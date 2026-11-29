/// Русские числительные словами → числа. Используется нормализацией
/// названий и офлайн-переводчиком голосовой команды.
const Map<String, int> russianNumbers = {
  'ноль': 0,
  'один': 1,
  'одна': 1,
  'одно': 1,
  'два': 2,
  'две': 2,
  'три': 3,
  'четыре': 4,
  'пять': 5,
  'шесть': 6,
  'семь': 7,
  'восемь': 8,
  'девять': 9,
  'десять': 10,
  'одиннадцать': 11,
  'двенадцать': 12,
  'тринадцать': 13,
  'четырнадцать': 14,
  'пятнадцать': 15,
  'шестнадцать': 16,
  'семнадцать': 17,
  'восемнадцать': 18,
  'девятнадцать': 19,
  'двадцать': 20,
  'тридцать': 30,
  'сорок': 40,
  'пятьдесят': 50,
  'шестьдесят': 60,
  'семьдесят': 70,
  'восемьдесят': 80,
  'девяносто': 90,
  'сто': 100,
  'двести': 200,
  'триста': 300,
  'четыреста': 400,
  'пятьсот': 500,
  'шестьсот': 600,
  'семьсот': 700,
  'восемьсот': 800,
  'девятьсот': 900,
  'тысяча': 1000,
  'тысячи': 1000,
  'тысяч': 1000,
};

const _numbers = {
  ...russianNumbers,
  'zero': 0,
  'one': 1,
  'two': 2,
  'three': 3,
  'four': 4,
  'five': 5,
  'six': 6,
  'seven': 7,
  'eight': 8,
  'nine': 9,
  'ten': 10,
  'eleven': 11,
  'twelve': 12,
  'thirteen': 13,
  'fourteen': 14,
  'fifteen': 15,
  'sixteen': 16,
  'seventeen': 17,
  'eighteen': 18,
  'nineteen': 19,
  'twenty': 20,
  'thirty': 30,
  'forty': 40,
  'fifty': 50,
  'sixty': 60,
  'seventy': 70,
  'eighty': 80,
  'ninety': 90,
  'hundred': 100,
  'houndred': 100,
  'thousand': 1000
};
String foldRussianNumbers(String text) {
  final words = text.split(' '), out = <String>[];
  var i = 0;
  while (i < words.length) {
    if (!_numbers.containsKey(words[i])) {
      out.add(words[i++]);
      continue;
    }
    var total = 0, group = 0, individual = true;
    final digits = StringBuffer();
    while (i < words.length) {
      final word = words[i], n = _numbers[word];
      if (n == null) {
        if (word == 'and' &&
            group + total >= 100 &&
            i + 1 < words.length &&
            _numbers.containsKey(words[i + 1])) {
          i++;
          continue;
        }
        break;
      }
      if (n >= 10) individual = false;
      digits.write(n);
      if (n == 1000) {
        total += (group == 0 ? 1 : group) * 1000;
        group = 0;
      } else if (word == 'hundred' || word == 'houndred') {
        group = (group == 0 ? 1 : group) * 100;
      } else {
        group += n;
      }
      i++;
    }
    out.add(individual ? digits.toString() : (total + group).toString());
  }
  return out.join(' ');
}
