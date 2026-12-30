// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'change_desk.dart';
import 'support/records.dart' show neededIntakes;
import 'support/wall_clock.dart' show KnownZones;

/// Отговорът с приемите точно по петте заявки е като с всички (К6).
void main() {
  Future<void> keepNeeded(Desk desk, {bool isChange = false}) async =>
      desk.history = neededIntakes(
        await desk.store.load(null),
        desk.history,
        desk.now.ms,
        KnownZones(const TestZones()),
        isChange: isChange,
      );

  group('стар прием, чийто час е местен след отговора:', () {
    for (final (name, before, after, days, now) in [
      ('един час', ['9:00'], ['20:00'], {Weekday.monday}, '5.01 21:00'),
      (
        'два часа',
        ['8:00', '9:00'],
        ['20:00', '21:00'],
        {Weekday.monday},
        '5.01 21:00',
      ),
    ]) {
      Future<(Desk, PlanChange)> moved() async {
        final desk = Desk('3.01 8:00');
        PlanDraft on(List<String> times) =>
            draft(clock(times, days: onDays(days)));
        final [plan] = await desk.create([on(before)]);
        await desk.takeUntil('4.01 10:00');
        await desk.apply(desk.editing(plan, on(after)));
        desk.moveTo(now);
        return (
          desk,
          desk.editing(
            plan,
            draft(everyHours(48, '10:00'), chosen: {Chosen.kind}),
            from: const FromTomorrow(),
          ),
        );
      }

      for (final isNeeded in [false, true]) {
        final with_ = isNeeded ? 'с нужните' : 'с всички';

        test('$name, $with_: кога започва новото (BR3.5)', () async {
          final (desk, change) = await moved();
          if (isNeeded) await keepNeeded(desk, isChange: true);
          final outcome = await desk.apply(change);
          expect(local(outcome.effectiveFrom!), '6.01 10:00');
        });

        test('$name, $with_: прегледът (BR7.5)', () async {
          final (desk, change) = await moved();
          if (isNeeded) await keepNeeded(desk, isChange: true);
          expect(await desk.preview(change), [
            '4.01 9:00, доза 1',
            '6.01 10:00, доза 1',
            '8.01 10:00, доза 1',
          ]);
        });
      }
    }
  });

  test(
    'номерът на приема е същият и само с най-големия известен (BR3.7)',
    () async {
      final desk = Desk('5.01 7:00');
      final [plan] = await desk.create([
        draft(sinceLast(4)),
      ], firstAt: at('5.01 8:00'));
      await desk.takeUntil('7.01 11:00');
      await desk.apply(
        desk.editing(
          plan,
          draft(everyHours(5, '5:00'), chosen: {Chosen.kind}),
          from: const FromTomorrow(),
        ),
      );
      final early = (await desk.rules)
          .intakes(desk.now, at('8.01 5:01'))
          .intakes
          .singleWhere((one) => one.plannedAt == at('8.01 5:00'));
      desk.hold(early, Taken(takenAt: desk.now));
      Future<DueKey> next() async =>
          (await desk.rules).next(plan, desk.now).intakes.single.key;
      final key = await next();
      final used = {for (final one in desk.history) one.key};
      expect(used, isNot(contains(key)));
      desk.moveTo('9.01 12:00');
      final later = await next();
      await keepNeeded(desk);
      expect(desk.history.length, lessThan(used.length));
      expect(await next(), later);
      desk.moveTo('7.01 11:00');
      expect(await next(), key);
    },
  );

  for (final isNeeded in [false, true]) {
    test('„според последния прием“ с край по брой и ранен „Друг прием“, '
        '${isNeeded ? 'с нужните' : 'с всички'} (BR4.3)', () async {
      final desk = Desk('5.01 7:00');
      final [plan] = await desk.create([
        draft(sinceLast(12), end: DraftCount(count: 4)),
      ], firstAt: at('9.01 10:00'));
      desk
        ..moveTo('5.01 7:10')
        ..history = [
          LastIntake(
            plan: plan,
            state: Taken(takenAt: at('5.01 7:00')),
            recordedAt: desk.now,
          ),
        ];
      final found = <String>[];
      for (var one = 0; one < 8; one++) {
        if (isNeeded) await keepNeeded(desk);
        final next = (await desk.rules).next(plan, desk.now).intakes;
        if (next.isEmpty) break;
        found.add(local(next.single.plannedAt));
        desk
          ..now = next.single.plannedAt
          ..hold(next.single, Taken(takenAt: next.single.plannedAt));
      }
      expect(found, ['5.01 19:00', '6.01 7:00', '6.01 19:00', '7.01 7:00']);
    });
  }
}
