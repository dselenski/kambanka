import 'dart:convert';
import 'dart:io';

import 'emulator/builds.dart';
import 'emulator/phone.dart';
import 'emulator/sdk.dart';
import 'emulator/u1_acceptance.dart';
import 'process_stops.dart';

const _usage = '''
Употреба: dart tool/emulator_checks.dart --api 31|37 --group <група> [--reuse-builds]

  acceptance  приемните проби без дългите, тестовете на Kotlin и Dart
  stops       процесът спира след всяка стъпка на събуждането и на „Взех“
  reasons     разговори от 1 и 5 минути, отнето разрешение, смяна на зоната
  load        обем и времена, копиране, чуждо приложение, изданието
  wait        истинско чакане до 10 минути след спрян процес
''';

/// Кои приемни проби пуска групата и кои свои проверки прави след тях.
typedef Group = ({
  List<String> acceptance,
  List<(String, Future<void> Function(Stage))> checks,
});

final Map<String, Group> groups = {
  'acceptance': (
    acceptance: [
      'средства', 'dart', 'kotlin', //
      'П26', 'П27', 'П28', 'П29', 'П31', 'П35',
    ],
    checks: [],
  ),
  'stops': (
    acceptance: [],
    checks: [
      for (var step = 1; step <= wakeSteps; step++)
        ('спрян процес след стъпка $step на събуждането', _wakeStop(step)),
      for (var step = 1; step <= pressSteps; step++)
        ('спрян процес след стъпка $step на „Взех“', _pressStop(step)),
    ],
  ),
  'reasons': (
    acceptance: ['П30а', 'П30б', 'П32'],
    checks: [
      ('команда при спрян процес', _commandAfterKill),
      ('смяна на зоната при спрян процес', _zoneAfterKill),
    ],
  ),
  'load': (
    acceptance: ['П33'],
    checks: [
      ('100 имена и 3000 приема: времена', _load),
      ('чужда заявка, докато звъни', _strangeIntent),
      ('изданието се отваря', _store),
      ('обратна проба на копирането', _openBackup),
    ],
  ),
  'wait': (
    acceptance: [],
    checks: [('звук от резервното събуждане', _realWait)],
  ),
};

/// Групите проби, които GitHub пуска поотделно; същото върви и на лаптопа.
///
/// Приемните проби са на `tool/emulator_tests.dart`; тук са другите проверки в
/// емулатор от `cicd-pipeline.md`. Провалена проба не се повтаря, а емулатор,
/// който не тръгва, се пуска още веднъж.
Future<void> main(List<String> arguments) async {
  final options = {
    for (var i = 0; i + 1 < arguments.length; i += 2)
      arguments[i]: arguments[i + 1],
  };
  final api = int.tryParse(options['--api'] ?? '');
  final group = groups[options['--group']];
  final isReused = arguments.contains('--reuse-builds');
  if ((api != 31 && api != 37) ||
      group == null ||
      arguments.length != (isReused ? 5 : 4)) {
    stderr.write(_usage);
    exit(2);
  }
  try {
    final sdk = Sdk.find();
    final builds = Builds(sdk);
    stdout.writeln('Сглобяване...');
    await builds.make(reuse: isReused);
    var isPassed = true;
    if (group.acceptance.isNotEmpty) {
      isPassed = await _acceptance(api!, group.acceptance);
    }
    if (group.checks.isNotEmpty) {
      isPassed = await _own(sdk, builds, api!, group.checks) && isPassed;
    }
    exit(isPassed ? 0 : 1);
  } on Failure catch (failure) {
    stderr.writeln('Провал: ${failure.message}');
    exit(1);
  }
}

