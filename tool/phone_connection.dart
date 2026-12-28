import 'dart:convert';

import 'emulator/phone.dart';
import 'emulator/sdk.dart';

/// Единственият свързан телефон или този с дадения номер.
///
/// Емулатор се приема само с [allowEmulator]: проба за телефон в емулатор не
/// доказва нищо.
Future<Phone> connectPhone(
  Sdk sdk,
  String? wanted, {
  bool allowEmulator = false,
}) async {
  final serial = chooseSerial(
    await run(sdk, sdk.adb, ['devices']),
    wanted,
    allowEmulator: allowEmulator,
  );
  final probe = Phone(sdk, serial, 0);
  final isEmulator =
      (await probe.shell('getprop ro.boot.qemu')).trim() == '1' ||
      (await probe.shell('getprop ro.kernel.qemu')).trim() == '1';
  if (isEmulator && !allowEmulator) {
    throw Failure('Свързан е емулатор, а не телефон.');
  }
  final api = int.parse(
    (await probe.shell('getprop ro.build.version.sdk')).trim(),
  );
  return Phone(sdk, serial, api);
}

/// Избира номера от изхода на `adb devices`.
String chooseSerial(
  String devices,
  String? wanted, {
  required bool allowEmulator,
}) {
  final ready = [
    for (final line in const LineSplitter().convert(devices))
      if (line.endsWith('\tdevice')) line.split('\t').first,
  ];
  final chosen = [
    for (final serial in ready)
      if (wanted == null
          ? allowEmulator || !serial.startsWith('emulator-')
          : serial == wanted)
        serial,
  ];
  if (chosen.length == 1) return chosen.single;
  throw Failure(
    chosen.isEmpty
        ? 'Няма свързан телефон с разрешена връзка.'
        : 'Свързани са няколко телефона. Избери един с --serial.',
  );
}
