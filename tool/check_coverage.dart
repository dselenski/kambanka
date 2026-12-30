import 'dart:io';

import 'checks/coverage.dart';
import 'checks/files.dart';

const _usage = '''
Употреба:
  dart tool/check_coverage.dart --unit u1
      след flutter test --coverage: границата от 95% за графика от част 1 и
      „Какво звъни“;
      отчета за Kotlin го прави самият скрипт през Gradle
  dart tool/check_coverage.dart --unit u2
      след flutter test --coverage: границата от 95% за целия пакет с графика
  dart tool/check_coverage.dart --total <lcov.info> <отчет.xml>...
      95% за целия пакет и „Какво звъни“ и 80% за целия код, Dart и Kotlin
      заедно, от готови отчети: от тестовете на компютъра и от двата емулатора
''';
const _lcov = 'coverage/lcov.info';
const _jacoco = 'build/app/reports/coverage/test/probe/debug/report.xml';

final _schedule = strictLimits.first;

/// Покритието на тестовете (NFR14.1). Под границата е провал.
Future<void> main(List<String> arguments) async {
  switch (arguments) {
    case ['--unit', 'u1']:
      await _reportKotlin();
      exitCode = _check(
        _lcov,
        [_jacoco],
        limits: firstRingLimits,
        mustBeLoaded: firstRingLimits.first.includes,
      );
    case ['--unit', 'u2']:
      exitCode = _check(
        _lcov,
        const [],
        limits: [_schedule],
        mustBeLoaded: _schedule.includes,
      );
    case ['--total', final lcov, final first, ...final others]:
      exitCode = _check(
        lcov,
        [first, ...others],
        limits: [...strictLimits, totalLimit],
        mustBeLoaded: totalLimit.includes,
      );
    default:
      stderr.write(_usage);
      exitCode = 2;
  }
}

Future<void> _reportKotlin() async {
  final gradle = await Process.start('sh', [
    'android/gradlew',
    '-p',
    'android',
    '-q',
    ':app:createProbeDebugUnitTestCoverageReport',
  ], mode: ProcessStartMode.inheritStdio);
  if (await gradle.exitCode != 0) {
    stderr.writeln('Отчетът за Kotlin не стана.');
    exit(1);
  }
}

/// Файловете от [mustBeLoaded], които ги няма в отчета, се броят за
/// неизпълнени.
int _check(
  String lcov,
  List<String> jacoco, {
  required List<Limit> limits,
  bool Function(String file)? mustBeLoaded,
}) {
  final missing = [lcov, ...jacoco].where((path) => !File(path).existsSync());
  if (missing.isNotEmpty) {
    stderr.writeln('Липсва отчет: ${missing.join(', ')}.');
    return 1;
  }
  final dart = readLcov(File(lcov).readAsStringSync());
  final coverage = merge([
    dart,
    for (final path in jacoco) readJacoco(File(path).readAsStringSync()),
    if (mustBeLoaded != null) _notLoaded(dart, mustBeLoaded),
  ]);
  final results = [for (final limit in limits) limit.check(coverage)];
  for (final (:row, :isMet) in results) {
    if (isMet) stdout.writeln(row);
  }
  return report('Покритие: наред.', [
    for (final (:row, :isMet) in results)
      if (!isMet) row,
  ]);
}

/// Нашите файлове на Dart, които не са в отчета.
Coverage _notLoaded(Coverage dart, bool Function(String file) includes) => {
  for (final (:path, :text) in readTexts(
    repoPaths().where(
      (path) =>
          RegExp(r'^(lib|packages/\w+/lib)/.*\.dart$').hasMatch(path) &&
          !path.startsWith('lib/l10n/app_localizations') &&
          includes(path),
    ),
  ))
    if (!dart.containsKey(path)) path: notLoaded(text),
};
