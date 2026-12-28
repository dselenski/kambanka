import 'dart:convert';
import 'dart:io';

/// Текстов файл от репото: път с „/“ и съдържание.
typedef RepoFile = ({String path, String text});

/// Следените от Git файлове и новите, които Git не прескача.
List<String> repoPaths() {
  final answer = Process.runSync(
    'git',
    ['ls-files', '-z', '--cached', '--others', '--exclude-standard'],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (answer.exitCode != 0) {
    throw StateError('git не даде списък на файловете: ${answer.stderr}');
  }
  final paths = [
    for (final path in (answer.stdout as String).split('\x00'))
      // tool/.probe/ е на друг и не влиза в репото.
      if (path.isNotEmpty && !path.startsWith('tool/.probe/'))
        if (File(path).existsSync()) path,
  ];
  if (paths.isEmpty) throw StateError('Няма нито един файл за проверка.');
  return paths;
}

/// Текстовите файлове; двоичните се прескачат.
List<RepoFile> readTexts(Iterable<String> paths) {
  final files = <RepoFile>[];
  for (final path in paths) {
    try {
      files.add((path: path, text: utf8.decode(File(path).readAsBytesSync())));
    } on FormatException {
      continue;
    }
  }
  return files;
}

/// На кой ред е мястото [offset].
int lineAt(String text, int offset) =>
    '\n'.allMatches(text.substring(0, offset)).length + 1;

/// Показва пропуските и връща кода за изход: 0 или 1.
int report(String done, List<String> problems) {
  if (problems.isEmpty) {
    stdout.writeln(done);
    return 0;
  }
  problems.forEach(stderr.writeln);
  stderr.writeln('Пропуски: ${problems.length}');
  return 1;
}
