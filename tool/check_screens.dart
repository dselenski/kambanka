// Проверява, че всеки екран има част, вход и доказателство.
//
// Пускане от корена на репото:
//   dart tool/check_screens.dart
//   dart tool/check_screens.dart <папка inception на друга работа>
//
// Чете mockups.md, interaction-spec.md, stories.md и unit-of-work.md.
// Излиза с 0, когато всичко е наред, с 1 при пропуск и с 2, когато не може
// да прочете файл. Ползва само стандартната библиотека на Dart.

import 'dart:io';

const _defaultRoot =
    'aidlc/spaces/default/intents/261225-first-release/inception';

/// Входове, които не са екран.
const _outsideEntries = {'икона', 'раздел', 'час', 'известие'};

/// Какво спира проба, която не е минала.
const _testMoments = {'част', 'ранна употреба', 'издание', 'няма'};

final _screenId = RegExp(r'^\d+[а-я]?$');
final _textId = RegExp(r'^Т\d+$');

/// Един ред от таблиците с екрани в unit-of-work.md.
class ScreenRow {
  ScreenRow(this.line, List<String> cells)
    : screen = cells[0],
      unit = cells[1],
      adds = cells[2],
      from = _split(cells[3]),
      how = cells[4],
      evidence = cells[5];

  final int line;
  final String screen;
  final String unit;
  final String adds;
  final List<String> from;
  final String how;
  final String evidence;

  int get unitNumber => int.parse(unit.substring(1));
}

List<String> _split(String text) => text
    .split(',')
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toList();

/// Клетките на ред от таблица или null, когато редът не е таблица.
List<String>? _cells(String line) {
  final text = line.trim();
  if (!text.startsWith('|') || !text.endsWith('|') || text.length < 2) {
    return null;
  }
  return text
      .substring(1, text.length - 1)
      .split('|')
      .map((cell) => cell.trim())
      .toList();
}

bool _isSeparator(List<String> cells) =>
    cells.every((cell) => RegExp(r'^:?-+:?$').hasMatch(cell));

/// Номерата на нарисуваните екрани от mockups.md.
Set<String> readDrawnScreens(List<String> lines) {
  final result = <String>{};
  for (final line in lines) {
    // Таблиците след този раздел не описват екрани.
    if (line.startsWith('## Истории без собствен екран')) break;
    final cells = _cells(line);
    if (cells == null) continue;
    result.addAll(_split(cells.first).where(_screenId.hasMatch));
  }
  return result;
}

/// Текстовете без рисунка от interaction-spec.md: ред по ред.
///
/// За всеки са цитираните му изрази, без този, който казва кога се вижда.
List<Set<String>> readTextOnly(List<String> lines) {
  var inside = false;
  var afterSeparator = false;
  final result = <Set<String>>[];
  for (final line in lines) {
    if (line.startsWith('## ')) {
      inside = line.trim() == '## Текстове без рисунка';
    }
    // Разделът спира при първото подзаглавие, което не е таблица с текстове.
    if (line.startsWith('### Списък за аптеката при няколко души')) {
      inside = false;
    }
    if (!inside) continue;
    final cells = _cells(line);
    if (cells == null) {
      afterSeparator = false;
    } else if (_isSeparator(cells)) {
      afterSeparator = true;
    } else if (afterSeparator) {
      result.add(_quotes(cells.skip(1).join(' ')));
    }
  }
  return result;
}

/// Изразите в кавички; при кавички в кавички се взимат и външните.
Set<String> _quotes(String text) {
  final result = <String>{};
  final open = <int>[];
  for (var i = 0; i < text.length; i++) {
    if (text[i] == '„') {
      open.add(i + 1);
    } else if (text[i] == '“' && open.isNotEmpty) {
      result.add(text.substring(open.removeLast(), i));
    }
  }
  return result;
}

/// Текстовете, за които няма отделен ред в таблицата.
List<Set<String>> _unmatchedTexts(
  List<Set<String>> texts,
  Map<String, Set<String>> rows,
) {
  final takenBy = <String, int>{};
  bool place(int index, Set<String> tried) {
    for (final entry in rows.entries) {
      if (entry.value.intersection(texts[index]).isEmpty) continue;
      if (!tried.add(entry.key)) continue;
      final other = takenBy[entry.key];
      if (other == null || place(other, tried)) {
        takenBy[entry.key] = index;
        return true;
      }
    }
    return false;
  }

  return [
    for (var i = 0; i < texts.length; i++)
      if (!place(i, <String>{})) texts[i],
  ];
}

