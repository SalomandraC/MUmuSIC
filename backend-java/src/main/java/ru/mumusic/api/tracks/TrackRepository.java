package ru.mumusic.api.tracks;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;
import ru.mumusic.api.common.Db;

import java.util.List;
import java.util.Optional;

@Repository
public class TrackRepository {

    static final RowMapper<Track> MAPPER = (rs, i) -> new Track(
            rs.getLong("id"),
            rs.getLong("user_id"),
            rs.getString("title"),
            rs.getString("artist"),
            rs.getString("album"),
            Db.intOrNull(rs, "duration"),
            rs.getString("file_path"),
            rs.getString("file_format"),
            rs.getString("file_size"),
            rs.getString("notes"),
            rs.getBoolean("is_public"),
            rs.getInt("play_count"),
            Db.instant(rs, "created_at")
    );

    private final JdbcTemplate jdbc;

    private final ObjectMapper json;

    public TrackRepository(JdbcTemplate jdbc, ObjectMapper json) {
        this.jdbc = jdbc;
        this.json = json;
    }

    public record NewTrack(String title, String artist, String album, Integer duration, String notes, boolean isPublic, String scope) {}

    public Track create(long userId, NewTrack t, String filePath, String fileFormat, long fileSize) {
        return jdbc.queryForObject("""
                INSERT INTO tracks (user_id, title, artist, album, duration, file_path, file_format, file_size, notes, is_public,audio_scope)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                RETURNING *
                """, MAPPER,
                userId, t.title(), t.artist(), t.album(), t.duration(), filePath, fileFormat, fileSize, t.notes(), t.isPublic(), t.scope());
    }

    public Optional<Track> findById(long id) {
        return jdbc.query("SELECT * FROM tracks WHERE id = ? LIMIT 1", MAPPER, id).stream().findFirst();
    }

    public record CatalogEntry(Track track, JsonNode analysis) {}

    public List<CatalogEntry> findByUserId(long userId) {
        return jdbc.query("""
                SELECT t.*, CASE WHEN a.status = 'ready' THEN jsonb_build_object(
                    'audio_hash', a.audio_hash, 'pipeline_version', a.pipeline_version,
                    'analysis_scope', a.analysis_scope, 'valence', a.valence,
                    'arousal', a.arousal, 'vocal_score', a.vocal_score,
                    'tempo_bpm', a.tempo_bpm, 'tags', a.tags,
                    'file_seconds', a.quality->'file_seconds',
                    'analyzed_duration_sec', a.analyzed_duration_sec
                ) END AS analysis
                FROM tracks t LEFT JOIN track_analysis a ON a.track_id = t.id
                WHERE t.user_id = ? AND t.file_format != 'metadata'
                ORDER BY t.created_at DESC
                """, (rs, row) -> {
                    String raw = rs.getString("analysis");
                    try {
                        return new CatalogEntry(MAPPER.mapRow(rs, row), raw == null ? null : json.readTree(raw));
                    } catch (JsonProcessingException e) {
                        throw new java.sql.SQLException("Invalid track analysis", e);
                    }
                }, userId);
    }

    public boolean delete(long id, long userId) {
        return !jdbc.queryForList("DELETE FROM tracks WHERE id = ? AND user_id = ? RETURNING id", Long.class, id, userId)
                .isEmpty();
    }
}
