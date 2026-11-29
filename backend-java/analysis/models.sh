set -eu
mkdir -p models
base=https://essentia.upf.edu/models
for graph in feature-extractors/musicnn/msd-musicnn-1 classification-heads/deam/deam-msd-musicnn-2 classification-heads/voice_instrumental/voice_instrumental-msd-musicnn-1; do
  curl --fail --retry 3 "$base/$graph.pb" -o "models/$(basename "$graph").pb"
done
curl --fail --retry 3 "$base/feature-extractors/musicnn/msd-musicnn-1.json" -o models/classes.json