/// Всички пропуски; празен списък значи, че е наред.
List<String> check({
  required List<String> mockups,
  required List<String> spec,
  required List<String> stories,
  required List<String> units,
}) {
  final problems = <String>[];
  final drawn = readDrawnScreens(mockups);
  final textOnly = readTextOnly(spec);
  final criteria = RegExp(r'\*\*(AC\d+\.\d+\.\d+)\*\*')
      .allMatches(stories.join('\n'))
      .map((match) => match.group(1)!)
      .toSet();

  if (drawn.isEmpty) problems.add('mockups.md: не намерих нито един екран.');
  if (textOnly.isEmpty) {
    problems.add('interaction-spec.md: не намерих текстовете без рисунка.');
  }

  final unitIds = <String>{};
  final phoneTests = <String>{};
  final phoneUnits = <String>{};
  final listed = <String, Set<String>>{};
  final rows = <ScreenRow>[];
  String? section;

  for (var i = 0; i < units.length; i++) {
    final line = units[i];
    final heading = RegExp(r'^## (?:(U\d+)\.)?').firstMatch(line);
    if (heading != null) section = heading.group(1);

    if (line.startsWith('**Екрани:**') && section != null) {
      final text = line.substring('**Екрани:**'.length).trim();
      final ids = text == 'няма' ? <String>[] : _split(text);
      listed[section] = ids.toSet();
      if (ids.toSet().length != ids.length) {
        problems.add('ред ${i + 1}: екран е записан два пъти в $section.');
      }
    }

    final cells = _cells(line);
    if (cells == null) continue;
    final first = cells.first;
    if (RegExp(r'^U\d+$').hasMatch(first)) unitIds.add(first);
    if (RegExp(r'^ПТ\d+\.\d+$').hasMatch(first)) {
      phoneTests.add(first);
      phoneUnits.add(cells[1]);
      if (!_testMoments.contains(cells[2])) {
        problems.add('ред ${i + 1}: $first не пише кога се прави.');
      }
    }
    if (_screenId.hasMatch(first) || _textId.hasMatch(first)) {
      if (cells.length != 6) {
        problems.add('ред ${i + 1}: екран $first няма точно шест колони.');
      } else if (!RegExp(r'^U\d+$').hasMatch(cells[1])) {
        problems.add('ред ${i + 1}: екран $first е без част.');
      } else {
        rows.add(ScreenRow(i + 1, cells));
      }
    }
  }

  final known = rows.map((row) => row.screen).toSet();
  for (final screen in drawn.difference(known)) {
    problems.add('екран $screen от mockups.md няма ред с част и вход.');
  }
  for (final screen in known.where(_screenId.hasMatch)) {
    if (!drawn.contains(screen)) {
      problems.add('екран $screen го няма в mockups.md.');
    }
  }
  final textRows = <String, Set<String>>{};
  for (final row in rows.where((row) => _textId.hasMatch(row.screen))) {
    (textRows[row.screen] ??= {}).addAll(_quotes(row.adds));
  }
  for (final text in _unmatchedTexts(textOnly, textRows)) {
    problems.add(
      'interaction-spec.md: „${text.isEmpty ? '?' : text.first}“ '
      "няма ред с част и вход.",
    );
  }

  final seen = <String>{};
  for (final row in rows) {
    final where = 'ред ${row.line}: екран ${row.screen} в ${row.unit}';
    if (!unitIds.contains(row.unit)) problems.add('$where: няма такава част.');
    if (!seen.add('${row.screen}/${row.unit}')) {
      problems.add('$where: записан е два пъти.');
    }
    if (row.adds.isEmpty) problems.add('$where: не пише какво добавя.');
    if (row.from.isEmpty || row.how.isEmpty) {
      problems.add('$where: няма вход.');
    }
    if (row.evidence.isEmpty) problems.add('$where: няма доказателство.');
    for (final entry in row.from) {
      if (entry == row.screen) {
        problems.add('$where: сочи себе си като вход.');
      } else if (!_outsideEntries.contains(entry) && !known.contains(entry)) {
        problems.add('$where: входът „$entry“ не съществува.');
      }
    }
    for (final match in RegExp(r'AC\d+\.\d+\.\d+').allMatches(row.evidence)) {
      if (!criteria.contains(match.group(0))) {
        problems.add('$where: ${match.group(0)} го няма в stories.md.');
      }
    }
    for (final match in RegExp(r'ПТ\d+\.\d+').allMatches(row.evidence)) {
      if (!phoneTests.contains(match.group(0))) {
        problems.add('$where: пробата ${match.group(0)} не съществува.');
      }
    }
  }

  // Бутон върху по-ранен екран: частта, която го добавя, има ред за екрана.
  // Когато входът е „вид на“ същия екран, бутон няма.
  final unitsOf = <String, Set<int>>{};
  for (final row in rows) {
    (unitsOf[row.screen] ??= {}).add(row.unitNumber);
  }
  for (final row in rows.where((row) => !row.how.startsWith('вид на'))) {
    for (final entry in row.from) {
      final built = unitsOf[entry];
      if (built == null || built.contains(row.unitNumber)) continue;
      final earlier = rows.any(
        (other) =>
            other.screen == row.screen &&
            other.unitNumber < row.unitNumber &&
            other.from.contains(entry),
      );
      if (!earlier) {
        problems.add(
          'ред ${row.line}: ${row.unit} отваря ${row.screen} от $entry, но няма '
          'ред какво добавя към $entry.',
        );
      }
    }
  }

  // След всяка част: стига ли се до всеки екран, построен дотогава.
  final numbers = unitIds.map((id) => int.parse(id.substring(1))).toList()
    ..sort();
  for (final number in numbers) {
    final built = rows.where((row) => row.unitNumber <= number).toList();
    final reachable = <String>{};
    var grew = true;
    while (grew) {
      grew = false;
      for (final row in built) {
        if (reachable.contains(row.screen)) continue;
        if (row.from.any(
          (entry) =>
              _outsideEntries.contains(entry) || reachable.contains(entry),
        )) {
          reachable.add(row.screen);
          grew = true;
        }
      }
    }
    for (final row in built.where((row) => row.unitNumber == number)) {
      if (!reachable.contains(row.screen)) {
        problems.add(
          'ред ${row.line}: до екран ${row.screen} не се стига '
          'след ${row.unit}; входът му идва по-късно.',
        );
      }
    }
  }

  for (final unit in unitIds) {
    final inTable = rows
        .where((row) => row.unit == unit)
        .map((row) => row.screen)
        .toSet();
    final inList = listed[unit];
    if (inList == null) {
      problems.add('$unit: в описанието няма ред „Екрани“.');
      continue;
    }
    for (final screen in inTable.difference(inList)) {
      problems.add('$unit: $screen е в таблицата, но не и в описанието.');
    }
    for (final screen in inList.difference(inTable)) {
      problems.add('$unit: $screen е в описанието, но не и в таблицата.');
    }
    if (!phoneUnits.contains(unit)) {
      problems.add('$unit: не пише какво се пробва на истински телефон.');
    }
  }

  return problems;
}

void main(List<String> args) {
  final root = args.isEmpty ? _defaultRoot : args.first;
  final files = <String, List<String>>{};
  for (final path in const [
    'refined-mockups/mockups.md',
    'refined-mockups/interaction-spec.md',
    'user-stories/stories.md',
    'units-generation/unit-of-work.md',
  ]) {
    try {
      files[path] = File('$root/$path').readAsLinesSync();
    } on FileSystemException catch (error) {
      stderr.writeln('Не мога да прочета $path: ${error.message}');
      exit(2);
    }
  }

  final mockups = files['refined-mockups/mockups.md']!;
  final spec = files['refined-mockups/interaction-spec.md']!;
  final problems = check(
    mockups: mockups,
    spec: spec,
    stories: files['user-stories/stories.md']!,
    units: files['units-generation/unit-of-work.md']!,
  );
  if (problems.isNotEmpty) {
    problems.forEach(stderr.writeln);
    stderr.writeln('Пропуски: ${problems.length}');
    exit(1);
  }
  stdout.writeln(
    'Екрани с рисунка: ${readDrawnScreens(mockups).length}. '
    'Прозорци, списъци и грешки само с текст: ${readTextOnly(spec).length}. '
    'Всеки има част, вход и доказателство.',
  );
}
