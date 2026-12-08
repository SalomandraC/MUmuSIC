import 'package:mumusic/core/global_widgets/library_cover.dart';
import 'package:flutter/material.dart';
import 'package:mumusic/domain/entities/playlist.dart';

class PlaylistItem extends StatelessWidget {
  final PlaylistEntity playlist;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const PlaylistItem({
    super.key,
    required this.playlist,
    required this.onTap,
    required this.onDelete,
  });

  String _getTrackCountText(int count) {
    if (count == 0) return 'Нет треков';
    final lastDigit = count % 10;
    final lastTwoDigits = count % 100;
    
    if (lastTwoDigits >= 11 && lastTwoDigits <= 14) {
      return '$count треков';
    } else if (lastDigit == 1) {
      return '$count трек';
    } else if (lastDigit >= 2 && lastDigit <= 4) {
      return '$count трека';
    } else {
      return '$count треков';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: LibraryCover(metadataKey: 'playlist:${playlist.id}', imageUrl: playlist.coverImageUri, icon: Icons.library_music),
        title: Text(
          playlist.name,
          style: theme.textTheme.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          _getTrackCountText(playlist.tracks.length),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline),
          onPressed: onDelete,
          tooltip: 'Удалить плейлист',
        ),
        onTap: onTap,
      ),
    );
  }
}

