import 'dart:convert';

import 'package:flutter/services.dart';

import '../app_ports.dart';
import '../reminders/reminders.dart';

/// Каналът към Kotlin. Същите имена са в `DartEngine.kt`.
const _channel = MethodChannel('io.github.dselenski.kambanka/phone');
const _wake = 'wake';

/// Извикванията към Ringer и телефона. Документите минават като текст JSON.
///
/// Отказ от Kotlin е [PlatformException] само с код, а отговор с друг вид е
/// [FormatException].
class PhoneChannel implements PhonePort {
  const PhoneChannel();

  @override
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]) async {
    final answer = await _channel.invokeMethod<String>(
      method,
      jsonEncode(arguments),
    );
    return _document(answer);
  }
}

/// Пуска [reminders] при всяко събуждане от Ringer (К3). Събуждане, дошло преди
/// това извикване, чака в канала.
void answerWakes(Reminders reminders) =>
    _channel.setMethodCallHandler((call) async {
      if (call.method != _wake) throw MissingPluginException();
      return jsonEncode(await reminders.wake(_document(call.arguments)));
    });

JsonMap _document(Object? text) => switch (text) {
  final String text => switch (jsonDecode(text)) {
    final JsonMap document => document,
    _ => throw const FormatException('Очаква се обект.'),
  },
  _ => throw const FormatException('Очаква се текст.'),
};
