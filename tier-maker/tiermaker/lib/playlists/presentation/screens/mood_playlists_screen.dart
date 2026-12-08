import 'package:mumusic/core/global_widgets/library_cover.dart';
import 'package:flutter/material.dart';
import 'package:mumusic/core/api/tracks_api.dart';
import 'package:mumusic/core/app_database/offline_catalog.dart';
import 'package:mumusic/playlists/offline_mood.dart';
import 'package:mumusic/core/audio/player_adapters.dart';
import 'package:mumusic/core/services/speech_service.dart';
import 'package:mumusic/data/models/track_dto.dart';
import 'package:mumusic/di/dependency_injection.dart';

class MoodPlaylistsScreen extends StatefulWidget {
  const MoodPlaylistsScreen({super.key});
  @override
  State<MoodPlaylistsScreen> createState() => _MoodPlaylistsState();
}

class _MoodPlaylistsState extends State<MoodPlaylistsScreen> {
  final query = TextEditingController();
  final artists = TextEditingController();
  final minutes = TextEditingController(text: '30');
  static const labels = {
    'melancholy': 'грустное',
    'happy': 'весёлое',
    'calm': 'спокойное',
    'energetic': 'энергичное',
    'aggressive': 'агрессивное'
  };
  Set<String> desired = {}, avoid = {};
  bool instrumental = false, busy = false, listening = false, starting = false;
  int count = 3;
  String message = '';
  List<Map<String, dynamic>> results = [];
  final saved = <int>{};
  bool offline = false;
  int? localCount;

  @override
  void initState() {
    super.initState();
    loadLocalCount();
  }

  Future<void> loadLocalCount() async {
    try {
      final local = await OfflineCatalog.current(await TracksApi.getBaseUrl());
      final available = await local?.readySongs() ?? <OfflineSong>[];
      if (!mounted) return;
      setState(() {
        localCount = available.length;
        offline = available.isNotEmpty;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          localCount = 0;
          message =
              'Не удалось прочитать локальный каталог. Повторите синхронизацию.';
        });
    }
  }

  @override
  void dispose() {
    if (SpeechService.instance.ownsPreview(transcript)) {
      SpeechService.instance.cancel();
    }
    query.dispose();
    artists.dispose();
    minutes.dispose();
    super.dispose();
  }

  void transcript(String text, bool finished) {
    if (!mounted) return;
    setState(() {
      query.text = text;
      listening = !finished;
    });
  }

  Future<void> microphone() async {
    final speech = SpeechService.instance;
    if (listening) {
      await speech.end();
      return;
    }
    setState(() {
      listening = true;
      starting = true;
    });
    await speech.begin(preview: transcript);
    if (!mounted) {
      if (speech.ownsPreview(transcript)) await speech.cancel();
      return;
    }
    setState(() {
      starting = false;
      listening = speech.ownsPreview(transcript);
    });
  }

  Future<void> run(Future<void> Function() task) async {
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await task();
    } catch (e) {
      if (mounted) setState(() => message = 'Не удалось выполнить запрос. $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> interpret() => run(() async {
        final f = await TracksApi.moodRequest(
            'interpret', {'text': query.text.trim()});
        if (!mounted) return;
        setState(() {
          artists.text = (f['artists'] as List).join(', ');
          desired = Set<String>.from(f['desired_moods']);
          avoid = Set<String>.from(f['avoid']);
          instrumental = f['instrumental_only'] as bool;
          minutes.text = f['target_duration_minutes'].toString();
          count = f['variants'] as int;
          results = [];
          message = 'Проверьте условия и нажмите «Собрать».';
        });
      });

  Future<void> generate() => run(() async {
        final duration = int.tryParse(minutes.text);
        if (duration == null || duration < 1 || duration > 180) {
          throw const FormatException('Укажите от 1 до 180 минут');
        }
        final catalog = await TracksApi.getBaseUrl();
        final names = artists.text
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        final Map<String, dynamic> reply;
        if (offline) {
          final local = await OfflineCatalog.current(catalog);
          final available = await local?.readySongs() ?? <OfflineSong>[];
          localCount = available.length;
          reply = {
            'ready': available.length,
            'variants': selectOffline(available,
                artists: names,
                desired: desired,
                avoid: avoid,
                instrumental: instrumental,
                minutes: duration,
                variants: count),
          };
        } else {
          reply = await TracksApi.moodRequest('generate', {
            'artists': names,
            'desired_moods': desired.toList(),
            'avoid': avoid.toList(),
            'instrumental_only': instrumental,
            'target_duration_minutes': duration,
            'variants': count
          });
        }
        if (!mounted) return;
        setState(() {
          results = List<Map<String, dynamic>>.from(reply['variants']);
          for (final item in results) {
            item['target'] = duration * 60;
            item['catalog'] = catalog;
          }
          saved.clear();
          message = results.isEmpty
              ? 'Подходящих треков нет. Проанализировано в каталоге: ${reply['ready']}.'
              : results.length < count
                  ? 'Удалось собрать разных вариантов: ${results.length} из $count.'
                  : '';
        });
      });

