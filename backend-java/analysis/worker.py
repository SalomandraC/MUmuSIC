import hashlib
import json
import os
import subprocess
import time
from pathlib import Path

import numpy as np
import psycopg
from psycopg.types.json import Jsonb
import essentia.standard as es

ROOT = Path(os.environ["STORAGE_ROOT"]).resolve()
VERSION = "1"
RATE = 16000
MODELS = Path("models")
MODEL = str(MODELS / "msd-musicnn-1.pb")
RESULT = ["analyzed_duration_sec", "tempo_bpm", "valence", "arousal", "vocal_score",
          "tags", "quality"]
embed = es.TensorflowPredictMusiCNN(graphFilename=MODEL, output="model/dense/BiasAdd")
tags_model = es.TensorflowPredictMusiCNN(graphFilename=MODEL, output="model/Sigmoid")
deam = es.TensorflowPredict2D(graphFilename=str(MODELS / "deam-msd-musicnn-2.pb"), output="model/Identity")
voice = es.TensorflowPredict2D(graphFilename=str(MODELS / "voice_instrumental-msd-musicnn-1.pb"),
                               output="model/Softmax")
classes = json.loads((MODELS / "classes.json").read_text())["classes"]


def analyze(path, analyzed_scope):
    input_options = ["-protocol_whitelist", "file", "-format_whitelist", "mp3,mov,wav,flac"]
    audio = subprocess.check_output(["ffmpeg", "-v", "error", "-nostdin", *input_options, "-i", str(path),
        "-t", "180", "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"], timeout=120)
    audio = np.frombuffer(audio, dtype=np.float32)
    duration = len(audio) / RATE
    if duration < 3:
        raise ValueError("слишком короткое аудио")
    total = float(subprocess.check_output(["ffprobe", "-v", "error", *input_options, "-show_entries",
        "format=duration", "-of", "csv=p=0", str(path)], timeout=15))
    features = embed(audio)
    v, a = np.clip((deam(features).mean(axis=0) - 1) / 8, 0, 1)
    vocal = float(voice(features).mean(axis=0)[1])
    scores = tags_model(audio).mean(axis=0)
    tempo, confidence, _, _, _ = es.RhythmExtractor2013()(es.Resample(
        inputSampleRate=RATE, outputSampleRate=44100)(audio))
    if not np.isfinite([total, v, a, vocal, confidence]).all():
        raise ValueError("некорректный результат")
    quality = {"coverage": min(1, duration / total), "file_seconds": total,
               "tempo_confidence": float(confidence), "window": "first_180_seconds"}
    tags = {name: round(float(score), 3) for name, score in zip(classes, scores) if score >= .25}
    scope = "fragment" if analyzed_scope == "full_track" and total > duration + 1 else analyzed_scope
    return [duration, float(tempo) if confidence > 0 else None, float(v), float(a),
            vocal, tags, quality], scope


def run(db):
    # One session owns inference, so a crashed worker can be recovered without a stale lease.
    if not db.execute("SELECT pg_try_advisory_lock(64791302)").fetchone()[0]:
        return
    db.execute("UPDATE track_analysis SET status='pending' WHERE status='processing'")
    while True:
        job = db.execute("""SELECT a.track_id,t.file_path,t.audio_scope FROM track_analysis a
            JOIN tracks t ON t.id=a.track_id WHERE a.status='pending' ORDER BY a.track_id LIMIT 1""").fetchone()
        if not job:
            time.sleep(3)
            continue
        track, relative, scope = job
        db.execute("UPDATE track_analysis SET status='processing' WHERE track_id=%s", (track,))
        try:
            path = (ROOT / relative.replace(chr(92), "/")).resolve()
            if not path.is_relative_to(ROOT):
                raise ValueError("путь вне хранилища")
            with path.open("rb") as stream:
                digest = hashlib.file_digest(stream, "sha256").hexdigest()
            cached = db.execute("SELECT " + ",".join(RESULT) + """ FROM track_analysis
                WHERE audio_hash=%s AND pipeline_version=%s AND status='ready' LIMIT 1""",
                (digest, VERSION)).fetchone()
            if cached:
                values = list(cached)
                if scope == "full_track" and values[-1]["file_seconds"] > values[0] + 1:
                    scope = "fragment"
            else:
                values, scope = analyze(path, scope)
            values[-2:] = [Jsonb(x) for x in values[-2:]]
            db.execute("UPDATE track_analysis SET " + ",".join(k+"=%s" for k in RESULT) +
                ",audio_hash=%s,analysis_scope=%s,pipeline_version=%s,analyzed_at=now(),status='ready' WHERE track_id=%s",
                (*values, digest, scope, VERSION, track))
        except psycopg.Error:
            raise
        except Exception as error:
            db.execute("UPDATE track_analysis SET status='failed',quality=%s WHERE track_id=%s",
                       (Jsonb({"error": type(error).__name__}), track))
            print("analysis failed", track, type(error).__name__, flush=True)


if __name__ == "__main__":
    while True:
        try:
            with psycopg.connect(os.environ["DATABASE_URL"], autocommit=True) as connection:
                run(connection)
        except psycopg.Error as error:
            print("database unavailable", type(error).__name__)
        time.sleep(5)

