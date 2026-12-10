import 'package:flutter/services.dart';
import 'package:mumusic/core/audio/pocket_command.dart';
import 'package:mumusic/core/audio/title_match.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mumusic/core/audio/voice_command.dart';
import 'package:mumusic/home/domain/model/downloaded_track_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tracks = [
    for (final artist in ['Alice', 'Bob'])
      DownloadedTrack(
          filePath: artist,
          fileName: artist,
          trackName: 'Heart 404',
          artistName: artist)
  ];
  test('exact spoken title + artist works without network or Pocket', () async {
    expect(
        await VoiceCommand.run('включи Heart четыре ноль четыре Bob',
            catalog: tracks, play: false),
        contains('Bob'));
    expect(
        await VoiceCommand.run('play heart four hundred four',
            catalog: tracks, play: false),
        contains('уточните'));
  });
  test('phone mode calls Pocket and preserves numeric constraints', () async {
    const channel = MethodChannel('mumusic/pocket');
    var calls = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      final lines = (call.arguments as String).split('\n');
      expect(lines[1], 'Query: hart 404 bob');
      return lines.firstWhere((line) => line.endsWith('— bob'))[0];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(
        await VoiceCommand.run('play hart 404 bob',
            catalog: tracks, mode: SearchMode.phone, play: false),
        contains('Bob'));
    expect(
        await VoiceCommand.run('play hart 405 bob',
            catalog: tracks, mode: SearchMode.phone, play: false),
        contains('Нет уверенного'));
    expect(calls, 1);
  });

  test('local cascade resolves typos and pronunciation without Pocket',
      () async {
    final catalog = [
      for (final title in ['Боже, какой пустяк', 'In The End', '404 Heart'])
        DownloadedTrack(
            filePath: title,
            fileName: title,
            trackName: title,
            artistName: 'Artist')
    ];
    for (final item in {
      'боже какой пустякк': 'Боже, какой пустяк',
      'ин зе энд': 'In The End',
      'ин зэ энд': 'In The End',
      'четыреста четыре': '404 Heart',
      'four hundred four': '404 Heart'
    }.entries) {
      final log = <String>[];
      expect(
          await VoiceCommand.run('включи ${item.key}',
              catalog: catalog,
              mode: SearchMode.phone,
              play: false,
              onStatus: log.add),
          contains(item.value));
      expect(log.join(), isNot(contains('Pocket')));
    }
  });
  test('Pocket shortlist excludes new, missing and unrelated numbers', () {
    final entries = [
      for (final name in [
        'Moonlight',
        'Moonlight 404',
        'Moonlight 4040',
        'Unrelated'
      ])
        SearchEntry.of(name, '')
    ];
    expect(pocketCandidates('moonlight', entries, [0, 1, 2, 3]), [0]);
    expect(pocketCandidates('moonlight 404', entries, [0, 1, 2, 3]), [1]);
    expect(pocketCandidates('moonlight 405', entries, [0, 1, 2, 3]), isEmpty);
    expect(pocketCandidates('unrelated', entries, [0]), isEmpty);
  });
  test('Pocket only accepts an in-range single digit', () async {
    const channel = MethodChannel('mumusic/pocket');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final answer in ['0', '404', '3', '{"title":"404"}', '-1', '2']) {
      messenger.setMockMethodCallHandler(channel, (call) async => answer);
      expect(await PocketCommand.choose('moon', ['moon', 'moons']),
          answer == '2' ? 1 : -1);
    }
  });
}
