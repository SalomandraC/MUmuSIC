ALTER TABLE tracks ADD COLUMN audio_scope text NOT NULL DEFAULT 'fragment';
CREATE TABLE track_analysis (
  track_id bigint PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','processing','ready','failed')),
  audio_hash text, pipeline_version text NOT NULL DEFAULT '1',
  analysis_scope text NOT NULL CHECK (analysis_scope IN ('full_track','preview','fragment')),
  analyzed_at timestamptz, analyzed_duration_sec double precision,
  tempo_bpm double precision, valence double precision, arousal double precision,
  vocal_score double precision, tags jsonb, quality jsonb
);
CREATE INDEX track_analysis_hash ON track_analysis(audio_hash,pipeline_version) WHERE status='ready';
CREATE INDEX track_analysis_pending ON track_analysis(track_id) WHERE status='pending';
CREATE FUNCTION enqueue_track() RETURNS trigger AS $$
BEGIN
  INSERT INTO track_analysis(track_id,analysis_scope) VALUES(NEW.id,NEW.audio_scope);
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
CREATE TRIGGER enqueue AFTER INSERT ON tracks FOR EACH ROW WHEN (NEW.file_format <> 'metadata')
EXECUTE FUNCTION enqueue_track();
INSERT INTO track_analysis(track_id,analysis_scope)
SELECT id,audio_scope FROM tracks WHERE file_format <> 'metadata';
