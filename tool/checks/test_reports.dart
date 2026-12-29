import 'dart:convert';

import 'files.dart';

/// Какво пише в един отчет: брой тестове и пропуски.
typedef TestReport = ({int count, List<String> problems});

/// Отчетът на `flutter test --file-reporter json:<файл>`.
TestReport readFlutterReport(String name, String text) {
  final titles = <int, String>{};
  final reasons = <int, String?>{};
  final problems = <String>[];
  var count = 0;
  var isDone = false;
  for (final line in const LineSplitter().convert(text)) {
    if (!line.startsWith('{')) continue;
    final event = jsonDecode(line) as Map<String, dynamic>;
    switch (event['type']) {
      case 'testStart':
        final test = event['test'] as Map<String, dynamic>;
        final id = test['id'] as int;
        titles[id] = test['name'] as String;
        reasons[id] = (test['metadata'] as Map)['skipReason'] as String?;
      case 'testDone' when event['hidden'] != true:
        final id = event['testID'] as int;
        count++;
        if (event['skipped'] == true) {
          if (reasons[id]?.trim().isEmpty ?? true) {
            problems.add('$name: „${titles[id]}“ е пропуснат без причина.');
          }
        } else if (event['result'] != 'success') {
          problems.add('$name: „${titles[id]}“ се провали.');
        }
      case 'done':
        isDone = event['success'] == true;
    }
  }
  if (count == 0) problems.add('$name: няма нито един тест.');
  if (!isDone && problems.isEmpty) problems.add('$name: отчетът е недовършен.');
  return (count: count, problems: problems);
}

/// Отчет на JUnit. Причината за пропуск я няма в него; затова всяко `@Ignore`
/// се гледа и в кода, с [checkIgnored].
TestReport readJUnitReport(String name, String xml) {
  final problems = <String>[];
  var count = 0;
  for (final test in RegExp(
    r'<testcase name="([^"]*)"[^>]*?(?:/>|>(.*?)</testcase>)',
    dotAll: true,
  ).allMatches(xml)) {
    count++;
    final body = test[2] ?? '';
    if (body.contains('<failure') || body.contains('<error')) {
      problems.add('$name: „${test[1]}“ се провали.');
    }
  }
  return (count: count, problems: problems);
}

final _kotlinSkip = RegExp(
  r'@Ignore(?!\s*\(\s*"[^"\s][^"]*"\s*\))|\bassumeTrue\((?!\s*")',
);
final _dartSkip = RegExp(r'''\bskip:(?!\s*(null|false|['"][^'"\s]))''');

/// Пропуснат тест без причина в самия код.
List<String> checkIgnored(Iterable<RepoFile> files) => [
  for (final (:path, :text) in files)
    if (RegExp(r'^(test|integration_test)/.*\.dart$').hasMatch(path) ||
        RegExp('^android/app/src/[^/]*[tT]est[^/]*/.*\\.kt\$').hasMatch(path))
      for (final match
          in (path.endsWith('.kt') ? _kotlinSkip : _dartSkip).allMatches(text))
        '$path:${lineAt(text, match.start)}: пропуснат тест без причина.',
];
