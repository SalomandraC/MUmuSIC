import 'package:flutter/material.dart';
import 'package:mumusic/core/audio/voice_command.dart';
import 'package:mumusic/core/global_widgets/panel_header.dart';
import 'package:mumusic/core/services/dev_log.dart';
import 'package:mumusic/core/services/speech_service.dart';

/// Страница «Режим разработчика»: журнал конвейера голосового запуска
/// (распознавание, модель, подбор, ошибки с трейсами) и запуск команды
/// текстом — чтобы проверить локальную модель без микрофона.
class DevScreen extends StatefulWidget {
  const DevScreen({super.key});

  @override
  State<DevScreen> createState() => _DevScreenState();
}

class _DevScreenState extends State<DevScreen> {
  final _command = TextEditingController();

  SearchMode _mode = SearchMode.auto;
  bool _busy = false;
  bool _micActive = false;
  bool _micStarting = false;
  String _heard = '';

  void _showSpeech(String text, bool finished) {
    if (!mounted) return;
    setState(() {
      _micActive = !finished;
      _heard = finished ? 'Итог: $text' : 'Слышу: $text';
    });
  }

  Future<void> _toggleMicrophone() async {
    final speech = SpeechService.instance;
    if (_micActive) {
      await speech.end();
      return;
    }
    setState(() {
      _micStarting = true;
      _micActive = true;
      _heard = 'Подготовка микрофона…';
    });
    await speech.begin(preview: _showSpeech);
    if (!mounted) {
      if (speech.ownsPreview(_showSpeech)) await speech.cancel();
      return;
    }
    setState(() {
      _micStarting = false;
      if (_micActive && _heard == 'Подготовка микрофона…') {
        _heard = 'Говорите…';
      }
    });
  }

  @override
  void dispose() {
    if (!_micStarting && SpeechService.instance.ownsPreview(_showSpeech)) {
      SpeechService.instance.cancel();
    }
    _command.dispose();
    super.dispose();
  }

  Future<void> _run([String? preset]) async {
    final text = (preset ?? _command.text).trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    DevLog.log('команда', 'Запуск текстом: «$text»');
    try {
      final result = await VoiceCommand.run(text, mode: _mode, play: false);
      DevLog.log('тест', result);
    } catch (e, st) {
      DevLog.error('тест', e, st);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            PanelHeader(
              name: 'Режим разработчика',
              showBackButton: true,
              onBackClick: () => Navigator.of(context).pop(),
            ),
            ListTile(
              title: const Text('Ввод микрофона'),
              subtitle: Text(
                  _heard.isEmpty ? 'Проверить распознавание речи' : _heard,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: _micActive ? 'Завершить запись' : 'Проверить микрофон',
                onPressed: _micStarting ? null : _toggleMicrophone,
                icon: Icon(_micActive ? Icons.stop : Icons.mic),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _command,
                      decoration: const InputDecoration(
                        labelText: 'Команда без микрофона',
                        hintText: 'Play me track four hundred four',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : () => _run(),
                    child: const Text('Выполнить'),
                  ),
                ],
              ),
            ),
            DropdownButton<SearchMode>(
                value: _mode,
                items: const [
                  DropdownMenuItem(
                      value: SearchMode.auto,
                      child: Text('Авто · без воспроизведения')),
                  DropdownMenuItem(
                      value: SearchMode.server, child: Text('Только сервер')),
                  DropdownMenuItem(
                      value: SearchMode.model,
                      child: Text('Сервер: проверить Qwen')),
                  DropdownMenuItem(
                      value: SearchMode.phone,
                      child: Text('Только телефон (Pocket)')),
                ],
                onChanged:
                    _busy ? null : (value) => setState(() => _mode = value!)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Логи конвейера',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  TextButton(
                    onPressed: DevLog.instance.clear,
                    child: const Text('Очистить'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: DevLog.instance,
                builder: (context, _) {
                  final entries =
                      DevLog.instance.entries.reversed.toList(growable: false);
                  if (entries.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Логов пока нет. Нажмите микрофон во «Внутреннем хранилище» '
                          'или выполните команду текстом.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: entries.length,
                    itemBuilder: (context, i) {
                      final entry = entries[i];
                      final time =
                          '${entry.time.hour.toString().padLeft(2, '0')}:'
                          '${entry.time.minute.toString().padLeft(2, '0')}:'
                          '${entry.time.second.toString().padLeft(2, '0')}';
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: entry.error
                              ? theme.colorScheme.errorContainer
                                  .withValues(alpha: 0.25)
                              : theme.colorScheme.surfaceContainerHighest
                                  .withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SelectableText(
                          '$time  [${entry.scope}]'
                          '${entry.error ? ' ОШИБКА' : ''}\n${entry.message}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: entry.error
                                ? theme.colorScheme.error
                                : theme.colorScheme.onSurfaceVariant,
                            fontFamily: 'monospace',
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
