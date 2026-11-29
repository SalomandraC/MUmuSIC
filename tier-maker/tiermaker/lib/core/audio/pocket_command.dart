import 'dart:convert';
import 'package:flutter/services.dart';

class PocketCommand {
  static const _channel = MethodChannel('mumusic/pocket');

  static Future<String> extractTitle(String transcript) async {
    final result = await _channel.invokeMethod<String>('generate', transcript);
    return (jsonDecode(result ?? '')['title'] as String).trim();
  }
}
