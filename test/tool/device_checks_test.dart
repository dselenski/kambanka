@Tags(['u1'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/emulator/builds.dart';
import '../../tool/emulator/phone.dart';
import '../../tool/emulator/sdk.dart';
import '../../tool/emulator_checks.dart';
import '../../tool/phone_app.dart';
import '../../tool/phone_checks.dart';
import '../../tool/process_stops.dart';

const _nine = 1799737200000;
const _minute = 60 * 1000;

Map<String, Object?> _trace({int? actualAt = _nine + 800}) => {
  'plannedAt': _nine,
  'actualAt': actualAt,
};

List<String> _problems({
  int step = 8,
  int? next = _nine + 10 * _minute,
  List<Map<String, Object?>>? traces,
}) => wakeStopProblems(
  step: step,
  plannedAt: _nine,
  next: next,
  traces: traces ?? [_trace()],
);

void main() {
  group('Спрян процес (NFR2.3)', () {
    test('резервното събуждане до 10 минути и следата минават', () {
      expect(_problems(), isEmpty);
      expect(_problems(step: 4, traces: []), isEmpty);
    });

    test('липсващо и закъсняло събуждане и липсваща следа са провал', () {
      expect(_problems(next: null), hasLength(1));
      expect(_problems(next: _nine + 12 * _minute), hasLength(1));
      expect(_problems(step: 5, traces: []), hasLength(1));
      expect(_problems(traces: [_trace(actualAt: null)]), hasLength(1));
    });

    test('от dumpsys alarm се четат само нашите събуждания', () {
      const dump =
          '''
  RTC_WAKEUP #1: Alarm{1a2b3c type 0 origWhen 1799737800000 whenElapsed 99 $probePackage}
  RTC_WAKEUP #2: Alarm{4d5e6f type 0 origWhen 1799737200000 whenElapsed 98 $probePackage}
  RTC_WAKEUP #3: Alarm{7a8b9c type 0 origWhen 1799737100000 whenElapsed 97 com.example}
''';
      expect(alarmTimes(dump, probePackage), [1799737200000, 1799737800000]);
      expect(alarmTimes(dump, storePackage), isEmpty);
    });
  });

  test('Времената се четат от дневника; липсващо и бавно са провал', () {
    const log = '''
12-28 10:00:00.000  1000  1000 I Kambanka: PRESS_SAVED 35
12-28 10:01:00.000  1000  1000 I Kambanka: PRESS_SAVED 2001
12-28 10:01:01.000  1000  1000 I Kambanka: MAP_READ 12
''';
    expect(measured(log, 'PRESS_SAVED'), [35, 2001]);
    expect(checkTimes(log, 'MAP_READ', 2000), contains('12 ms'));
    expect(() => checkTimes(log, 'PRESS_SAVED', 2000), throwsA(isA<Failure>()));
    expect(
      () => checkTimes(log, 'FIRST_SCREEN', 3000),
      throwsA(isA<Failure>()),
    );
  });

  test('Втори опит има само когато емулаторът не е тръгнал', () {
    expect(didNotStart('  провал    подготовка\nОбщо 1, провалени 1.'), isTrue);
    expect(
      didNotStart('  провал след 40 секунди: x\n  провал    подготовка'),
      isFalse,
    );
    expect(didNotStart('  провал    П26: звъни'), isFalse);
  });

  test('Всяка приемна проба е точно в една група', () {
    final source = File('tool/emulator/u1_acceptance.dart').readAsStringSync();
    final wanted = [
      'средства', 'dart', 'kotlin', //
      for (final match in RegExp(r"Acceptance\('([^']+)'").allMatches(source))
        match[1]!,
    ];
    final grouped = [for (final group in groups.values) ...group.acceptance];
    expect(grouped, unorderedEquals(wanted));
    final workflows = [
      for (final name in ['checks', 'after-merge'])
        File('.github/workflows/$name.yml').readAsStringSync(),
    ].join();
    for (final name in groups.keys) {
      expect(workflows, contains(name), reason: 'групата $name не се пуска');
    }
  });

  test('Разходът на батерията е само на приложението', () {
    const stats = '''
  Estimated power use (mAh):
    Capacity: 5000, Computed drain: 400, actual drain: 400-450
    UID u0a123: 25.0 ( cpu=20.0 wakelock=5.0 )
    UID u0a12: 300.0
''';
    expect(batteryUse(stats, 10123), (used: 25.0, capacity: 5000.0));
    expect(batteryUse(stats, 10999), isNull);
    expect(batteryUse('', 10123), isNull);
  });

  test('Батерията се смята за 24 часа и при започната наново сметка', () {
    double perDay(double before, double after) =>
        batteryPerDay(before: before, after: after, capacity: 5000, hours: 12);
    expect(perDay(10, 35), 1);
    expect(perDay(50, 25), 1);
  });

  test('Звъненията се четат от звука; липсващо и дълго са провал', () {
    List<(int, bool)> samples(int attempts, {int seconds = 120}) => [
      for (var second = -10; second < 3780; second++)
        (
          _nine + second * 1000,
          second >= 0 && second ~/ 600 < attempts && second % 600 < seconds,
        ),
    ];
    List<String> problems(List<(int, bool)> samples) =>
        attemptProblems(ringSpans(samples), _nine);
    expect(ringSpans(samples(6)).first, (from: _nine, to: _nine + 120000));
    expect(problems(samples(6)), isEmpty);
    expect(problems(samples(5)), isNotEmpty);
    expect(problems(samples(7)), isNotEmpty);
    expect(problems(samples(6, seconds: 60)), isNotEmpty);
    expect(problems(samples(6, seconds: 600)), isNotEmpty);
    expect(problems([]), isNotEmpty);
  });

  test('Приемът се познава от екран 1, а записът от листа', () {
    expect(intakeName('9:00\nпроба 7\nвзето в 9:01\nВзето'), 'проба 7');
    expect(intakeName('9:00\nпроба 17\nНяма отговор'), 'проба 17');
    expect(intakeName('проба 7\nЩе звънне днес в 9:00.'), isNull);
    expect(intakeName('9:00\nПримерол\nВзето'), isNull);
    expect(isEntry('Взето в 9:01'), isTrue);
    expect(isEntry('Няма отговор, записано в 10:00'), isTrue);
    expect(isEntry('Взето'), isFalse);
  });

  test('Два записа, чужд час и липсващ прием са провал', () {
    const expected = <Expected>[
      (test: 'ПТ1.9', name: 'проба 1', times: ['9:01', '9:02']),
      (test: 'ПТ1.10', name: 'проба 2', times: []),
    ];
    List<String> problems(List<String> first, List<String>? second) =>
        entryProblems(expected, {'проба 1': first, 'проба 2': ?second});
    const none = ['Няма отговор, записано в 10:00'];
    expect(problems(['Взето в 9:02'], none), isEmpty);
    expect(problems(['Взето в 9:01', 'Взето в 9:01'], none), hasLength(1));
    expect(problems(['Взето в 9:03'], none), hasLength(1));
    expect(problems(['Взето в 9:01'], ['Взето в 9:01']), hasLength(1));
    expect(problems(['Взето в 9:01'], null), hasLength(1));
  });

  test('Спрял емулатор: кодът и причината от ядрото', () {
    final killed = describeDeath(-9, '''
[1.0] eth0: link up
[2.0] Out of memory: Killed process 4823 (qemu-system-x86)
''');
    expect(killed, contains('с код -9'));
    expect(killed, contains('Out of memory: Killed process 4823'));
    expect(killed, isNot(contains('eth0')));
    expect(describeDeath(-11, ''), contains('Ядрото не казва нищо'));
  });

  test('Непознато действие и непозната настройка се отказват', () {
    expect(PhoneOptions.parse([]), isNull);
    expect(PhoneOptions.parse(['run']), isNull);
    expect(PhoneOptions.parse(['auto', '--only']), isNull);
    expect(PhoneOptions.parse(['auto', '--fast']), isNull);
    final options = PhoneOptions.parse(['auto', '--only', 'ПТ1.8,ПТ1.9'])!;
    expect(options.only, {'ПТ1.8', 'ПТ1.9'});
    expect(options.isEmulatorAllowed, isFalse);
  });
}
