import 'package:flutter_test/flutter_test.dart';
import 'package:mumusic/core/audio/player_adapters.dart';
import 'package:mumusic/home/domain/model/network_track_model.dart';

void main() {
  NetworkTrack track(int? id, String? preview) => NetworkTrack(
        trackId: id,
        trackName: 'Радужный день',
        artistName: 'Радужный синтезатор',
        previewUrl: preview,
      );

  test('catalog track wrapped in NetworkTrack resolves its real source', () {
    final player = track(-7, 'mumusic:http://192.168.31.200:5050').toPlayerTrack();
    expect(player.source, isEmpty);
    expect(player.resolveSource, isNotNull);
    expect(player.hasSource, isTrue);
  });

  test('ordinary network track keeps its preview url', () {
    final player = track(42, 'https://example.com/preview.m4a').toPlayerTrack();
    expect(player.source, 'https://example.com/preview.m4a');
    expect(player.resolveSource, isNull);
  });
}
