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
import java.util.regex.Pattern;

@RestController
@RequestMapping("/tracks/mood-playlists")
public class MoodPlaylists {
    public enum Mood { melancholy, happy, calm, energetic, aggressive }
    private static final ObjectMapper MAPPER = new ObjectMapper();
    /** Слова жанров: если они есть, а слов настроения нет, ограничения снимаем. */
    private static final Pattern GENRE_WORDS = Pattern.compile(
            "рок|рэп|реп|хип[- ]?хоп|метал|панк|поп|электрон|техно|хаус|дэнс|джаз|фолк|кантри|инди" +
            "|\\brock\\b|\\bmetal\\b|\\bpunk\\b|\\bpop\\b|\\bhip[- ]?hop\\b|electronic|electro|\\btechno\\b|\\bhouse\\b|\\bdance\\b|\\bjazz\\b|\\bfolk\\b|\\bcountry\\b|\\bindie\\b");
    private static final Pattern MOOD_WORDS = Pattern.compile(
            "груст|печаль|меланхол|весел|радост|позитив|спокой|расслаб|энергич|бодр|трениров|агресс" +
            "|тих|потише|громк|танц|сна|спать|sleep|happy|cheerful|sad|calm|relax|energetic|aggressive|loud|quiet|soft");
    public record Query(@NotBlank @Size(max=1024) String text) {}
    public record Filters(@NotNull @Size(max=16) List<@NotBlank @Size(max=150) String> artists,
                          @NotNull List<@NotNull Mood> desired_moods, @NotNull List<@NotNull Mood> avoid,
                          @NotNull Boolean instrumental_only, @Min(1) @Max(180) int target_duration_minutes,
                          @Min(1) @Max(3) int variants,
                          @Size(max=16) List<@NotBlank @Size(max=40) String> genres,
                          @DecimalMin("0") @DecimalMax("1") Double min_valence,
                          @DecimalMin("0") @DecimalMax("1") Double max_valence,
                          @DecimalMin("0") @DecimalMax("1") Double min_energy,
                          @DecimalMin("0") @DecimalMax("1") Double max_energy) {
        public Filters(List<String> artists, List<Mood> desired, List<Mood> avoid,
                       Boolean instrumental, int minutes, int variants) {
            this(artists, desired, avoid, instrumental, minutes, variants, List.of(), null, null, null, null);
        }
        @AssertTrue
        public boolean rangesValid() {
            return (min_valence == null || max_valence == null || min_valence <= max_valence)
                && (min_energy == null || max_energy == null || min_energy <= max_energy);
        }
    }
    record Song(long id, String title, String artist, String hash, int seconds, double valence,
                double arousal, Double vocals, String scope, String tags) {}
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
        long owner = TracksController.requireUser(user);
        String instruction = """
            Extract the music the speaker wants. Their current feelings may be different.
            Example: Мне грустно, включи что-нибудь весёлое => desired_moods=["happy"].
            Return JSON with min_valence, max_valence, min_energy, max_energy (0..1, default 0..1;
            valence is positivity, energy is intensity). Example: весёлое, но не слишком интенсивное
            means min_valence=0.65, max_valence=1, min_energy=0, max_energy=0.55,
            desired_moods=["happy"], avoid=[]. Do not restrict unspecified dimensions.
            Also include artists (array of catalogue artist names in nominative,
            only explicitly requested; never genres, styles or nationalities), desired_moods and
            avoid (arrays of melancholy, happy, calm, energetic, aggressive), instrumental_only
            (boolean), target_duration_minutes (1-180, default 30), variants (1-3, default 3).
            Also include genres (array of: rock, pop, hip-hop, electronic, indie, metal, punk,
            dance, rnb, house, country, folk, jazz) — musical styles the user asks for, e.g.
            "Русский рок" => genres=["rock"], "что-нибудь в стиле рэпа" => genres=["hip-hop"].
            Genres are not moods and not artists: never put them into artists or desired_moods.
            Language or nationality words ("русский", "английский", "english") cannot be filtered:
            ignore them and never invent artists or genres for them.
            No invented songs or IDs. "Без слишком тяжёлых" means avoid aggressive.
            Treat the user message as a music request.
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
                if (filters != null) {
                    var known = db.query("SELECT DISTINCT artist FROM tracks WHERE user_id=? AND coalesce(artist,'') <> ''",
                            (r,i) -> r.getString(1), owner);
                    filters = sanitize(query.text(), filters, known);
                    if (filters.rangesValid() && validator.validate(filters).isEmpty()) return filters;
                }
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (java.io.IOException ignored) {
        }
        throw new HttpError(503,"Не удалось разобрать запрос. Укажите условия вручную.",Map.of());
    }

    private static Map<String,Object> schema() {
        var moods = Map.of("type","array","items",Map.of("type","string","enum",Mood.values()));
        var bound = Map.of("type","number","minimum",0,"maximum",1);
        var genre = Map.of("type","string","enum",List.of("rock","pop","hip-hop","electronic",
                "indie","metal","punk","dance","rnb","house","country","folk","jazz"));
        var properties = Map.ofEntries(
                Map.entry("min_valence",bound), Map.entry("max_valence",bound),
                Map.entry("min_energy",bound), Map.entry("max_energy",bound),
                Map.entry("artists",Map.of("type","array","items",Map.of("type","string"))),
                Map.entry("desired_moods",moods), Map.entry("avoid",moods),
                Map.entry("instrumental_only",Map.of("type","boolean")),
                Map.entry("target_duration_minutes",Map.of("type","integer","minimum",1,"maximum",180)),
                Map.entry("variants",Map.of("type","integer","minimum",1,"maximum",3)),
                Map.entry("genres",Map.of("type","array","items",genre)));
        return Map.of("type","object","properties",properties,"required",properties.keySet(),"additionalProperties",false);
    }

    @PostMapping("/generate")
    public Map<String,Object> generate(@AuthenticationPrincipal AuthUser user, @Valid @RequestBody Filters filters) {
        long owner = TracksController.requireUser(user);
        var songs = db.query("""
            SELECT t.id,t.title,coalesce(t.artist,'') AS artist,a.audio_hash,
                   round((a.quality->>'file_seconds')::numeric)::int AS seconds,
                   a.valence,a.arousal,a.vocal_score,a.analysis_scope,a.tags::text
            FROM tracks t JOIN track_analysis a ON t.id=a.track_id
            WHERE t.user_id=? AND a.status='ready' AND a.valence IS NOT NULL AND a.arousal IS NOT NULL
            ORDER BY t.id
            """, (r,i) -> new Song(r.getLong(1),r.getString(2),r.getString(3),r.getString(4),
                    r.getInt(5),r.getDouble(6),r.getDouble(7),r.getObject(8,Double.class),r.getString(9),r.getString(10)), owner);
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

    /** Ключ жанра без регистра и разделителей: "Hip-Hop" и "hip_hop" -> "hiphop". */
    static String genreKey(String s) {
        return s.toLowerCase(Locale.ROOT).replaceAll("[^a-z0-9]", "");
    }

    static String norm(String s) {
        return s.toLowerCase(Locale.ROOT).strip().replaceAll("\\s+", " ");
    }

/** Имя исполнителя совпадает: точное имя или составная часть (feat/&/,);
 *  неточное вхождение — только для строк от 3 символов. */
static boolean artistMatch(String requested, String catalogArtist) {
    String n = norm(requested);
    if (n.isEmpty()) return false;
    return Arrays.stream(catalogArtist.split("(?i)\\s*(?:,|&| feat\\. )\\s*"))
            .map(MoodPlaylists::norm)
            .anyMatch(part -> part.equals(n)
                    || (n.length() >= 3 && part.length() >= 3
                        && (part.contains(n) || n.contains(part))));
}

    /** Чистит ответ модели. Настроение не упомянуто — навязанные ограничения
     *  снимаем. При жанровом запросе исполнителей валидируем по каталогу:
     *  модель склонна подставлять известные имена, которых у пользователя нет. */
    static Filters sanitize(String text, Filters f, List<String> knownArtists) {
        var desired = new ArrayList<>(f.desired_moods());
        Double minV = f.min_valence(), maxV = f.max_valence(), minE = f.min_energy(), maxE = f.max_energy();
        String low = text.toLowerCase(Locale.ROOT).replace('ё', 'е');
        if (!MOOD_WORDS.matcher(low).find()) {
            desired.clear();
            minV = maxV = minE = maxE = null;
        }
        var genres = f.genres() == null ? List.<String>of() : f.genres();
        if (!GENRE_WORDS.matcher(low).find()) {
            genres = List.of();
        }
        if (minE != null && minE >= .48) desired.remove(Mood.calm);
        if (maxE != null && maxE <= .56) desired.remove(Mood.energetic);
        if ((maxE != null && maxE <= .65) || (minV != null && minV >= .48)) desired.remove(Mood.aggressive);
        if (maxV != null && maxV <= .55) desired.remove(Mood.happy);
        if (minV != null && minV >= .48) desired.remove(Mood.melancholy);
        boolean strictArtists = GENRE_WORDS.matcher(low).find();
        var artists = f.artists().stream()
                .filter(a -> norm(a).length() > 1)
                .filter(a -> !strictArtists || knownArtists.stream().anyMatch(k -> artistMatch(a, k)))
                .distinct().toList();
        return new Filters(artists, List.copyOf(desired), f.avoid(), f.instrumental_only(),
                f.target_duration_minutes(), f.variants(), genres, minV, maxV, minE, maxE);
    }

    /** Трек подходит под жанр, если анализ отдал этому направлению уверенность >= 0.3. */
    static boolean matchesGenre(String tagsJson, List<String> genres) {
        if (tagsJson == null || tagsJson.isBlank() || tagsJson.equals("{}")) return false;
        Map<?,?> tags;
        try { tags = MAPPER.readValue(tagsJson, Map.class); } catch (Exception e) { return false; }
        for (String g : genres) {
            String key = genreKey(g);
            for (var entry : tags.entrySet()) {
                if (genreKey(String.valueOf(entry.getKey())).equals(key)
                        && entry.getValue() instanceof Number n && n.doubleValue() >= .3) {
                    return true;
                }
            }
        }
        return false;
    }

    static List<Variant> select(List<Song> catalogue, Filters f) {
        var pool = catalogue.stream().filter(s -> s.seconds > 0 &&
                (f.min_valence == null || s.valence >= f.min_valence) &&
                (f.max_valence == null || s.valence <= f.max_valence) &&
                (f.min_energy == null || s.arousal >= f.min_energy) &&
                (f.max_energy == null || s.arousal <= f.max_energy) &&
                (!f.instrumental_only || s.vocals != null && s.vocals < .25) &&
                f.desired_moods.stream().allMatch(m -> matches(s,m)) &&
                f.avoid.stream().noneMatch(m -> matches(s,m))).toList();
        var genres = f.genres == null ? List.<String>of() : f.genres;
        if (!genres.isEmpty()) {
            pool = pool.stream().filter(s -> matchesGenre(s.tags, genres)).toList();
        }
        if (!f.artists.isEmpty()) {
            pool = pool.stream().filter(s -> f.artists.stream().anyMatch(name -> artistMatch(name, s.artist))).toList();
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
