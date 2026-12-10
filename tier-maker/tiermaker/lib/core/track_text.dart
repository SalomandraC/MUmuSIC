import 'dart:convert';

/// Исправляем только обратимое искажение UTF-8 в кириллических тегах.
String readableTrackText(String value) {
  if (!value.contains('Ð') && !value.contains('Ñ')) return value;
  return value.replaceAllMapped(RegExp(r'(?:[ÐÑ][\x80-\xBF])+'), (match) {
    final raw = match[0]!;
    final decoded = utf8.decode(latin1.encode(raw));
    return RegExp(r'^[А-Яа-яЁё]+$').hasMatch(decoded) ? decoded : raw;
  });
}
