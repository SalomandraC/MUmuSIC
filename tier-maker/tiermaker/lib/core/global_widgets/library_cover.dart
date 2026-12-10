import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mumusic/core/app_database/track_metadata_store.dart';

class LibraryCover extends StatelessWidget {
  final String metadataKey;
  final String? imageUrl;
  final double size;
  final IconData icon;

  const LibraryCover(
      {super.key,
      required this.metadataKey,
      this.imageUrl,
      this.size = 56,
      this.icon = Icons.music_note});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
        color: colors.surfaceContainerHighest,
        child: Center(
            child: Icon(icon,
                size: size > 100 ? 64 : 24, color: colors.onSurfaceVariant)));
    return SizedBox.square(
        dimension: size,
        child: ClipRRect(
            borderRadius: BorderRadius.circular(size > 100 ? 16 : 8),
            child: ValueListenableBuilder(
              valueListenable: TrackMetadataStore.listen(metadataKey),
              builder: (context, box, _) {
                final path =
                    TrackMetadataStore.read(box, metadataKey)?.coverPath;
                final url = imageUrl;
                Widget original() => url == null || url.isEmpty
                    ? placeholder
                    : Image.network(url,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => placeholder);
                if (path == null) return original();
                final pixels =
                    (size * MediaQuery.devicePixelRatioOf(context)).ceil();
                return Image.file(File(path),
                    cacheWidth: size <= 56 ? pixels : null,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => original());
              },
            )));
  }
}
