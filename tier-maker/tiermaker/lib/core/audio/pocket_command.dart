import 'package:flutter/services.dart';

class PocketCommand {
  static const _channel = MethodChannel('mumusic/pocket');

  static Future<String> mood(String text) async =>
      (await _channel.invokeMethod<String>('mood', text))!.trim();

  static Future<int> choose(String key, List<String> options) async {
    if (options.isEmpty || options.length > 5) return -1;
    final request = [
      options.length.toString(),
      'Query: $key',
      for (var i = 0; i < options.length; i++) '${i + 1}. ${options[i]}',
    ].join('\n');
    final reply = await _channel.invokeMethod<String>('generate', request);
    final value = reply?.trim() ?? '';
    if (!RegExp(r'^[1-5]$').hasMatch(value)) return -1;
    final index = int.parse(value) - 1;
    return index < options.length ? index : -1;
  }
}
