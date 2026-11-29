import 'dart:math' as math;

import 'package:mumusic/core/audio/ru_numbers.dart';

/// Нормализованная форма названия: нижний регистр (поиск не зависит от
/// регистра), «four hundred four» и «четыреста четыре» → 404,
/// разделение цифр и букв, пунктуация заменяется пробелами.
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

/// Слова команды, которые не являются названием трека. Используются
/// как запасной путь подбора, если модель не извлекла название.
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

/// Убирает командные слова из нормализованной фразы — остаётся название.
String stripCommandWords(String normalized) => normalized
    .split(' ')
    .skipWhile((w) => commandWords.contains(w) && w != 'the' && w != 'a')
    .join(' ');

/// Подбор записи каталога. Точное совпадение играет первую запись
/// (дубли импорта «404 Heart» и «404Heart» — одно название), уникальное
/// вхождение всех слов запроса — второй приоритет. Иначе запрос и
/// названия представляются векторами частот символьных триграмм, и играет
/// ближайший по косинусу; если и он не проходит — сравниваются фонетические
/// скелеты (согласный каркас): русское произношение английского названия
/// («аркнайтс анмаск» ≈ «ArknightsUnmask») находит трек. Кандидат обязан
/// отрываться от второго места и содержать числа запроса точно:
/// «404» не совпадает с «4040».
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

  // Векторный подбор по написанию.
  final letterBest = _bestByCosine(key, names, digitsOk);
  if (letterBest != null) return letterBest;

  // Векторный подбор по фонетическим скелетам — мост RU↔EN.
  final skelKey = _skeleton(key);
  if (skelKey.isEmpty) return -1;
  final skelBest = _bestByCosine(
      skelKey, names.map(_skeleton).toList(), digitsOk,
      floor: 0.55, margin: 0.10);
  return skelBest ?? -1;
}

/// Лучший кандидат по косинусу векторов триграмм, если он проходит порог
/// [floor] и отрыв [margin] от второго места.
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

/// Фонетический скелет: кириллица транслитерируется, дифтонги
/// упрощаются («ph»→«f», «gh» немое), гласные отбрасываются — остаются
/// согласные и цифры. «arknights» → «rknts» и «аркнайтс» → «rknts»:
/// произношение совпало, значит и трек находится.
String _skeleton(String normalized) {
  var result = normalized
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

/// Символьные триграммы с граничными пробелами: ловят опечатки и
/// окончания на стыке слов.
List<String> _grams(String doc) {
  final padded = ' $doc ';
  return [
    for (var i = 0; i + 3 <= padded.length; i++) padded.substring(i, i + 3)
  ];
}

/// Вектор частот триграмм документа: компонента — доля триграммы в тексте.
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

/// Features shared by repeated searches; edits produce a different cache key.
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

/// Inverted trigram index over the current ordered catalogue. Rebuild after
/// import, deletion, rename or reorder so returned indices stay valid.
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

/// null: обычный запрос без исполнителя; -1: пара не найдена; -2: неоднозначно.
int? matchTitleByArtist(String key, List<SearchEntry> entries) {
  final split = RegExp(r'^(.+) (?:от|by|исполнителя|группы) (.+)$').firstMatch(key);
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
  String sound(String s) => _skeleton(s.replaceAllMapped(
      RegExp(r'c(?=[eiy])'), (_) => 's')).replaceAll(' ', '');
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
