@Tags(['u2'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/checks/files.dart';
import '../../tool/checks/texts.dart';

const _lib = 'packages/schedule/lib/';
const _allowed = {'dart:core', 'dart:collection', 'dart:math'};

/// Всяка папка вижда себе си и онези преди нея.
const _layers = ['model', 'time', 'rules', 'changes', 'check'];

final _directive = RegExp(
  r'^\s*(?:import|export|part)\s[^;]*;',
  multiLine: true,
);
final _quoted = RegExp('["\']([^"\']+)["\']');

/// Кодът без редовете, които са само коментар. Номерата на редовете остават.
String _codeOf(String text) =>
    text.replaceAll(RegExp(r'^[ \t]*//.*$', multiLine: true), '');

/// Какво внася файлът и на кой ред. Своите файлове са с целия си път.
Iterable<({String target, int line})> _importsOf(RepoFile file) sync* {
  final code = _codeOf(file.text);
  for (final directive in _directive.allMatches(code)) {
    for (final match in _quoted.allMatches(directive[0]!)) {
      final uri = Uri.parse(match[1]!);
      final isOwn =
          uri.scheme == 'package' && uri.pathSegments.first == 'schedule';
      yield (
        target: isOwn
            ? _lib + uri.pathSegments.skip(1).join('/')
            : uri.hasScheme
            ? '$uri'
            : Uri.parse(file.path).resolveUri(uri).path,
        line: lineAt(code, directive.start + directive[0]!.indexOf(match[0]!)),
      );
    }
  }
}

/// Само трите позволени библиотеки и файловете на пакета (NFR6.3).
List<String> _libraries(RepoFile file) => [
  for (final (:target, :line) in _importsOf(file))
    if (!_allowed.contains(target) && !target.startsWith(_lib))
      '${file.path}:$line: чужда библиотека $target',
];

final _never = RegExp(
  r'\bDateTime\s*\.\s*(?:now|timestamp|parse|tryParse|new)\b|'
  r'\bDateTime\s*\(|\bStopwatch\b|\btoLocal\b|'
  r'\bRandom\s*\.\s*(?:secure|new)\b|\bRandom\s*\(\s*\)|\bprint\b',
);
final _sinceEpoch = RegExp(r'\bfromMi(?:lli|cro)secondsSinceEpoch\b');
final _utc = RegExp(r'\bisUtc\s*:\s*true\b');

/// Часовник, зоната на машината, случайност без начало и печатане (NFR6.3).
List<String> _calls(RepoFile file) {
  final code = _codeOf(file.text);
  return [
    for (final match in _never.allMatches(code))
      '${file.path}:${lineAt(code, match.start)}: забранено ${match[0]}',
    for (final match in _sinceEpoch.allMatches(code))
      if (!_utc.hasMatch(_argumentsAt(code, match.end)))
        '${file.path}:${lineAt(code, match.start)}: '
            '${match[0]} без isUtc: true',
  ];
}

/// Аргументите на извикването, чието име свършва на [start].
String _argumentsAt(String code, int start) {
  if (!code.startsWith(RegExp(r'\s*\('), start)) return '';
  var depth = 0;
  for (var at = code.indexOf('(', start); at < code.length; at++) {
    if (code[at] == '(') depth++;
    if (code[at] == ')' && --depth == 0) return code.substring(start, at);
  }
  return '';
}

/// Папката на файла в `src/`; празно, когато стои направо там или в `lib/`.
String _layerOf(String path) {
  final parts = path.substring(_lib.length).split('/');
  return parts.length > 2 ? parts[1] : '';
}

/// Посоката: `check` вижда `changes`, те `rules`, после `time` и `model`.
/// Файловете направо в `src/` ги внасят всички, а те не внасят папки.
List<String> _directions(RepoFile file) {
  const everything = {
    '${_lib}schedule.dart',
    '${_lib}src/create_schedule.dart',
  };
  if (everything.contains(file.path)) return const [];
  final own = _layerOf(file.path);
  final rank = _layers.indexOf(own);
  if (own.isNotEmpty && rank < 0) return ['${file.path}: непозната папка'];
  return [
    for (final (:target, :line) in _importsOf(file))
      if (target.startsWith(_lib))
        if (everything.contains(target) ||
            _layerOf(target).isNotEmpty &&
                (_layers.indexOf(_layerOf(target)) > rank ||
                    !_layers.contains(_layerOf(target))))
          '${file.path}:$line: обратна посока към $target',
  ];
}

/// Библиотеките в `dependencies` на пакета (NFR7.9).
List<String> _dependencies(String pubspec) {
  final lines = pubspec.split(RegExp(r'\r?\n'));
  final start = lines.indexWhere((line) => line.startsWith('dependencies:'));
  if (start < 0) return const [];
  return [
    lines[start].substring('dependencies:'.length),
    ...lines
        .skip(start + 1)
        .takeWhile((line) => line.isEmpty || line.startsWith(RegExp(r'[\s#]'))),
  ].map((line) => line.split('#').first.trim()).where((line) {
    return line.isNotEmpty && line != '{}';
  }).toList();
}

RepoFile _file(String text, {String path = 'src/rules/wrong.dart'}) =>
    (path: '$_lib$path', text: text);

void main() {
  late final List<RepoFile> files;

  setUpAll(() {
    files = readTexts([
      for (final one in Directory(_lib).listSync(recursive: true))
        if (one is File) one.path.replaceAll(r'\', '/'),
    ]);
    // Празен списък би минал всяка проверка.
    expect(files.length, greaterThan(15));
  });

  List<String> all(List<String> Function(RepoFile) check) => [
    for (final file in files) ...check(file),
  ];

  test('пакетът внася само трите позволени библиотеки и себе си', () {
    expect(all(_libraries), isEmpty);
  });

  test('чужда библиотека се намира', () {
    for (final wrong in [
      "import 'dart:io';",
      "import 'dart:async' show Timer;",
      "export 'package:flutter/widgets.dart';",
      'import "package:other/other.dart" as other;',
      "import '../model/keys.dart'\n    if (dart.library.io) 'dart:io';",
      "import '../../../../../lib/main.dart';",
      "part 'package:other/part.dart';",
    ]) {
      expect(_libraries(_file(wrong)), hasLength(1), reason: wrong);
    }
    for (final right in [
      "import 'dart:math';",
      "import 'dart:collection' show HashMap;",
      "import '../model/keys.dart';",
      "import 'package:schedule/src/local_time.dart';",
      "// import 'dart:io';",
    ]) {
      expect(_libraries(_file(right)), isEmpty, reason: right);
    }
  });

  test('пакетът не чете часовника и зоната на машината и не печата', () {
    expect(all(_calls), isEmpty);
  });

  test('часовник, местна зона, случайност и печатане се намират', () {
    for (final wrong in [
      'final now = DateTime.now();',
      'final now = DateTime.now;',
      'final now = DateTime.timestamp();',
      'final watch = Stopwatch();',
      'final day = DateTime(2027, 1, 5);',
      'final make = DateTime.new;',
      "final day = DateTime.parse('2027-01-05');",
      "final day = DateTime.tryParse('2027-01-05');",
      'final here = moment.toLocal();',
      'final here = DateTime.fromMillisecondsSinceEpoch(ms);',
      'final here = DateTime.fromMicrosecondsSinceEpoch(us, isUtc: false);',
      'final make = DateTime.fromMillisecondsSinceEpoch;',
      'final two = [DateTime.fromMillisecondsSinceEpoch(f(1)), g(isUtc: true)];',
      'final random = Random();',
      'final random = Random.secure();',
      "void f() => print('x');",
    ]) {
      expect(_calls(_file(wrong)), hasLength(1), reason: wrong);
    }
    for (final right in [
      'final day = DateTime.utc(2027, 1, 5);',
      'final day = DateTime.fromMillisecondsSinceEpoch(\n'
          '  f(ms),\n  isUtc: true,\n);',
      'final random = Random(7);',
      '/// Не чете `DateTime.now()`.',
    ]) {
      expect(_calls(_file(right)), isEmpty, reason: right);
    }
  });

  test('папките на пакета се внасят само в едната посока', () {
    expect(all(_directions), isEmpty);
  });

  test('обратна посока се намира', () {
    for (final (path, wrong) in [
      ('src/model/a.dart', '../time/dates.dart'),
      ('src/time/a.dart', '../rules/clock_times.dart'),
      ('src/rules/a.dart', '../changes/b.dart'),
      ('src/changes/a.dart', '../check/b.dart'),
      ('src/check/a.dart', '../create_schedule.dart'),
      ('src/rules/a.dart', 'package:schedule/schedule.dart'),
      ('src/local_time.dart', 'model/value.dart'),
      ('src/check/a.dart', '../other/b.dart'),
    ]) {
      expect(
        _directions(_file("import '$wrong';", path: path)),
        hasLength(1),
        reason: '$path внася $wrong',
      );
    }
    expect(_directions(_file('', path: 'src/other/a.dart')), hasLength(1));
    for (final (path, right) in [
      ('src/check/a.dart', '../changes/b.dart'),
      ('src/time/a.dart', '../model/zones.dart'),
      ('src/model/a.dart', '../local_time.dart'),
      ('src/rules/a.dart', 'b.dart'),
      ('src/create_schedule.dart', 'check/b.dart'),
    ]) {
      expect(
        _directions(_file("import '$right';", path: path)),
        isEmpty,
        reason: '$path внася $right',
      );
    }
  });

  test('пакетът няма нито една зависимост', () {
    final pubspec = File('packages/schedule/pubspec.yaml').readAsStringSync();
    expect(_dependencies(pubspec), isEmpty);

    expect(
      _dependencies('dependencies:\n\ndev_dependencies:\n  a: 1'),
      isEmpty,
    );
    expect(_dependencies('dependencies: {}\n'), isEmpty);
    expect(_dependencies('dependencies: # няма\n'), isEmpty);
    expect(_dependencies('dependencies:\n  # бележка\n  other: ^1.0.0\n'), [
      'other: ^1.0.0',
    ]);
    expect(_dependencies('dependencies: {other: any}\n'), hasLength(1));
  });

  test('в кода няма текст за човек, освен в съобщенията на грешки', () {
    expect(checkTextInCode(files), isEmpty);

    expect(
      checkTextInCode([_file("final name = 'Лекарство 1';")]),
      hasLength(1),
    );
    expect(
      checkTextInCode([
        _file("// 'Лекарство 1'\nvoid f() => throw StateError('Няма ден.');"),
      ]),
      isEmpty,
    );
  });
}
