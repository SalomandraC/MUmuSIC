import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Нативной части audioplayers в тестах нет: отвечаем на вызовы пустотой,
/// а на setSourceUrl присылаем событие «готово», как это делает Android.
void mockAudioplayers() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = StandardMethodCodec();
  messenger.setMockMethodCallHandler(
    const MethodChannel('xyz.luan/audioplayers.global'),
    (call) async => null,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('xyz.luan/audioplayers'),
    (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      final id = args?['playerId'];
      if (id != null) {
        final channel = 'xyz.luan/audioplayers/events/$id';
        messenger.setMockMethodCallHandler(
            MethodChannel(channel), (call) async => null);
        if (call.method == 'setSourceUrl') {
          Future<void>.delayed(Duration.zero, () {
            messenger.handlePlatformMessage(
              channel,
              codec.encodeSuccessEnvelope(
                  {'event': 'audio.onPrepared', 'value': true}),
              (_) {},
            );
          });
        }
      }
      return null;
    },
  );
}
