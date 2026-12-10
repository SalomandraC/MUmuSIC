import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../api/tracks_api.dart';
import '../../home/domain/model/downloaded_track_model.dart';
import 'package:mumusic/core/audio/pocket_command.dart';
import 'package:mumusic/core/audio/player_adapters.dart';
import 'package:mumusic/core/audio/player_service.dart';
import 'package:mumusic/core/audio/title_match.dart';
import 'package:mumusic/core/services/dev_log.dart';
import 'package:mumusic/home/domain/repository/downloaded_tracks_repository_impl.dart';
import 'package:mumusic/home/domain/usecase/get_downloaded_tracks_usecase.dart';

enum SearchMode { auto, server, phone, model }

class VoiceCommand {
  static Future<bool> hasNetwork() async {
    if (!Platform.isAndroid) return true;
    try {
      return await const MethodChannel('mumusic/network')
              .invokeMethod<bool>('hasNetwork') ??
          true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  static Future<String> run(String phrase,
      {void Function(String)? onStatus,
      List<DownloadedTrack>? catalog,
      SearchMode mode = SearchMode.auto,
      bool play = true}) async {
    final clock = Stopwatch()..start();
    void report(String message) {
      DevLog.log('поиск', '${clock.elapsedMilliseconds} мс · $message');
      onStatus?.call(message);
    }

    final tracks = catalog ??
        await GetDownloadedTracksUseCase(DownloadedTracksRepositoryImpl())
            .execute();
    if (tracks.isEmpty) return 'В хранилище нет треков';
    final key = stripCommandWords(normalizeTitle(phrase));
    if (key.isEmpty) return 'Уточните название';
    final entries = [
      for (final t in tracks) SearchEntry.of(t.trackName, t.artistName)
    ];
    final exact = exactTrack(key, entries);
    final withArtist =
        exact < 0 && (mode == SearchMode.auto || mode == SearchMode.phone)
            ? matchTitleByArtist(key, entries)
            : null;
    var index = -1;
    if (withArtist != null) {
      if (withArtist == -2)
        return 'Несколько совпадений — уточните название и исполнителя';
      if (withArtist < 0)
        return 'Такое сочетание названия и исполнителя не найдено';
      index = withArtist;
      report('Совпали название и исполнитель');
    } else if ((mode == SearchMode.auto || mode == SearchMode.phone) &&
        exact >= 0) {
      index = exact;
      report('Точное совпадение');
    } else if (exact == -2) {
      return 'Несколько исполнителей — уточните имя';
    } else {
      final shortlist = candidatesFor(key, entries);
      report(
          'Запрос «$key», кандидатов ${shortlist.length} из ${tracks.length}');
      if (!play) {
        DevLog.log(
            'кандидаты',
            shortlist
                .take(5)
                .map((i) => '${tracks[i].trackName} — ${tracks[i].artistName}')
                .join(' | '));
      }
      if (RegExp(r'^\d+$').hasMatch(key) && exact < 0 && shortlist.length > 1) {
        return 'Число встречается в нескольких треках — уточните название или исполнителя';
      }
      var offline = mode == SearchMode.phone;
      if (!offline && shortlist.isNotEmpty && !await hasNetwork()) {
        report('На телефоне нет активной сети');
        if (mode != SearchMode.auto) return 'Нет сети для серверного поиска';
        offline = true;
      }
      if (!offline && shortlist.isNotEmpty) {
        try {
          final token = await TracksApi.getAccessToken();
          if (token == null) throw StateError('Для сервера требуется вход');
          final url = await TracksApi.getBaseUrl();
          final res = await http
              .post(Uri.parse('$url/tracks/voice-search'),
                  headers: {
                    'Content-Type': 'application/json',
                    'Authorization': 'Bearer $token',
                    'localtonet-skip-warning': 'true'
                  },
                  body: jsonEncode({
                    'query': key,
                    'forceModel': mode == SearchMode.model,
                    'candidates': [
                      for (final i in shortlist)
                        {'title': entries[i].title, 'artist': entries[i].artist}
                    ]
                  }))
              .timeout(const Duration(seconds: 18));
          if (res.statusCode != 200) throw StateError('HTTP ${res.statusCode}');
          final answer = jsonDecode(utf8.decode(res.bodyBytes));
          final id = answer['index'] as int;
          if (id < -1 || id >= shortlist.length)
            throw const FormatException('Недопустимый индекс');
          index = id < 0 ? -1 : shortlist[id];
          report('Сервер ${answer["model"]}: индекс $id');
        } catch (e) {
          report('Сервер недоступен: $e');
          if (mode != SearchMode.auto) return 'Ошибка сервера: $e';
          offline = true;
        }
      } else if (shortlist.isEmpty && mode == SearchMode.auto) {
        offline = true;
      }
      if (offline && shortlist.isNotEmpty) {
        final subset = [for (final i in shortlist) entries[i].title];
        final best = matchTrackTitle(key, subset);
        if (best >= 0 && exactTrack(subset[best], entries) >= 0) {
          index = shortlist[best];
          report('Офлайн: совпадение по индексу');
        } else {
          final ids = pocketCandidates(key, entries, shortlist);
          if (ids.isNotEmpty) {
            report('Телефон: Pocket выбирает из ${ids.length} вариантов');
            try {
              final choice = await PocketCommand.choose(key, [
                for (final id in ids)
                  '${entries[id].title} — ${entries[id].artist}',
              ]);
              if (choice >= 0) {
                final selected = entries[ids[choice]];
                final ambiguous = exactTrack(selected.title, entries) == -2;
                if (!ambiguous ||
                    (selected.artist.isNotEmpty &&
                        ' $key '.contains(' ${selected.artist} '))) {
                  index = ids[choice];
                }
              }
            } catch (e) {
              report('Pocket: $e');
            }
          }
        }
      }
    }
    if (index < 0) return 'Нет уверенного совпадения для «$key»';
    final t = tracks[index];
    if (play) await PlayerService.instance.playSingle(t.toPlayerTrack());
    final result =
        '${play ? "Запущен" : "Найден"} «${t.trackName}» — ${t.artistName}';
    report(result);
    return result;
  }
}
