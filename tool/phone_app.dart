import 'dart:convert';
import 'dart:io';

import 'emulator/builds.dart';
import 'emulator/commands.dart';
import 'emulator/phone.dart';
import 'emulator/sdk.dart';
import 'emulator/u1_acceptance.dart';
import 'process_stops.dart';

const minuteMs = 60 * 1000;

/// Опитите са през 10 минути, по 2 минути, до час след часа (BR4.2, BR4.4).
const attemptEveryMs = 10 * minuteMs;
const attemptMs = 2 * minuteMs;
const limitMs = 60 * minuteMs;

/// Командата `removeTestRings` от К14: маха само пробните имена, чакането и
/// историята им. Така `testRings` не отказва с „testRingsWaiting“.
Future<void> removeTestRings(Phone phone) async {
  Future<Map<String, Object?>> send(String extras) async {
    final output = await phone.shell(
      'am broadcast --include-stopped-packages '
      '-n $probePackage/$storePackage.probe.ProbeCommandReceiver '
      '-a $storePackage.probe.COMMAND --es command removeTestRings $extras',
    );
    final data = RegExp('data="(.*)"', dotAll: true).firstMatch(output)?[1];
    if (data == null) throw Failure('Пробната версия не е на телефона.');
    final answer = jsonDecode(data) as Map<String, Object?>;
    if (answer['error'] case final code?) {
      throw Failure('Пробните имена не се махнаха: $code.');
    }
    return answer;
  }

  final request = (await send("--es input '{}'"))['requestNumber'];
  await waitFor(
    'махане на пробните имена',
    const Duration(seconds: 90),
    () async {
      final answer = await send('--ei request $request --ei part 1');
      return answer['state'] == 'done' ? true : null;
    },
  );
}

/// Пробното приложение на личен телефон, гледано отвън.
///
/// Помощникът чете целия екран, но текстът на други приложения не се показва и
/// не се записва. Общите дневници и сметки на телефона не се чистят.
class ProbeApp {
  ProbeApp(this.phone) : commands = ProbeCommands(phone);

  final Phone phone;
  final ProbeCommands commands;

  late final _clock = Stage(phone, Builds(phone.sdk));

  Future<String> localTime(int moment) => _clock.localTime(moment);

  // Слагане

  /// Празно приложение с дадени разрешения. Не пипа нищо друго.
  Future<void> reset() async {
    await phone.shell('pm clear $probePackage');
    await _clock.allow(probePackage);
  }

  Future<void> installHelper() async {
    await run(phone.sdk, 'sh', [
      'android/gradlew', '-p', 'android', '-q', ':driver:assembleDebug', //
    ], timeout: const Duration(minutes: 15));
    await phone.install('build/driver/outputs/apk/debug/driver-debug.apk');
  }

  Future<void> removeHelper() => phone.uninstall(Phone.driver);

  // Дневникът: само нашите редове и само след даден момент

  Future<String> logSince(int moment) => phone.adb([
    'logcat', '-d', '-T', _seconds(moment), '-s', 'Kambanka', //
  ]);

  Future<void> waitForDeathSince(int moment) => waitFor(
    'спиране на процеса след стъпката',
    const Duration(seconds: 60),
    () async {
      final events = await phone.adb([
        'logcat', '-b', 'events', '-d', '-T', _seconds(moment), //
        '-s', 'am_proc_died',
      ]);
      return events.contains(',$probePackage,') ? true : null;
    },
  );

  static String _seconds(int moment) =>
      '${moment ~/ 1000}.${'${moment % 1000}'.padLeft(3, '0')}';

  // Екранът

  Future<List<Seen>> screen() async => [
    for (final node in await phone.screen())
      if (node.package == probePackage) node,
  ];

  Future<Seen> see(
    String text, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    var last = const <Seen>[];
    try {
      return await waitFor('„$text“ на екрана', timeout, () async {
        last = await screen();
        return Phone.find(last, text);
      });
    } on Failure catch (failure) {
      throw Failure('${failure.message} Вижда се: ${Phone.describe(last)}');
    }
  }