Future<bool> _acceptance(int api, List<String> only) async {
  for (var attempt = 1; ; attempt++) {
    final process = await Process.start(Platform.resolvedExecutable, [
      'tool/emulator_tests.dart', '--unit', 'u1', '--api', '$api', //
      '--reuse-builds', '--only', only.join(','),
    ]);
    final output = StringBuffer();
    await Future.wait([
      for (final (from, to) in [
        (process.stdout, stdout),
        (process.stderr, stderr),
      ])
        from.transform(utf8.decoder).forEach((text) {
          output.write(text);
          to.write(text);
        }),
    ]);
    if (await process.exitCode == 0) return true;
    if (attempt == 2 || !didNotStart('$output')) return false;
    stdout.writeln('Емулаторът не тръгна; втори и последен опит.');
  }
}

/// Дали приемните проби са спрели още преди първата.
bool didNotStart(String output) =>
    output.contains('провал    подготовка') &&
    !output.contains(RegExp('  (мина за|провал след) '));

Future<bool> _own(
  Sdk sdk,
  Builds builds,
  int api,
  List<(String, Future<void> Function(Stage))> checks,
) async {
  stdout.writeln('Пускане на емулатора...');
  final emulator = await _start(sdk, api);
  final phone = emulator.phone;
  var failed = 0;
  try {
    await phone.install(builds.probe);
    await phone.installDriver(builds.driver);
    for (final (index, (name, check)) in checks.indexed) {
      final watch = Stopwatch()..start();
      stdout.writeln('\n$name');
      try {
        await check(Stage(phone, builds));
        stdout.writeln('  мина за ${watch.elapsed.inSeconds} секунди');
      } on Failure catch (failure) {
        failed++;
        if (await emulator.death() case final death?) {
          stdout.writeln('  провал: ${failure.message}\n  $death');
          break;
        }
        final folder = Directory(
          'build/emulator/failures/api$api-own-${index + 1}',
        );
        await phone.saveState(folder);
        stdout.writeln(
          '  провал след ${watch.elapsed.inSeconds} секунди: '
          '${failure.message} Състоянието е в ${folder.path}.',
        );
      }
    }
  } finally {
    await emulator.stop();
  }
  stdout.writeln('\nAPI $api: общо ${checks.length}, провалени $failed.');
  return failed == 0;
}

Future<Emulator> _start(Sdk sdk, int api) async {
  // Предишният емулатор на същата група спира малко след края на пробите.
  await waitFor(
    'край на предишния емулатор',
    const Duration(minutes: 2),
    () async {
      final devices = await run(sdk, sdk.adb, ['devices']);
      return devices.contains('emulator-${5600 + 2 * (api - 31)}\t')
          ? null
          : true;
    },
  );
  try {
    return await Emulator.start(sdk, api);
  } on Failure catch (failure) {
    stdout.writeln('${failure.message}\nВтори и последен опит.');
    return Emulator.start(sdk, api);
  }
}

/// Процесът спира сам след [step]; следващото събуждане идва до 10 минути.
/// Гледа се за кога е насрочено; истинското чакане е в групата „wait“.
Future<void> Function(Stage) _wakeStop(int step) => (stage) async {
  final phone = stage.phone;
  await stage.fresh();
  final planned = (await stage.commands.testRings(
    stopAfter: (path: 'wake', step: step),
  )).single;
  await phone.lock();
  await phone.clearLog();
  final left = planned.plannedAt - await phone.now();
  await waitForDeath(phone, Duration(milliseconds: left + 90 * 1000));
  final next = await nextAlarm(phone);
  await phone.unlock();
  final problems = wakeStopProblems(
    step: step,
    plannedAt: planned.plannedAt,
    next: next,
    traces: await stage.commands.readTestTraces(),
  );
  if (problems.isNotEmpty) throw Failure(problems.join(' '));
};

