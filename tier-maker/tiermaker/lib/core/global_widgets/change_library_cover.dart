import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mumusic/core/app_database/track_metadata_store.dart';

Future<void> changeLibraryCover(BuildContext context, String key) async {
  try {
    final meta = await TrackMetadataStore.get(key);
    if (!context.mounted) return;
    final hasCustom = meta?.coverPath != null;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () => Navigator.of(context).pop('pick'),
            ),
            if (hasCustom)
              ListTile(
                leading: const Icon(Icons.restore),
                title: const Text('Вернуть исходную обложку'),
                onTap: () => Navigator.of(context).pop('reset'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    String? target;
    if (action == 'pick') {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 90,
      );
      if (picked == null || !context.mounted) return;
      final docs = await getApplicationDocumentsDirectory();
      final coversDir = Directory('${docs.path}/covers');
      if (!await coversDir.exists()) await coversDir.create(recursive: true);
      final dot = picked.name.lastIndexOf('.');
      final ext = dot > 0 ? picked.name.substring(dot) : '.jpg';
      target = '${coversDir.path}/${DateTime.now().microsecondsSinceEpoch}$ext';
      await File(picked.path).copy(target);
    }
    try {
      final current = await TrackMetadataStore.get(key);
      await TrackMetadataStore.put(
          key,
          TrackMetadata(
              title: current?.title,
              artist: current?.artist,
              coverPath: target));
    } catch (_) {
      if (target != null) await File(target).delete();
      rethrow;
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось изменить обложку: $e')));
    }
  }
}
