import 'dart:io';

/// Покритието на двете части с граница 95%: `packages/schedule/` и „Какво
/// звъни“. Пуска се след `flutter test --coverage`:
///
///     dart tool/check_coverage.dart --unit u1
///
/// Отчета за Kotlin го прави самият скрипт през Gradle. Границата от 80% за
/// целия код се проверява в Build and Test, върху пълните тестове.
const _minimum = 95.0;
const _lcov = 'coverage/lcov.info';
const _jacoco = 'build/app/reports/coverage/test/probe/debug/report.xml';

Future<void> main(List<String> arguments) async {
  if (arguments.length != 2 ||
      arguments[0] != '--unit' ||
      arguments[1] != 'u1') {
    stderr.writeln('Употреба: dart tool/check_coverage.dart --unit u1');
    exit(2);
  }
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
  var failed = false;
  for (final (name, lines) in [
    ('График (Dart)', _dart(File(_lcov))),
    ('Какво звъни (Kotlin)', _kotlin(File(_jacoco))),
  ]) {
    if (lines.total == 0) {
      stderr.writeln('$name: няма нито един ред в отчета.');
      failed = true;
      continue;
    }
    final percent = 100 * lines.hit / lines.total;
    final row =
        '$name: ${lines.hit} от ${lines.total} реда, '
        '${percent.toStringAsFixed(1)}%';
    if (percent < _minimum) {
      stderr.writeln('$row, а трябва поне $_minimum%.');
      failed = true;
    } else {
      stdout.writeln(row);
    }
  }
  if (failed) exit(1);
}

typedef _Lines = ({int hit, int total});

/// Редовете на `packages/schedule/lib/` от отчета на Flutter.
_Lines _dart(File report) {
  if (!report.existsSync()) return (hit: 0, total: 0);
  var hit = 0, total = 0;
  var ours = false;
  for (final line in report.readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      ours = line.replaceAll(r'\', '/').contains('packages/schedule/lib/');
    } else if (ours && line.startsWith('DA:')) {
      total++;
      if (int.parse(line.split(',')[1]) > 0) hit++;
    }
  }
  return (hit: hit, total: total);
}

/// Редовете на `WhatRings*.kt` от отчета на JaCoCo.
_Lines _kotlin(File report) {
  if (!report.existsSync()) return (hit: 0, total: 0);
  var hit = 0, total = 0;
  final files = RegExp(
    r'<sourcefile name="WhatRings\w*\.kt">(.*?)</sourcefile>',
    dotAll: true,
  );
  for (final file in files.allMatches(report.readAsStringSync())) {
    for (final line in RegExp(
      r'<line nr="\d+" mi="\d+" ci="(\d+)"',
    ).allMatches(file[1]!)) {
      total++;
      if (int.parse(line[1]!) > 0) hit++;
    }
  }
  return (hit: hit, total: total);
}
