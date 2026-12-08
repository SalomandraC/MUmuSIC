import 'package:flutter/material.dart';
import 'package:mumusic/core/audio/player_service.dart';
import 'package:mumusic/core/audio/player_track.dart';
import 'package:mumusic/core/api/guest_tracks_api.dart';
import 'package:mumusic/core/api/tracks_api.dart';
import 'package:mumusic/domain/entities/track.dart';
import 'package:mumusic/home/domain/model/downloaded_track_model.dart';
import 'package:mumusic/home/domain/model/network_track_model.dart';

extension TrackEntityPlayer on TrackEntity {
  PlayerTrack toPlayerTrack() => PlayerTrack(
        id: 'entity:$id',
        title: trackName,
        artist: artistName,
        source: isCatalogTrack ? '' : previewUrl ?? '',
        resolveSource: isCatalogTrack ? () => TracksApi.resolveCatalogTrack(-id, previewUrl!.substring('mumusic:'.length)) : null,
        artworkUrl: image,
      );
  bool get isCatalogTrack => id < 0 && (previewUrl?.startsWith('mumusic:') ?? false);
}

extension DownloadedTrackPlayer on DownloadedTrack {
  PlayerTrack toPlayerTrack() => PlayerTrack(
        id: 'file:$filePath',
        title: trackName,
        artist: artistName,
        source: filePath,
      );
}

extension NetworkTrackPlayer on NetworkTrack {
  PlayerTrack toPlayerTrack() {
    final catalogBase =
        (trackId ?? 0) < 0 && (previewUrl?.startsWith('mumusic:') ?? false)
            ? previewUrl!.substring('mumusic:'.length)
            : null;
    return PlayerTrack(
      id: 'network:$uniqueId',
      title: trackName,
      artist: artistName,
      source: catalogBase == null ? previewUrl ?? '' : '',
      resolveSource: catalogBase == null
          ? null
          : () => TracksApi.resolveCatalogTrack(-trackId!, catalogBase),
      artworkUrl: artworkUrl100,
    );
  }
}

extension GuestTrackPlayer on GuestTrack {
  PlayerTrack toPlayerTrack() => PlayerTrack(
        id: 'guest:$id',
        title: title,
        artist: artist,
        source: streamUrl,
        resolveSource:
            streamUrl.isEmpty ? () => GuestTracksApi.getStreamUrl(id) : null,
      );
}

Future<void> playFromList(
  BuildContext context,
  List<PlayerTrack> tracks,
  String trackId,
) async {
  final playable = tracks.where((t) => t.hasSource).toList();
  final index = playable.indexWhere((t) => t.id == trackId);
  if (index == -1) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Превью для этого трека недоступно'),
        duration: Duration(seconds: 2),
      ),
    );
    return;
  }
  try {
    await PlayerService.instance.toggleFromList(playable, index);
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Ошибка воспроизведения: $e'),
        duration: const Duration(seconds: 3),
        backgroundColor: Colors.red,
      ),
    );
  }
}
