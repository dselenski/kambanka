@Tags(['u1'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/checks/libraries.dart';

Library _library(String name, Use use) =>
    (ecosystem: 'Maven', name: name, version: '1.0.0', use: use);

Policy _policy([Map<String, Object?> exception = const {}]) => Policy(
  jsonEncode({
    'licenses': ['MIT', 'BSD-3-Clause', 'Apache-2.0'],
    'testOnly': [
      {'library': 'org.jacoco:*', 'license': 'EPL-2.0'},
    ],
    'vulnerabilities': [
      if (exception.isNotEmpty)
        {
          'id': 'GHSA-1',
          'library': 'a:b',
          'version': '1.0.0',
          'reason': 'само в тестовете',
          'approvedOn': '2027-01-01',
          'until': '2027-01-31',
          ...exception,
        },
    ],
  }),
);

String _pom(String name) =>
    '<licenses><license><name>$name</name></license></licenses>';

void main() {
  group('Лицензи', () {
    test('GPL и AGPL се отказват навсякъде', () {
      for (final name in ['GNU General Public License v3', 'AGPL-3.0']) {
        for (final use in [Use.app, Use.test]) {
          expect(
            _policy().licenseProblem(
              _library('a:b', use),
              licensesOfPom(_pom(name)),
            ),
            contains('непозволен лиценз GPL'),
          );
        }
      }
      expect(licenseOf('GNU AFFERO GENERAL PUBLIC LICENSE Version 3'), 'GPL');
    });

    test('позволените се познават по текста', () {
      expect(licenseOf('Apache License\n  Version 2.0'), 'Apache-2.0');
      expect(licenseOf('Permission is hereby granted, free of\ncharge'), 'MIT');
      expect(
        licenseOf(
          'Redistribution and use in source and binary forms ... '
          'Neither the name of',
        ),
        'BSD-3-Clause',
      );
    });

    test('непознат и липсващ лиценз спират', () {
      expect(licenseOf('Всички права запазени.'), isNull);
      expect(
        _policy().licenseProblem(_library('a:b', Use.app), []),
        contains('неизвестен лиценз'),
      );
    });

    test('EPL е позволен само в тестовете', () {
      final jacoco = licensesOfPom(_pom('Eclipse Public License 2.0'));
      expect(
        _policy().licenseProblem(_library('org.jacoco:core', Use.test), jacoco),
        isNull,
      );
      expect(
        _policy().licenseProblem(_library('org.jacoco:core', Use.app), jacoco),
        contains('само за тестове'),
      );
      expect(
        _policy().licenseProblem(_library('a:b', Use.test), jacoco),
        contains('непозволен'),
      );
    });
  });

  test('Неточна версия в pubspec.yaml се отказва (NFR7.7)', () {
    const text = '''
environment:
  sdk: ^3.14.0
dependencies:
  flutter:
    sdk: flutter
  drift: 2.1.0
  path: ^1.9.0
dev_dependencies:
  lints: any
''';
    expect(checkExactVersions(text), [
      startsWith('path:'),
      startsWith('lints:'),
    ]);
    expect(
      checkExactVersions(File('pubspec.yaml').readAsStringSync()),
      isEmpty,
    );
  });

  test(
    'Заключващият файл на Gradle дели приложение, тестове и инструменти',
    () {
      final libraries = readGradleLock('''
# коментар
a:app:1.0=probeDebugRuntimeClasspath,storeReleaseRuntimeClasspath
a:test:1.1=probeDebugAndroidTestRuntimeClasspath
a:tool:1.2=androidLintTool
a:profile:1.3=storeProfileRuntimeClasspath
empty=
''');
      expect(
        [for (final library in libraries) (library.name, library.use)],
        [('a:app', Use.app), ('a:test', Use.test), ('a:tool', Use.tool)],
      );
    },
  );

  test('Библиотеките на самия Gradle се четат веднъж и са инструменти', () {
    final tools = readGradleTools(
      'WARNING: нещо друго\n'
      'KAMBANKA_TOOL a:b:1.2 settings\n'
      'KAMBANKA_TOOL a:b:1.2 :app\r\n'
      'KAMBANKA_TOOL a:b:1.1 :integration_test\n',
    );
    expect(tools.map((l) => (l.name, l.version, l.use)), [
      ('a:b', '1.2', Use.tool),
      ('a:b', '1.1', Use.tool),
    ]);
  });

  test('Списък без общите приставки на Gradle не се приема', () {
    const plugin = 'KAMBANKA_TOOL com.android.tools.build:gradle:9.3.1';
    expect(hasAllGradleTools('$plugin settings\r\n'), isTrue);
    expect(hasAllGradleTools('$plugin :integration_test\n'), isFalse);
    expect(hasAllGradleTools(''), isFalse);
  });

  test('Заключващият файл на Dart дава само библиотеките от pub.dev', () {
    final libraries = readPubspecLock('''
packages:
  drift:
    dependency: "direct main"
    source: hosted
    version: "2.1.0"
  flutter:
    dependency: "direct main"
    source: sdk
    version: "0.0.0"
''');
    expect(libraries.single.name, 'drift');
    expect(libraries.single.version, '2.1.0');
  });

  test('Библиотека извън pub.dev не минава мълчаливо', () {
    expect(
      checkSources('''
packages:
  flutter:
    dependency: "direct main"
    source: sdk
    version: "0.0.0"
  foo:
    dependency: "direct main"
    source: git
    version: "1.0.0"
  bar:
    dependency: "direct main"
    version: "1.0.0"
'''),
      [contains('foo: източникът „git“'), contains('bar: източникът „няма“')],
    );
  });

  test('Вложена версия също трябва да е точна', () {
    expect(
      checkExactVersions('''
dependencies:
  foo:
    hosted: https://pub.dev
    version: ^1.0.0
  bar:
    version: 1.2.3
'''),
      [contains('foo: версията „^1.0.0“')],
    );
  });

  group('Изключение за уязвимост', () {
    final library = _library('a:b', Use.test);

    test('важи само за своята библиотека и до крайната дата', () {
      final policy = _policy({'id': 'GHSA-1'});
      expect(policy.exceptionProblems(), isEmpty);
      expect(
        policy.isExcepted(library, 'GHSA-1', DateTime(2027, 1, 31, 20)),
        isTrue,
      );
      expect(
        policy.isExcepted(library, 'GHSA-1', DateTime(2027, 2, 2)),
        isFalse,
      );
      expect(
        policy.isExcepted(library, 'GHSA-2', DateTime(2027, 1, 2)),
        isFalse,
      );
      expect(
        policy.isExcepted(
          (ecosystem: 'Maven', name: 'a:b', version: '1.0.1', use: Use.test),
          'GHSA-1',
          DateTime(2027, 1, 2),
        ),
        isFalse,
      );
      expect(
        policy.isExcepted(
          _library('a:c', Use.test),
          'GHSA-1',
          DateTime(2027, 1, 2),
        ),
        isFalse,
      );
    });

    test('без причина, за над 30 дни или непълно се отказва', () {
      expect(_policy({'reason': ' '}).exceptionProblems(), [
        contains('без причина'),
      ]);
      expect(_policy({'until': '2027-02-01'}).exceptionProblems(), [
        contains('повече от 30 дни'),
      ]);
      expect(_policy({'approvedOn': null}).exceptionProblems(), [
        contains('Непълно'),
      ]);
    });
  });

  test('Описанието на библиотека сочи родителя си', () {
    expect(
      parentOf(
        '<parent><groupId>a</groupId><artifactId>p</artifactId>'
        '<version>3</version></parent>',
      ),
      (name: 'a:p', version: '3'),
    );
    expect(parentOf('<project/>'), isNull);
  });

  group('Временен отказ на сървъра', () {
    Future<((int, String), int)> run(List<int> statuses) async {
      var asked = 0;
      final answer = await askPatiently(
        () async => (statuses[asked++], '$asked'),
        waits: const [Duration.zero, Duration.zero],
      );
      return (answer, asked);
    }

    test('след 429 и 503 се пита пак', () async {
      expect(await run([429, 503, 200]), ((200, '3'), 3));
    });

    test('траен отказ се връща, а не се крие', () async {
      expect(await run([429, 429, 429]), ((429, '3'), 3));
    });

    test('липсващ файл не се пита втори път', () async {
      expect(await run([404]), ((404, '1'), 1));
    });
  });
}