  Future<void> tap(String text) async {
    await see(text);
    final named = (await screen()).where(
      (node) => node.text.split('\n').contains(text),
    );
    final button =
        named.where((node) => node.clickable).firstOrNull ?? named.firstOrNull;
    if (button == null) throw Failure('Няма бутон „$text“.');
    await phone.tapAt(button.x, button.y);
  }

  /// Натиска „Взех“ в прозореца или в известието, когато телефонът е отключен.
  /// Връща момента на натискането.
  Future<int> take() async {
    try {
      await see('Взех', timeout: const Duration(seconds: 10));
      final pressedAt = await phone.now();
      await tap('Взех');
      return pressedAt;
    } on Failure {
      await phone.shell('cmd statusbar expand-notifications');
      try {
        final button = await waitFor(
          'бутон „Взех“ в прозореца или в известието',
          const Duration(seconds: 15),
          () async => (await phone.screen())
              .where((node) => node.text.split('\n').contains('Взех'))
              .firstOrNull,
        );
        final pressedAt = await phone.now();
        await phone.tapAt(button.x, button.y);
        return pressedAt;
      } finally {
        await phone.shell('cmd statusbar collapse');
      }
    }
  }

  Future<void> open() =>
      phone.shell('am start -n $probePackage/$storePackage.MainActivity');

  Future<bool> isScreenOn() async {
    final power = await phone.shell('dumpsys power');
    final state = RegExp(r'mWakefulness=(\w+)').firstMatch(power)?[1];
    if (state == null) throw Failure('Не се разбира дали екранът свети.');
    return state == 'Awake';
  }

  /// Изгася екрана и чака заключването със своя ПИН на телефона.
  Future<void> turnOff() async {
    await leaveApp(phone);
    await phone.shell('input keyevent KEYCODE_SLEEP');
    await waitFor(
      'заключване. Телефонът трябва да има ПИН и да се заключва веднага',
      const Duration(seconds: 60),
      () async => await phone.isLocked() ? true : null,
    );
  }

  /// Чака човек да отключи; скриптът не знае и не пита за ПИН кода.
  Future<void> waitUnlocked() async {
    if (!await phone.isLocked()) return;
    sayNow('Отключи телефона.');
    await waitFor(
      'отключване',
      const Duration(minutes: 5),
      () async => await phone.isLocked() ? null : true,
    );
  }

  // Звънене

  /// Чака звук от часа до 60 секунди след него. До малко преди часа не праща
  /// нищо на телефона, за да не го буди. Връща кога е чут звукът.
  Future<int> ringsAt(int plannedAt) async {
    final left = plannedAt - await phone.now();
    if (left <= 0) throw Failure('Часът мина, преди да започне чакането.');
    if (left > 5000) {
      await Future<void>.delayed(Duration(milliseconds: left - 5000));
    }
    await _reachable();
    if (await phone.now() < plannedAt - 1000) {
      expectThat(!await phone.alarmSounds(), 'Звъни преди часа.');
    }
    final until = plannedAt + minuteMs - await phone.now();
    await waitFor(
      'звук до 60 секунди след часа',
      Duration(milliseconds: until),
      () async => await phone.alarmSounds() ? true : null,
    );
    return phone.now();
  }

  /// След дълго мълчание връзката по Wi-Fi се връща с няколко секунди.
  Future<void> _reachable() =>
      waitFor('връзка с телефона', const Duration(seconds: 60), () async {
        try {
          await phone.now();
          return true;
        } on Failure {
          return null;
        }
      });

  Future<void> quiet() => waitFor(
    'тишина',
    const Duration(seconds: 5),
    () async => await phone.alarmSounds() ? null : true,
  );

