import '../core/app_database/offline_catalog.dart';

bool matchesMood(OfflineSong song, String mood) => switch (mood) {
      'melancholy' => song.valence < .48,
      'happy' => song.valence > .55,
      'calm' => song.arousal < .48,
      'energetic' => song.arousal > .56,
      'aggressive' => song.arousal > .65 && song.valence < .48,
      _ => false,
    };

String genreKey(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

bool matchesGenre(Map<String, dynamic>? tags, Set<String> genres) {
  if (tags == null || tags.isEmpty) return false;
  for (final g in genres) {
    final key = genreKey(g);
    for (final entry in tags.entries) {
      if (genreKey(entry.key) == key &&
          entry.value is num &&
          (entry.value as num).toDouble() >= .3) {
        return true;
      }
    }
  }
  return false;
}

bool artistMatch(String requested, String catalogArtist) {
  final n = requested.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (n.isEmpty) return false;
  return catalogArtist
      .split(RegExp(r'\s*(?:,|&| feat\. )\s*', caseSensitive: false))
      .map((p) => p.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' '))
      .any((part) =>
          part == n ||
          (n.length >= 3 &&
              part.length >= 3 &&
              (part.contains(n) || n.contains(part))));
}

List<Map<String, dynamic>> selectOffline(
  List<OfflineSong> songs, {
  required List<String> artists,
  required Set<String> desired,
  required Set<String> avoid,
  required bool instrumental,
  required int minutes,
  required int variants,
  Set<String> genres = const {},
  double minEnergy = 0,
  double maxEnergy = 1,
  double minValence = 0,
  double maxValence = 1,
}) {
  final names = artists.map((a) => a.trim().toLowerCase()).toSet();
  final pool = songs.where((s) {
    if (!s.ready || (instrumental && (s.vocals ?? 1) >= .25)) return false;
    if (s.arousal < minEnergy ||
        s.arousal > maxEnergy ||
        s.valence < minValence ||
        s.valence > maxValence) {
      return false;
    }
    if (genres.isNotEmpty && !matchesGenre(s.analysis?['tags'], genres)) {
      return false;
    }
    if (names.isNotEmpty && !names.any((n) => artistMatch(n, s.artist))) {
      return false;
    }
    return desired.every((m) => matchesMood(s, m)) &&
        !avoid.any((m) => matchesMood(s, m));
  }).toList()
    ..sort((a, b) => a.id.compareTo(b.id));
  const labels = ['Спокойный', 'Энергичный', 'С постепенным подъёмом'];
  final result = <Map<String, dynamic>>[];
  final previous = <String>{};
  final compositions = <Set<String>>[];
  final target = minutes * 60;
  for (int style = 0; style < variants; style++) {
    final tracks = <OfflineSong>[];
    final chosen = <String>{};
    int seconds = 0;
    while (seconds < target) {
      final energy =
          switch (style) { 0 => .3, 1 => .75, _ => .3 + .4 * seconds / target };
      OfflineSong? best;
      double bestScore = double.infinity;
      for (final s in pool) {
        if (chosen.contains(s.hash)) continue;
        final n = tracks.length;
        if (artists.length != 1 &&
            n >= 2 &&
            tracks.last.artist.toLowerCase() == s.artist.toLowerCase() &&
            tracks[n - 2].artist.toLowerCase() == s.artist.toLowerCase()) {
          continue;
        }
        if (n > 0 && s.seconds > 2 * (target - seconds)) continue;
        final score =
            (s.arousal - energy).abs() + (previous.contains(s.hash) ? 0.65 : 0);
        if (score < bestScore) {
          bestScore = score;
          best = s;
        }
      }
      if (best == null) break;
      tracks.add(best);
      seconds += best.seconds;
      chosen.add(best.hash);
    }
    if (chosen.isEmpty ||
        compositions.any((old) =>
            chosen.intersection(old).length > .75 * chosen.union(old).length)) {
      continue;
    }
    result.add({
      'name': labels[style],
      'seconds': seconds,
      'tracks': [
        for (final s in tracks)
          {
            'id': s.id,
            'title': s.title,
            'artist': s.artist,
            'seconds': s.seconds,
            'scope': s.analysis?['analysis_scope']
          }
      ]
    });
    compositions.add(chosen);
    previous.addAll(chosen);
  }
  return result;
}
