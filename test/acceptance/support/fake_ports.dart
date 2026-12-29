import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:kambanka/app_ports.dart';

import 'fake_phone.dart';

/// Имената на файловете на Dart, от `contracts/README.md`.
const firstRingFile = 'first-ring.json';

/// Файлове в паметта, с проверка какво е записано и с провал по желание.
class FakeFiles implements DataFiles {
  final Map<String, String> contents = {};

  /// С какво се проваля всеки запис; null значи, че записите минават.
  WriteProblem? failWith;

  JsonMap get firstRing => jsonDecode(contents[firstRingFile]!) as JsonMap;

  @override
  Future<String?> read(String name) async => contents[name];

  @override
  Future<void> replace(String name, String content) async {
    if (failWith case final problem?) throw DataWriteException(problem);
    contents[name] = content;
  }
}

/// Часовник, който стои, докато тестът не го премести, и зона с нейните смени.
class FakeClock implements PhoneClock {
  FakeClock(this.moment, JsonMap zone) {
    useZone(zone);
  }

  int moment;
  late int _offset;
  late List<JsonMap> _changes;

  void useZone(JsonMap zone) {
    _offset = zone['offsetSeconds']! as int;
    _changes = (zone['changes']! as List<Object?>).cast<JsonMap>();
  }

  @override
  int now() => moment;

  @override
  int offsetSecondsAt(int moment) {
    var offset = _offset;
    for (final change in _changes) {
      if (moment >= (change['at']! as int)) {
        offset = change['offsetSeconds']! as int;
      }
    }
    return offset;
  }
}

class _SameThread implements BackgroundWork {
  @override
  Future<R> run<R>(FutureOr<R> Function() work) async => work();
}

class _CountedIds implements IdSource {
  int _count = 0;

  @override
  String newId() => 'new-id-${'${++_count}'.padLeft(6, '0')}';
}

/// Всичко отвън за един тест.
class TestWorld {
  TestWorld({
    required int now,
    JsonMap zone = sofiaWinter,
    JsonMap? firstRing,
    JsonMap? map,
    List<JsonMap> presses = const [],
  }) : clock = FakeClock(now, zone) {
    phone = FakePhone(clock.now, map: map, presses: presses)
      ..zone = zone['name']! as String;
    if (firstRing != null) {
      files.contents[firstRingFile] = jsonEncode(firstRing);
    }
  }

  final FakeClock clock;
  final FakeFiles files = FakeFiles();
  late final FakePhone phone;

  late final AppPorts ports = AppPorts(
    phone: phone,
    files: files,
    clock: clock,
    background: _SameThread(),
    ids: _CountedIds(),
    appVersion: 'v2027.01.12.0',
  );
}

const JsonMap sofiaWinter = {
  'name': 'Europe/Sofia',
  'offsetSeconds': 7200,
  'changes': <Object?>[],
};

/// Документ от `contracts/`.
JsonMap readContract(String path) =>
    jsonDecode(File('contracts/$path').readAsStringSync()) as JsonMap;
