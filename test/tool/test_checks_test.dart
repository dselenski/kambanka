@Tags(['u1'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_phone_tests.dart';
import '../../tool/checks/coverage.dart';
import '../../tool/checks/probe_version.dart';
import '../../tool/checks/test_reports.dart';
import '../../tool/ci_gate.dart';
import '../../tool/emulator/sdk.dart';
import '../../tool/install_probe.dart';
import '../../tool/phone_connection.dart';

String _report({String? reason, bool isSkipped = false, String? result}) => [
  {
    'type': 'testStart',
    'test': {
      'id': 1,
      'name': 'Звъни',
      'metadata': {'skip': isSkipped, 'skipReason': reason},
    },
  },
  {
    'type': 'testDone',
    'testID': 1,
    'hidden': false,
    'skipped': isSkipped,
    'result': result ?? 'success',
  },
  {'type': 'done', 'success': result == null},
].map(jsonEncode).join('\n');

const _plan = '''
| Проба | Част | Кога | Какво |
|---|---|---|---|
| ПТ1.1 | U1 | част | Звъни. |
| ПТ1.2 | U1 | издание | Звъни пак. |
| ПТ2.1 | U2 | част | Друго. |
''';

String _results(List<String> rows) => [
  '| № | Кога | Резултат | Дата | Версия | Бележка |',
  '|---|---|---|---|---|---|',
  ...rows,
].join('\n');

List<String> _phone(List<String> rows, {String? moment}) => checkPhoneTests(
  plan: _plan,
  rows: readResults(_results(rows)),
  unit: 'u1',
  moment: moment,
);

void main() {
  group('Покритие (NFR14.1)', () {
    test('под границата е провал, на границата минава', () {
      Coverage lines(int hit) => {
        'packages/schedule/lib/a.dart': {
          for (var i = 0; i < 100; i++) i: i < hit,
        },
      };
      expect(strictLimits.first.check(lines(94)).isMet, isFalse);
      expect(strictLimits.first.check(lines(95)).isMet, isTrue);
      expect(totalLimit.check(lines(79)).isMet, isFalse);
      expect(totalLimit.check({}).isMet, isFalse, reason: 'празен отчет');
    });

    test('логиката от част 2 се брои към целия график, не към част 1', () {
      const report = {
        'packages/schedule/lib/src/daily_schedule.dart': {1: true},
        'packages/schedule/lib/src/rules/engine.dart': {1: false},
      };
      expect(firstRingLimits.first.check(report).isMet, isTrue);
      expect(strictLimits.first.check(report).isMet, isFalse);
    });

    test('ред, изпълнен в един от отчетите, се брои веднъж', () {
      final computer = readLcov(
        'SF:lib${r'\'}a.dart\nDA:1,1\nDA:2,0\nend_of_record\n'
        'SF:lib/l10n/app_localizations.dart\nDA:1,0\n',
      );
      expect(computer, {
        'lib/a.dart': {1: true, 2: false},
      });
      final phone = readJacoco(
        '<package name="a/b"><sourcefile name="C.kt">'
        '<line nr="3" mi="0" ci="2" mb="0" cb="0"/>'
        '<line nr="4" mi="1" ci="0" mb="0" cb="0"/>'
        '</sourcefile></package>',
      );
      expect(phone, {
        'a/b/C.kt': {3: true, 4: false},
      });
      expect(
        merge([
          phone,
          {
            'a/b/C.kt': {3: false, 4: true},
          },
        ]),
        {
          'a/b/C.kt': {3: true, 4: true},
        },
      );
    });

    test('незареден файл се брои за неизпълнен', () {
      expect(notLoaded("import 'a.dart';\n\nint a() {\n  return 1;\n}\n"), {
        3: false,
        4: false,
      });
    });
  });

  group('Пропуснати тестове', () {
    test('с причина минава, без причина и с провал не', () {
      expect(
        readFlutterReport(
          'a',
          _report(isSkipped: true, reason: 'чака'),
        ).problems,
        isEmpty,
      );
      expect(readFlutterReport('a', _report(isSkipped: true)).problems, [
        contains('пропуснат без причина'),
      ]);
      expect(
        readFlutterReport('a', _report(result: 'failure')).problems,
        contains(contains('се провали')),
      );
      expect(readFlutterReport('a', '').problems, [contains('нито един тест')]);
    });

    test('@Ignore и skip без причина се намират в кода', () {
      List<String> check(String path, String text) =>
          checkIgnored([(path: path, text: text)]);
      const kotlin = 'android/app/src/androidTest/kotlin/A.kt';
      expect(check(kotlin, '@Ignore\nfun a() {}'), hasLength(1));
      expect(check(kotlin, '@Ignore("чака")\nfun a() {}'), isEmpty);
      expect(
        check('test/a_test.dart', "test('a', () {}, sk${'ip'}: true);"),
        hasLength(1),
      );
      expect(
        check('test/a_test.dart', "test('a', () {}, skip: 'чака');"),
        isEmpty,
      );
    });

    test('провал в отчет на JUnit се намира', () {
      final report = readJUnitReport(
        'a',
        '<testcase name="минава"/><testcase name="пада"><failure/></testcase>',
      );
      expect(report.count, 2);
      expect(report.problems, ['a: „пада“ се провали.']);
    });
  });

  group('Проби на телефона (NFR14.3)', () {
    test('всички редове, още непускани, минават; липсващ ред не', () {
      expect(
        _phone([
          '| ПТ1.1 | част | не е пускана | | | |',
          '| ПТ1.2 | издание | не е пускана | | | |',
        ]),
        isEmpty,
      );
      expect(_phone(['| ПТ1.1 | част | не е пускана | | | |']), [
        startsWith('ПТ1.2: няма ред'),
      ]);
    });

    test('за своя момент пробата трябва да е минала', () {
      final rows = [
        '| ПТ1.1 | част | не е пускана | | | |',
        '| ПТ1.2 | издание | не е пускана | | | |',
      ];
      expect(_phone(rows, moment: 'част'), [startsWith('ПТ1.1:')]);
      rows[0] =
          '| ПТ1.1 | част | мина | 15.01.2027 | v2027.01.15.1, 0a1b2c3 | |';
      expect(_phone(rows, moment: 'част'), isEmpty);
    });

    test('резултат без дата или от незаписани промени се отказва', () {
      const other = '| ПТ1.2 | издание | не е пускана | | | |';
      for (final row in [
        '| ПТ1.1 | част | мина | | v2027.01.15.1, 0a1b2c3 | |',
        '| ПТ1.1 | част | мина | 15.01.2027 | v2027.01.15.1, 0a1b2c3-dirty | |',
        '| ПТ1.1 | издание | не е пускана | | | |',
      ]) {
        expect(_phone([row, other]), [startsWith('ПТ1.1:')], reason: row);
      }
    });
  });

  group('Версия за телефона', () {
    final today = DateTime(2027, 1, 15);

    test('първата за деня е 1, следващата е с едно повече', () {
      final first = ProbeVersion.next(today, [27011403]);
      expect((first.name, first.code), ('v2027.01.15.1', 27011501));
      expect(
        ProbeVersion.next(today, [27011501, 27011502]).name,
        'v2027.01.15.3',
      );
      expect(ProbeVersion.next(today, []).number, 1);
    });

    test('по-късна версия на телефона е грешка, не изтрити данни', () {
      expect(() => ProbeVersion.next(today, [27011601]), throwsStateError);
      expect(() => ProbeVersion.next(today, [27011599]), throwsArgumentError);
    });

    test('пазят се последните три файла', () {
      expect(outdated([27011501, 27011402, 27011503, 27011502, 27010101]), [
        27011402,
        27010101,
      ]);
      expect(outdated([1, 2]), isEmpty);
    });
  });

  group('Слагане на телефона', () {
    test('несъвместими и непознати настройки се отказват', () {
      for (final wrong in [
        ['--build-only', '--fresh'],
        ['--number', '100'],
        ['--file'],
        ['--друго', '1'],
      ]) {
        expect(InstallOptions.parse(wrong), isNull, reason: '$wrong');
      }
      expect(
        InstallOptions.parse(['--build-only', '--number', '0'])!.number,
        0,
      );
    });

    test('емулатор, два телефона и неразрешена връзка не минават', () {
      String choose(List<String> devices, {String? wanted, bool any = false}) =>
          chooseSerial(
            'List of devices attached\n${devices.join('\n')}\n',
            wanted,
            allowEmulator: any,
          );
      expect(choose(['emulator-5554\tdevice', 'A1\tdevice']), 'A1');
      expect(choose(['A1\tdevice', 'B2\tdevice'], wanted: 'B2'), 'B2');
      expect(choose(['emulator-5554\tdevice'], any: true), 'emulator-5554');
      for (final devices in [
        ['emulator-5554\tdevice'],
        ['A1\tdevice', 'B2\tdevice'],
        ['A1\tunauthorized'],
      ]) {
        expect(
          () => choose(devices),
          throwsA(isA<Failure>()),
          reason: '$devices',
        );
      }
    });
  });

  group('Общият резултат в GitHub', () {
    Map<String, dynamic> needs({
      String code = 'true',
      String quick = 'success',
      String build = 'success',
    }) => {
      'changes': {
        'result': 'success',
        'outputs': {'code': code},
      },
      'quick': {'result': quick},
      'build': {'result': build},
    };

    test('пропусната работа минава само когато няма код', () {
      expect(gateProblems(needs()), isEmpty);
      expect(gateProblems(needs(build: 'skipped')), ['build: skipped.']);
      expect(gateProblems(needs(code: 'false', build: 'skipped')), isEmpty);
      expect(
        gateProblems(needs(code: 'false', quick: 'skipped')),
        hasLength(1),
      );
      expect(gateProblems(needs(build: 'cancelled')), hasLength(1));
      expect(gateProblems({}), isNotEmpty);
    });

    test('само чист документ не е код', () {
      expect(isCodeChange(['docs/vision.md', 'README.md']), isFalse);
      for (final path in [
        'docs/phone-tests.md',
        'contracts/README.md',
        'pubspec.lock',
        '.github/workflows/checks.yml',
      ]) {
        expect(isCodeChange(['README.md', path]), isTrue, reason: path);
      }
      expect(isCodeChange([]), isTrue);
    });
  });

  test('Сменен приемен файл спира', () {
    // Списъкът се чете от работната папка, затова скриптът се пуска в празна.
    final folder = Directory('build').createTempSync('acceptance');
    addTearDown(() => folder.deleteSync(recursive: true));
    final script = File('tool/check_acceptance.dart').absolute.path;
    final contract = File('${folder.path}/contracts/a.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{}\n');
    ProcessResult check([List<String> options = const []]) => Process.runSync(
      _dart(),
      [script, ...options],
      workingDirectory: folder.path,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    expect(check(['--approve']).exitCode, 0);
    expect(check().exitCode, 0);
    contract.writeAsStringSync('{"a": 1}\n');
    final answer = check();
    expect(answer.exitCode, 1);
    expect(answer.stderr, contains('Сменен: contracts/a.json'));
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
