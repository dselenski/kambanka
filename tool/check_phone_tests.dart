import 'dart:io';

import 'checks/files.dart';

const _plan =
    'aidlc/spaces/default/intents/261225-first-release/inception/'
    'units-generation/unit-of-work.md';
const _results = 'docs/phone-tests.md';
const _moments = ['част', 'ранна употреба', 'издание'];
const _notRun = 'не е пускана';
const _passed = 'мина';
const _failed = 'провалена';

const _usage = '''
Употреба: dart tool/check_phone_tests.dart --unit u1 [--moment <кога>]

  --moment  „част“, „ранна употреба“ или „издание“: спира, когато проба с този
            момент не е минала. Без него е нужен само ред за всяка проба.
''';

/// Всяка проба на телефона има ред в `docs/phone-tests.md` (NFR14.3, BR11.2).
void main(List<String> arguments) {
  final options = {
    for (var i = 0; i + 1 < arguments.length; i += 2)
      arguments[i]: arguments[i + 1],
  };
  final unit = options['--unit'];
  final moment = options['--moment'];
  if (unit == null ||
      arguments.length != options.length * 2 ||
      options.keys.any((key) => key != '--unit' && key != '--moment') ||
      (moment != null && !_moments.contains(moment))) {
    stderr.write(_usage);
    exit(2);
  }
  final rows = readResults(File(_results).readAsStringSync());
  final problems = checkPhoneTests(
    plan: File(_plan).readAsStringSync(),
    rows: rows,
    unit: unit,
    moment: moment,
  );
  final waiting = [
    for (final row in rows)
      if (row.result == _notRun) row.id,
  ];
  if (waiting.isNotEmpty) {
    stdout.writeln('Не са пускани: ${waiting.join(', ')}.');
  }
  exitCode = report('Проби на телефона: ${rows.length} реда, наред.', problems);
}

/// Ред от таблицата с резултатите.
typedef PhoneRow = ({
  String id,
  String moment,
  String result,
  String date,
  String version,
});

/// Чете таблицата `| № | Кога | Резултат | Дата | Версия | ... |`.
List<PhoneRow> readResults(String text) {
  final rows = <PhoneRow>[];
  var isInside = false;
  for (final line in text.split('\n')) {
    final cells = _cells(line);
    if (cells == null) {
      isInside = false;
    } else if (cells.length >= 5 && cells[0] == '№' && cells[2] == 'Резултат') {
      isInside = true;
    } else if (isInside && !cells[0].startsWith('-')) {
      rows.add((
        id: cells[0],
        moment: cells[1],
        result: cells[2],
        date: cells[3],
        version: cells[4],
      ));
    }
  }
  return rows;
}

List<String>? _cells(String line) {
  final text = line.trim();
  if (!text.startsWith('|') || !text.endsWith('|') || text.length < 2) {
    return null;
  }
  return [
    for (final cell in text.substring(1, text.length - 1).split('|'))
      cell.trim(),
  ];
}

/// Пропуските в [rows] спрямо пробите за [unit] от плана.
List<String> checkPhoneTests({
  required String plan,
  required List<PhoneRow> rows,
  required String unit,
  String? moment,
}) {
  final planned = {
    for (final cells in plan.split('\n').map(_cells).nonNulls)
      if (cells.length > 2 &&
          RegExp(r'^ПТ\d+\.\d+$').hasMatch(cells[0]) &&
          cells[1].toLowerCase() == unit)
        cells[0]: cells[2],
  };
  final ids = <String>{};
  return [
    if (planned.isEmpty) 'В плана няма проби за $unit.',
    for (final row in rows) ...[
      if (!ids.add(row.id)) '${row.id}: записана е два пъти.',
      if (!_moments.contains(row.moment)) '${row.id}: не пише кога се прави.',
      if (planned[row.id] case final wanted? when wanted != row.moment)
        '${row.id}: в плана моментът е „$wanted“, а не „${row.moment}“.',
      if (row.result != _notRun &&
          row.result != _passed &&
          row.result != _failed)
        '${row.id}: непознат резултат „${row.result}“.',
      if ((row.result == _passed || row.result == _failed) &&
          (!RegExp(r'^\d{2}\.\d{2}\.\d{4}$').hasMatch(row.date) ||
              !RegExp(r'^v\d{4}\.\d{2}\.\d{2}\.\d+, [0-9a-f]{7,40}$')
                  .hasMatch(row.version)))
        '${row.id}: без дата или без версия и запис от чисто репо.',
      if (moment == row.moment && row.result != _passed)
        '${row.id}: ${row.result}, а моментът „$moment“ я иска минала.',
    ],
    for (final id in planned.keys)
      if (!ids.contains(id)) '$id: няма ред в $_results.',
  ];
}
