import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/services.dart';

import '../app_ports.dart';
import 'phone_channel.dart';
import 'phone_files.dart';

/// Истинските връзки с телефона, диска и часовника.
AppPorts createPhonePorts() => AppPorts(
  phone: const PhoneChannel(),
  files: PhoneFiles(_dataFolder()),
  clock: const SystemClock(),
  background: const IsolateWork(),
  ids: RandomIds(),
  appVersion: appBuildName ?? 'dev',
);

/// Папката с данни на приложението. Flutter дава само тази за временни файлове,
/// а Android ги държи една до друга.
Directory _dataFolder() =>
    Directory('${Directory.systemTemp.parent.path}/files');

/// Часовникът и зоната, каквито са в мига на въпроса. Не пази нищо, затова може
/// да мине и в друга нишка.
class SystemClock implements PhoneClock {
  const SystemClock();

  @override
  int now() => DateTime.now().millisecondsSinceEpoch;

  @override
  int offsetSecondsAt(int moment) =>
      DateTime.fromMillisecondsSinceEpoch(moment).timeZoneOffset.inSeconds;
}

/// Тежката работа в отделна нишка.
class IsolateWork implements BackgroundWork {
  const IsolateWork();

  @override
  Future<R> run<R>(FutureOr<R> Function() work) => Isolate.run(work);
}

/// Случайни номера от 128 бита.
class RandomIds implements IdSource {
  final _random = Random.secure();

  @override
  String newId() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
