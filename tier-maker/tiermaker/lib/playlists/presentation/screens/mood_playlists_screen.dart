import 'package:mumusic/core/global_widgets/library_cover.dart';
import 'package:flutter/material.dart';
import 'package:mumusic/core/api/tracks_api.dart';
import 'package:mumusic/core/app_database/offline_catalog.dart';
import 'package:mumusic/playlists/offline_mood.dart';
import 'package:mumusic/playlists/mood_request.dart';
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
  static const moodLabels = {
    'melancholy': 'грустное',
    'happy': 'весёлое',
    'calm': 'спокойное',
    'energetic': 'энергичное',
    'aggressive': 'агрессивное'
  };
  Set<String> desired = {}, avoid = {}, genres = {};
  bool instrumental = false, busy = false, listening = false, starting = false;
  String stage = '';
  int count = 3;
  String message = '';
  List<Map<String, dynamic>> results = [];
  final saved = <int>{};
  MoodEngine engine = MoodEngine.auto;
  RangeValues energy = const RangeValues(0, 1),
      valence = const RangeValues(0, 1);
  String parsedBy = '';
  String parsedQuery = '';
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
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          localCount = 0;
          message =
              'Не удалось прочитать локальный каталог. Повторите синхронизацию.';
        });
      }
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
      if (mounted) {
        setState(() {
          busy = false;
          stage = '';
        });
      }
    }
  }

  Future<void> applyParse() async {
    if (mounted) setState(() => stage = 'Разбираю запрос…');
    final local = await OfflineCatalog.current(await TracksApi.getBaseUrl());
    final songs = await local?.readySongs() ?? <OfflineSong>[];
    final f = await parseMood(query.text.trim(), engine,
        artists: songs.map((s) => s.artist));
    RangeValues bounds(String key) => RangeValues(
        (f['min_$key'] as num?)?.toDouble() ?? 0,
        (f['max_$key'] as num?)?.toDouble() ?? 1);
    if (!mounted) return;
    setState(() {
      parsedBy = f['engine'] as String;
      parsedQuery = query.text.trim();
      energy = bounds('energy');
      valence = bounds('valence');
      artists.text = (f['artists'] as List).join(', ');
      desired = Set<String>.from(f['desired_moods']);
      avoid = Set<String>.from(f['avoid']);
      genres = Set<String>.from(f['genres'] ?? const []);
      instrumental = f['instrumental_only'] as bool;
      minutes.text = f['target_duration_minutes'].toString();
      count = f['variants'] as int;
      results = [];
    });
  }

  Future<void> interpret() => run(() async {
        await applyParse();
        if (!mounted) return;
        setState(() {
          message = 'Условия обновлены.';
        });
      });

  Future<void> generate() => run(() async {
        final text = query.text.trim();
        if (text.isNotEmpty && text != parsedQuery) {
          await applyParse();
          if (!mounted) return;
        }
        if (mounted) setState(() => stage = 'Собираю подборку…');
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
        final local = await OfflineCatalog.current(catalog);
        final available = await local?.readySongs() ?? <OfflineSong>[];
        localCount = available.length;
        final variants = selectOffline(available,
            artists: names,
            desired: desired,
            avoid: avoid,
            instrumental: instrumental,
            minutes: duration,
            variants: count,
            genres: genres,
            minEnergy: energy.start,
            maxEnergy: energy.end,
            minValence: valence.start,
            maxValence: valence.end);
        if (!mounted) return;
        setState(() {
          results = variants;
          for (final item in results) {
            item['target'] = duration * 60;
            item['catalog'] = catalog;
          }
          saved.clear();
          message = results.isEmpty
              ? 'Подходящих треков нет.'
              : results.length < count
                  ? 'Удалось собрать разных вариантов: ${results.length} из $count.'
                  : '';
        });
      });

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
            Text(localCount == 0
                ? 'Подгрузите треки с сервера в настройках синхронизации.'
                : 'Подбор на телефоне · ${localCount ?? "…"} треков'),
            if (busy)
              Card(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(stage.isEmpty ? 'Выполняется…' : stage))
                      ]))),
            DropdownButton<MoodEngine>(
                value: engine,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(
                      value: MoodEngine.auto,
                      child: Text('Авто · Qwen или Pocket без сети')),
                  DropdownMenuItem(
                      value: MoodEngine.qwen, child: Text('Qwen · сервер')),
                  DropdownMenuItem(
                      value: MoodEngine.pocket,
                      child: Text('Pocket · без сети')),
                ],
                onChanged: listening
                    ? null
                    : (v) => setState(() {
                          engine = v!;
                          parsedBy = '';
                          parsedQuery = '';
                        })),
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
            if (parsedBy.isNotEmpty)
              Card(
                  margin: const EdgeInsets.symmetric(vertical: 8),
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Разбор запроса · $parsedBy',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            Text(desired.isEmpty
                                ? 'Настроение: любое'
                                : 'Настроение: ${desired.map((m) => moodLabels[m] ?? m).join(', ')}'),
                            if (avoid.isNotEmpty)
                              Text(
                                  'Исключено: ${avoid.map((m) => moodLabels[m] ?? m).join(', ')}'),
                            if (genres.isNotEmpty)
                              Text('Жанр: ${genres.join(', ')}'),
                            if (artists.text.trim().isNotEmpty)
                              Text('Исполнители: ${artists.text}'),
                            Text(
                                'Позитивность: ${(valence.start * 100).round()}–${(valence.end * 100).round()}%'),
                            Text(
                                'Энергия: ${(energy.start * 100).round()}–${(energy.end * 100).round()}%'),
                            if (instrumental) const Text('Только без вокала'),
                          ]))),
            TextField(
                controller: artists,
                decoration: const InputDecoration(
                    labelText: 'Только исполнители (через запятую)')),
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
                onPressed:
                    listening || (localCount ?? 0) == 0 ? null : generate,
                child: const Text('Собрать')),
            if (busy) const LinearProgressIndicator(),
            if (message.isNotEmpty) Text(message),
            for (int i = 0; i < results.length; i++) variant(i),
          ])));
}
