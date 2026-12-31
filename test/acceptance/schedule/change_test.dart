@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/world.dart';

const _tomorrow = FromTomorrow();
const _times = {Chosen.times};
const _newInterval = {Chosen.kind, Chosen.times, Chosen.interval};
const _hour = 60 * 60 * 1000;

/// План, записан на 5.01 малко след полунощ, и часът, в който ще се смени.
Future<(World, PlanId)> _on5January(
  PlanDraft entered, {
  required String now,
}) async {
  final world = World('5.01 0:30');
  await world.newPerson();
  final plan = await world.create(entered);
  world.moveTo('5.01 $now');
  return (world, plan);
}

/// Поредица А, Б и В през 10 минути, записана на 5.01 малко след полунощ.
Future<(World, Map<PlanId, String>, List<PlanId>)> _sequence(
  String first, {
  required String now,
}) async {
  final world = World('5.01 0:30');
  final plans = await world.createAll([
    draft(clock([first])),
    draft(afterPrevious(10)),
    draft(afterPrevious(10)),
  ]);
  world.moveTo('5.01 $now');
  return (world, {plans[0]: 'А', plans[1]: 'Б', plans[2]: 'В'}, plans);
}

List<PlanId> _steps(DueIntake intake) => [
  for (final one in (intake.followRule! as SequenceFollow).steps) one.plan,
];

