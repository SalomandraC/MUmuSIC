import 'package:flutter_test/flutter_test.dart';
import 'package:mumusic/core/audio/title_match.dart';

void main() {
  test('RU/EN scales, digit sequences and digits adjacent to a title', () {
    expect(normalizeTitle('две тысячи двадцать четыре'), '2024');
    expect(normalizeTitle('two thousand twenty four'), '2024');
    expect(normalizeTitle('трек четыре ноль четыре'), 'трек 404');
    expect(normalizeTitle('zero zero seven'), '007');
    expect(normalizeTitle('Blink182'), 'blink 182');
    expect(stripCommandWords('play the a team'), 'the a team');
  });
  test('same title with distinct artists needs disambiguation', () {
    final entries = [
      SearchEntry.of('Heart 404', 'Alice'),
      SearchEntry.of('Heart 404', 'Bob'),
      SearchEntry.of('Heart 4040', 'Alice')
    ];
    expect(exactTrack('heart 404', entries), -2);
    expect(exactTrack('heart 404 bob', entries), 1);
    expect(candidatesFor('hart 404 alice', entries), isNot(contains(2)));
  });

  test('matches spoken numbers, prefers exact title and rejects ambiguity', () {
    expect(matchTrackTitle('four houndred four', ['404Heart']), 0);
    expect(matchTrackTitle('404', ['404Heart', '404']), 1);
    expect(matchTrackTitle('404', ['404 Heart', '404 Live']), -1);
    expect(matchTrackTitle('404', ['4040']), -1);
    expect(matchTrackTitle('', ['404']), -1);
  });

  test('picks the most similar title when the request has a typo', () {
    expect(matchTrackTitle('404 hart', ['404 Heart', '404 Live']), 0);
    expect(matchTrackTitle('404 haert', ['404 Heart']), 0);
    expect(matchTrackTitle('heart', ['404 Heart', 'Moonlight']), 0);
    expect(matchTrackTitle('prayer', ['404 Heart', 'Moonlight']), -1);
    expect(matchTrackTitle('404', ['Sunshine', 'Moonlight']), -1);
  });

  test('case and duplicate imports of the same title play the first entry', () {
    expect(matchTrackTitle('404 Heart', ['404 Heart', '404Heart', 'Song']), 0);
    expect(matchTrackTitle('404 HEART', ['song', '404 hEART']), 1);
  });

  test('russian spoken numbers and titles match without translation', () {
    expect(matchTrackTitle('четыреста четыре', ['404 Heart']), 0);
    expect(matchTrackTitle('сорок четыре', ['404 Heart', 'Song 44']), 1);
    expect(matchTrackTitle('там высоко', ['Там Высоко', '404 Heart']), 0);
  });

  test('phonetic skeleton bridges russian speech and english titles', () {
    expect(
        matchTrackTitle(
            'аркнайтс анмаск', ['ArknightsUnmask', '404 Heart', 'Moonlight']),
        0);
    expect(matchTrackTitle('харт', ['404 Heart', 'Moonlight']), 0);
    expect(matchTrackTitle('мунлайт', ['ArknightsUnmask', 'Moonlight']), 1);
  });
}
