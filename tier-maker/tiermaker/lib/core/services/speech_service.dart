import 'dart:async';
import 'dart:convert';
import 'package:mumusic/core/app_database/app_database.dart';
import 'package:mumusic/core/services/dev_log.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:vosk_flutter_fixed/vosk_flutter.dart' as vosk;

class SpeechService {
  SpeechService._();

  static final SpeechService instance = SpeechService._();

  static const _sampleRate = 16000;
  static const _models = {
    'en': 'assets/models/vosk-model-small-en-us-0.15.zip',
    'ru': 'assets/models/vosk-model-small-ru-0.22.zip',
  };

  vosk.SpeechService? _service;
  Timer? _silenceTimer;
  bool _running = false;
  bool _completed = false;
  bool _starting = false;
  bool _diagnostic = false;
  String _lastPartial = '';
  Completer<String>? _released;
  void Function(String text, bool finished)? _preview;
  String _lang = 'en';
  bool _langRestored = false;

  String get lang => _lang;

  bool ownsPreview(void Function(String, bool) callback) => _preview == callback;

  void Function(String partial)? onPartial;
  void Function(String phrase)? onResult;
  void Function(String message)? onError;

  void Function()? onLangChanged;

  Future<void> setLang(String lang) async {
    final value = lang == 'ru' ? 'ru' : 'en';
    if (_langRestored && value == _lang) return;
    _lang = value;
    _langRestored = true;
    await AppDatabase.setVoiceLang(value);
    try {
      await _service?.dispose();
    } on Exception {
    }
    _service = null;
    DevLog.log('голос',
        'Язык распознавания: ${value == 'ru' ? 'русский' : 'английский'} (модель Vosk)');
    onLangChanged?.call();
  }

  Future<bool> _ensurePermission() async {
    var status = await Permission.microphone.status;
    if (status.isGranted || status.isLimited) return true;
    status = await Permission.microphone.request();
    if (status.isGranted || status.isLimited) {
      DevLog.log('голос', 'Разрешение на микрофон выдано');
      return true;
    }
    _reportError(
        'Нет разрешения на микрофон — выдайте его в настройках приложения');
    return false;
  }

  void _reportError(String message) {
    if (_diagnostic) {
      _preview?.call(message, true);
    } else {
      onError?.call(message);
    }
  }

  Future<void> _ensureService() async {
    if (_service != null) return;
    DevLog.log('голос',
        'Разворачиваю офлайн-модель Vosk (${_lang == 'ru' ? 'русский' : 'английский'}, первый раз ~2–5 с)');
    final plugin = vosk.VoskFlutterPlugin.instance();
    final modelPath =
        await vosk.ModelLoader().loadFromAssets(_models[_lang] ?? _models['en']!);
    final model = await plugin.createModel(modelPath);
    final recognizer =
        await plugin.createRecognizer(model: model, sampleRate: _sampleRate);
    _service = await plugin.initSpeechService(recognizer);
    _service!.onPartial().listen((json) {
      final text = (jsonDecode(json) as Map?)?['partial'] as String? ?? '';
      if (_running && !_completed && text.isNotEmpty) {
        _armSilenceTimer();
        if (text != _lastPartial) {
          _lastPartial = text;
          DevLog.log('микрофон', 'Слышу: «$text»');
          if (_diagnostic) {
            _preview?.call(text, false);
          } else {
            onPartial?.call(text);
          }
        }
      }
    });
    _service!.onResult().listen((json) {
      final text = (jsonDecode(json) as Map?)?['text'] as String? ?? '';
      final released = _released;
      if (released != null) {
        if (!released.isCompleted) released.complete(text);
      } else if (_running) {
        _finish(text);
      }
    });
    DevLog.log('голос',
        'Модель Vosk готова: локальное распознавание, $_sampleRate Гц');
  }

  void _finish(String text) {
    if (_completed) return;
    _completed = true;
    if (_running) _stop();
    DevLog.log('голос', 'Итог Vosk: ${text.isEmpty ? 'пусто' : '«$text»'}');
    if (_diagnostic) {
      _preview?.call(text.isEmpty ? 'Речь не распознана' : text, true);
    } else {
      onResult?.call(text);
    }
    _preview = null;
  }

  void _armSilenceTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(const Duration(seconds: 12), () {
      _completed = true;
      _stop();
      _reportError('Голос не услышан — нажмите микрофон и говорите сразу');
      _preview = null;
    });
  }

  Future<void> _stop() async {
    _silenceTimer?.cancel();
    _silenceTimer = null;
    _running = false;
    try {
      await _service?.stop();
    } on Exception catch (e) {
      DevLog.log('голос', 'Остановка Vosk: $e', error: true);
    }
  }

  Future<void> begin({void Function(String, bool)? preview}) async {
    if (_running || _starting || _released != null) {
      preview?.call('Микрофон уже используется', true);
      return;
    }
    _starting = true;
    _diagnostic = preview != null;
    _preview = preview;
    _lastPartial = '';
    try {
    if (!_langRestored) {
      _lang = await AppDatabase.getVoiceLang();
      _langRestored = true;
      DevLog.log('голос',
          'Язык распознавания из настроек: ${_lang == 'ru' ? 'русский' : 'английский'}');
    }
    if (!await _ensurePermission()) return;
    _running = true;
    _completed = false;
      await _ensureService();
      await _service!.start();
      _armSilenceTimer();
      DevLog.log('голос', 'Микрофон зажат: слушаю (Vosk, полностью офлайн)');
    } catch (e, st) {
      DevLog.error('голос', e, st);
      _running = false;
      _reportError('Не удалось запустить распознавание: $e');
    } finally {
      _starting = false;
      if (!_running) _preview = null;
    }
  }

  Future<void> end() async {
    if (!_running) return;
    final released = Completer<String>();
    _released = released;
    _running = false;
    _silenceTimer?.cancel();
    _silenceTimer = null;
    try {
      await _service?.stop();
    } on Exception catch (e) {
      DevLog.log('голос', 'Остановка Vosk: $e', error: true);
    }
    String text = '';
    try {
      text = await released.future.timeout(const Duration(milliseconds: 700),
          onTimeout: () => _lastPartial);
    } on Exception catch (e) {
      DevLog.log('голос', 'Финальный результат Vosk: $e', error: true);
    }
    _released = null;
    _finish(text.isEmpty ? _lastPartial : text);
  }

  Future<void> cancel() async {
    if (!_running) return;
    DevLog.log('голос', 'Слушание отменено пользователем');
    _completed = true;
    _preview = null;
    await _stop();
  }
}
