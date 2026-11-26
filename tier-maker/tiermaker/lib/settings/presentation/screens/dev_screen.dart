import 'package:flutter/material.dart';
import 'package:mumusic/core/audio/voice_command.dart';
import 'package:mumusic/core/global_widgets/panel_header.dart';
import 'package:mumusic/core/services/dev_log.dart';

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

  @override
  void dispose() {
    _command.dispose();
    super.dispose();
  }

  Future<void> _run([String? preset]) async {
    final text = (preset ?? _command.text).trim();
    if (text.isEmpty) return;
    DevLog.log('команда', 'Запуск текстом: «$text»');
    await VoiceCommand.run(text);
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
                    onPressed: () => _run(),
                    child: const Text('Выполнить'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: OutlinedButton.icon(
                onPressed: () =>
                    _run('Play me track four hundred four'),
                icon: const Icon(Icons.science_outlined),
                label: const Text(
                    'Тест офлайн-модели: Play me track four hundred four'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 40),
                ),
              ),
            ),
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
