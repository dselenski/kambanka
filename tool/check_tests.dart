import 'dart:io';

import 'checks/files.dart';
import 'checks/test_reports.dart';

const _usage = '''
Употреба: dart tool/check_tests.dart <отчет.json> <папка с отчети на JUnit>...

  flutter test --file-reporter json:<отчет.json> прави първия,
  Gradle прави вторите в build/app/test-results/
''';

/// Спира при провален тест и при тест, пропуснат без причина (NFR14.3).
void main(List<String> arguments) {
  if (arguments.length < 2) {
    stderr.write(_usage);
    exit(2);
  }
  final reports = [
    readFlutterReport(
      arguments.first,
      File(arguments.first).readAsStringSync(),
    ),
    for (final folder in arguments.skip(1)) _readFolder(folder),
  ];
  final count = reports.fold(0, (sum, report) => sum + report.count);
  exitCode = report(
    'Тестове: $count, без провален и без мълчаливо пропуснат.',
    [
      for (final report in reports) ...report.problems,
      ...checkIgnored(readTexts(repoPaths())),
    ],
  );
}

TestReport _readFolder(String folder) {
  final files = Directory(folder).existsSync()
      ? Directory(folder)
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.xml'))
      : const <File>[];
  final reports = [
    for (final file in files)
      readJUnitReport(file.uri.pathSegments.last, file.readAsStringSync()),
  ];
  final count = reports.fold(0, (sum, report) => sum + report.count);
  return (
    count: count,
    problems: [
      if (count == 0) '$folder: няма нито един тест.',
      for (final report in reports) ...report.problems,
    ],
  );
}
