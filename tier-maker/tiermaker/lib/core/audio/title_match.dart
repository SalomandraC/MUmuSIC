import 'dart:math' as math;

import 'package:mumusic/core/audio/ru_numbers.dart';

String normalizeTitle(String value) {
  var result = value.toLowerCase();
  result =
      result.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();
  result = foldRussianNumbers(result);
  result = result.replaceAllMapped(
      RegExp(r'([a-zа-яё])([0-9])'), (m) => '${m[1]} ${m[2]}');
  result = result.replaceAllMapped(
      RegExp(r'([0-9])([a-zа-яё])'), (m) => '${m[1]} ${m[2]}');
  return result.trim();
}

const commandWords = {
  'play',
  'track',
  'me',
  'song',
  'please',
  'the',
  'a',
  'включи',
  'включить',
  'мне',
  'номер',
  'врубить',
  'поставь',
  'поставить',
  'запусти',
  'запустить',
  'играй',
  'сыграй',
  'трек',
  'песню',
  'песня',
  'музыку',
  'композицию',
  'давай',
  'эй',
  'ну',
  'пожалуйста',
};

String stripCommandWords(String normalized) => normalized
    .split(' ')
    .skipWhile((w) => commandWords.contains(w) && w != 'the' && w != 'a')
    .join(' ');

int matchTrackTitle(String query, List<String> titles) {
  final key = normalizeTitle(query);
  if (key.isEmpty) return -1;
  final names = titles.map(normalizeTitle).toList();
  final exact = names.indexOf(key);
  if (exact >= 0) return exact;
  final contained = [
    for (var i = 0; i < names.length; i++)
      if (' ${names[i]} '.contains(' $key ')) i
  ];
  if (contained.length == 1) return contained.first;
  if (contained.length > 1) return -1;

  final digits =
      key.split(' ').where((t) => RegExp(r'^[0-9]+$').hasMatch(t)).toSet();
  bool digitsOk(String name) =>
      digits.isEmpty || digits.every(name.split(' ').contains);

  final letterBest = _bestByCosine(key, names, digitsOk);
  if (letterBest != null) return letterBest;

  final skelKey = _skeleton(key);
  if (skelKey.isEmpty) return -1;
  final skelBest = _bestByCosine(
      skelKey, names.map(_skeleton).toList(), digitsOk,
      floor: 0.55, margin: 0.10);
  return skelBest ?? -1;
}

int? _bestByCosine(
    String query, List<String> names, bool Function(String) digitsOk,
    {double floor = 0.45, double margin = 0.08}) {
  final queryVector = _vector(query);
  var best = -1;
  var bestScore = 0.0, runnerUp = 0.0;
  for (var i = 0; i < names.length; i++) {
    if (!digitsOk(names[i])) continue;
    final score = _cosine(queryVector, _vector(names[i]));
    if (score > bestScore) {
      runnerUp = bestScore;
      bestScore = score;
      best = i;
    } else if (score > runnerUp) {
      runnerUp = score;
    }
  }
  return bestScore >= floor && bestScore - runnerUp >= margin ? best : null;
}

String _skeleton(String normalized) {
  // The English article is often transcribed as «зе», «зэ» or «дэ».
  var result = normalized
      .replaceAll(RegExp(r'(^| )(зе|зэ|дэ)(?= )'), ' the')
      .replaceAll('ph', 'f')
      .replaceAll('ck', 'k')
      .replaceAll('gh', '')
      .replaceAll('th', 't');
  result = result.split('').map((c) => _translit[c] ?? c).join();
  result = result.replaceAll(RegExp(r'[aeiouy]+'), '');
  return result.trim();
}

const _translit = {
  'а': 'a',
  'б': 'b',
  'в': 'v',
  'г': 'g',
  'д': 'd',
  'е': 'e',
  'ё': 'e',
  'ж': 'z',
  'з': 'z',
  'и': 'i',
  'й': '',
  'к': 'k',
  'л': 'l',
  'м': 'm',
  'н': 'n',
  'о': 'o',
  'п': 'p',
  'р': 'r',
  'с': 's',
  'т': 't',
  'у': 'u',
  'ф': 'f',
  'х': 'h',
  'ц': 'c',
  'ч': 'c',
  'ш': 's',
  'щ': 's',
  'ъ': '',
  'ы': 'i',
  'ь': '',
  'э': 'e',
  'ю': 'u',
  'я': 'a',
};