  /// Кога звукът е вървял до [moment]: начало и край на всяко звънене.
  Future<List<RingSpan>> listenUntil(int moment) async {
    final samples = <(int, bool)>[];
    while (true) {
      final now = await phone.now();
      if (now >= moment) return ringSpans(samples);
      samples.add((now, await phone.alarmSounds()));
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  // Записаното

  /// Отваря листа на всеки прием от екран 1 и връща записите му по име.
  Future<Map<String, List<String>>> entries(Set<String> names) async {
    await waitUnlocked();
    await open();
    await see('Днес');
    final size = RegExp(r'(\d+)x(\d+)')
        .allMatches(await phone.shell('wm size'))
        .last;
    final width = int.parse(size[1]!), height = int.parse(size[2]!);
    final found = <String, List<String>>{};
    for (var page = 0; page < 40 && found.length < names.length; page++) {
      final rows = [
        for (final node in await screen())
          if (intakeName(node.text) case final name?
              when names.contains(name) && !found.containsKey(name))
            (name, node),
      ];
      for (final (name, node) in rows) {
        await phone.tapAt(node.x, node.y);
        await see('$name, ');
        final places = <(int, int), String>{
          for (final seen in await screen())
            if (isEntry(seen.text)) (seen.x, seen.y): seen.text.trim(),
        };
        found[name] = places.values.toList();
        await tap('Назад');
        await waitFor(
          'затваряне на листа',
          const Duration(seconds: 10),
          () async {
            return Phone.find(await screen(), '$name, ') == null ? true : null;
          },
        );
      }
      if (rows.isEmpty) {
        await phone.shell(
          'input swipe ${width ~/ 2} ${height * 7 ~/ 10} '
          '${width ~/ 2} ${height * 4 ~/ 10} 600',
        );
      }
    }
    await leaveApp(phone);
    return found;
  }
}

/// Името от реда на прием на екран 1; null за ред с име или друг текст.
String? intakeName(String text) {
  final lines = text.split('\n').map((line) => line.trim()).toList();
  final isIntake = lines.any(
    (line) => line == 'Взето' || line == 'Няма отговор',
  );
  return isIntake
      ? lines.where(RegExp(r'^проба \d+$').hasMatch).firstOrNull
      : null;
}

/// Дали текстът е един запис от листа „Виж записаното“.
bool isEntry(String text) => RegExp(
  r'^(Взето в|Не е взето, записано в|Няма отговор, записано в) \d+:\d\d$',
).hasMatch(text.trim());

/// Едно звънене: кога е започнало и кога е спряло; null, ако още върви.
typedef RingSpan = ({int from, int? to});

List<RingSpan> ringSpans(List<(int, bool)> samples) {
  final spans = <RingSpan>[];
  int? from;
  for (final (at, isOn) in samples) {
    if (isOn) {
      from ??= at;
    } else if (from != null) {
      spans.add((from: from, to: at));
      from = null;
    }
  }
  if (from != null) spans.add((from: from, to: null));
  return spans;
}

/// Пропуските, когато никой не отговаря: шест опита по 2 минути през 10, а на
/// границата тишина (ПТ1.10).
List<String> attemptProblems(List<RingSpan> spans, int plannedAt) => [
  if (spans.length != limitMs ~/ attemptEveryMs)
    'Звъненията са ${spans.length}, а трябва да са '
        '${limitMs ~/ attemptEveryMs}.',
  for (final (index, span) in spans.indexed) ...[
    if ((span.from - plannedAt - index * attemptEveryMs) case final late
        when late < -1000 || late > minuteMs)
      'Звънене ${index + 1} е с разлика ${late ~/ 1000} секунди.',
    if (span.to case final to?)
      if ((to - span.from - attemptMs).abs() > 15 * 1000)
        'Звънене ${index + 1} трае ${(to - span.from) ~/ 1000} секунди.',
    if (span.to == null || span.to! > plannedAt + limitMs + 5000)
      'Звънене ${index + 1} не спря до границата.',
  ],
];

/// Каквото трябва да е записано за едно пробно име. [times] са възможните
/// часове на натискането; празно значи „няма отговор“.
typedef Expected = ({String test, String name, List<String> times});

List<String> entryProblems(
  List<Expected> expected,
  Map<String, List<String>> found,
) => [
  for (final (:test, :name, :times) in expected)
    if (found[name] case final entries?)
      if (entries.length != 1)
        '$test, $name: записите са ${entries.length}, а трябва да е един.'
      else if (times.isEmpty
          ? !entries.single.startsWith('Няма отговор')
          : !times.any((time) => entries.single == 'Взето в $time'))
        '$test, $name: записано е „${entries.single}“.'
      else
        ...const <String>[]
    else
      '$test, $name: няма запис на екран 1.',
];

/// Какво да направи човекът сега; със звук в терминала.
void sayNow(String text) => stdout.writeln('\x07\n  >>> СЕГА: $text');
