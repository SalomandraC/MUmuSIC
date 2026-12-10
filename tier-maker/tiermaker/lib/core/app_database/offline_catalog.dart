import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'app_database.dart';
import '../track_text.dart';

class OfflineSong {
  final int id, seconds, size, modified;
  final String title, artist, path, hash;
  final Map<String, dynamic>? analysis;
  const OfflineSong(
      {required this.id,
      required this.title,
      required this.artist,
      required this.path,
      required this.hash,
      required this.size,
      required this.modified,
      required this.seconds,
      required this.analysis});

  double get valence => (analysis!['valence'] as num).toDouble();
  double get arousal => (analysis!['arousal'] as num).toDouble();
  double? get vocals => (analysis?['vocal_score'] as num?)?.toDouble();
  bool get ready =>
      seconds > 0 &&
      analysis?['valence'] is num &&
      analysis?['arousal'] is num &&
      analysis?['audio_hash'] == hash;

  Future<bool> available() async {
    final stat = await File(path).stat();
    return stat.type == FileSystemEntityType.file &&
        stat.size == size &&
        stat.modified.microsecondsSinceEpoch == modified;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'path': path,
        'hash': hash,
        'seconds': seconds,
        'size': size,
        'modified': modified,
        'analysis': analysis,
      };
  factory OfflineSong.fromJson(Map<String, dynamic> m) => OfflineSong(
      id: m['id'],
      title: readableTrackText(m['title']),
      artist: readableTrackText(m['artist']),
      path: m['path'],
      hash: m['hash'],
      seconds: m['seconds'],
      size: m['size'],
      modified: m['modified'],
      analysis: m['analysis']);
}

class OfflineCatalog {
  final String server;
  final int user;
  OfflineCatalog(this.server, this.user);
  String get key => sha256.convert(utf8.encode('$user@$server')).toString();

  static Future<OfflineCatalog?> current(String server) async {
    final user = await AppDatabase.getUserId();
    if (user == null || await AppDatabase.getIsGuest()) return null;
    return OfflineCatalog(server, user);
  }

  Future<Box<String>> get _box => Hive.openBox<String>('offlineCatalog');
  Future<Map<int, OfflineSong>> read() async {
    final raw = (await _box).get(key);
    if (raw == null) return {};
    final songs = (jsonDecode(raw) as List).map((m) => OfflineSong.fromJson(m));
    return {for (final s in songs) s.id: s};
  }

  Future<void> save(Iterable<OfflineSong> songs) async {
    await (await _box).put(key, jsonEncode(songs.toList()));
  }

  Future<List<OfflineSong>> readySongs() async {
    final result = <OfflineSong>[];
    for (final song in (await read()).values) {
      if (song.ready && await song.available()) result.add(song);
    }
    return result..sort((a, b) => a.id.compareTo(b.id));
  }
}