void main() {
  group('П38 само час или доза, от днес', () {
    test('П38.1 предстои в 9:00; в 8:30 става 8:00 с доза 2', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '8:30',
      );
      final before = await world.due(plan, '5.01 9:00');
      final outcome = await world.edit(
        plan,
        draft(clock(['8:00'], dose: pills(2)), chosen: _times),
      );

      expect(outcome.effectiveFrom, at('5.01 8:30'));
      expect(outcome.movedToNextDay, isFalse);
      expect(await world.ringsOn('5.01'), ['5.01 9:00, доза 2']);
      expect(await world.ringsOn('6.01'), ['6.01 8:00, доза 2']);
      final today = await world.due(plan, '5.01 9:00');
      expect(today.key, before.key);
      expect(today.setTime, hour('9:00'));
      expect(today.version, (await world.newest(plan)).id);
    });

    test('П38.2 предстои в 9:00; в 8:30 става 9:40', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '8:30',
      );
      final before = await world.due(plan, '5.01 9:00');
      await world.edit(plan, draft(clock(['9:40']), chosen: _times));

      expect(await world.ringsOn('5.01'), ['5.01 9:40, доза 1']);
      expect(await world.ringsOn('6.01'), ['6.01 9:40, доза 1']);
      expect((await world.due(plan, '5.01 9:40')).key, before.key);
    });

    test('П38.3 чака от 9:00; в 9:20 става 9:40: звъни в 9:40 със същия '
        'ключ', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '9:20',
      );
      final waiting = await world.wait(plan, '5.01 9:00');
      await world.edit(plan, draft(clock(['9:40']), chosen: _times));

      // Ключът е един, затова „няма отговор“ за 9:00 няма откъде да дойде.
      final [today] = await world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([today]), ['5.01 9:40, доза 1']);
      expect(today.key, waiting.key);
      expect(today.version, (await world.newest(plan)).id);
      expect(await world.ringsOn('6.01'), [
        '5.01 9:40, доза 1',
        '6.01 9:40, доза 1',
      ]);
    });

    test(
      'П38.4 чака от 9:00; в 9:20 става 9:10: чака със старата доза',
      () async {
        final (world, plan) = await _on5January(
          draft(clock(['9:00'])),
          now: '9:20',
        );
        final waiting = await world.wait(plan, '5.01 9:00');
        await world.edit(
          plan,
          draft(clock(['9:10'], dose: pills(2)), chosen: _times),
        );

        final [today] = await world.intakes('5.01 0:00', '6.01 0:00');
        expect(rows([today]), ['5.01 9:00, доза 1']);
        expect(today.key, waiting.key);
        expect(today.version, waiting.version);
        expect(await world.ringsOn('6.01'), [
          '5.01 9:00, доза 1',
          '6.01 9:10, доза 2',
        ]);
      },
    );

    test('П38.5 взет в 9:00; в 10:00 става 14:00: днес не звъни', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '10:00',
      );
      await world.take(plan, '5.01 9:00');
      await world.edit(plan, draft(clock(['14:00']), chosen: _times));

      expect(await world.ringsOn('5.01'), isEmpty);
      expect(await world.ringsOn('6.01'), ['6.01 14:00, доза 1']);
    });

    test('П38.6 взет в 9:00; в 10:00 се добавя 14:00: звъни и днес', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '10:00',
      );
      await world.take(plan, '5.01 9:00');
      final outcome = await world.edit(
        plan,
        draft(clock(['9:00', '14:00']), chosen: _times),
      );

      expect(outcome.movedToNextDay, isFalse);
      expect(await world.ringsOn('5.01'), ['5.01 14:00, доза 1']);
      expect(await world.ringsOn('6.01'), daily(['6.01'], ['9:00', '14:00']));
    });

    test('П38.7 взет в 9:00; в 14:30 се добавя 14:00: днес нищо', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '14:30',
      );
      await world.take(plan, '5.01 9:00');
      await world.edit(plan, draft(clock(['9:00', '14:00']), chosen: _times));

      expect(await world.ringsOn('5.01'), isEmpty);
      expect(await world.ringsOn('6.01'), daily(['6.01'], ['9:00', '14:00']));
    });

    test('П38.8 отложен до 10:00; в 9:30 става 11:00: завършва по стария '
        'план', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '9:30',
      );
      final snoozed = await world.due(plan, '5.01 9:00');
      world.answer(snoozed, const Snoozed(), at('5.01 9:15'));
      await world.edit(
        plan,
        draft(clock(['11:00'], dose: pills(2)), chosen: _times),
      );

      final [today] = await world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([today]), ['5.01 9:00, доза 1']);
      expect(today.key, snoozed.key);
      expect(today.version, snoozed.version);
      expect(await world.ringsOn('6.01'), [
        '5.01 9:00, доза 1',
        '6.01 11:00, доза 2',
      ]);
    });

    test('П38.9 сутрин е взето; в 10:00 вечер (20:00) с 1 става 21:00 с 2: '
        'днес само 21:00 с 2', () async {
      final (world, plan) = await _on5January(
        draft(clock(['сутрин', 'вечер'])),
        now: '10:00',
      );
      await world.take(plan, '5.01 8:00');
      final evening = await world.due(plan, '5.01 20:00');
      final outcome = await world.edit(
        plan,
        draft(
          clock(['сутрин', '21:00'], doses: [pills(1), pills(2)]),
          chosen: _times,
        ),
      );

      expect(outcome.effectiveFrom, at('5.01 10:00'));
      expect(outcome.movedToNextDay, isFalse);
      expect(await world.ringsOn('5.01'), ['5.01 21:00, доза 2']);
      expect((await world.due(plan, '5.01 21:00')).key, evening.key);
      expect(await world.ringsOn('6.01'), [
        '6.01 8:00, доза 1',
        '6.01 21:00, доза 2',
      ]);
    });

    test('П38.10 сутрин (взето) и 20:00 с 1 стават 9:00 и вечер с 2: днес '
        '20:00 с 2', () async {
      final (world, plan) = await _on5January(
        draft(clock(['сутрин', '20:00'])),
        now: '10:00',
      );
      await world.take(plan, '5.01 8:00');
      final evening = await world.due(plan, '5.01 20:00');
      final outcome = await world.edit(
        plan,
        draft(clock(['9:00', 'вечер'], dose: pills(2)), chosen: _times),
      );

      expect(outcome.effectiveFrom, at('5.01 10:00'));
      expect(outcome.movedToNextDay, isFalse);
      expect(await world.ringsOn('5.01'), ['5.01 20:00, доза 2']);
      expect((await world.due(plan, '5.01 20:00')).key, evening.key);
      expect(
        await world.ringsOn('6.01'),
        daily(['6.01'], ['9:00', '20:00'], dose: 'доза 2'),
      );
    });
  });

  group('П39 кой нов час кой стар замества', () {
    /// Часът и поредният номер на старото място, което той продължава.
    Future<void> check(
      List<String> before,
      List<String> after, {
      required List<(String, int)> today,
      required List<(String, int)> tomorrow,
    }) async {
      final (world, plan) = await _on5January(
        draft(clock(before)),
        now: '10:00',
      );
      final old = await world.intakes('5.01 0:00', '6.01 0:00');
      await world.take(plan, '5.01 8:00');
      await world.edit(plan, draft(clock(after), chosen: _times));

      for (final (date, expected) in [('5.01', today), ('6.01', tomorrow)]) {
        final intakes = await world.intakes(
          '$date 0:00',
          '${later(date, 1)} 0:00',
        );
        expect(rows(intakes), [
          for (final (time, _) in expected) '$date $time, доза 1',
        ]);
        expect(
          [for (final one in intakes) slotOf(one.key)],
          [for (final (_, index) in expected) old[index].slot],
        );
      }
    }

    test('П39.1 8:00 (взет) и 20:00 стават 14:00 и 20:00: 14:00 продължава '
        '8:00', () async {
      await check(
        ['8:00', '20:00'],
        ['14:00', '20:00'],
        today: [('20:00', 1)],
        tomorrow: [('14:00', 0), ('20:00', 1)],
      );
    });

    test('П39.2 8:00 (взет) и 20:00 стават 9:00 и 21:00', () async {
      await check(
        ['8:00', '20:00'],
        ['9:00', '21:00'],
        today: [('21:00', 1)],
        tomorrow: [('9:00', 0), ('21:00', 1)],
      );
    });

    test('П39.3 8:00 (взет) и 12:00 стават 12:00 и 16:00: 16:00 продължава '
        '8:00', () async {
      await check(
        ['8:00', '12:00'],
        ['12:00', '16:00'],
        today: [('12:00', 1)],
        tomorrow: [('12:00', 1), ('16:00', 0)],
      );
    });

    test('П39.4 сутрин 8:00 (взет) става обед 13:00: днес нищо', () async {
      await check(['сутрин'], ['обед'], today: [], tomorrow: [('13:00', 0)]);
    });
  });

  group('П40 пак избраното същото число дни', () {
    Future<void> check(
      Set<Chosen> chosen, {
      required String lastDay,
      required int count,
    }) async {
      final world = World('1.01 0:30');
      final plan = await world.create(
        draft(clock(['8:00']), end: const DraftDays(days: 7)),
      );
      world.moveTo('4.01 7:00');
      await world.takeAllFrom('1.01 0:30');
      await world.edit(
        plan,
        draft(
          clock(['8:00'], dose: pills(2)),
          end: const DraftDays(days: 7),
          chosen: chosen,
        ),
      );

      expect(
        await world.rings('4.01 0:00', '1.02 0:00'),
        daily(dates('4.01', count), ['8:00'], dose: 'доза 2'),
      );
      final phase = (await world.newest(plan)).timetable!.phases.single;
      expect(
        (phase as IntakePhase).end,
        DaysEnd(days: 7, lastDate: day(lastDay)),
      );
    }

    test('П40.1 доза 2, краят не е избиран: остава 7.01', () async {
      await check({}, lastDay: '7.01', count: 4);
    });

    test('П40.2 доза 2 и избрано пак „7 дни“: последният е 10.01', () async {
      await check({Chosen.end}, lastDay: '10.01', count: 7);
    });
  });

  group('П41 друг вид, брой или интервал', () {
    test('П41.1 8:00 (взет) и 20:00 стават 9:00, 14:00 и 21:00 от '
        'утре', () async {
      final (world, plan) = await _on5January(
        draft(clock(['8:00', '20:00'])),
        now: '10:00',
      );
      await world.take(plan, '5.01 8:00');
      final outcome = await world.edit(
        plan,
        draft(
          clock(['9:00', '14:00', '21:00'], dose: pills(2)),
          chosen: {Chosen.times, Chosen.count},
        ),
      );

      expect(outcome.movedToNextDay, isTrue);
      expect(outcome.effectiveFrom, at('6.01 0:00'));
      expect(await world.ringsOn('5.01'), ['5.01 20:00, доза 1']);
      expect(
        await world.ringsOn('6.01'),
        daily(['6.01'], ['9:00', '14:00', '21:00'], dose: 'доза 2'),
      );
    });

    test('П41.2 сутрин 8:00 (взет) става точен час 9:00: днес нищо', () async {
      final (world, plan) = await _on5January(
        draft(clock(['сутрин'])),
        now: '8:30',
      );
      await world.take(plan, '5.01 8:00');
      final outcome = await world.edit(
        plan,
        draft(clock(['9:00']), chosen: _times),
      );

      expect(outcome.movedToNextDay, isFalse);
      expect(await world.ringsOn('5.01'), isEmpty);
      expect(await world.ringsOn('6.01'), ['6.01 9:00, доза 1']);
    });

    test('П41.3 на 8 часа от 7:00 става от 9:00: 7:00 утре не идва', () async {
      final (world, plan) = await _on5January(
        draft(everyHours(8, '7:00')),
        now: '20:00',
      );
      await world.takeAllFrom('5.01 0:30');
      final outcome = await world.edit(
        plan,
        draft(everyHours(8, '9:00'), chosen: _times),
        from: _tomorrow,
      );

      expect(outcome.effectiveFrom, at('6.01 9:00'));
      expect(await world.rings('5.01 0:00', '8.01 0:00'), [
        '5.01 23:00, доза 1',
        '6.01 9:00, доза 1',
        '6.01 17:00, доза 1',
        '7.01 1:00, доза 1',
        '7.01 9:00, доза 1',
        '7.01 17:00, доза 1',
      ]);
    });

    test('П41.4 на 8 часа от 7:00 става от 22:00: утре 7:00 по стария и '
        '22:00 по новия', () async {
      final (world, plan) = await _on5January(
        draft(everyHours(8, '7:00')),
        now: '20:00',
      );
      await world.takeAllFrom('5.01 0:30');
      await world.edit(
        plan,
        draft(everyHours(8, '22:00'), chosen: _times),
        from: _tomorrow,
      );

      expect(await world.rings('5.01 0:00', '8.01 0:00'), [
        '5.01 23:00, доза 1',
        '6.01 7:00, доза 1',
        '6.01 22:00, доза 1',
        '7.01 6:00, доза 1',
        '7.01 14:00, доза 1',
        '7.01 22:00, доза 1',
      ]);
    });

    test('П41.5 на 48 часа в 8:00, взет на 5.01, става 9:00: 7.01 в '
        '9:00', () async {
      final (world, plan) = await _on5January(
        draft(everyHours(48, '8:00')),
        now: '10:00',
      );
      await world.take(plan, '5.01 8:00');
      await world.edit(
        plan,
        draft(everyHours(48, '9:00'), chosen: _times),
        from: _tomorrow,
      );

      expect(
        await world.rings('5.01 0:00', '10.01 0:00'),
        daily(['7.01', '9.01'], ['9:00']),
      );
    });

    test('П41.6 на 48 часа става на 72: 8.01 в 8:00, а 7.01 не идва', () async {
      final (world, plan) = await _on5January(
        draft(everyHours(48, '8:00')),
        now: '10:00',
      );
      await world.take(plan, '5.01 8:00');
      await world.edit(
        plan,
        draft(everyHours(72, '8:00'), chosen: {Chosen.interval}),
        from: _tomorrow,
      );

      expect(
        await world.rings('5.01 0:00', '12.01 0:00'),
        daily(['8.01', '11.01'], ['8:00']),
      );
    });

    test('П41.7 23:00 чака, първи час 1:00 от утре: новото започва на '
        '7.01', () async {
      final (world, plan) = await _on5January(
        draft(everyHours(8, '7:00')),
        now: '23:50',
      );
      await world.take(plan, '5.01 7:00');
      await world.take(plan, '5.01 15:00');
      await world.wait(plan, '5.01 23:00');
      final outcome = await world.edit(
        plan,
        draft(everyHours(8, '1:00'), chosen: _times),
        from: _tomorrow,
      );

      expect(outcome.effectiveFrom, at('7.01 1:00'));
      expect(await world.rings('5.01 0:00', '8.01 0:00'), [
        '5.01 23:00, доза 1',
        '6.01 7:00, доза 1',
        '6.01 15:00, доза 1',
        '7.01 1:00, доза 1',
        '7.01 9:00, доза 1',
        '7.01 17:00, доза 1',
      ]);
    });

    test('П41.8 точен час 9:00 става сутрин (8:00) в 8:30: днес 9:00, утре '
        '8:00', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '8:30',
      );
      final outcome = await world.edit(
        plan,
        draft(clock(['сутрин']), chosen: _times),
      );

      expect(outcome.movedToNextDay, isFalse);
      expect(await world.ringsOn('5.01'), ['5.01 9:00, доза 1']);
      expect(await world.ringsOn('6.01'), ['6.01 8:00, доза 1']);
    });

    test('П41.9 всеки ден става само в петък, във вторник в 8:30: днес '
        'нищо', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '8:30',
      );
      final outcome = await world.edit(
        plan,
        draft(
          clock(['9:00'], days: onDays({Weekday.friday})),
          chosen: {Chosen.kind},
        ),
      );

      expect(outcome.effectiveFrom, at('5.01 8:30'));
      expect(
        await world.rings('5.01 0:00', '16.01 0:00'),
        daily(['8.01', '15.01'], ['9:00']),
      );
    });

    test('П41.10 преди лягане в 0:30 става точен час 22:00 от утре', () async {
      final world = World('4.01 12:00');
      await world.newPerson();
      await world.hours(hoursSet(fourHours('8:00', '13:00', '20:00', '0:30')));
      final plan = await world.create(draft(clock(['преди лягане'])));
      world.moveTo('5.01 10:00');
      await world.take(plan, '5.01 0:30');
      await world.edit(
        plan,
        draft(clock(['22:00']), chosen: _times),
        from: _tomorrow,
      );

      final intakes = await world.intakes('5.01 1:00', '8.01 0:00');
      expect(rows(intakes), [
        '6.01 0:30, доза 1',
        '6.01 22:00, доза 1',
        '7.01 22:00, доза 1',
      ]);
      // 0:30 е към вечерта на 5.01 (BR2.3).
      expect(intakes.first.planDate, day('5.01'));
      expect(intakes[1].planDate, day('6.01'));
    });

    test('П41.11 спрян план в 9:00, нов график 8:00 в 8:30: от утре', () async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '8:10',
      );
      await world.stop(plan);
      world.moveTo('5.01 8:30');
      await world.edit(plan, draft(clock(['8:00']), chosen: _times));

      expect((await world.newest(plan)).status, PlanStatus.active);
      expect(await world.ringsOn('5.01'), isEmpty);
      expect(await world.ringsOn('6.01'), ['6.01 8:00, доза 1']);
    });

    test(
      'П41.12 поредица: А от 9:00 става 8:00 в 8:30: днес е в 9:00',
      () async {
        final (world, names, [a, b, c]) = await _sequence('9:00', now: '8:30');
        await world.edit(a, draft(clock(['8:00']), chosen: _times));

        final [today] = await world.intakes('5.01 0:00', '6.01 0:00');
        expect(rows([today], names: names), ['А 5.01 9:00, доза 1']);
        expect(_steps(today), [b, c]);
        expect(
          (today.followRule! as SequenceFollow).endsBefore,
          at('6.01 8:00'),
        );
        expect(await world.ringsOn('6.01', names: names), [
          'А 6.01 8:00, доза 1',
        ]);
        await world.take(a, '5.01 9:00');
        expect(await world.ringsOn('5.01', names: names), [
          'Б 5.01 9:10, доза 1',
        ]);
        await world.take(b, '5.01 9:10');
        expect(await world.ringsOn('5.01', names: names), [
          'В 5.01 9:20, доза 1',
        ]);
      },
    );

    test('П41.13 от утре А излиза и е на 8 часа от 20:00: 6.01 звъни сам и '
        'в 9:00', () async {
      final (world, names, [a, b, c]) = await _sequence('9:00', now: '14:00');
      await world.takeAllFrom('5.01 0:30');
      await world.apply(
        world.leaving(a, draft(everyHours(8, '20:00'), chosen: _newInterval)),
      );

      final next = await world.intakes('6.01 0:00', '7.01 0:00');
      expect(
        rows(next, names: names),
        unorderedEquals([
          'А 6.01 9:00, доза 1',
          'Б 6.01 9:00, доза 1',
          'А 6.01 20:00, доза 1',
        ]),
      );
      final alone = next.firstWhere((one) => planOf(one.key) == a);
      expect(alone.plannedAt, at('6.01 9:00'));
      expect(alone.followRule, isNull);
      final first = next.singleWhere((one) => planOf(one.key) == b);
      expect(_steps(first), [c]);
      expect(await world.ringsOn('7.01', names: names), [
        'А 7.01 4:00, доза 1',
        'Б 7.01 9:00, доза 1',
        'А 7.01 12:00, доза 1',
        'А 7.01 20:00, доза 1',
      ]);

      world.moveTo('6.01 9:05');
      await world.take(a, '6.01 9:00');
      expect(await world.ringsOn('6.01', plan: c), isEmpty);
      await world.take(b, '6.01 9:00');
      expect(await world.ringsOn('6.01', plan: c), ['6.01 9:10, доза 1']);
    });

    test('П41.14 от утре А излиза и е на 8 часа от 2:00: 6.01 не звъни, '
        'започва на 7.01', () async {
      final (world, names, [a, b, c]) = await _sequence('20:00', now: '14:00');
      await world.apply(
        world.leaving(a, draft(everyHours(8, '2:00'), chosen: _newInterval)),
      );

      final [today] = await world.intakes('5.01 14:00', '6.01 0:00');
      expect(rows([today], names: names), ['А 5.01 20:00, доза 1']);
      expect(_steps(today), [b, c]);
      world.moveTo('5.01 21:00');
      await world.take(a, '5.01 20:00');
      expect(await world.ringsOn('5.01', plan: b), ['5.01 20:10, доза 1']);
      await world.take(b, '5.01 20:10');
      expect(await world.ringsOn('5.01', plan: c), ['5.01 20:20, доза 1']);
      await world.take(c, '5.01 20:20');

      final [next] = await world.intakes('6.01 0:00', '7.01 0:00');
      expect(rows([next], names: names), ['Б 6.01 20:00, доза 1']);
      expect(_steps(next), [c]);
      expect(await world.ringsOn('7.01', names: names), [
        'А 7.01 2:00, доза 1',
        'А 7.01 10:00, доза 1',
        'А 7.01 18:00, доза 1',
        'Б 7.01 20:00, доза 1',
      ]);
    });

    test('П41.15 нов план 8:00, въведен в 21:00; в 21:10 става 22:00: звъни '
        'днес', () async {
      final world = World('29.12.2026 21:00');
      final plan = await world.create(draft(clock(['8:00'])));
      world.moveTo('29.12.2026 21:10');
      await world.edit(plan, draft(clock(['22:00']), chosen: _times));

      expect(await world.rings('29.12.2026 0:00', '31.12.2026 0:00'), [
        '29.12.2026 22:00, доза 1',
        '30.12.2026 22:00, доза 1',
      ]);
    });

    test('П41.16 спрян или без график, без скорошен прием: на 8 часа от '
        '7:00 дава и днешните 15:00 и 23:00', () async {
      for (final isStopped in [true, false]) {
        final world = World('3.01 0:30');
        final plan = await world.create(
          isStopped ? draft(clock(['9:00'])) : draftOf([]),
        );
        if (isStopped) {
          world.moveTo('3.01 8:00');
          await world.stop(plan);
        }
        world.moveTo('5.01 10:00');
        await world.edit(
          plan,
          draft(everyHours(8, '7:00'), chosen: _newInterval),
        );

        expect(
          await world.ringsOn('5.01'),
          daily(['5.01'], ['15:00', '23:00']),
          reason: 'спрян: $isStopped',
        );
        expect(
          await world.ringsOn('6.01'),
          daily(['6.01'], ['7:00', '15:00', '23:00']),
          reason: 'спрян: $isStopped',
        );
      }
    });

    /// План, взет в [taken] и спрян по-късно в същия час, става на 8 часа от
    /// 7:00, от днес.
    Future<World> stoppedAfter(String taken, {required String now}) async {
      final (world, plan) = await _on5January(
        draft(clock([taken])),
        now: taken.replaceFirst(':00', ':30'),
      );
      await world.take(plan, '5.01 $taken');
      await world.stop(plan);
      world.moveTo('5.01 $now');
      await world.edit(
        plan,
        draft(everyHours(8, '7:00'), chosen: _newInterval),
      );
      return world;
    }

    test('П41.17 спрян, последен прием в 14:00; в 15:00 на 8 часа: днес '
        '23:00', () async {
      final world = await stoppedAfter('14:00', now: '15:00');
      expect(await world.ringsOn('5.01'), ['5.01 23:00, доза 1']);
      expect(
        await world.ringsOn('6.01'),
        daily(['6.01'], ['7:00', '15:00', '23:00']),
      );
    });

    test('П41.18 спрян, последен прием в 18:00; в 19:00 на 8 часа: днес '
        'нищо', () async {
      final world = await stoppedAfter('18:00', now: '19:00');
      expect(await world.ringsOn('5.01'), isEmpty);
      expect(
        await world.ringsOn('6.01'),
        daily(['6.01'], ['7:00', '15:00', '23:00']),
      );
    });

    test('П41.19 спрян, взет днес в 8:00; в 8:30 става 9:00 и 20:00: от '
        'утре', () async {
      final (world, plan) = await _on5January(
        draft(clock(['8:00'])),
        now: '8:10',
      );
      await world.take(plan, '5.01 8:00');
      await world.stop(plan);
      world.moveTo('5.01 8:30');
      final outcome = await world.edit(
        plan,
        draft(clock(['9:00', '20:00']), chosen: {Chosen.times, Chosen.count}),
      );

      expect(outcome.movedToNextDay, isTrue);
      expect(await world.ringsOn('5.01'), isEmpty);
      expect(await world.ringsOn('6.01'), daily(['6.01'], ['9:00', '20:00']));
    });

    test('П41.20 спрян; в 21:00 на 29.12 става 8:00 за 7 дни: от 30.12 до '
        '5.01', () async {
      final world = World('27.12.2026 12:00');
      final plan = await world.create(draft(clock(['8:00'])));
      world.moveTo('28.12.2026 7:00');
      await world.stop(plan);
      world.moveTo('29.12.2026 21:00');
      await world.edit(
        plan,
        draft(
          clock(['8:00']),
          end: const DraftDays(days: 7),
          chosen: {Chosen.times, Chosen.end},
        ),
      );

      expect(
        await world.rings('29.12.2026 0:00', '1.02 0:00'),
        daily(dates('30.12.2026', 7), ['8:00']),
      );
      final timetable = (await world.newest(plan)).timetable!;
      expect(timetable.startDate, day('30.12.2026'));
      expect(
        (timetable.phases.single as IntakePhase).end,
        DaysEnd(days: 7, lastDate: day('5.01')),
      );
    });

    /// Нощен прием в 0:30 става друг вид място в същия час: всяка нощ от 5.01
    /// до 10.01 има точно един прием, когато и да е смяната.
    Future<void> everyNight(String before, String after) async {
      for (final now in ['0:10', '10:00', '23:50']) {
        for (final from in const <StartFrom>[FromToday(), _tomorrow]) {
          final world = World('4.01 12:00');
          await world.newPerson();
          await world.hours(
            hoursSet(fourHours('8:00', '13:00', '20:00', '0:30')),
          );
          final plan = await world.create(draft(clock([before])));
          world.moveTo('5.01 $now');
          final taken = await world.takeAllFrom('4.01 12:00');
          await world.edit(
            plan,
            draft(clock([after], dose: pills(2)), chosen: _times),
            from: from,
          );
          world.moveTo('10.01 12:00');
          taken.addAll(await world.takeAllFrom('4.01 12:00'));

          final reason = 'в $now, $from';
          expect(
            [for (final one in taken) local(one.plannedAt)],
            [for (final date in dates('5.01', 6)) '$date 0:30'],
            reason: reason,
          );
          // Започнатата нощ е по стария план, после новата доза остава.
          final doses = [for (final one in taken) doseText(one.dose)];
          expect(doses.first, 'доза 1', reason: reason);
          expect(doses.last, 'доза 2', reason: reason);
          expect(doses, [...doses]..sort(), reason: reason);
        }
      }
    }

    test('П41.21 преди лягане (0:30) става точен час 0:30: всяка нощ има '
        'един прием', () async {
      await everyNight('преди лягане', '0:30');
    });

    test('П41.22 точен час 0:30 става преди лягане (0:30): всяка нощ има '
        'един прием', () async {
      await everyNight('0:30', 'преди лягане');
    });
  });

  group('П42 три смени една след друга в един ден', () {
    /// Първите [count] от трите смени на прием в 9:00 с доза 1.
    Future<World> after(int count) async {
      final (world, plan) = await _on5January(
        draft(clock(['9:00'])),
        now: '8:30',
      );
      for (final (now, entered) in [
        ('8:30', draft(clock(['8:00']), chosen: _times)),
        ('8:45', draft(clock(['8:00'], dose: pills(2)))),
        ('8:50', draft(clock(['9:30'], dose: pills(2)), chosen: _times)),
      ].take(count)) {
        world.moveTo('5.01 $now');
        await world.edit(plan, entered);
      }
      return world;
    }

    test('П42.1 в 8:30 часът става 8:00', () async {
      final world = await after(1);
      expect(await world.ringsOn('5.01'), ['5.01 9:00, доза 1']);
      expect(await world.ringsOn('6.01'), ['6.01 8:00, доза 1']);
    });

    test('П42.2 после в 8:45 дозата става 2', () async {
      final world = await after(2);
      expect(await world.ringsOn('5.01'), ['5.01 9:00, доза 2']);
      expect(await world.ringsOn('6.01'), ['6.01 8:00, доза 2']);
    });

    test('П42.3 после в 8:50 часът става 9:30', () async {
      final world = await after(3);
      expect(await world.ringsOn('5.01'), ['5.01 9:30, доза 2']);
      expect(await world.ringsOn('6.01'), ['6.01 9:30, доза 2']);
    });
  });

  group('П56 на 5 часа от 8:00 на 26.12', () {
    const from = '26.12.2026 7:00';
    const until = '31.12.2026 0:00';

    /// Планът и приемите му без промяна: 8:00, 13:00, 18:00 и нататък.
    Future<(World, PlanId, List<DueIntake>)> unchanged() async {
      final world = World(from);
      final plan = await world.create(draft(everyHours(5, '8:00')));
      final all = await world.intakes(from, until);
      expect(
        [for (final one in all) one.plannedAt],
        [
          for (
            var moment = at('26.12.2026 8:00').ms;
            moment < at(until).ms;
            moment += 5 * _hour
          )
            Moment(moment),
        ],
      );
      return (world, plan, all);
    }

    List<(DueKey, Moment)> keys(Iterable<DueIntake> intakes) => [
      for (final one in intakes) (one.key, one.plannedAt),
    ];

    test(
      'П56.1 на 27.12 дозата се сменя от утре: часовете са същите',
      () async {
        final (world, plan, before) = await unchanged();
        world.moveTo('27.12.2026 12:00');
        await world.takeAllFrom(from);
        await world.edit(
          plan,
          draft(everyHours(5, '8:00', dose: pills(2))),
          from: _tomorrow,
        );

        final after = await world.intakes(from, until, history: const []);
        expect(keys(after), keys(before));
        final midnight = at('28.12.2026 0:00');
        expect(
          [for (final one in after) one.dose],
          [
            for (final one in before)
              one.plannedAt.ms < midnight.ms ? storedPills(1) : storedPills(2),
          ],
        );
        expect(after.last.dose, storedPills(2));
      },
    );

    test('П56.2 пауза на 27.12 и „Продължи“ на 28.12: часовете са '
        'същите', () async {
      final (world, plan, before) = await unchanged();
      world.moveTo('27.12.2026 12:00');
      await world.takeAllFrom(from);
      await world.pause(plan);
      world.moveTo('28.12.2026 12:00');
      await world.resume(plan);

      final after = await world.intakes(from, until, history: const []);
      expect(
        keys(after),
        keys([
          for (final one in before)
            if (one.plannedAt.ms < at('27.12.2026 12:00').ms ||
                one.plannedAt.ms > at('28.12.2026 12:00').ms)
              one,
        ]),
      );
      expect(after.length, lessThan(before.length));
    });
  });

  test('П61 десет минали приема с доза 1; от утре дозата е 2', () async {
    final world = World('1.01 0:30');
    final plan = await world.create(draft(clock(['9:00', '21:00'])));
    world.moveTo('6.01 8:00');
    expect(await world.takeAllFrom('1.01 0:30'), hasLength(10));
    await world.edit(
      plan,
      draft(clock(['9:00', '21:00'], dose: pills(2))),
      from: _tomorrow,
    );

    // Минали и днешни с доза 1, утрешни с 2.
    expect(await world.rings('1.01 0:30', '8.01 0:00', history: const []), [
      ...daily(dates('1.01', 6), ['9:00', '21:00']),
      ...daily(['7.01'], ['9:00', '21:00'], dose: 'доза 2'),
    ]);
  });

  group('П64 край след 10 приема, а денят на отговорен прием е махнат', () {
    const fridays = ['8.01', '15.01', '22.01', '29.01', '5.02'];

    Future<(World, PlanId)> tenIntakes(
      DraftDaysOf days, {
      required String now,
    }) async {
      final world = World('1.01 0:30');
      final plan = await world.create(
        draft(clock(['9:00'], days: days), end: const DraftCount(count: 10)),
      );
      world.moveTo('5.01 $now');
      await world.takeAllFrom('1.01 0:30');
      return (world, plan);
    }

    Future<ChangeOutcome> onlyFriday(
      World world,
      PlanId plan, {
      Set<Chosen> chosen = const {},
    }) => world.edit(
      plan,
      draft(
        clock(['9:00'], days: onDays({Weekday.friday})),
        end: const DraftCount(count: 10),
        chosen: chosen,
      ),
    );

    /// Последният прием е на 5.02, и на 4.02, когато четирите са взети.
    Future<void> expectLastOn5February(World world, PlanId plan) async {
      world.moveTo('4.02 12:00');
      expect(
        rows(await world.takeAllFrom('8.01 0:00')),
        daily(fridays.take(4), ['9:00']),
      );
      for (final from in ['4.02 12:00', '1.01 0:00']) {
        final [last] = await world.intakes(from, '1.04 0:00');
        expect(rows([last]), ['5.02 9:00, доза 1'], reason: 'от $from');
        expect(last.nextIntakeAt, isNull);
      }
      world.moveTo('5.02 10:00');
      await world.take(plan, '5.02 9:00');
      final after = await world.next(plan, '5.02 10:00');
      expect(after.intakes, isEmpty);
      expect(after.notComputed, isEmpty);
    }

    test('П64.1 на 5.01 е взет в 8:30, в 8:40 остава само петък', () async {
      final (world, plan) = await tenIntakes(
        onDays(Weekday.values.toSet()),
        now: '8:40',
      );
      await world.take(plan, '5.01 9:00', takenAt: '5.01 8:30');
      await onlyFriday(world, plan);

      expect(
        await world.rings('5.01 0:00', '1.04 0:00'),
        daily(fridays, ['9:00']),
      );
      await expectLastOn5February(world, plan);
    });

    test('П64.2 на 5.01 чака, в 9:10 остава само петък', () async {
      final (world, plan) = await tenIntakes(
        onDays(Weekday.values.toSet()),
        now: '8:50',
      );
      world.moveTo('5.01 9:10');
      await world.wait(plan, '5.01 9:00');
      await onlyFriday(world, plan);

      expect(
        await world.rings('5.01 0:00', '1.04 0:00'),
        daily(['5.01', ...fridays], ['9:00']),
      );
      await world.noAnswer(plan, '5.01 9:00', recorded: '5.01 10:00');
      await expectLastOn5February(world, plan);
    });

    test('П64а видът се сменя от „всеки ден“: новото е от 6.01', () async {
      final (world, plan) = await tenIntakes(
        const DraftEveryDay(),
        now: '8:40',
      );
      await world.take(plan, '5.01 9:00', takenAt: '5.01 8:30');
      final outcome = await onlyFriday(world, plan, chosen: {Chosen.kind});

      expect(outcome.movedToNextDay, isTrue);
      expect(outcome.effectiveFrom, at('6.01 0:00'));
      expect(
        await world.rings('5.01 0:00', '1.04 0:00'),
        daily(fridays, ['9:00']),
      );
      await expectLastOn5February(world, plan);
    });
  });

  test('П67 нова промяна се сравнява с днешния график, а не с '
      'предстоящия', () async {
    final world = World('4.01 0:30');
    final plan = await world.create(draft(clock(['8:00', '20:00'])));
    final [morning, evening] = await world.intakes('4.01 0:30', '5.01 0:00');
    world.moveTo('4.01 12:00');
    await world.take(plan, '4.01 8:00');
    await world.edit(
      plan,
      draft(
        clock(['9:00', '14:00', '21:00']),
        chosen: {Chosen.times, Chosen.count},
      ),
      from: FromDate(date: day('10.01')),
    );
    world.moveTo('5.01 10:00');
    await world.takeAllFrom('4.01 0:30');
    final outcome = await world.edit(
      plan,
      draft(clock(['7:00', '20:00']), chosen: _times),
      from: _tomorrow,
    );

    expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
    expect(outcome.effectiveFrom, at('6.01 0:00'));
    final intakes = await world.intakes('5.01 0:00', '13.01 0:00');
    expect(rows(intakes), [
      '5.01 20:00, доза 1',
      ...daily(dates('6.01', 7), ['7:00', '20:00']),
    ]);
    // 7:00 пази мястото на 8:00.
    for (final one in intakes) {
      final isMorning = one.setTime == hour('7:00');
      expect(one.slot, isMorning ? morning.slot : evening.slot);
    }
  });

  test('П72 21 дни прием и 7 почивка: пауза не мести цикъла', () async {
    final world = World('1.01 0:30');
    final plan = await world.create(cycle(21, 7, clock(['9:00'])));
    world.moveTo('10.01 10:00');
    await world.takeAllFrom('1.01 0:30');
    await world.pause(plan);
    world.moveTo('12.01 10:00');
    await world.resume(plan);

    expect(
      await world.rings('10.01 10:00', '31.01 0:00'),
      daily([...dates('13.01', 9), '29.01', '30.01'], ['9:00']),
    );
    expect(
      (await world.due(plan, '21.01 9:00')).nextIntakeAt,
      at('29.01 9:00'),
    );
  });

  group('П80 пак избраният същият край не мести няколко фази и цикъл', () {
    test('П80.1 3 таблетки за 5 дни, после 2, после 1; на 7.01 пак „5 '
        'дни“', () async {
      final world = World('1.01 0:30');
      PlanDraft entered({Set<Chosen> chosen = const {}}) => draftOf([
        for (final count in [3, 2, 1])
          DraftIntakes(
            end: const DraftDays(days: 5),
            rule: clock(['9:00'], dose: pills(count)),
          ),
      ], chosen: chosen);
      final plan = await world.create(entered());
      world.moveTo('7.01 7:00');
      await world.takeAllFrom('1.01 0:30');
      await world.edit(plan, entered(chosen: {Chosen.end}));

      expect(await world.rings('7.01 0:00', '1.03 0:00'), [
        ...daily(dates('7.01', 4), ['9:00'], dose: 'доза 2'),
        ...daily(dates('11.01', 5), ['9:00']),
      ]);
    });

    test('П80.2 цикъл 21/7; на 10.01 пак „21 дни“', () async {
      final world = World('1.01 0:30');
      final plan = await world.create(cycle(21, 7, clock(['9:00'])));
      world.moveTo('10.01 7:00');
      await world.takeAllFrom('1.01 0:30');
      await world.edit(
        plan,
        cycle(21, 7, clock(['9:00']), chosen: {Chosen.end}),
      );

      // Прием до 21.01, после от 29.01 до 18.02 и пак от 26.02.
      expect(
        await world.rings('10.01 0:00', '27.02 0:00'),
        daily(
          [...dates('10.01', 12), ...dates('29.01', 21), '26.02'],
          ['9:00'],
        ),
      );
    });
  });

  group('П84 смяна, след която до края няма нито един прием', () {
    /// Всеки ден в 8:00 от понеделник, 4.01, до петък, 8.01; сега е сряда и
    /// приемът в 8:00 е взет.
    Future<(World, PlanId)> onWednesday() async {
      final world = World('4.01 0:30');
      final plan = await world.create(
        draft(clock(['8:00']), end: const DraftDays(days: 5)),
      );
      world.moveTo('6.01 9:00');
      await world.takeAllFrom('4.01 0:30');
      return (world, plan);
    }

    final onSundays = clock(['8:00'], days: onDays({Weekday.sunday}));
    const refused = [(ProblemCode.noIntakes, 'phases')];

    test('П84.1 дните стават само неделя, а краят остава петък: '
        'отказ', () async {
      final (world, plan) = await onWednesday();
      final problems = await world.refuse(
        world.editing(plan, draft(onSundays, end: const DraftDays(days: 5))),
      );
      expect(codes(problems), refused);
      expect(
        await world.rings('6.01 9:00', '1.02 0:00'),
        daily(['7.01', '8.01'], ['8:00']),
        reason: 'старият график остава',
      );
    });

    test('П84.2 същото с край в неделя: записва се и звъни на 10.01', () async {
      final (world, plan) = await onWednesday();
      await world.edit(
        plan,
        draft(
          onSundays,
          end: DraftDate(lastDate: day('10.01')),
          chosen: {Chosen.end},
        ),
      );
      expect(
        await world.rings('6.01 9:00', '1.02 0:00'),
        daily(['10.01'], ['8:00']),
      );
    });

    test('П84.3 само краят става днес, след последния прием: записва се и '
        'повече не звъни', () async {
      final (world, plan) = await onWednesday();
      await world.edit(
        plan,
        draft(
          clock(['8:00']),
          end: DraftDate(lastDate: day('6.01')),
          chosen: {Chosen.end},
        ),
      );
      expect(await world.rings('6.01 9:00', '1.02 0:00'), isEmpty);
    });

    test('П84.4 цикъл с по 3 приема и 2 дни почивка става обикновен курс '
        'без нов край: отказ', () async {
      const threeIntakes = DraftCount(count: 3);
      final world = World('1.01 0:30');
      final plan = await world.create(
        draftOf([
          DraftIntakes(end: threeIntakes, rule: clock(['9:00'])),
          const DraftRest(end: DraftDays(days: 2)),
        ], repeats: true),
      );
      world.moveTo('12.01 10:00');
      await world.takeAllFrom('1.01 0:30');
      final problems = await world.refuse(
        world.editing(plan, draft(clock(['9:00']), end: threeIntakes)),
      );
      expect(codes(problems), refused);
    });

    test('П84.5 поредица за 5 дни, дните стават само неделя: отказ', () async {
      const fiveDays = DraftDays(days: 5);
      final world = World('4.01 0:30');
      final plans = await world.createAll([
        draft(clock(['8:00']), end: fiveDays),
        draft(afterPrevious(10), end: fiveDays),
      ]);
      world.moveTo('6.01 9:00');
      await world.takeAllFrom('4.01 0:30');
      final problems = await world.refuse(
        world.editingSequence(plans.first, [
          (plans.first, draft(onSundays, end: fiveDays)),
          (plans.last, draft(afterPrevious(10), end: fiveDays)),
        ]),
      );
      expect(codes(problems).toSet(), refused.toSet());
    });
  });
}
