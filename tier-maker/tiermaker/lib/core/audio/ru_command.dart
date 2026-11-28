import 'package:mumusic/core/audio/ru_numbers.dart';

/// Офлайн-перевод русской голосовой команды на английский для локальной
/// модели (её промпт англоязычный). Командные слова переводятся словарём,
/// числительные словами складываются в цифры, названия передаются как
/// есть — подбор по каталогу понимает и русский.
/// «включи мне трек четыреста четыре» → «play me track 404».
String translateRuCommand(String phrase) {
  if (!RegExp(r'[а-яё]').hasMatch(phrase.toLowerCase())) return phrase;

  final words = phrase
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim()
      .split(' ');
  final out = <String>[];
  for (final word in foldRussianNumbers(words.join(' ')).split(' ')) {
    final translation = _commandDictionary[word];
    if (translation != null) {
      out.add(translation);
    } else if (!_fillers.contains(word)) {
      out.add(word);
    }
  }

  return out.join(' ').trim();
}

const _commandDictionary = {
  'включи': 'play',
  'включить': 'play',
  'врубить': 'play',
  'вруб': 'play',
  'поставь': 'play',
  'поставить': 'play',
  'запусти': 'play',
  'запустить': 'play',
  'играй': 'play',
  'сыграй': 'play',
  'трек': 'track',
  'песню': 'track',
  'песня': 'track',
  'музыку': 'track',
  'композицию': 'track',
  'номер': 'track',
  'мне': 'me',
};

const _fillers = {'пожалуйста', 'давай', 'эй', 'ну'};
