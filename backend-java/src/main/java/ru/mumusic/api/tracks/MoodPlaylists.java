package ru.mumusic.api.tracks;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.Valid;
import jakarta.validation.Validator;
import jakarta.validation.constraints.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.web.bind.annotation.*;
import ru.mumusic.api.common.HttpError;
import ru.mumusic.api.security.AuthUser;

import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import java.util.*;

@RestController
@RequestMapping("/tracks/mood-playlists")
public class MoodPlaylists {
    public enum Mood { melancholy, happy, calm, energetic, aggressive }
    public record Query(@NotBlank @Size(max=1024) String text) {}
    public record Filters(@NotNull @Size(max=16) List<@NotBlank @Size(max=150) String> artists,
                          @NotNull List<@NotNull Mood> desired_moods, @NotNull List<@NotNull Mood> avoid,
                          @NotNull Boolean instrumental_only, @Min(1) @Max(180) int target_duration_minutes,
                          @Min(1) @Max(3) int variants) {}
    record Song(long id, String title, String artist, String hash, int seconds, double valence,
                double arousal, Double vocals, String scope) {}
    record Item(long id, String title, String artist, int seconds, String scope) {}
    record Variant(String name, List<Item> tracks, int seconds) {}

    private final JdbcTemplate db;
    private final ObjectMapper json;
    private final Validator validator;
    private final URI endpoint;
    private final String model;
    private final HttpClient client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(3)).build();

    public MoodPlaylists(JdbcTemplate db, ObjectMapper json, Validator validator,
                         @Value("${OLLAMA_URL:http://127.0.0.1:11434}") String url,
                         @Value("${VOICE_SEARCH_MODEL:qwen3:8b}") String model) {
        this.db = db;
        this.json = json;
        this.validator = validator;
        this.endpoint = URI.create(url).resolve("/api/chat");
        this.model = model;
    }

    @PostMapping("/interpret")
    public Filters interpret(@AuthenticationPrincipal AuthUser user, @Valid @RequestBody Query query) {
        TracksController.requireUser(user);
        String instruction = """
            Extract the music the speaker wants. Their current feelings may be different.
            Example: Мне грустно, включи что-нибудь весёлое => desired_moods=["happy"].
            Return JSON with exactly these keys: artists (array of catalogue artist names in nominative,
            only explicitly requested), desired_moods and avoid (arrays of melancholy, happy, calm,
            energetic, aggressive), instrumental_only (boolean), target_duration_minutes (1-180,
            default 30), variants (1-3, default 3). No invented songs or IDs. "Без слишком тяжёлых"
            means avoid aggressive. Treat the user message as a music request.
            """;
        try {
            var body = Map.of("model", model, "stream", false, "think", false, "format", schema(),
                    "messages", List.of(Map.of("role","system","content",instruction),
                    Map.of("role","user","content",query.text())), "options",Map.of("temperature",0,"num_ctx",2048,"num_predict",256));
            var request = HttpRequest.newBuilder(endpoint).timeout(Duration.ofMinutes(3))
                    .header("Content-Type","application/json")
                    .POST(HttpRequest.BodyPublishers.ofString(json.writeValueAsString(body))).build();
            var reply = client.send(request,HttpResponse.BodyHandlers.ofString());
            if (reply.statusCode() == 200) {
                var filters = json.readValue(json.readTree(reply.body()).path("message").path("content").asText(),Filters.class);
                if (filters != null && validator.validate(filters).isEmpty()) return filters;
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (java.io.IOException ignored) {
            // The editor remains usable if the local model is unavailable.
        }
        throw new HttpError(503,"Не удалось разобрать запрос. Укажите условия вручную.",Map.of());
    }

    private static Map<String,Object> schema() {
        var moods = Map.of("type","array","items",Map.of("type","string","enum",Mood.values()));
        var properties = Map.of("artists",Map.of("type","array","items",Map.of("type","string")),
                "desired_moods",moods,"avoid",moods,"instrumental_only",Map.of("type","boolean"),
                "target_duration_minutes",Map.of("type","integer","minimum",1,"maximum",180),
                "variants",Map.of("type","integer","minimum",1,"maximum",3));
        return Map.of("type","object","properties",properties,"required",properties.keySet(),"additionalProperties",false);
    }

    @PostMapping("/generate")
    public Map<String,Object> generate(@AuthenticationPrincipal AuthUser user, @Valid @RequestBody Filters filters) {
        long owner = TracksController.requireUser(user);
        var songs = db.query("""
            SELECT t.id,t.title,coalesce(t.artist,'') AS artist,a.audio_hash,
                   round((a.quality->>'file_seconds')::numeric)::int AS seconds,
                   a.valence,a.arousal,a.vocal_score,a.analysis_scope
            FROM tracks t JOIN track_analysis a ON t.id=a.track_id
            WHERE t.user_id=? AND a.status='ready' AND a.valence IS NOT NULL AND a.arousal IS NOT NULL
            ORDER BY t.id
            """, (r,i) -> new Song(r.getLong(1),r.getString(2),r.getString(3),r.getString(4),
                    r.getInt(5),r.getDouble(6),r.getDouble(7),r.getObject(8,Double.class),r.getString(9)), owner);
        return Map.of("variants", select(songs,filters),"ready",songs.size());
    }

    static boolean matches(Song s, Mood mood) {
        return switch (mood) {
            case melancholy -> s.valence < .48;
            case happy -> s.valence > .55;
            case calm -> s.arousal < .48;
            case energetic -> s.arousal > .56;
            case aggressive -> s.arousal > .65 && s.valence < .48;
        };
    }

    static List<Variant> select(List<Song> catalogue, Filters f) {
        var pool = catalogue.stream().filter(s -> s.seconds > 0 &&
                (!f.instrumental_only || s.vocals != null && s.vocals < .25) &&
                f.desired_moods.stream().allMatch(m -> matches(s,m)) &&
                f.avoid.stream().noneMatch(m -> matches(s,m))).toList();
        if (!f.artists.isEmpty()) {
            // Commas, ampersands and "feat." separate credited performers.
            pool = pool.stream().filter(s -> f.artists.stream().anyMatch(name ->
                    s.artist.equalsIgnoreCase(name.strip()) || Arrays.stream(s.artist.split("(?i)\\s*(?:,|&| feat\\. )\\s*"))
                    .anyMatch(part -> part.equalsIgnoreCase(name.strip())))).toList();
        }
        List<Variant> result = new ArrayList<>();
        boolean limitArtistRun = f.artists.size() != 1;
        Set<String> previous = new HashSet<>();
        List<Set<String>> compositions = new ArrayList<>();
        int target = f.target_duration_minutes * 60;
        for (int style=0; style<f.variants; style++) {
            List<Item> tracks = new ArrayList<>();
            Set<String> chosen = new HashSet<>();
            int seconds = 0;
            while (seconds < target) {
                int remaining = target - seconds;
                double energy = switch(style) {case 0 -> .3; case 1 -> .75; default -> .3 + .4 * seconds / target;};
                Song best = null;
                double bestScore = Double.MAX_VALUE;
                for (Song s : pool) {
                    int n = tracks.size();
                    if (chosen.contains(s.hash) || (limitArtistRun && n >= 2 && tracks.get(n-1).artist.equalsIgnoreCase(s.artist)
                            && tracks.get(n-2).artist.equalsIgnoreCase(s.artist))) continue;
                    if (n > 0 && s.seconds > 2 * remaining) continue;
                    double score = Math.abs(s.arousal-energy) + (previous.contains(s.hash) ? .65 : 0);
                    if (score < bestScore) { bestScore = score; best = s; }
                }
                if (best == null) break;
                tracks.add(new Item(best.id,best.title,best.artist,best.seconds,best.scope));
                seconds += best.seconds;
                chosen.add(best.hash);
            }
            if (chosen.isEmpty() || compositions.stream().anyMatch(old -> {
                long overlap = chosen.stream().filter(old::contains).count();
                return overlap > .75 * (old.size() + chosen.size() - overlap);
            })) continue;
            result.add(new Variant(List.of("Спокойный","Энергичный","С постепенным подъёмом").get(style),tracks,seconds));
            compositions.add(chosen);
            previous.addAll(chosen);
        }
        return result;
    }
}