List<String> _grams(String doc) {
  final padded = ' $doc ';
  return [
    for (var i = 0; i + 3 <= padded.length; i++) padded.substring(i, i + 3)
  ];
}

Map<String, double> _vector(String doc) {
  final grams = _grams(doc);
  final counts = <String, int>{};
  for (final gram in grams) {
    counts[gram] = (counts[gram] ?? 0) + 1;
  }
  return {
    for (final entry in counts.entries) entry.key: entry.value / grams.length
  };
}

double _cosine(Map<String, double> a, Map<String, double> b) {
  var dot = 0.0, normA = 0.0, normB = 0.0;
  for (final entry in a.entries) {
    normA += entry.value * entry.value;
    final other = b[entry.key];
    if (other != null) dot += entry.value * other;
  }
  for (final value in b.values) {
    normB += value * value;
  }
  if (normA == 0 || normB == 0) return 0;
  return dot / math.sqrt(normA * normB);
}

class SearchEntry {
  final String title, artist;
  late final text = _vector('$title $artist');
  late final sound = _vector(_skeleton(title));
  late final tokens = '$title $artist'.split(' ').toSet();
  SearchEntry._(this.title, this.artist);
  static final _cache = <(String, String), SearchEntry>{};
  static SearchEntry of(String name, String author) {
    final key = (name, author);
    if (_cache.length >= 8192 && !_cache.containsKey(key))
      _cache.remove(_cache.keys.first);
    return _cache.putIfAbsent(
        key, () => SearchEntry._(normalizeTitle(name), normalizeTitle(author)));
  }
}

class _CatalogIndex {
  final List<SearchEntry> entries;
  final text = <String, List<(int, double)>>{};
  final sound = <String, List<(int, double)>>{};
  _CatalogIndex(List<SearchEntry> source) : entries = List.of(source) {
    for (var i = 0; i < entries.length; i++) {
      _add(text, entries[i].text, i);
      _add(sound, entries[i].sound, i);
    }
  }
  static void _add(
      Map<String, List<(int, double)>> index, Map<String, double> v, int id) {
    final norm = math.sqrt(v.values.fold<double>(0, (a, b) => a + b * b));
    for (final e in v.entries) {
      (index[e.key] ??= []).add((id, e.value / norm));
    }
  }

  Map<int, double> score(String query, Map<String, List<(int, double)>> index) {
    final v = _vector(query);
    final norm = math.sqrt(v.values.fold<double>(0, (a, b) => a + b * b));
    final scores = <int, double>{};
    for (final e in v.entries) {
      final weight = e.value / norm;
      for (final (id, value) in index[e.key] ?? const <(int, double)>[]) {
        scores[id] = (scores[id] ?? 0) + weight * value;
      }
    }
    return scores;
  }

  bool matches(List<SearchEntry> source) {
    if (source.length != entries.length) return false;
    for (var i = 0; i < entries.length; i++) {
      if (!identical(source[i], entries[i])) return false;
    }
    return true;
  }
}

_CatalogIndex? _lastIndex;
List<int> candidatesFor(String query, List<SearchEntry> entries) {
  var index = _lastIndex;
  if (index == null || !index.matches(entries)) {
    index = _CatalogIndex(entries);
    _lastIndex = index;
  }
  final numbers = RegExp(r'\d+').allMatches(query).map((m) => m[0]!).toSet();
  final scores = index.score(query, index.text);
  index.score(_skeleton(query), index.sound).forEach((id, s) {
    scores[id] = math.max(scores[id] ?? 0, s);
  });
  final ids = scores.keys
      .where((i) => numbers.every(entries[i].tokens.contains))
      .toList()
    ..sort((a, b) {
      final cmp = scores[b]!.compareTo(scores[a]!);
      return cmp == 0 ? a.compareTo(b) : cmp;
    });
  return ids.take(12).toList();
}

