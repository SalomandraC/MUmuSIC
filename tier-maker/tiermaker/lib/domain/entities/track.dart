/// Доменная сущность трека
class TrackEntity {
  final int id;
  final String trackName;
  final String artistName;
  final String trackTime;
  final String? image;
  final String? previewUrl;
  final bool favorite;
  final String? metadataKey;
  String get coverKey {
    if (metadataKey != null) return metadataKey!;
    final source = previewUrl ?? '';
    final segments = Uri.tryParse(source)?.pathSegments ?? const <String>[];
    if (segments.contains('guest-tracks') || segments.contains('top-charts')) {
      return 'guest:$id';
    }
    if (source.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(source)) {
      return 'file:$source';
    }
    return 'network:$id';
  }

  int get durationMillis {
    final parts = trackTime.split(':');
    if (parts.length != 2) return 0;
    return ((int.tryParse(parts.first) ?? 0) * 60 +
            (int.tryParse(parts.last) ?? 0)) *
        1000;
  }

  final int playlistId;

  TrackEntity({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.trackTime,
    this.image,
    this.metadataKey,
    this.previewUrl,
    this.favorite = false,
    this.playlistId = 0,
  });

  TrackEntity copyWith({
    int? id,
    String? trackName,
    String? artistName,
    String? trackTime,
    String? image,
    String? previewUrl,
    bool? favorite,
    int? playlistId,
  }) {
    return TrackEntity(
      id: id ?? this.id,
      metadataKey: metadataKey,
      trackName: trackName ?? this.trackName,
      artistName: artistName ?? this.artistName,
      trackTime: trackTime ?? this.trackTime,
      image: image ?? this.image,
      previewUrl: previewUrl ?? this.previewUrl,
      favorite: favorite ?? this.favorite,
      playlistId: playlistId ?? this.playlistId,
    );
  }

  String get highQualityImage {
    if (image == null) return '';
    return image!.replaceAll('100x100bb', '600x600bb');
  }
}
