import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mumusic/core/app_database/track_metadata_store.dart';
import 'package:mumusic/data/models/track_dto.dart';
import 'package:mumusic/domain/entities/track.dart';
import 'package:mumusic/home/domain/model/network_track_model.dart';
import 'package:mumusic/home/presentation/screens/universal_track_details_screen.dart';
import 'package:mumusic/home/presentation/widgets/network_track_item.dart';
import 'package:mumusic/di/dependency_injection.dart';
import 'package:mumusic/playlists/presentation/screens/playlist_details_screen.dart';
import 'package:mumusic/playlists/presentation/widgets/playlist_item.dart';
import 'mock_audioplayers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  mockAudioplayers();
  late Directory temp;
  late File cover;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('mumusic_covers');
    Hive.init(temp.path);
    await Hive.openBox<String>('trackMetadata', bytes: Uint8List(0));
    await Hive.openBox<String>('appBox', bytes: Uint8List(0));
    cover = File('${temp.path}/cover.png');
    await cover.writeAsBytes(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jf5kAAAAASUVORK5CYII='));
  });
  tearDown(() async {
    await Hive.close();
    await temp.delete(recursive: true);
  });
  test('сохранение во время определения длительности сохраняет ключ обложки',
      () {
    final track = TrackEntity(
        id: 5,
        trackName: 'Трек',
        artistName: 'Исполнитель',
        trackTime: '…',
        metadataKey: 'guest:5');
    final json = TrackDto.fromEntity(track).toJson(includeLocalMetadata: true);
    expect(json['trackTimeMillis'], 0);
    expect(TrackDto.fromJson(json).toEntity().coverKey, 'guest:5');
    expect(
        TrackDto.fromJson({...json}..remove('metadataKey')).toEntity().coverKey,
        'network:5');
  });
  testWidgets('редактирование трека и возврат к обновлённой миниатюре',
      (tester) async {
    final track =
        NetworkTrack(trackId: 7, trackName: 'Трек', artistName: 'Исполнитель');
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: NetworkTrackItem(
                    track: track,
                    isCurrentlyPlaying: false,
                    isPlaying: false,
                    isDownloading: false,
                    isFavorite: false,
                    onPlay: () {},
                    onDownload: () {},
                    onToggleFavorite: () {},
                    onLongPress: () => Navigator.of(context).push(
                        MaterialPageRoute<bool>(
                            builder: (_) => UniversalTrackDetailsScreen(
                                networkTrack: track))))))));
    await tester.longPress(find.text('Трек'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить название и подпись'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Новый трек');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await TrackMetadataStore.put(
        'network:7', TrackMetadata(title: 'Новый трек', coverPath: cover.path));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    final image = tester.widget<Image>(find.descendant(
        of: find.byType(NetworkTrackItem), matching: find.byType(Image)));
    expect(((image.image as ResizeImage).imageProvider as FileImage).file.path,
        cover.path);
    expect(tester.takeException(), isNull);
  });
  testWidgets('обложка подборки в списке, в подробностях и после сброса',
      (tester) async {
    final playlist = await DependencyInjection.playlistsRepository
        .createPlaylist(name: 'Вечер');
    await TrackMetadataStore.put(
        'playlist:${playlist.id}', TrackMetadata(coverPath: cover.path));
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: PlaylistItem(
                    playlist: playlist,
                    onDelete: () {},
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => PlaylistDetailsScreen(
                                playlistId: playlist.id))))))));
    expect(tester.widget<Image>(find.byType(Image)).image, isA<ResizeImage>());
    await tester.tap(find.text('Вечер'));
    await tester.pumpAndSettle();
    expect(tester.widget<Image>(find.byType(Image)).image, isA<FileImage>());
    await tester.tap(find.byTooltip('Изменить обложку'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вернуть исходную обложку'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
