import 'emulator/commands.dart';

/// Най-голямото закъснение на напомняне (NFR1.1).
const _lateMs = 60 * 1000;

/// Таблицата „планиран, действителен, разлика, код“ от една проба (NFR15.7).
class ProbeTable {
  ProbeTable._(this.lines, this.failures);

  /// [expected] е поисканият брой, [planned] е списъкът от `testRings`, а
  /// [traces] са редовете от `readTestTraces`.
  factory ProbeTable({
    required int expected,
    required List<Planned> planned,
    required List<Map<String, Object?>> traces,
  }) {
    final lines = <String>[
      '| № | планиран | действителен | разлика | код |',
      '|---|---|---|---|---|',
    ];
    final failures = <String>[
      if (planned.isEmpty)
        'Списъкът с насрочени напомняния е празен.'
      else if (planned.length < expected)
        'Насрочени са ${planned.length} напомняния вместо $expected.',
    ];
    for (final (index, intake) in planned.indexed) {
      final number = index + 1;
      final row = _firstAttempt(intake, traces);
      final actualAt = row?['actualAt'] as int?;
      final late = actualAt == null ? null : actualAt - intake.plannedAt;
      if (row == null) {
        failures.add('Напомняне $number: няма ред за първия опит.');
      } else if (late == null) {
        failures.add('Напомняне $number: няма действителен момент.');
      } else if (late.abs() > _lateMs) {
        failures.add('Напомняне $number: разлика ${_seconds(late)}.');
      }
      lines.add(
        '| $number | ${_time(intake.plannedAt)} | ${_time(actualAt)} | '
        '${late == null ? '–' : _seconds(late)} | ${row?['code'] ?? '–'} |',
      );
    }
    final keys = {for (final intake in planned) intake.intakeKey};
    final others = traces.where(
      (trace) => !keys.contains(trace['intakeKey']) || trace['attempt'] != 1,
    );
    if (others.isNotEmpty) {
      lines.addAll(['', 'Други редове, които не се броят:']);
      for (final trace in others) {
        lines.add(
          '- ${_time(trace['occurredAt'] as int?)} ${trace['code']}, '
          'опит ${trace['attempt'] ?? '–'}',
        );
      }
    }
    return ProbeTable._(lines, failures);
  }

  final List<String> lines;

  /// По изречение за всяка причина пробата да е провалена.
  final List<String> failures;

  bool get isPassed => failures.isEmpty;

  /// Редът за първия опит; който има действителен момент, е преди другите.
  static Map<String, Object?>? _firstAttempt(
    Planned intake,
    List<Map<String, Object?>> traces,
  ) {
    final own = traces.where(
      (trace) =>
          trace['intakeKey'] == intake.intakeKey && trace['attempt'] == 1,
    );
    return own.where((trace) => trace['actualAt'] != null).firstOrNull ??
        own.firstOrNull;
  }

  static String _time(int? moment) {
    if (moment == null) return '–';
    final time = DateTime.fromMillisecondsSinceEpoch(moment);
    String two(int number) => '$number'.padLeft(2, '0');
    return '${time.hour}:${two(time.minute)}:${two(time.second)}';
  }

  static String _seconds(int ms) => '${(ms / 1000).toStringAsFixed(1)} сек';
}