/// Процесът спира сам след [step] от „Взех“; записът пак е точно един.
Future<void> Function(Stage) _pressStop(int step) => (stage) async {
  final phone = stage.phone;
  await stage.fresh();
  final planned = (await stage.commands.testRings(
    stopAfter: (path: 'press', step: step),
  )).single;
  await phone.lock();
  await stage.rings(planned.plannedAt);
  await phone.clearLog();
  await stage.tap('Взех');
  await waitForDeath(phone, const Duration(seconds: 30));
  await stage.quiet();
  await phone.unlock();
  await stage.open();
  await stage.see('взето в ', timeout: const Duration(seconds: 40));
  final rows = (await phone.screen()).where(
    (node) => node.package == probePackage && node.text.contains('взето в '),
  );
  expectThat(
    {for (final row in rows) (row.x, row.y)}.length == 1,
    'Записът не е точно един: ${Phone.describe(rows.toList())}',
  );
};

/// Причината `testCommand`: няма отворен екран и процес, нищо не чака.
Future<void> _commandAfterKill(Stage stage) async {
  await stage.fresh();
  await stage.commands.testRings(firstAfterMinutes: 120);
  await stage.phone.home();
  await killInBackground(stage.phone);
  await stage.phone.clearLog();
  // Отговорът идва само от Dart, значи Ringer го е събудил.
  await stage.commands.readTestTraces();
  _show(checkTimes(await stage.phone.log(), 'DART_WORK', 60000));
}

/// Причината `zoneChanged`: същият местен час в новата зона (BR4.10).
Future<void> _zoneAfterKill(Stage stage) async {
  final phone = stage.phone;
  await stage.fresh();
  // Дубай е 2 часа напред: прием след 2 часа би се паднал точно сега.
  final planned = (await stage.commands.testRings(firstAfterMinutes: 240))
      .single;
  final time = await stage.localTime(planned.plannedAt);
  await phone.home();
  await killInBackground(phone);
  await phone.setZone('Asia/Dubai');
  await waitFor(
    'събуждане в $time по новата зона',
    const Duration(seconds: 90),
    () async {
      final next = await nextAlarm(phone);
      return next != null &&
              next != planned.plannedAt &&
              await stage.localTime(next) == time
          ? true
          : null;
    },
  );
}

/// Границите важат и със 100 пробни имена и 30 дни напред (NFR4.1).
Future<void> _load(Stage stage) async {
  final phone = stage.phone;
  await stage.fresh();
  // Иначе при този обем най-старите редове се губят, преди да се прочетат.
  await phone.adb(['logcat', '-G', '16M']);
  final planned = await stage.commands.testRings(
    count: 100,
    everyMinutes: 5,
    firstAfterMinutes: 3,
  );
  await phone.lock();
  await stage.rings(planned.first.plannedAt);
  await stage.tap('Взех');
  await stage.quiet();
  // Dart обработва натискането с новата карта от 3000 приема.
  await waitFor('работата на Dart', const Duration(seconds: 90), () async {
    return measured(await phone.log(), 'DART_WORK').isEmpty ? null : true;
  });
  await phone.unlock();
  await phone.home();
  await killInBackground(phone);
  await stage.open();
  await stage.see('проба 1');
  final log = await phone.log();
  // Всички граници се гледат, за да се види всяка надхвърлена наведнъж.
  final problems = <String>[];
  for (final (name, limit) in const [
    ('MAP_READ', 2000),
    ('PRESS_SAVED', 2000),
    ('DART_WORK', 60000),
    ('FIRST_SCREEN', 3000),
  ]) {
    try {
      _show(checkTimes(log, name, limit));
    } on Failure catch (failure) {
      problems.add(failure.message);
    }
  }
  if (problems.isNotEmpty) throw Failure(problems.join(' '));
}

/// Изданието тръгва и стига до първия си екран.
Future<void> _store(Stage stage) async {
  final phone = stage.phone;
  await stage.fresh();
  await phone.install(stage.builds.store);
  try {
    await stage.open(storePackage);
    await phone.see('Започни', package: storePackage);
  } finally {
    await phone.uninstall(storePackage);
  }
}

