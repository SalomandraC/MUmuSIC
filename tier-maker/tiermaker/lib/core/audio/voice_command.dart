import 'package:mumusic/core/audio/pocket_command.dart';
import 'package:mumusic/core/audio/player_adapters.dart';
import 'package:mumusic/core/audio/player_service.dart';
import 'package:mumusic/core/audio/ru_command.dart';
import 'package:mumusic/core/audio/title_match.dart';
import 'package:mumusic/core/services/dev_log.dart';
import 'package:mumusic/home/domain/repository/downloaded_tracks_repository_impl.dart';
import 'package:mumusic/home/domain/usecase/get_downloaded_tracks_usecase.dart';

/// Полный конвейер команды: фраза (английская или русская) → при
/// необходимости офлайн-перевод на английский → локальная модель →
/// векторный подбор трека из внутреннего хранилища → воспроизведение.
/// Работает и с распознанной речью, и с текстом со страницы «Режим
/// разработчика». Каждый шаг пишет в журнал; возвращает итог для статусной
/// строки.
class VoiceCommand {
  static Future<String> run(String phrase,
      {void Function(String status)? onStatus}) async {
    onStatus?.call('Читаю локальный каталог…');
    DevLog.log('команда', 'Команда: «$phrase»');
    final repository = DownloadedTracksRepositoryImpl();
    final tracks = await GetDownloadedTracksUseCase(repository).execute();
    final names = tracks.map((t) => t.trackName).join(', ');
    DevLog.log('каталог',
        'Треков в хранилище: ${tracks.length}${tracks.isEmpty ? '' : ': $names'}');
    if (tracks.isEmpty) {
      return 'В хранилище нет треков — импортируйте файл во «Внутреннем хранилище»';
    }
    final titleNames = tracks.map((t) => t.trackName).toList();

    final translated = translateRuCommand(phrase);
    if (translated != phrase) {
      DevLog.log('перевод', '«$phrase» → «$translated» (RU→EN для модели)');
      onStatus?.call('Перевод: «$translated»');
    }

    var query = '';
    try {
      onStatus?.call('Локальная модель извлекает название…');
      final stopwatch = Stopwatch()..start();
      final title = await PocketCommand.extractTitle(translated);
      stopwatch.stop();
      DevLog.log('модель',
          'Модель вернула название: «$title» (${stopwatch.elapsedMilliseconds / 1000} с)');
      query = title.trim();
    } catch (e, st) {
      DevLog.error('модель', e, st);
      return 'Ошибка локальной модели: $e';
    }
    if (query.isEmpty) {
      // Нейронка не выделила название — ищем по остатку фразы
      // без командных слов.
      query = stripCommandWords(normalizeTitle(translated));
      DevLog.log('модель', 'Название пустое — ищу по остатку команды: «$query»');
      if (query.isEmpty) {
        return 'Не удалось понять название: скажите «play me track …» или «включи трек …»';
      }
    }

    onStatus?.call('Подбираю похожие (вектора)…');
    DevLog.log(
        'подбор',
        'Векторный подбор без учёта регистра: запрос «${normalizeTitle(query)}», '
        'каталог: ${titleNames.map(normalizeTitle).join(' | ')}');
    var index = matchTrackTitle(query, titleNames);
    if (index < 0) {
      // Запасной путь: та же фраза без командных слов.
      final stripped = stripCommandWords(normalizeTitle(translated));
      if (stripped.isNotEmpty && normalizeTitle(stripped) != normalizeTitle(query)) {
        DevLog.log('подбор', 'Пробую без командных слов: «$stripped»');
        index = matchTrackTitle(stripped, titleNames);
      }
    }
    if (index < 0) {
      DevLog.log('подбор', 'Нет похожего названия для «$query»', error: true);
      return '«$query»: похожего названия среди ${tracks.length} треков нет — уточните';
    }
    DevLog.log('подбор', '«$query» → «${tracks[index].trackName}»');
    await PlayerService.instance.playSingle(tracks[index].toPlayerTrack());
    DevLog.log('плеер', 'Запущен «${tracks[index].trackName}»');
    return 'Запущен «${tracks[index].trackName}»';
  }
}
