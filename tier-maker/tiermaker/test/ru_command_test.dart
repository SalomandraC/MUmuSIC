import 'package:flutter_test/flutter_test.dart';
import 'package:mumusic/core/audio/ru_command.dart';

void main() {
  test('translates russian commands offline for the local model', () {
    expect(translateRuCommand('включи мне трек четыреста четыре'),
        'play me track 404');
    expect(translateRuCommand('поставь песню сорок два'), 'play track 42');
    expect(translateRuCommand('запусти трек двести'), 'play track 200');
    expect(translateRuCommand('включи трек там высоко'), 'play track там высоко');
    expect(translateRuCommand('Play me track four hundred four'),
        'Play me track four hundred four');
  });
}
