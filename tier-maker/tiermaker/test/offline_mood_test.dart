import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mumusic/core/api/tracks_api.dart';
import 'package:mumusic/core/app_database/app_database.dart';
import 'package:mumusic/core/app_database/offline_catalog.dart';
import 'package:mumusic/core/services/download_service.dart';
import 'package:mumusic/core/track_text.dart';
import 'package:mumusic/playlists/offline_mood.dart';
import 'package:mumusic/data/models/playlist_dto.dart';
import 'package:mumusic/data/models/track_dto.dart';
import 'package:mumusic/core/audio/player_adapters.dart';

void main() {
  test('Восстанавливает кириллицу, сохраняя обычные имена', () {
    for (final name in [
      'Панки на танке (Nightcore)',
      'Шах и Мат',
      'Беды с головой'
    ]) {
      expect(readableTrackText(latin1.decode(utf8.encode(name))), name);
    }
    expect(readableTrackText('Ñandú и Ёж'), 'Ñandú и Ёж');
  });
  test('Жанровый фильтр: совпадение ключа и уверенность >= 0.3', () {
    expect(matchesGenre(null, {'rock'}), isFalse);
    expect(matchesGenre({}, {'rock'}), isFalse);
    expect(matchesGenre({'rock': .29}, {'rock'}), isFalse);
    expect(matchesGenre({'rock': .3}, {'rock'}), isTrue);
    // регистр и разделители не важны
    expect(matchesGenre({'Hip-Hop': .4}, {'hip-hop'}), isTrue);
    // тег и запрос нормализуются одинаково
    expect(matchesGenre({'RnB': .4}, {'rnb'}), isTrue);
  });
  test('Подбор по исполнителю оставляет только его треки', () {
    OfflineSong song(int id, String artist) => OfflineSong(
        id: id,
        title: 't$id',
        artist: artist,
        path: '',
        hash: '$id',
        size: 1,
        modified: 0,
        seconds: 60,
        analysis: {'audio_hash': '$id', 'valence': .5, 'arousal': .5});
    expect(artistMatch('Coldplay', 'Coldplay'), isTrue);
    expect(artistMatch('chainz', '2 Chainz & Wiz'), isTrue);
    expect(artistMatch('2 chainz', '2 Chainz'), isTrue);
    expect(artistMatch('Русский рок', 'СерьГа'), isFalse);
    expect(artistMatch('a', 'Coldplay'), isFalse);
    final variants = selectOffline(
        [song(1, 'Coldplay'), song(2, '2 Chainz & Wiz'), song(3, 'Dear Jane')],
        artists: ['chainz'],
        desired: {},
        avoid: {},
        instrumental: false,
        minutes: 2,
        variants: 3);
    final ids = (variants.first['tracks'] as List).map((t) => t['id']).toSet();
    expect(ids, {2});
  });
  test('Жанр «рок» оставляет в подборке только уверенные рок-треки', () {
    OfflineSong song(int id, Map<String, dynamic> tags) => OfflineSong(
        id: id,
        title: 't$id',
        artist: 'a$id',
        path: '',
        hash: '$id',
        size: 1,
        modified: 0,
        seconds: 60,
        analysis: {
          'audio_hash': '$id',
          'valence': .5,
          'arousal': .5,
          'tags': tags
        });
    final pool = [
      song(1, {'rock': .4}),
      song(2, {'Rock': .35, 'indie': .2}),
      song(3, {'rock': .2, 'pop': .9}),
      song(4, {}),
      song(5, {'Hip-Hop': .5})
    ];
    final variants = selectOffline(pool,
        artists: [],
        desired: {},
        avoid: {},
        instrumental: false,
        minutes: 2,
        variants: 3,
        genres: {'rock'});
    final ids = (variants.first['tracks'] as List).map((t) => t['id']).toSet();
    expect(ids, {1, 2});
  });
  test('Повторная синхронизация, подбор и сохранённый плейлист без сети',
      () async {
    final dir = await Directory.systemTemp.createTemp('mumusic-sync-');
    Hive.init(dir.path);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    const server = 'http://127.0.0.1:1';
    await AppDatabase.setUserId(7);
    await AppDatabase.setIsGuest(false);
    await AppDatabase.setApiBaseUrl(server);
    final catalog = OfflineCatalog(server, 7);
    final bytes = [1, 2, 3, 4];
    final row = <String, dynamic>{
      'id': 12,
      'artist': 'A',
      'title': 'Песня',
      'file_size': '4',
      'file_format': 'mp3',
      'file_url': '/signed',
      'analysis': null
    };
    int calls = 0;
    Future<void> sync() async {
      final result =
          await DownloadService.syncFiles(catalog, dir, [row], (_) async {
        calls++;
        return bytes;
      });
      expect(result['success'], true);
    }

    await sync();
    expect(await catalog.readySongs(), isEmpty);
    row['analysis'] = {
      'audio_hash': sha256.convert(bytes).toString(),
      'arousal': .8,
      'valence': .3,
      'vocal_score': .1,
      'tempo_bpm': 100,
      'tags': {'rock': .7},
      'file_seconds': 120
    };
    await sync();
    expect(calls, 1);
    await Hive.close();
    final songs = await catalog.readySongs();
    expect(songs.single.analysis!['tags']['rock'], .7);
    expect(await OfflineCatalog(server, 8).readySongs(), isEmpty);
    expect(await OfflineCatalog('other', 7).readySongs(), isEmpty);
    final variants = selectOffline(songs,
        artists: ['a'],
        desired: {'aggressive'},
        avoid: {'happy'},
        instrumental: true,
        minutes: 2,
        variants: 3);
    expect(variants.single['seconds'], 120);
    final list = PlaylistDto(
        id: 1,
        name: 'test',
        tracks: [TrackDto(trackId: -12, previewUrl: 'mumusic:$server')]);
    final player = PlaylistDto.fromJson(jsonDecode(jsonEncode(list)))
        .toEntity()
        .tracks
        .single
        .toPlayerTrack();
    expect(await player.resolveSource!(), songs.single.path);
    await File(songs.single.path).delete();
    expect(await catalog.readySongs(), isEmpty);
    expect(await TracksApi.getBaseUrl(), server);
  });
}
