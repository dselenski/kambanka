@Tags(['u1'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/ci_gate.dart';

/// Пробен тест за `flutter_test` и за етикета `u1`; тестовете за частта с
/// графика носят и `u2`.
void main() {
  test('Flutter е точно от версията в .flutter-version', () {
    final wanted = File('.flutter-version').readAsStringSync().trim();
    final sdk = Directory(File(Platform.resolvedExecutable).parent.path).uri
        .resolve('../../../../../')
        .toFilePath();
    final version = File('${sdk}bin/cache/flutter.version.json');
    expect(version.existsSync(), isTrue, reason: 'Flutter не е намерен.');
    expect(version.readAsStringSync(), contains('"$wanted"'));
  });

  test('26-те случая са код, а другите документи не', () {
    expect(isCodeChange(['docs/schedule-cases.md']), isTrue);
    expect(isCodeChange(['README.md', 'docs/schedule-cases.md']), isTrue);
    expect(isCodeChange(['docs/vision.md', 'docs/other-cases.md']), isFalse);
  }, tags: 'u2');

  test('друга зона на машината спира проверката при Токио', () {
    expect(zoneProblem(9, const Duration(hours: 9)), isNull);
    expect(zoneProblem(9, Duration.zero), contains('0 минути'));
  }, tags: 'u2');

  group('Покритие с --unit u2', () {
    late Directory folder;

    /// Отчет, в който [hit] от 100 реда на графика са изпълнени.
    void writeReport(int hit) => File('${folder.path}/coverage/lcov.info')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        [
          'SF:packages/schedule/lib/src/a.dart',
          for (var line = 1; line <= 100; line++)
            'DA:$line,${line <= hit ? 1 : 0}',
          'end_of_record',
          // Другият код не влиза в границата на графика.
          'SF:lib/other.dart',
          'DA:1,0',
          'end_of_record\n',
        ].join('\n'),
      );

    void writeCode(String path) => File('${folder.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync('int sum(int a) {\n  return a;\n}\n' * 5);

    ProcessResult check() => Process.runSync(
      _dart(),
      [File('tool/check_coverage.dart').absolute.path, '--unit', 'u2'],
      workingDirectory: folder.path,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );

    setUp(() {
      // Скриптът чете от работната папка и пита Git кои са файловете.
      folder = Directory('build').createTempSync('coverage-u2');
      Process.runSync('git', ['init', '-q'], workingDirectory: folder.path);
      writeCode('packages/schedule/lib/src/a.dart');
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('иска 95% само от графика и не иска отчет за Kotlin', () {
      writeReport(95);
      final enough = check();
      expect(enough.exitCode, 0, reason: '${enough.stderr}');
      expect(enough.stdout, contains('95 от 100'));

      writeReport(94);
      final short = check();
      expect(short.exitCode, 1);
      expect(short.stderr, contains('94 от 100'));
    }, tags: 'u2');

    test('файл на графика, който никой тест не зарежда, сваля процента', () {
      writeReport(95);
      writeCode('packages/schedule/lib/src/forgotten.dart');
      expect(check().exitCode, 1);
    }, tags: 'u2');

    test('без отчет спира', () {
      final answer = check();
      expect(answer.exitCode, 1);
      expect(answer.stderr, contains('Липсва отчет: coverage/lcov.info'));
    }, tags: 'u2');
  });
}

/// `dart` до `flutter_tester`, с който вървят тестовете.
String _dart() {
  final cache = Platform.resolvedExecutable
      .replaceAll(r'\', '/')
      .split('/artifacts/')
      .first;
  return '$cache/dart-sdk/bin/dart';
}
