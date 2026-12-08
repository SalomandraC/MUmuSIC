import 'dart:io';
import 'dart:convert';
import '../track_text.dart';
import 'package:crypto/crypto.dart';
import '../app_database/offline_catalog.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../api/tracks_api.dart';
import '../api/sync_api.dart';
import '../../data/datasources/local/local_storage_datasource.dart';
import '../../data/models/track_dto.dart';
import '../../data/models/playlist_dto.dart';

class DownloadService {
  static final LocalStorageDataSource _localStorage =
      LocalStorageDataSourceImpl();

  static Future<Map<String, dynamic>> downloadTracks() async {
    try {
      final server = await TracksApi.getBaseUrl();
      final catalog = await OfflineCatalog.current(server);
      if (catalog == null) throw StateError('Войдите в аккаунт');
      final result = await TracksApi.getUserTracks();
      if (result['success'] != true) return result;
      final rows =
          (result['data']['tracks'] as List).cast<Map<String, dynamic>>();
      if (Platform.isAndroid &&
          rows.isNotEmpty &&
          !(await Permission.storage.request()).isGranted &&
          !(await Permission.audio.request()).isGranted) {
        throw StateError('Разрешите доступ к аудиофайлам');
      }
      final directory = await _getDownloadDirectory();
      final client = http.Client();
      try {
        return await syncFiles(catalog, directory, rows, (url) async {
          final uri = Uri.parse(server).resolve(url);
          if (uri.origin != Uri.parse(server).origin) {
            throw StateError('Неверный адрес файла');
          }
          final response =
              await client.get(uri).timeout(const Duration(seconds: 60));
          if (response.statusCode != 200) {
            throw HttpException('HTTP ${response.statusCode}');
          }
          return response.bodyBytes;
        });
      } finally {
        client.close();
      }
    } catch (e) {
      return {'success': false, 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> syncFiles(
      OfflineCatalog catalog,
      Directory directory,
      List<Map<String, dynamic>> rows,
      Future<List<int>> Function(String) fetch) async {
    final old = await catalog.read();
    final current = <int, OfflineSong>{};
    int downloaded = 0, failed = 0;
    for (final row in rows) {
      final id = row['id'] as int;
      final previous = old[id];
      try {
        final title = readableTrackText(row['title'] as String);
        final artist = readableTrackText(row['artist'] as String? ?? '');
        final size = int.parse(row['file_size'].toString());
        final analysis = row['analysis'] as Map<String, dynamic>?;
        final expected = analysis?['audio_hash'] as String?;
        final ext = row['file_format'];
        if (!{'mp3', 'm4a', 'wav', 'flac', 'mp4'}.contains(ext) || size <= 0) {
          throw const FormatException();
        }
        final stem = _sanitizeFileName(
            '${artist.isEmpty ? 'Unknown Artist' : artist} - $title');
        File? file;
        String? hash;
        if (previous != null &&
            previous.size == size &&
            (expected == null || expected == previous.hash) &&
            await previous.available()) {
          file = File(previous.path);
          hash = previous.hash;
        }
        final plain = File('${directory.path}/$stem.$ext');
        final unique = File(
            '${directory.path}/$stem [${catalog.key.substring(0, 8)}-$id].$ext');
        if (file == null && expected != null) {
          final legacyStem =
              _sanitizeFileName(latin1.decode(utf8.encode(stem)));
          for (final candidate in [
            plain,
            unique,
            if (legacyStem != stem &&
                utf8.encode('$legacyStem.$ext').length <= 255)
              File('${directory.path}/$legacyStem.$ext'),
          ]) {
            if (await candidate.exists() &&
                await candidate.length() == size &&
                (await sha256.bind(candidate.openRead()).first).toString() ==
                    expected) {
              file = candidate;
              hash = expected;
              break;
            }
          }
        }
        if (file == null) {
          final bytes = await fetch(row['file_url'] as String);
          hash = sha256.convert(bytes).toString();
          if (bytes.length != size || (expected != null && hash != expected)) {
            throw const FormatException('Файл повреждён');
          }
          file = await plain.exists() ? unique : plain;
          if (await file.exists()) {
            file = File(
                '${directory.path}/$stem [$id-${DateTime.now().microsecondsSinceEpoch}].$ext');
          }
          await file.create(exclusive: true);
          try {
            await file.writeAsBytes(bytes, flush: true);
          } catch (_) {
            await file.delete();
            rethrow;
          }
          downloaded++;
        }
        final stat = await file.stat();
        current[id] = OfflineSong(
            id: id,
            title: title,
            artist: artist,
            path: file.path,
            hash: hash!,
            size: size,
            modified: stat.modified.microsecondsSinceEpoch,
            seconds:
                ((analysis?['file_seconds'] ?? row['duration'] ?? 0) as num)
                    .round(),
            analysis: row.containsKey('analysis')
                ? analysis
                : previous?.hash == hash
                    ? previous?.analysis
                    : null);
      } catch (e) {
        failed++;
        debugPrint(
            '[DownloadService] Не удалось синхронизировать трек $id (${e.runtimeType})');
        if (previous != null && await previous.available()) {
          current[id] = previous;
        }
      }
    }
    await catalog.save(current.values);
    final ready = current.values.where((s) => s.ready).length;
    return {
      'success': failed == 0,
      'downloadedCount': downloaded,
      'failedCount': failed,
      'count': rows.length,
      'ready': ready,
      'skippedCount': rows.length - downloaded - failed,
      'message':
          'Скачано новых файлов: $downloaded. Для офлайн-подбора: $ready из ${rows.length}.'
              '${failed > 0 ? ' Ошибок: $failed. Повторите синхронизацию.' : ''}'
    };
  }

  static Future<Map<String, dynamic>> downloadPlaylists() async {
    try {
      final result = await SyncApi.downloadData();
      if (result['success'] != true) {
        return result;
      }

      final data = result['data'] as Map<String, dynamic>;
      final playlistsJson = data['playlists'] as List<dynamic>?;

      if (playlistsJson == null || playlistsJson.isEmpty) {
        return {'success': true, 'message': 'Нет плейлистов на сервере'};
      }

      // Преобразуем плейлисты в PlaylistDto и сохраняем локально
      final playlists = playlistsJson.map((json) {
        final playlistData = json as Map<String, dynamic>;
        final tracksJson = playlistData['tracks'] as List<dynamic>? ?? [];

        final nameValue = playlistData['name'];
        final nameString = nameValue is String
            ? nameValue
            : (nameValue != null ? nameValue.toString() : '');
        final descriptionValue = playlistData['description'];
        final descriptionString = descriptionValue is String
            ? descriptionValue
            : (descriptionValue != null ? descriptionValue.toString() : '');
        return PlaylistDto(
          id: playlistData['id'] != null ? playlistData['id'] as int : 0,
          name: nameString,
          description: descriptionString,
          coverImageUri: playlistData['coverImageUri'] as String?,
          tracks: tracksJson.map((t) {
            final trackData = t as Map<String, dynamic>;
            return TrackDto(
              trackId: trackData['trackId'] as int,
              trackName: trackData['trackName'] as String?,
              artistName: trackData['artistName'] as String?,
              trackTimeMillis: trackData['trackTimeMillis'] as int?,
              previewUrl: trackData['previewUrl'] as String?,
              artworkUrl100: trackData['artworkUrl100'] as String?,
            );
          }).toList(),
        );
      }).toList();

      // Сохраняем плейлисты локально
      await _localStorage.savePlaylists(playlists);

      debugPrint('[DownloadService] Загружено плейлистов: ${playlists.length}');

      return {
        'success': true,
        'message': 'Загружено плейлистов: ${playlists.length}',
        'count': playlists.length,
      };
    } catch (e) {
      debugPrint('[DownloadService] Ошибка загрузки плейлистов: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  /// Получение директории для скачивания
  /// ВАЖНО: Должен использовать тот же путь, что и NetworkRepository
  static Future<Directory> _getDownloadDirectory() async {
    if (Platform.isAndroid) {
      // ПРИОРИТЕТ 1: Используем путь, где реально скачиваются файлы
      // Это путь, который использует NetworkRepository
      try {
        final directory = Directory('/storage/emulated/0/Download/MuMuSIC');
        if (await directory.exists()) {
          debugPrint(
              '[DownloadService] ✅ Используется путь скачивания: ${directory.path}');
          return directory;
        }
        // Если директория не существует, пытаемся создать
        if (await _canCreateDirectory(directory)) {
          debugPrint(
              '[DownloadService] ✅ Создана директория скачивания: ${directory.path}');
          return directory;
        }
      } catch (e) {
        debugPrint('[DownloadService] ⚠️ Ошибка пути скачивания: $e');
      }

      // ПРИОРИТЕТ 2: Fallback на директорию приложения (если основной путь недоступен)
      try {
        final directory = await getExternalStorageDirectory();
        if (directory != null) {
          final downloadDir = Directory('${directory.path}/Downloads/MuMuSIC');
          if (!await downloadDir.exists()) {
            await downloadDir.create(recursive: true);
          }
          debugPrint(
              '[DownloadService] ✅ Используется fallback путь: ${downloadDir.path}');
          return downloadDir;
        }
      } catch (e) {
        debugPrint(
            '[DownloadService] ⚠️ Ошибка получения fallback директории: $e');
      }

      // ПРИОРИТЕТ 3: Последний fallback - директория приложения
      final directory = await getApplicationDocumentsDirectory();
      final downloadDir = Directory('${directory.path}/Downloads/MuMuSIC');
      if (!await downloadDir.exists()) {
        await downloadDir.create(recursive: true);
      }
      debugPrint(
          '[DownloadService] ✅ Используется директория приложения: ${downloadDir.path}');
      return downloadDir;
    } else if (Platform.isIOS) {
      final directory = await getApplicationDocumentsDirectory();
      final downloadDir = Directory('${directory.path}/Downloads');
      if (!await downloadDir.exists()) {
        await downloadDir.create(recursive: true);
      }
      return downloadDir;
    } else {
      final directory = await getApplicationDocumentsDirectory();
      final downloadDir = Directory('${directory.path}/Downloads');
      if (!await downloadDir.exists()) {
        await downloadDir.create(recursive: true);
      }
      return downloadDir;
    }
  }

  /// Проверка возможности создания директории
  static Future<bool> _canCreateDirectory(Directory directory) async {
    try {
      await directory.create(recursive: true);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Очистка имени файла от недопустимых символов
  static String _sanitizeFileName(String fileName) {
    return fileName
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