// Pocket may only choose among plausible matches. Compare numbers in order,
// including repetitions. Artist numbers matter only for a title + artist query.
List<int> pocketCandidates(
    String key, List<SearchEntry> entries, List<int> ids) {
  final number = RegExp(r'\d+');
  String digits(String s) => number.allMatches(s).map((m) => m[0]).join(',');
  final required = digits(key);
  final letters = _vector(key);
  final sound = _vector(_skeleton(key));
  final seen = <(String, String)>{};
  final scores = <int, double>{};
  for (final id in ids) {
    final e = entries[id];
    if (e.title.isEmpty || !seen.add((e.title, e.artist))) continue;
    for (final field in {
      e.title,
      '${e.title} ${e.artist}',
      '${e.artist} ${e.title}'
    }) {
      if (digits(field) != required) continue;
      final literal = _cosine(letters, _vector(field));
      final phonetic = _cosine(sound, _vector(_skeleton(field)));
      if (literal < .45 && phonetic < .55) continue;
      scores[id] = math.max(scores[id] ?? 0.0, math.max(literal, phonetic));
    }
  }
  final ranked = scores.keys.toList()
    ..sort((a, b) => scores[b]!.compareTo(scores[a]!));
  if (ranked.isEmpty) return [];
  final floor = scores[ranked.first]! - .12;
  return ranked.where((id) => scores[id]! >= floor).take(5).toList();
}

int exactTrack(String key, List<SearchEntry> entries) {
  final matches = <int>[];
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    if (key == e.title ||
        key == '${e.title} ${e.artist}' ||
        key == '${e.artist} ${e.title}') matches.add(i);
  }
  if (matches.isEmpty) return -1;
  final first = entries[matches.first];
  return matches.every((i) =>
          entries[i].title == first.title && entries[i].artist == first.artist)
      ? matches.first
      : -2;
}

int? matchTitleByArtist(String key, List<SearchEntry> entries) {
  final split =
      RegExp(r'^(.+) (?:от|by|исполнителя|группы) (.+)$').firstMatch(key);
  if (split == null) return null;
  final title = split[1]!, artist = split[2]!;
  var best = -1, highest = 0.0, second = 0.0;
  final seen = <(String, String)>{};
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (!seen.add((entry.title, entry.artist))) continue;
    final artistScore = _spokenScore(artist, entry.artist, partial: true);
    if (artistScore < .75) continue;
    final titleScore = _spokenScore(title, entry.title);
    if (titleScore < .72) continue;
    final score = (titleScore + artistScore) / 2;
    if (score > highest) {
      second = highest;
      highest = score;
      best = i;
    } else {
      second = math.max(second, score);
    }
  }
  if (best < 0) return -1;
  return highest - second >= .06 ? best : -2;
}

double _spokenScore(String query, String field, {bool partial = false}) {
  if (field.isEmpty) return 0;
  if (query == field) return 1;
  final words = field.split(' ');
  final count = query.split(' ').length;
  final options = {field};
  if (partial) {
    for (var i = 0; i + count <= words.length; i++) {
      options.add(words.sublist(i, i + count).join(' '));
    }
  }
  String sound(String s) =>
      _skeleton(s.replaceAllMapped(RegExp(r'c(?=[eiy])'), (_) => 's'))
          .replaceAll(' ', '');
  final a = sound(query);
  final numbers = RegExp(r'\d+');
  String digits(String s) => numbers.allMatches(s).map((m) => m[0]).join(',');
  var best = 0.0;
  for (final option in options) {
    if (query == option) return .98;
    final b = sound(option);
    if (a.length < 3 || b.isEmpty || digits(query) != digits(option)) continue;
    var row = List.generate(b.length + 1, (i) => i);
    for (var i = 0; i < a.length; i++) {
      final next = [i + 1];
      for (var j = 0; j < b.length; j++) {
        next.add(math.min(math.min(next.last, row[j + 1]) + 1,
            row[j] + (a[i] == b[j] ? 0 : 1)));
      }
      row = next;
    }
    best = math.max(best, .97 * (1 - row.last / math.max(a.length, b.length)));
  }
  return best;
}