  Widget choices(String title, Set<String> selected) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title),
        Wrap(
            spacing: 6,
            children: labels.entries
                .map((e) => FilterChip(
                    label: Text(e.value),
                    selected: selected.contains(e.key),
                    onSelected: (value) => setState(() {
                          if (value) {
                            selected.add(e.key);
                          } else {
                            selected.remove(e.key);
                          }
                        })))
                .toList())
      ]);

  Widget variant(int index) {
    final v = results[index];
    final rows = List<Map<String, dynamic>>.from(v['tracks']);
    final tracks = rows
        .map((r) => TrackDto(
                trackId: -(r['id'] as int),
                trackName: r['title'],
                artistName: r['artist'],
                trackTimeMillis: (r['seconds'] as int) * 1000,
                previewUrl: 'mumusic:${v['catalog']}')
            .toEntity())
        .toList();
    final players = tracks.map((t) => t.toPlayerTrack()).toList();
    final seconds = v['seconds'] as int;
    final short = seconds < (v['target'] as int? ?? 0);
    return Card(
        child: ExpansionTile(
            title: Text(v['name']),
            subtitle: Text(
                '${tracks.length} треков · ${seconds ~/ 60} мин ${seconds % 60} с${short ? ' · короче запроса' : ''}'),
            children: [
          for (int i = 0; i < tracks.length; i++)
            ListTile(
                leading: LibraryCover(
                    metadataKey: tracks[i].coverKey,
                    imageUrl: tracks[i].image,
                    size: 48),
                title: Text(tracks[i].trackName),
                subtitle: Text([
                  tracks[i].artistName,
                  if (rows[i]['scope'] != 'full_track') 'оценка по фрагменту'
                ].join(' · ')),
                onTap: () => playFromList(context, players, players[i].id)),
          TextButton.icon(
              icon: const Icon(Icons.save),
              label: Text(
                  saved.contains(index) ? 'Сохранено' : 'Сохранить плейлист'),
              onPressed: saved.contains(index)
                  ? null
                  : () => run(() async {
                        await DependencyInjection.playlistsRepository
                            .createPlaylist(name: v['name'], tracks: tracks);
                        if (mounted) setState(() => saved.add(index));
                      }))
        ]));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Подбор по настроению')),
      body: AbsorbPointer(
          absorbing: busy,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (localCount == null) const LinearProgressIndicator(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Подбирать на телефоне'),
              subtitle: Text(localCount == null
                  ? 'Проверяем файлы…'
                  : localCount == 0
                      ? 'Для работы без сети подгрузите треки с сервера в настройках синхронизации.'
                      : 'Доступно без сети: $localCount. ${offline ? 'Выберите условия ниже.' : 'Сейчас подбор выполняет сервер.'}'),
              value: offline,
              onChanged: (localCount ?? 0) == 0 || listening
                  ? null
                  : (value) => setState(() {
                        offline = value;
                        results = [];
                        saved.clear();
                        message = '';
                      }),
            ),
            if (!offline && localCount != null) ...[
              TextField(
                  controller: query,
                  maxLength: 1024,
                  maxLines: 2,
                  decoration: InputDecoration(
                      labelText: 'Что хочется послушать?',
                      suffixIcon: IconButton(
                          tooltip: listening
                              ? 'Завершить запись'
                              : 'Продиктовать запрос',
                          onPressed: starting ? null : microphone,
                          icon: Icon(listening ? Icons.stop : Icons.mic)))),
              OutlinedButton(
                  onPressed: listening ? null : interpret,
                  child: const Text('Разобрать запрос')),
            ],
            TextField(
                controller: artists,
                decoration: const InputDecoration(
                    labelText: 'Только исполнители (через запятую)')),
            choices('Желаемое настроение', desired),
            choices('Исключить', avoid),
            SwitchListTile(
                title: const Text('Только без вокала'),
                value: instrumental,
                onChanged: (v) => setState(() => instrumental = v)),
            TextField(
                controller: minutes,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Длительность, минуты')),
            DropdownButton<int>(
                value: count,
                items: [1, 2, 3]
                    .map((v) => DropdownMenuItem(
                        value: v, child: Text('Вариантов: $v')))
                    .toList(),
                onChanged: (v) => setState(() => count = v!)),
            FilledButton(
                onPressed: listening || localCount == null ? null : generate,
                child: const Text('Собрать')),
            if (busy) const LinearProgressIndicator(),
            if (message.isNotEmpty) Text(message),
            for (int i = 0; i < results.length; i++) variant(i),
          ])));
}
