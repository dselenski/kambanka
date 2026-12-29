import 'dart:convert';
import 'dart:io';

/// Спира, когато одобрен приемен тест или файл от `contracts/` е сменен.
///
///     dart tool/check_acceptance.dart            сравнява
///     dart tool/check_acceptance.dart --approve  записва списъка наново
///
/// `--approve` се пуска само след решение на архитекта. Отпечатъкът е този на
/// `git hash-object` и е еднакъв на Windows и Linux, защото редовете се четат с
/// LF.
const approved = 'contracts/approved.txt';

const _folders = [
  'contracts',
  'test/acceptance',
  'tool/emulator',
  'android/stranger/src',
  'android/driver/src',
];
const _files = ['tool/emulator_tests.dart', 'tool/check_acceptance.dart'];

/// В android/app/ приемните тестове са във всяка папка „acceptance“.
const _android = 'android/app/src';

Future<void> main(List<String> arguments) async {
  final now = await _fingerprints();
  final list = File(approved);
  if (arguments.contains('--approve')) {
    list.writeAsStringSync(
      now.entries.map((entry) => '${entry.value}  ${entry.key}\n').join(),
    );
    stdout.writeln('Записани са ${now.length} файла в $approved.');
    return;
  }
  if (!list.existsSync()) {
    stderr.writeln('Липсва $approved.');
    exit(1);
  }
  final before = {
    for (final line in list.readAsLinesSync())
      if (line.trim().isNotEmpty) line.substring(42): line.substring(0, 40),
  };
  final problems = [
    for (final MapEntry(key: path, value: print) in before.entries)
      if (!now.containsKey(path))
        'Липсва: $path'
      else if (now[path] != print)
        'Сменен: $path',
    for (final path in now.keys)
      if (!before.containsKey(path)) 'Нов: $path',
  ];
  if (before.isEmpty) problems.add('Списъкът е празен.');
  if (problems.isEmpty) {
    stdout.writeln('Приемните файлове са същите: ${before.length}.');
    return;
  }
  problems.forEach(stderr.writeln);
  stderr.writeln('Приемен файл се сменя само след решение на архитекта.');
  exit(1);
}

Future<Map<String, String>> _fingerprints() async {
  final paths = <String>[
    for (final path in _files)
      if (File(path).existsSync()) path,
    for (final folder in _folders) ..._within(folder),
    for (final path in _within(_android))
      if (path.contains('/acceptance/')) path,
  ]..remove(approved);
  paths.sort();
  // Git смята отпечатъка; така не трябва библиотека за SHA.
  final prints = <String, String>{};
  for (final path in paths) {
    prints[path] = await _hash(File(path).readAsBytesSync());
  }
  return prints;
}

Iterable<String> _within(String folder) => Directory(folder).existsSync()
    ? Directory(folder)
          .listSync(recursive: true)
          .whereType<File>()
          .map((file) => file.path.replaceAll(r'\', '/'))
    : const [];

Future<String> _hash(List<int> bytes) async {
  final process = await Process.start('git', [
    'hash-object',
    '--no-filters',
    '--stdin',
  ]);
  process.stdin.add([
    for (final byte in bytes)
      if (byte != 13) byte,
  ]);
  await process.stdin.close();
  final print = (await process.stdout.transform(utf8.decoder).join()).trim();
  if (await process.exitCode != 0 || print.length != 40) {
    throw StateError('git не даде отпечатък.');
  }
  return print;
}
