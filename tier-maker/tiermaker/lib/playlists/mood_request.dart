import '../core/audio/pocket_command.dart';
import '../core/audio/voice_command.dart';
import '../core/api/tracks_api.dart';

enum MoodEngine { auto, qwen, pocket }

Future<Map<String, dynamic>> parseMood(String text, MoodEngine engine,
    {required Iterable<String> artists,
    Future<String> Function(String) pocket = PocketCommand.mood,
    Future<Map<String, dynamic>> Function(String)? online,
    Future<bool> Function() connected = VoiceCommand.hasNetwork}) async {
  if (text.trim().isEmpty) {
    throw const FormatException('Введите или продиктуйте запрос');
  }
  Map<String, dynamic>? result;
  if (engine == MoodEngine.qwen ||
      (engine == MoodEngine.auto && await connected())) {
    try {
      result = await (online?.call(text) ??
          TracksApi.moodRequest('interpret', {'text': text}));
      result['engine'] = 'Qwen';
    } catch (_) {
      if (engine == MoodEngine.qwen) rethrow;
    }
  }
  final phrase = text.toLowerCase().replaceAll('ё', 'е');
  bool has(String pattern) => RegExp(pattern).hasMatch(phrase);
  if (result == null) {
    final parts = (await pocket(text)).split(',');
    if (parts.length != 3) {
      throw const FormatException('Не удалось разобрать фразу на телефоне');
    }
    final moods = <String>[];
    final avoid = <String>[];
    final minutes = RegExp(r'(\d+)\s*(?:мин|min)').firstMatch(phrase);
    final duration = minutes != null
        ? int.parse(minutes[1]!).clamp(1, 180)
        : has('полчаса')
            ? 30
            : has('на час|one hour')
                ? 60
                : 30;
    final happy = has('весел|радост|позитив|happy|cheerful');
    final sad = has('груст|печаль|меланхол|sad');
    if (has('не груст|без груст|not sad')) {
      avoid.add('melancholy');
      if (happy) moods.add('happy');
    } else if (has('не весел|без весел|not happy')) {
      avoid.add('happy');
      if (sad) moods.add('melancholy');
    } else if (happy || sad) {
      moods.add(
          phrase.lastIndexOf(RegExp('весел|радост|позитив|happy|cheerful')) >
                  phrase.lastIndexOf(RegExp('груст|печаль|меланхол|sad'))
              ? 'happy'
              : 'melancholy');
    } else if (parts.first != 'any') {
      moods.add(parts.first == 'happy' ? 'happy' : 'melancholy');
    }
    if (has('без агресс|не агресс|not aggressive')) {
      avoid.add('aggressive');
    } else if (has('агресс|aggressive')) {
      moods.add('aggressive');
    } else if (has('спокой|расслаб|для сна|calm|relax|sleep')) {
      moods.add('calm');
    } else if (has('энергич|бодр|трениров|workout|energetic')) {
      moods.add('energetic');
    } else if (parts[1] == 'low') {
      moods.add('calm');
    } else if (parts[1] == 'high') {
      moods.add('energetic');
    }

    final genres = <String>[];
    if (has('рок|\\brock\\b')) {
      genres.add('rock');
    } else if (has('рэп|\\bреп\\b|хип[- ]?хоп|hip[- ]?hop|\\brap\\b')) {
      genres.add('hip-hop');
    } else if (has('метал|metal')) {
      genres.add('metal');
    } else if (has('панк|punk')) {
      genres.add('punk');
    } else if (has('поп|\\bpop\\b')) {
      genres.add('pop');
    } else if (has(
        'электрон|electro|техно|techno|дэнс|\\bdance\\b|хаус|\\bhouse\\b')) {
      genres.add('electronic');
    } else if (has('инди|indie')) {
      genres.add('indie');
    } else if (has('джаз|jazz')) {
      genres.add('jazz');
    } else if (has('фолк|folk|кантри|country')) {
      genres.add('folk');
    }
    result = {
      'engine': 'Pocket',
      'artists': artists
          .where((a) =>
              a.trim().length > 1 &&
              phrase.contains(a.toLowerCase().replaceAll('ё', 'е')))
          .toSet()
          .toList(),
      'desired_moods': moods,
      'avoid': avoid,
      'genres': genres,
      'instrumental_only':
          has('без (?:слов|вокала|голоса)|инструменталь|instrumental|no vocals') ||
              (!has('с вокалом|with vocals') && parts.last == 'instrumental'),
      'target_duration_minutes': duration,
      'variants': 3,
      if (parts[1] == 'medium' &&
          !moods.any({'calm', 'energetic', 'aggressive'}.contains)) ...{
        'min_energy': .35,
        'max_energy': .65
      }
    };
  }
  if (has(
      r'(?:не|без)\s+(?:слишком\s+|очень\s+)?(?:интенсив|энергич|бодр|актив)|not (?:too )?(?:intense|energetic)')) {
    result['min_energy'] = 0.0;
    result['max_energy'] = .55;
    result['desired_moods'] = (result['desired_moods'] as List)
        .where((m) => !{'energetic', 'aggressive', 'calm'}.contains(m))
        .toList();
    result['avoid'] =
        (result['avoid'] as List).where((m) => m != 'calm').toList();
  }
  return result;
}
