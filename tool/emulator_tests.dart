import 'dart:io';

import 'emulator/builds.dart';
import 'emulator/phone.dart';
import 'emulator/sdk.dart';
import 'emulator/tools_probe.dart';
import 'emulator/u1_acceptance.dart';

const _usage = '''
Употреба: dart tool/emulator_tests.dart --unit u1 --api 31|37 [настройки]

  --only П26,П27   само тези проби; „средства“ е проверка на самия скрипт,
                   „kotlin“ са тестовете на Kotlin, „dart“ е integration_test
  --reuse-builds   ползва файловете от предишното пускане
  --window         показва прозореца на емулатора
  --keep           не спира емулатора накрая
''';

/// Пуска чист емулатор, сглобява и минава през приемните проби на цялото
/// приложение. Спира само емулатора, който е пуснал.
Future<void> main(List<String> arguments) async {
  final options = _Options.parse(arguments);
  if (options == null) {
    stderr.write(_usage);
    exit(2);
  }
  final results = <(String, String?)>[];
  try {
    await _runAll(options, results);
  } on Failure catch (failure) {
    stdout.writeln('  провал: ${failure.message}');
    results.add(('подготовка', failure.message));
  }
  final failed = results.where((result) => result.$2 != null).length;
  stdout.writeln('\nAndroid API ${options.api}:');
  for (final (name, problem) in results) {
    stdout.writeln(problem == null ? '  мина      $name' : '  провал    $name');
  }
  stdout.writeln('Общо ${results.length}, провалени $failed.');
  exit(failed == 0 && results.isNotEmpty ? 0 : 1);
}

Future<void> _runAll(_Options options, List<(String, String?)> results) async {
  final sdk = Sdk.find();
  final builds = Builds(sdk);
  final tests = <(String, Future<void> Function(Phone))>[
    ('средства: скриптът вижда звук, заключване и сън', probeTools),
    ('dart: integration_test', (phone) => _integrationTest(sdk, phone)),
    ('kotlin: тестовете в androidTest, с П34', (phone) => _kotlin(sdk, phone)),
    for (final test in u1Acceptance)
      if (test.onlyApi == null || test.onlyApi == options.api)
        (
          '${test.id}: ${test.name}',
          (phone) => test.check(Stage(phone, builds)),
        ),
  ].where((test) => options.wants(test.$1.split(':').first)).toList();
  if (tests.isEmpty) throw Failure('Няма такава проба за този Android.');

  stdout.writeln('Сглобяване...');
  await builds.make(reuse: options.reuse);
  stdout.writeln('Пускане на емулатора...');
  final emulator = await Emulator.start(
    sdk,
    options.api,
    window: options.window,
  );
  try {
    await emulator.phone.install(builds.probe);
    await emulator.phone.installDriver(builds.driver);
    for (final (name, check) in tests) {
      final watch = Stopwatch()..start();
      stdout.writeln('\n$name');
      String? problem;
      try {
        await check(emulator.phone);
      } on Failure catch (failure) {
        problem = failure.message;
        if (await emulator.death() case final death?) {
          results.add((name, problem));
          stdout.writeln(
            '  провал след ${watch.elapsed.inSeconds} секунди: $problem',
          );
          throw Failure(death);
        }
        final folder = Directory(
          'build/emulator/failures/api${options.api}-${name.split(':').first}',
        );
        await emulator.phone.saveState(folder);
        problem += ' Състоянието е в ${folder.path}.';
      }
      stdout.writeln(
        problem == null
            ? '  мина за ${watch.elapsed.inSeconds} секунди'
            : '  провал след ${watch.elapsed.inSeconds} секунди: $problem',
      );
      results.add((name, problem));
    }
  } finally {
    if (!options.keep) await emulator.stop();
  }
}

Future<void> _integrationTest(Sdk sdk, Phone phone) async {
  await phone.unlock();
  await phone.uninstall(probePackage);
  await run(sdk, sdk.flutter, [
    'test', 'integration_test', '-d', phone.serial, '--flavor', 'probe', //
  ], timeout: const Duration(minutes: 15));
  await _restore(sdk, phone);
}

/// JUnit в емулатора. Оставя и покритието от JaCoCo.
Future<void> _kotlin(Sdk sdk, Phone phone) async {
  await phone.unlock();
  await phone.removePin();
  await phone.uninstall(probePackage);
  final reports = Directory('build/app/outputs/androidTest-results/connected');
  if (reports.existsSync()) reports.deleteSync(recursive: true);
  String? problem;
  try {
    await run(
      sdk,
      'sh',
      [
        'android/gradlew',
        '-p',
        'android',
        ':app:connectedProbeDebugAndroidTest',
        // Без нея Gradle търси lib/main.dart, а такъв файл няма.
        '-Ptarget=lib/main_probe.dart',
      ],
      environment: {'ANDROID_SERIAL': phone.serial},
      timeout: const Duration(minutes: 30),
    );
  } on Failure catch (failure) {
    problem = failure.message;
  }
  await _restore(sdk, phone);

  final xml = reports.existsSync()
      ? reports
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.xml'))
            .map((file) => file.readAsStringSync())
            .join()
      : '';
  var count = 0;
  final failures = <String>[];
  for (final test in RegExp(
    r'<testcase name="([^"]*)"[^>]*?(?:/>|>(.*?)</testcase>)',
    dotAll: true,
  ).allMatches(xml)) {
    count++;
    final body = test[2] ?? '';
    if (body.contains('<failure') || body.contains('<skipped')) {
      final reason = RegExp(r'<failure[^>]*>([^\n]*)').firstMatch(body)?[1];
      failures.add('${test[1]}: ${reason ?? 'пропуснат'}');
    }
  }
  if (failures.isNotEmpty) {
    throw Failure(
      '${failures.length} от $count теста:\n    ${failures.join('\n    ')}',
    );
  }
  if (problem != null) throw Failure(problem);
  if (count == 0) throw Failure('Не е пуснат нито един тест на Kotlin.');
}

/// Връща пробната версия след тестове, които слагат друга компилация.
Future<void> _restore(Sdk sdk, Phone phone) async {
  final builds = Builds(sdk);
  await phone.uninstall(probePackage);
  await phone.install(builds.probe);
  await phone.installDriver(builds.driver);
}

class _Options {
  _Options({
    required this.api,
    required this.only,
    required this.reuse,
    required this.window,
    required this.keep,
  });

  final int api;
  final Set<String> only;
  final bool reuse;
  final bool window;
  final bool keep;

  bool wants(String id) => only.isEmpty || only.contains(id);

  static _Options? parse(List<String> arguments) {
    String? unit;
    int? api;
    var only = <String>{};
    var reuse = false, window = false, keep = false;
    for (var index = 0; index < arguments.length; index++) {
      String? next() =>
          index + 1 < arguments.length ? arguments[++index] : null;
      switch (arguments[index]) {
        case '--unit':
          unit = next();
        case '--api':
          api = int.tryParse(next() ?? '');
        case '--only':
          only = {...?next()?.split(',').map((id) => id.trim())};
        case '--reuse-builds':
          reuse = true;
        case '--window':
          window = true;
        case '--keep':
          keep = true;
        default:
          return null;
      }
    }
    if (unit != 'u1' || (api != 31 && api != 37)) return null;
    return _Options(
      api: api!,
      only: only,
      reuse: reuse,
      window: window,
      keep: keep,
    );
  }
}
