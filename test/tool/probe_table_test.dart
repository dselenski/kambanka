@Tags(['u1'])
library;

import 'package:flutter_test/flutter_test.dart';

import '../../tool/emulator/commands.dart';
import '../../tool/probe_table.dart';

const _nine = 1799737200000;
const _minute = 60 * 1000;

Planned _planned(int number) =>
    (intakeKey: 'plan-$number', plannedAt: _nine + number * 5 * _minute);

Map<String, Object?> _trace(
  int number, {
  int? late = 800,
  int attempt = 1,
  String code = 'rang',
}) {
  final plannedAt = _planned(number).plannedAt;
  return {
    'ringTraceId': number,
    'occurredAt': plannedAt + (late ?? 0),
    'intakeKey': 'plan-$number',
    'attempt': attempt,
    'plannedAt': plannedAt,
    'actualAt': late == null ? null : plannedAt + late,
    'code': code,
  };
}

ProbeTable _table(
  List<Map<String, Object?>> traces, {
  List<Planned>? planned,
}) => ProbeTable(
  expected: 2,
  planned: planned ?? [_planned(1), _planned(2)],
  traces: traces,
);

void main() {
  test('навременните напомняния минават, а чуждите редове само се виждат', () {
    final table = _table([
      _trace(1),
      _trace(2, late: _minute),
      _trace(1, attempt: 2),
      _trace(7, late: 10 * _minute),
      {'ringTraceId': 9, 'occurredAt': _nine, 'code': 'wakeTimeout'},
    ]);
    expect(table.failures, isEmpty);
    expect(table.isPassed, isTrue);
    expect(table.lines[2], contains('| 0.8 сек | rang |'));
    expect(table.lines.where((line) => line.startsWith('| ')), hasLength(3));
    expect(table.lines.where((line) => line.startsWith('- ')), hasLength(3));
  });

  test('празен и къс списък са провал', () {
    expect(_table([_trace(1)], planned: []).failures, [
      'Списъкът с насрочени напомняния е празен.',
    ]);
    expect(_table([_trace(1)], planned: [_planned(1)]).failures, [
      'Насрочени са 1 напомняния вместо 2.',
    ]);
  });

  test('липсващ ред за първия опит е провал, и когато има за втория', () {
    expect(_table([]).failures, hasLength(2));
    expect(_table([_trace(1), _trace(2, attempt: 2)]).failures, [
      'Напомняне 2: няма ред за първия опит.',
    ]);
  });

  test('ред без действителен момент е провал', () {
    expect(
      _table([_trace(1), _trace(2, late: null, code: 'soundFailed')]).failures,
      ['Напомняне 2: няма действителен момент.'],
    );
  });

  test('разлика над 60 секунди е провал', () {
    expect(_table([_trace(1), _trace(2, late: _minute + 1)]).failures, [
      'Напомняне 2: разлика 60.0 сек.',
    ]);
  });
}
