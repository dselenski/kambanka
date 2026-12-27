@Tags(['u1'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/diagnostics/diagnostics.dart';

import '../acceptance/support/fake_ports.dart';

void main() {
  const file = 'diagnostics.jsonl';
  const day = 24 * 60 * 60 * 1000;
  const now = 1799737500000;

  late FakeFiles files;
  late FakeClock clock;
  late Diagnostics diagnostics;
  setUp(() {
    files = FakeFiles();
    clock = FakeClock(now, sofiaWinter);
    diagnostics = Diagnostics(
      files: files,
      clock: clock,
      appVersion: 'v2027.01.12.0',
    );
  });

  List<JsonMap> rows() => [
    for (final line in const LineSplitter().convert(files.contents[file] ?? ''))
      jsonDecode(line) as JsonMap,
  ];

  DiagnosticEvent failed(int at) =>
      DiagnosticEvent(occurredAt: at, kind: DiagnosticKind.wakeFailed);

  test('редът за всеки вид е точно като примера от К5', () async {
    final expected = [
      for (final line in File(
        'contracts/k5-traces/diagnostics.jsonl',
      ).readAsLinesSync())
        jsonDecode(line) as JsonMap,
    ];
    await diagnostics.record([
      for (final row in expected)
        DiagnosticEvent(
          occurredAt: row['occurredAt']! as int,
          kind: DiagnosticKind.values.byName(row['kind']! as String),
          plannedAt: row['plannedAt'] as int?,
          actualAt: row['actualAt'] as int?,
          technicalCode: row['technicalCode'] as String?,
        ),
    ]);
    expect(rows(), expected);
    expect(
      {for (final row in expected) row['kind']},
      {for (final kind in DiagnosticKind.values) kind.name},
    );
  });

  test('от грешка остават видът и мястото, без съобщението', () async {
    await diagnostics.record([
      DiagnosticEvent.error(
        const FormatException('Примерол в 9:00'),
        place: 'firstRing',
        at: now,
      ),
      const DiagnosticEvent(
        occurredAt: now,
        kind: DiagnosticKind.unhandledError,
        technicalCode: 'Образцин не е код',
      ),
    ]);
    expect(
      [for (final row in rows()) row['technicalCode']],
      ['FormatException@firstRing', 'invalid'],
    );
    expect(files.contents[file], isNot(contains('Примерол')));
    expect(files.contents[file], isNot(contains('Образцин')));
  });

  test('ред на повече от 14 дни отпада при следващия запис', () async {
    await diagnostics.record([failed(now - 1)]);
    clock.moment = now - 1 + 14 * day;
    await diagnostics.record([failed(clock.moment)]);
    expect(rows(), hasLength(2), reason: 'точно 14 дни още се пазят');
    clock.moment++;
    await diagnostics.record([failed(clock.moment)]);
    expect(rows(), hasLength(2));
    expect(rows().first['occurredAt'], now - 1 + 14 * day);
  });

  test('ред от преместен напред часовник не остава завинаги', () async {
    clock.moment = now + 40 * day;
    await diagnostics.record([failed(clock.moment)]);
    clock.moment = now;
    await diagnostics.record([failed(now + day), failed(now)]);
    expect([for (final row in rows()) row['occurredAt']], [now + day, now]);
  });

  test('над 1 MB отпадат най-старите', () async {
    final line = jsonEncode({
      'occurredAt': now - 1,
      'kind': 'wakeFailed',
      'technicalCode': 'x' * 900,
    });
    files.contents[file] = '$line\n' * 1200;
    await diagnostics.record([failed(now)]);
    final content = files.contents[file]!;
    expect(utf8.encode(content).length, lessThanOrEqualTo(1024 * 1024));
    expect(content.length, greaterThan(1000 * 1000));
    expect(rows().last['occurredAt'], now);
  });

  test('скъсан ред не пречи, а еднакво събитие не се повтаря', () async {
    files.contents[file] = '{"occurredAt":17997';
    await diagnostics.record([failed(now)]);
    await diagnostics.record([failed(now), failed(now + 1)]);
    expect([for (final row in rows()) row['occurredAt']], [now, now + 1]);
  });

  test('отказан запис се връща като отговор, а следващият минава', () async {
    files.failWith = WriteProblem.noSpace;
    expect(await diagnostics.record([failed(now)]), isFalse);
    expect(files.contents, isEmpty);
    files.failWith = null;
    // Два записа един след друг не се презаписват.
    final both = [
      diagnostics.record([failed(now)]),
      diagnostics.record([failed(now + 1)]),
    ];
    expect(await Future.wait(both), [true, true]);
    expect(rows(), hasLength(2));
  });
}
