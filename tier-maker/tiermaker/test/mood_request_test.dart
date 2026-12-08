import 'package:flutter_test/flutter_test.dart';
import 'package:mumusic/playlists/mood_request.dart';
import 'package:mumusic/playlists/offline_mood.dart';
import 'package:mumusic/core/app_database/offline_catalog.dart';

void main() {
  const phrase = 'Хочу чего-нибудь веселого, но не слишком интенсивного';
  test('Без сети Pocket и явное ограничение интенсивности', () async {
    final f = await parseMood(phrase, MoodEngine.auto,
        artists: [],
        connected: () async => false,
        online: (_) async => fail('online'),
        pocket: (_) async => 'sad,high,any');
    expect(f['engine'], 'Pocket');
    expect(f['desired_moods'], ['happy']);
    expect(f['max_energy'], .55);
    OfflineSong song(int id, double energy) => OfflineSong(
        id: id,
        title: 'name',
        artist: 'artist',
        path: '',
        hash: '$id',
        size: 1,
        modified: 0,
        seconds: 60,
        analysis: {'audio_hash': '$id', 'valence': .7, 'arousal': energy});
    final result = selectOffline([song(1, .55), song(2, .83)],
        artists: [],
        desired: Set<String>.from(f['desired_moods']),
        avoid: {},
        instrumental: false,
        minutes: 5,
        variants: 3,
        maxEnergy: f['max_energy']);
    expect(result.single['seconds'], 60);
  });
  test('Qwen возвращает диапазоны, Pocket не вызывается', () async {
    final f = await parseMood('для сна', MoodEngine.auto,
        artists: [],
        connected: () async => true,
        online: (_) async => {'max_energy': .28},
        pocket: (_) async => fail('pocket'));
    expect(f['engine'], 'Qwen');
    expect(f['max_energy'], .28);
  });
  test('При ошибке API авто переключается на Pocket', () async {
    final f = await parseMood('для сна без слов на 20 минут', MoodEngine.auto,
        artists: [],
        connected: () async => true,
        online: (_) async => throw StateError('offline'),
        pocket: (_) async => 'any,low,any');
    expect(f['engine'], 'Pocket');
    expect(f['instrumental_only'], true);
    expect(f['target_duration_minutes'], 20);
    expect(f['desired_moods'], ['calm']);
  });
  test('Офлайн распознаёт жанр из запроса «Русский рок»', () async {
    final f = await parseMood('Русский рок на полчаса', MoodEngine.pocket,
        artists: const ['Кино'],
        pocket: (_) async => 'any,medium,any');
    expect(f['engine'], 'Pocket');
    expect(f['genres'], ['rock']);
    // «рок» — не исполнитель: навязанных артистов быть не должно
    expect(f['artists'], isEmpty);
    expect(f['target_duration_minutes'], 30);
    expect(f['desired_moods'], isEmpty);
  });
  test('Жанры Qwen приходят из сервера без изменений', () async {
    final f = await parseMood('Русский рок', MoodEngine.qwen,
        artists: [],
        online: (_) async => {'genres': ['rock'], 'artists': const []},
        pocket: (_) async => fail('pocket'));
    expect(f['engine'], 'Qwen');
    expect(f['genres'], ['rock']);
  });
}