/// П33 доказва, че името не се връща от копие. Тук копирането е нарочно
/// позволено и името трябва да се върне: иначе П33 не доказва нищо.
Future<void> _openBackup(Stage stage) async {
  const transport = 'com.android.localtransport/.LocalTransport';
  final phone = stage.phone;
  final sdk = stage.builds.sdk;
  await run(sdk, sdk.flutter, [
    'build', 'apk', '--debug', '--flavor', 'probe', //
    '-t', 'lib/main_probe.dart', '--target-platform', 'android-x64', //
    '--build-number', '1000', '--build-name', '0.0.1000', //
    '-Pkambanka.emulatorSigning=true', '-Pkambanka.openBackup=true',
  ], timeout: const Duration(minutes: 15));
  final apk = File('build/app/outputs/flutter-apk/app-probe-debug.apk')
      .copySync('${sdk.work.path}/apk/probe-open-backup.apk')
      .path;

  await phone.uninstall(probePackage);
  await stage.fresh(apk: apk);
  try {
    await stage.commands.testRings(
      count: 100,
      everyMinutes: 5,
      firstAfterMinutes: 60,
    );
    // Само тази компилация дава да се прочете размерът на картата (NFR4.4).
    final size = await phone.shell(
      'run-as $probePackage '
      'wc -c /data/user_de/0/$probePackage/files/ringer/ring-map.json',
    );
    _show('Картата с 3000 приема е ${size.trim().split(' ').first} байта.');
    await stage.open();
    await stage.see('проба 1');
    await phone.home();
    await phone.shell('bmgr enable true');
    await phone.shell('bmgr transport $transport');
    await phone.shell('bmgr backupnow $probePackage');
    await phone.uninstall(probePackage);
    await phone.install(apk);
    await phone.shell('bmgr restore 1 $probePackage', allowFailure: true);
    // Връщането на копие изчиства приложението, а с него и разрешенията.
    await stage.allow(probePackage);
    await stage.open();
    await stage.see('проба 1');
  } finally {
    await phone.uninstall(probePackage);
  }
}

/// Процесът спира, преди да тръгне звукът. Резервното събуждане звъни само,
/// до 10 минути по-късно (NFR2.3).
Future<void> _realWait(Stage stage) async {
  final phone = stage.phone;
  await stage.fresh();
  final planned = (await stage.commands.testRings(
    stopAfter: (path: 'wake', step: 3),
  )).single;
  await phone.lock();
  await phone.clearLog();
  final left = planned.plannedAt - await phone.now();
  await waitForDeath(phone, Duration(milliseconds: left + 90 * 1000));
  expectThat(!await phone.alarmSounds(), 'Звукът е тръгнал преди спирането.');
  final latest = planned.plannedAt + latestNextMs - await phone.now();
  await waitFor(
    'звук от резервното събуждане',
    Duration(milliseconds: latest),
    () async => await phone.alarmSounds() ? true : null,
  );
  final late = (await phone.now() - planned.plannedAt) ~/ 1000;
  _show('Звънна $late секунди след часа.');
}

/// Главният екран е отворен за всички приложения. Непозната стойност за Flutter
/// не бива да спре процеса и звука, нито при ново, нито при отворен екран.
Future<void> _strangeIntent(Stage stage) async {
  final phone = stage.phone;
  await stage.fresh();
  final plannedAt = await stage.enter('Измислин');
  await phone.lock();
  await stage.rings(plannedAt);
  Future<String> process() async =>
      (await phone.shell('pidof $probePackage; true')).trim();
  final before = await process();
  for (final flags in ['0x10008000', '0x10000000']) {
    await phone.shell(
      'am start -f $flags -n $probePackage/$storePackage.MainActivity '
      '--es background_mode x --es route /x --es cached_engine_id x '
      '--ez destroy_engine_with_activity true',
    );
    await Future<void>.delayed(const Duration(seconds: 4));
    expectThat(await process() == before, 'Процесът спря от чужда заявка.');
    expectThat(await phone.alarmSounds(), 'Звукът спря от чужда заявка.');
  }
}

void _show(String text) => stdout.writeln('  $text');
