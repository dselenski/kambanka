/// Редовете по файл: номер на ред и дали някой тест го е изпълнил.
typedef Coverage = Map<String, Map<int, bool>>;

/// Автоматично създаденият код не се брои.
final _generated = RegExp(
  r'(^lib/l10n/app_localizations.*\.dart|'
  r'/(GeneratedPluginRegistrant|BuildConfig|R)\.(java|kt))$',
);

/// Отчетът на `flutter test --coverage`.
Coverage readLcov(String text) {
  final result = <String, Map<int, bool>>{};
  var lines = <int, bool>{};
  for (final line in text.split('\n')) {
    if (line.startsWith('SF:')) {
      final path = line.substring(3).trim().replaceAll(r'\', '/');
      final from = RegExp(r'(^|/)(packages/|lib/)').firstMatch(path);
      final name = from == null
          ? path
          : path.substring(from.start + from[1]!.length);
      lines = _generated.hasMatch(name)
          ? {}
          : result.putIfAbsent(name, () => {});
    } else if (line.startsWith('DA:')) {
      final [number, hits, ...] = line.substring(3).trim().split(',');
      _add(lines, int.parse(number), isHit: int.parse(hits) > 0);
    }
  }
  return result;
}

/// Отчетът на JaCoCo в XML.
Coverage readJacoco(String xml) {
  final result = <String, Map<int, bool>>{};
  for (final package in RegExp(
    r'<package name="([^"]*)">(.*?)</package>',
    dotAll: true,
  ).allMatches(xml)) {
    for (final file in RegExp(
      r'<sourcefile name="([^"]*)">(.*?)</sourcefile>',
      dotAll: true,
    ).allMatches(package[2]!)) {
      final name = '${package[1]}/${file[1]}';
      if (_generated.hasMatch(name)) continue;
      final lines = result.putIfAbsent(name, () => {});
      for (final line in RegExp(
        r'<line nr="(\d+)" mi="\d+" ci="(\d+)"',
      ).allMatches(file[2]!)) {
        _add(lines, int.parse(line[1]!), isHit: int.parse(line[2]!) > 0);
      }
    }
  }
  return result;
}

void _add(Map<int, bool> lines, int number, {required bool isHit}) =>
    lines[number] = (lines[number] ?? false) || isHit;

/// Ред се брои за изпълнен, когато го е изпълнил поне един от отчетите.
Coverage merge(Iterable<Coverage> reports) {
  final result = <String, Map<int, bool>>{};
  for (final report in reports) {
    for (final MapEntry(key: file, value: lines) in report.entries) {
      final all = result.putIfAbsent(file, () => {});
      lines.forEach((number, isHit) => _add(all, number, isHit: isHit));
    }
  }
  return result;
}

/// Файл, който никой тест не зарежда, го няма в отчета на Flutter. Броят се
/// редовете му с код, все едно не са изпълнени: иначе процентът би бил
/// по-висок от истинския.
Map<int, bool> notLoaded(String source) {
  // Включванията не са код за изпълнение; редовете им остават празни.
  final code = source.replaceAllMapped(
    RegExp('^(import|export|part|library)\\b[^;]*;', multiLine: true),
    (match) => '\n' * '\n'.allMatches(match[0]!).length,
  );
  return {
    for (final (index, line) in code.split('\n').indexed)
      if (RegExp(r'[;{]\s*$').hasMatch(line) && !line.trim().startsWith('//'))
        index + 1: false,
  };
}

/// Една граница: [name] с поне [minimum] процента от редовете.
class Limit {
  const Limit(this.name, this.minimum, this.includes);

  final String name;
  final double minimum;
  final bool Function(String file) includes;

  /// Редът за човек и дали границата е спазена.
  ({String row, bool isMet}) check(Coverage coverage) {
    final lines = [
      for (final MapEntry(:key, :value) in coverage.entries)
        if (includes(key)) ...value.values,
    ];
    if (lines.isEmpty) {
      return (row: '$name: няма нито един ред в отчета.', isMet: false);
    }
    final hit = lines.where((isHit) => isHit).length;
    final percent = 100 * hit / lines.length;
    final row =
        '$name: $hit от ${lines.length} реда, ${percent.toStringAsFixed(1)}%';
    return percent < minimum
        ? (row: '$row, а трябва поне $minimum%.', isMet: false)
        : (row: row, isMet: true);
  }
}

bool _isSchedule(String file) => file.startsWith('packages/schedule/lib/');

/// Графикът от част 1. Стои в същия пакет като логиката от част 2, но има свои
/// тестове.
bool _isFirstSchedule(String file) => const {
  'packages/schedule/lib/src/daily_schedule.dart',
  'packages/schedule/lib/src/intake_key.dart',
  'packages/schedule/lib/src/local_time.dart',
}.contains(file);
bool _isWhatRings(String file) => RegExp(r'/WhatRings\w*\.kt$').hasMatch(file);

/// Двете части, в които грешка е най-опасна (NFR14.1).
const strictLimits = [
  Limit('График (Dart)', 95, _isSchedule),
  Limit('Какво звъни (Kotlin)', 95, _isWhatRings),
];

/// Границите само за „Първо звънене“: минават и когато са пуснати само тестовете
/// с етикет `u1`. Целият пакет се пази от [strictLimits].
const firstRingLimits = [
  Limit('График от част 1 (Dart)', 95, _isFirstSchedule),
  Limit('Какво звъни (Kotlin)', 95, _isWhatRings),
];

const totalLimit = Limit('Целият код', 80, _any);

bool _any(String file) => true;
