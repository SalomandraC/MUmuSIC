import 'package:flutter_test/flutter_test.dart';
import 'package:mumusic/core/audio/title_match.dart';

void main() {
  final library = [
    SearchEntry.of('Final Embrace', 'Primal Fear'),
    SearchEntry.of('Final Embrace', 'Monster Siren Records'),
    SearchEntry.of('Dormant Craving', 'Monster Siren Records'),
  ];
  int? resolve(String phrase) =>
      matchTitleByArtist(stripCommandWords(normalizeTitle(phrase)), library);

  test('recognizes both spoken title and artist', () {
    expect(resolve('включи мне файлнал ембрейс от монстер сирен'), 1);
    expect(resolve('play Final Embrace by Primal Fear'), 0);
    expect(resolve('Final Embrace by unknown artist'), -1);
    expect(resolve('Other title by Monster Siren'), -1);
    expect(resolve('Final Embrace'), isNull);
  });
  test('ambiguous artist prefix requires clarification', () {
    expect(
        matchTitleByArtist('final embrace by monster siren', [
          ...library,
          SearchEntry.of('Final Embrace', 'Monster Siren Orchestra')
        ]),
        -2);
  });
}
