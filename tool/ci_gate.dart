import 'dart:convert';
import 'dart:io';

/// Решенията в GitHub Actions, които не бива да зависят от реда в YAML:
///
///     dart tool/ci_gate.dart changes   има ли код в последната промяна
///     dart tool/ci_gate.dart result    минали ли са всички работи
///     dart tool/ci_gate.dart zone 9    машината е с 9 часа пред UTC
///
/// `changes` пише `code=true|false` в `GITHUB_OUTPUT`. `result` чете работите
/// от `NEEDS`, както ги дава `toJSON(needs)`.
void main(List<String> arguments) {
  switch (arguments) {
    case ['changes']:
      final diff = Process.runSync('git', [
        '-c', 'core.quotepath=false', //
        'diff', '--name-only', '--no-renames', 'HEAD^1', 'HEAD',
      ], stdoutEncoding: utf8);
      // Без предишен запис за сравнение се проверява всичко.
      final hasCode =
          diff.exitCode != 0 ||
          isCodeChange(const LineSplitter().convert(diff.stdout as String));
      final output = Platform.environment['GITHUB_OUTPUT'];
      if (output == null) throw StateError('Липсва GITHUB_OUTPUT.');
      File(output).writeAsStringSync('code=$hasCode\n', mode: FileMode.append);
      stdout.writeln(hasCode ? 'Има код.' : 'Само документи.');
    case ['result']:
      final needs = jsonDecode(
        Platform.environment['NEEDS'] ?? '{}',
      ) as Map<String, dynamic>;
      final problems = gateProblems(needs);
      problems.forEach(stderr.writeln);
      if (problems.isEmpty) stdout.writeln('Всички проверки минаха.');
      exitCode = problems.isEmpty ? 0 : 1;
    case ['zone', final hours]:
      final problem = zoneProblem(
        int.parse(hours),
        DateTime.now().timeZoneOffset,
      );
      if (problem != null) stderr.writeln(problem);
      exitCode = problem == null ? 0 : 1;
    default:
      stderr.writeln(
        'Употреба: dart tool/ci_gate.dart changes|result|zone <часове>',
      );
      exitCode = 2;
  }
}

/// Непознато име в `TZ` не е грешка за системата: тя мълчаливо остава в UTC.
String? zoneProblem(int hours, Duration offset) =>
    offset == Duration(hours: hours)
    ? null
    : 'Машината е на ${offset.inMinutes} минути от UTC, '
          'а трябва да е на $hours часа.';

/// Документи, по които има проверки: списъкът с пробите на телефона и 26-те
/// случая на графика.
const _codeDocuments = {'docs/phone-tests.md', 'docs/schedule-cases.md'};

/// Папки, в които и документът се брои за код.
const _codeFolders = [
  'contracts/', 'tool/', '.github/', 'lib/', 'packages/', 'android/', //
  'ios/', 'test/', 'integration_test/',
];

/// Дали промяната иска тежките работи. Празен списък е неяснота, не документ.
bool isCodeChange(List<String> paths) =>
    paths.isEmpty ||
    paths.any(
      (path) =>
          _codeDocuments.contains(path) ||
          _codeFolders.any(path.startsWith) ||
          !RegExp(
            r'\.(md|html|png|jpg|jpeg|svg|webp|gif)$',
            caseSensitive: false,
          ).hasMatch(path),
    );

/// Работите, които вървят винаги; другите се пропускат само без код.
const _always = {'changes', 'quick'};

/// Кои работи не са минали. Пропуснатата без право също е провал.
List<String> gateProblems(Map<String, dynamic> needs) {
  final changes = needs['changes'] as Map<String, dynamic>?;
  final code = (changes?['outputs'] as Map?)?['code'];
  return [
    if (code != 'true' && code != 'false') 'Не се знае има ли код в промяната.',
    for (final name in _always)
      if (!needs.containsKey(name)) '$name: липсва.',
    for (final MapEntry(key: name, :value) in needs.entries)
      if ((value as Map)['result'] case final result
          when result != 'success' &&
              !(result == 'skipped' &&
                  code == 'false' &&
                  !_always.contains(name)))
        '$name: $result.',
  ];
}
