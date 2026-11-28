import 'package:flutter/services.dart';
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
      return '{"title":"Heart 404 Bob"}';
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
    expect(calls, 2);
  });
}
