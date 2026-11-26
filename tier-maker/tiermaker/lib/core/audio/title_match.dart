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
  result = result
      .replaceAll(RegExp(r'four (?:hundred|houndred)(?: and)? four'), '404');
  result = result.replaceAllMapped(
      RegExp(r'([0-9])([a-zа-яё])'), (m) => '${m[1]} ${m[2]}');
  return result.trim();
}

/// Слова команды, которые не являются названием трека. Используются
/// как запасной путь подбора, если модель не извлекла название.
const commandWords = {
  'play', 'track', 'me', 'song', 'please', 'the', 'a',
  'включи', 'включить', 'включи мне', 'поставь', 'поставить', 'запусти',
  'запустить', 'играй', 'сыграй', 'трек', 'песню', 'песня', 'музыку',
  'композицию', 'давай', 'эй', 'ну', 'пожалуйста',
};

/// Убирает командные слова из нормализованной фразы — остаётся название.
String stripCommandWords(String normalized) => normalized
    .split(' ')
    .where((word) => !commandWords.contains(word))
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
int? _bestByCosine(String query, List<String> names,
    bool Function(String) digitsOk,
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
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e',
  'ж': 'z', 'з': 'z', 'и': 'i', 'й': '', 'к': 'k', 'л': 'l', 'м': 'm',
  'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u',
  'ф': 'f', 'х': 'h', 'ц': 'c', 'ч': 'c', 'ш': 's', 'щ': 's', 'ъ': '',
  'ы': 'i', 'ь': '', 'э': 'e', 'ю': 'u', 'я': 'a',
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
