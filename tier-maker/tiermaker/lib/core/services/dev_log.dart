import 'package:flutter/foundation.dart';

/// Одна запись журнала режима разработчика.
class DevLogEntry {
  const DevLogEntry(this.time, this.scope, this.message, {this.error = false});

  final DateTime time;
  final String scope;
  final String message;
  final bool error;
}

/// Глобальный журнал конвейера голосового запуска: распознавание,
/// локальная модель, подбор трека и ошибки с трейсами. Живёт в памяти,
/// хранит последние записи; страница «Режим разработчика» подписана на него.
class DevLog extends ChangeNotifier {
  DevLog._();

  static final DevLog instance = DevLog._();

  static const _limit = 500;

  final List<DevLogEntry> entries = [];

  /// Добавляет запись и уведомляет страницу журнала.
  static void log(String scope, String message, {bool error = false}) {
    final log = instance;
    log.entries.add(DevLogEntry(DateTime.now(), scope, message, error: error));
    if (log.entries.length > _limit) {
      log.entries.removeRange(0, log.entries.length - _limit);
    }
    log.notifyListeners();
  }

  /// Записывает исключение и первые кадры стека — «трейс ошибки».
  static void error(String scope, Object exception, StackTrace trace) {
    log(scope, exception.toString(), error: true);
    final frames =
        trace.toString().split('\n').take(10).join('\n').trim();
    if (frames.isNotEmpty) log('$scope/трейс', frames, error: true);
  }

  void clear() {
    entries.clear();
    notifyListeners();
  }
}
