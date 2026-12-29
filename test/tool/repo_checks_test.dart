@Tags(['u1'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/checks/files.dart';
import '../../tool/checks/secrets.dart';
import '../../tool/checks/shared_words.dart';
import '../../tool/checks/texts.dart';
import '../../tool/checks/workflows.dart';

RepoFile _file(String path, String text) => (path: path, text: text);

/// Нарочно сглобени от части, за да не ги намери проверката в самия тест.
final _term = 'Ал${'арма'}';
final _awsKey = 'AK${'IA'}${'Z' * 16}';
final _token = 'gh${'p_'}${'a' * 36}';
final _path = 'C:${r'\Us'}${r'ers\'}mira';

const _pinned = 'actions/checkout@0123456789abcdef0123456789abcdef01234567';

String _workflow({
  String on = 'pull_request',
  String rights = 'contents: read',
  String step = '$_pinned # v1.2.3',
  String limit = '    timeout-minutes: 5\n',
  String command = 'true',
}) =>
    '''
on:
  $on:
permissions:
  $rights
jobs:
  quick:
    runs-on: ubuntu-24.04
$limit    steps:
      - uses: $step
      - run: $command
''';

List<String> _checkWorkflow(String text) =>
    checkWorkflows([_file('.github/workflows/checks.yml', text)]);

void main() {
  test('Файловете идват от git, без папката tool/.probe/', () {
    final paths = repoPaths();
    expect(paths, contains('pubspec.yaml'));
    expect(paths.where((path) => path.startsWith('tool/.probe/')), isEmpty);
    expect(paths.where((path) => path.startsWith('build/')), isEmpty);
  });

  test('Забраненият термин се намира с файл и ред', () {
    expect(checkTerm([_file('lib/a.dart', '// ред\n// $_term')]), [
      startsWith('lib/a.dart:2: '),
    ]);
    expect(checkTerm([_file('lib/a.dart', '// напомняне')]), isEmpty);
    expect(checkTerm([_file('CLAUDE.md', _term)]), isEmpty);
  });

  group('Текст в кода (NFR12.1)', () {
    test('видим текст се намира на Dart, Kotlin и в екран на Android', () {
      expect(
        checkTextInCode([
          _file('lib/a.dart', "final a = Text('Save');"),
          _file('lib/b.dart', "final b = 'Запази';"),
          _file('android/app/src/main/kotlin/A.kt', 'val a = "Запази"'),
          _file(
            'android/app/src/main/res/layout/ring.xml',
            '<Button android:text="Взех" />',
          ),
        ]),
        hasLength(4),
      );
    });

    test('ключ, коментар и съобщение на грешка не са текст за екрана', () {
      expect(
        checkTextInCode([
          _file('lib/a.dart', "// 'Запази'\nfinal a = Key('save');"),
          _file('lib/b.dart', "throw StateError('Няма запис.');"),
          _file(
            'android/app/src/main/res/layout/ring.xml',
            '<Button android:text="@string/take" />',
          ),
          _file('test/a_test.dart', "test('Запазва', () {});"),
        ]),
        isEmpty,
      );
    });
  });

  group('Думи и цветове на двата езика (BR6.7)', () {
    String read(String path) => File(path).readAsStringSync();
    List<String> check({
      String Function(String) strings = _same,
      String Function(String) dark = _same,
    }) => checkSharedWords(
      arb: read('lib/l10n/app_bg.arb'),
      strings: strings(read('android/app/src/main/res/values/strings.xml')),
      theme: read('lib/app_ui/theme.dart'),
      lightColors: read('android/app/src/main/res/values/colors.xml'),
      darkColors: dark(
        read('android/app/src/main/res/values-night/colors.xml'),
      ),
    );

    test('сегашните са еднакви', () => expect(check(), isEmpty));

    test('сменена и липсваща дума се намират', () {
      final name = RegExp('(<string name="app_name"[^>]*>)[^<]*');
      expect(
        check(
          strings: (xml) => xml.replaceFirstMapped(name, (m) => '${m[1]}Друго'),
        ),
        contains(startsWith('Различни думи: appName')),
      );
      expect(
        check(strings: (xml) => xml.replaceFirst('"retry"', '"other"')),
        contains('Липсва дума за сравнение: retry и retry.'),
      );
    });

    test('сменен цвят в тъмния вид се намира', () {
      final color = RegExp('(<color name="ring_accent">)#[0-9A-Fa-f]+');
      expect(
        check(
          dark: (xml) => xml.replaceFirstMapped(color, (m) => '${m[1]}#010203'),
        ),
        [contains('в тъмния вид: primary')],
      );
    });
  });

  group('Тайни (NFR7.8)', () {
    test('ключове, пароли и лични пътища се намират, без да се показват', () {
      final problems = checkSecrets(
        ['android/probe.jks'],
        [
          _file('a.txt', 'ред\n$_awsKey'),
          _file('b.txt', _token),
          _file('c.txt', _path),
          _file('d.txt', 'pass${'word'} = "${'q' * 16}"'),
        ],
      );
      expect(problems, [
        'android/probe.jks: файл с ключ или парола.',
        'a.txt:2: ключ за AWS.',
        'b.txt:1: ключ за GitHub.',
        'c.txt:1: път от личен компютър.',
        'd.txt:1: записана парола.',
      ]);
      expect(problems.join(), isNot(contains(_awsKey)));
    });

    test('обикновен текст и стойност от средата минават', () {
      expect(
        checkSecrets(
          ['lib/a.dart'],
          [_file('a.yml', r'token: "${{ secrets.TOKEN_FOR_THE_JOB }}"')],
        ),
        isEmpty,
      );
    });
  });

  group('Стъпки на GitHub (NFR7.8)', () {
    test('закачена стъпка с права само за четене минава', () {
      expect(_checkWorkflow(_workflow()), isEmpty);
    });

    test('без файл за GitHub е пропуск', () {
      expect(checkWorkflows([]), hasLength(1));
    });

    final wrong = {
      'стъпка по име на версия': (
        _workflow(step: 'actions/checkout@v7'),
        'не е закачена',
      ),
      'чужда стъпка': (
        _workflow(step: _pinned.replaceFirst('actions', 'someone')),
        'непозволена стъпка',
      ),
      'стъпка без версия в коментар': (
        _workflow(step: _pinned),
        'липсва версията',
      ),
      'права на чужда заявка': (
        _workflow(on: 'pull_request_target'),
        'pull_request_target',
      ),
      'право за писане': (_workflow(rights: 'contents: write'), 'липсва'),
      'работа без краен срок': (_workflow(limit: ''), 'краен срок'),
      'текст от заявка в команда': (
        _workflow(command: r'echo ${{ github.event.pull_request.title }}'),
        'текст от заявка',
      ),
      'машина без версия': (
        _workflow().replaceFirst('ubuntu-24.04', 'ubuntu-latest'),
        'машината',
      ),
    };
    for (final MapEntry(key: name, value: (text, message)) in wrong.entries) {
      test('$name се отказва', () {
        expect(_checkWorkflow(text), contains(contains(message)));
      });
    }

    test('стъпките в .github/actions/ също се гледат', () {
      expect(
        checkWorkflows([
          _file('.github/workflows/checks.yml', _workflow()),
          _file('.github/actions/setup/action.yml', '- uses: actions/cache@v6'),
        ]),
        [startsWith('.github/actions/setup/action.yml:1:')],
      );
    });
  });
}

String _same(String text) => text;
