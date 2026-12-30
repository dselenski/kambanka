@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/scenes.dart';

/// Капки А в 9:00, Б и В през 10 минути, от 5.01.
Future<Sequence> _drops() => Sequence.create('5.01 0:30');

/// Ключът и моментът на приемите, които няма да звънят.
Set<(DueKey, Moment)> _expired(IntakeForecast forecast) {
  for (final one in forecast.expired) {
    expect(one.followRule, isNull);
  }
  expect({
    for (final one in forecast.expired) one.key,
  }, hasLength(forecast.expired.length));
  return {for (final one in forecast.expired) (one.key, one.plannedAt)};
}

/// Подробностите на всяко място във версията.
List<SlotDetails> _details(PlanVersion version) =>
    switch ((version.timetable!.phases.single as IntakePhase).rule) {
      FixedHoursRule(:final slots) => [for (final one in slots) one.details],
      AfterPreviousRule(:final slot) => [slot.details],
      _ => fail('Друг вид правило.'),
    };

void main() {
  group('П44 поредица А, Б, В', () {
    test('П44.1 А взето в 9:02, Б взето в 9:15: Б в 9:12, В в 9:25', () async {
      final it = await _drops();
      final [first] = await it.world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([first], names: it.names), ['А 5.01 9:00, доза 1']);
      expect(plansAfter(first), [it.b, it.c]);
      expect((first.followRule! as SequenceFollow).endsBefore, at('6.01 9:00'));

      it.world.moveTo('5.01 9:20');
      await it.world.take(it.a, '5.01 9:00', takenAt: '5.01 9:02');
      final [second] = await it.world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([second], names: it.names), ['Б 5.01 9:12, доза 1']);
      expect(second.startedBy, first.key);
      expect(plansAfter(second), [it.c]);

      await it.world.take(it.b, '5.01 9:12', takenAt: '5.01 9:15');
      final [third] = await it.world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([third], names: it.names), ['В 5.01 9:25, доза 1']);
      expect(third.startedBy, second.key);
      expect(third.followRule, isNull);
      expect(
        [second.key, third.key],
        [for (final one in stepsOf(first)) one.key],
      );
    });

    test('П44.2 А пропуснато, записано в 9:30: Б в 9:40, В след Б', () async {
      final it = await _drops();
      it.world.moveTo('5.01 9:45');
      await it.world.skip(it.a, '5.01 9:00', recorded: '5.01 9:30');
      expect(await it.on('5.01'), ['Б 5.01 9:40, доза 1']);
      await it.world.take(it.b, '5.01 9:40', takenAt: '5.01 9:41');
      expect(await it.on('5.01'), ['В 5.01 9:51, доза 1']);
    });

    test('П44.3 А вписано в 9:04 като взето в 9:00: Б в 9:10', () async {
      final it = await _drops();
      it.world.moveTo('5.01 9:04');
      await it.world.take(it.a, '5.01 9:00', recorded: '5.01 9:04');
      expect(await it.on('5.01'), ['Б 5.01 9:10, доза 1']);
      await it.world.take(it.b, '5.01 9:10');
      expect(await it.on('5.01'), ['В 5.01 9:20, доза 1']);
    });

    test('П44.4 А взето и после отменено: само А чака', () async {
      final it = await _drops();
      it.world.moveTo('5.01 9:05');
      final taken = await it.world.take(
        it.a,
        '5.01 9:00',
        takenAt: '5.01 9:02',
      );
      it.world.answer(taken, const Waiting(), at('5.01 9:05'));

      final [waiting] = await it.world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([waiting], names: it.names), ['А 5.01 9:00, доза 1']);
      expect(waiting.key, taken.key);
      expect(plansAfter(waiting), [it.b, it.c]);
    });

    test('П44.5 Б отбелязано взето в 8:40, А взето в 9:03: В в 9:13', () async {
      final it = await _drops();
      it.world.moveTo('5.01 8:40');
      final before = await it.world.due(it.a, '5.01 9:00');
      final early = stepsOf(before).first;
      it.world.history = [
        LastIntake(
          plan: it.b,
          key: early.key,
          version: early.version,
          state: Taken(takenAt: at('5.01 8:40')),
          recordedAt: at('5.01 8:40'),
        ),
      ];
      final [first] = await it.world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([first], names: it.names), ['А 5.01 9:00, доза 1']);
      expect(plansAfter(first), [it.c]);

      it.world.moveTo('5.01 9:03');
      await it.world.take(it.a, '5.01 9:00', takenAt: '5.01 9:03');
      final [last] = await it.world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([last], names: it.names), ['В 5.01 9:13, доза 1']);
      expect(last.startedBy, first.key);
    });

    test('П44.6 А взето в 9:02, в 9:05 изчакването за Б става 20 минути: '
        'днес по стария план', () async {
      final it = await _drops();
      it.world.moveTo('5.01 9:05');
      await it.world.take(it.a, '5.01 9:00', takenAt: '5.01 9:02');
      final before = await it.world.due(it.b, '5.01 9:12');
      final outcome = await it.world.edit(
        it.b,
        draft(afterPrevious(20, dose: pills(2))),
      );

      expect(outcome.sequenceFinishesOld, isTrue);
      final [today] = await it.world.intakes('5.01 0:00', '6.01 0:00');
      expect(rows([today], names: it.names), ['Б 5.01 9:12, доза 1']);
      expect(today.key, before.key);
      expect(today.version, before.version);
      await it.world.take(it.b, '5.01 9:12');
      expect(await it.on('5.01'), ['В 5.01 9:22, доза 1']);

      final [tomorrow] = await it.world.intakes('6.01 0:00', '7.01 0:00');
      expect(rows([tomorrow], names: it.names), ['А 6.01 9:00, доза 1']);
      expect(
        [for (final one in stepsOf(tomorrow)) (one.plan, one.dose)],
        [(it.b, storedPills(2)), (it.c, storedPills(1))],
      );
      expect(
        [for (final one in stepsOf(tomorrow)) one.afterTakenMinutes],
        [20, 10],
      );
    });

    test('П44.7 А взето в 9:02, после „Пауза“: Б и В не звънят', () async {
      final it = await _drops();
      it.world.moveTo('5.01 9:05');
      await it.world.take(it.a, '5.01 9:00', takenAt: '5.01 9:02');
      await it.world.pause(it.a);

      final result = await it.world.forecast('5.01 0:00', '8.01 0:00');
      expect(result.intakes, isEmpty);
      // Прием в пауза не е „няма отговор“ (BR6.8).
      expect(result.expired, isEmpty);
      expect(result.notComputed, isEmpty);
      for (final plan in it.plans) {
        expect((await it.world.newest(plan)).status, PlanStatus.paused);
      }
    });

    test('П44.8 А отложено до 8:50 на 6.01 и взето тогава: Б и В за 5.01 са '
        '„няма отговор“ в 9:00', () async {
      final it = await _drops();
      final first = await it.world.due(it.a, '5.01 9:00');
      it.world.moveTo('6.01 8:55');
      it.world.answer(first, Taken(takenAt: at('6.01 8:50')), at('6.01 8:50'));

      final result = await it.world.forecast('6.01 0:00', '7.01 0:00');
      expect(rows(result.intakes, names: it.names), ['А 6.01 9:00, доза 1']);
      expect(_expired(result), {
        for (final one in stepsOf(first)) (one.key, at('6.01 9:00')),
      });
      it.world.moveTo('6.01 9:05');
      await it.world.take(it.a, '6.01 9:00', takenAt: '6.01 9:01');
      expect(await it.on('6.01'), ['Б 6.01 9:11, доза 1']);
    });

    test('П44.9 изключен от 3.01, включен на 6.01 в 8:00: старите не '
        'звънят', () async {
      final it = await Sequence.create('2.01 12:00');
      it.world.moveTo('6.01 8:00');
      final dropped = <DueKey>[];
      for (final date in ['3.01', '4.01', '5.01']) {
        final first = await it.world.due(it.a, '$date 9:00');
        dropped.addAll([for (final one in stepsOf(first)) one.key]);
        await it.world.noAnswer(
          it.a,
          '$date 9:00',
          recorded: '6.01 8:00',
          late: true,
        );
      }

      final result = await it.world.forecast('6.01 0:00', '7.01 0:00');
      expect(rows(result.intakes, names: it.names), ['А 6.01 9:00, доза 1']);
      expect(dropped, hasLength(6));
      expect(_expired(result), {
        for (final one in dropped) (one, at('6.01 8:00')),
      });
      it.world.moveTo('6.01 9:01');
      await it.world.take(it.a, '6.01 9:00');
      expect(await it.on('6.01'), ['Б 6.01 9:10, доза 1']);
      await it.world.take(it.b, '6.01 9:10');
      expect(await it.on('6.01'), ['В 6.01 9:20, доза 1']);
    });

    test('П44.10 изключен от 8:50 до 10:30 същия ден: Б в 10:40, В след '
        'Б', () async {
      final it = await _drops();
      it.world.moveTo('5.01 10:30');
      await it.world.noAnswer(it.a, '5.01 9:00', recorded: '5.01 10:30');
      final result = await it.world.forecast('5.01 0:00', '6.01 0:00');
      expect(rows(result.intakes, names: it.names), ['Б 5.01 10:40, доза 1']);
      expect(result.expired, isEmpty);
      await it.world.take(it.b, '5.01 10:40');
      expect(await it.on('5.01'), ['В 5.01 10:50, доза 1']);
    });

    test('П44.11 А взето в 9:02, човекът скрит в 9:05 и върнат в 9:08: Б и '
        'В не звънят', () async {
      final it = await _drops();
      it.world.moveTo('5.01 9:05');
      await it.world.take(it.a, '5.01 9:00', takenAt: '5.01 9:02');
      await it.world.hide();
      it.world.moveTo('5.01 9:08');
      await it.world.show();

      expect(await it.on('5.01'), isEmpty);
      expect(await it.on('6.01'), ['А 6.01 9:00, доза 1']);
      // Както при пауза, това не е „няма отговор“ и след новото начало.
      for (final until in ['6.01 0:00', '7.01 0:00']) {
        final result = await it.world.forecast('5.01 0:00', until);
        expect(result.expired, isEmpty);
        expect(result.notComputed, isEmpty);
      }
    });
  });

  group('П45 курсът на лекарство от поредицата свърши', () {
    const week = DraftDays(days: 7);
    const forever = DraftNoEnd();

    /// Дните от 1 до 7.01 са с трите лекарства, а 8.01 е [after].
    Future<List<DueIntake>> check(
      List<DraftEnd> ends, {
      required List<String> after,
    }) async {
      final it = await Sequence.create(
        '1.01 0:30',
        endA: ends[0],
        endB: ends[1],
        endC: ends[2],
      );
      for (final date in dates('1.01', 7)) {
        expect(rows(await it.takeDay(date), names: it.names), [
          'А $date 9:00, доза 1',
          'Б $date 9:10, доза 1',
          'В $date 9:20, доза 1',
        ]);
      }
      final last = await it.takeDay('8.01');
      expect(rows(last, names: it.names), [
        for (final one in after) '$one, доза 1',
      ]);
      return last;
    }

    test('П45.1 А 7 дни: от осмия Б в 9:00, В в 9:10', () async {
      final [first, _] = await check(
        [week, forever, forever],
        after: ['Б 8.01 9:00', 'В 8.01 9:10'],
      );
      // Първото участващо идва в началния час, без изчакване (BR5.9).
      expect(first.setTime, hour('9:00'));
      expect(first.planDate, day('8.01'));
      expect(first.startedBy, isNull);
    });

    test('П45.2 Б 7 дни: от осмия А в 9:00, В в 9:10', () async {
      await check(
        [forever, week, forever],
        after: ['А 8.01 9:00', 'В 8.01 9:10'],
      );
    });

    test('П45.3 А и Б 7 дни: от осмия само В, в 9:00', () async {
      final [only] = await check([week, week, forever], after: ['В 8.01 9:00']);
      expect(only.followRule, isNull);
    });

    test('П45.4 трите са 7 дни: от осмия няма нищо', () async {
      await check([week, week, week], after: []);
    });
  });

  test('П65 Б е с край след 10 приема: на единадесетия ден В идва 10 минути '
      'след А', () async {
    final it = await Sequence.create(
      '1.01 0:30',
      endB: const DraftCount(count: 10),
    );
    for (final date in dates('1.01', 10)) {
      expect(rows(await it.takeDay(date), names: it.names), [
        'А $date 9:00, доза 1',
        'Б $date 9:10, доза 1',
        'В $date 9:20, доза 1',
      ]);
    }
    expect(rows(await it.takeDay('11.01'), names: it.names), [
      'А 11.01 9:00, доза 1',
      'В 11.01 9:10, доза 1',
    ]);
  });

  group('П66 почивка в поредица', () {
    test('П66.1 нова поредица, в която Б е 21/7: отказ', () async {
      final world = World('5.01 0:30');
      final problems = await world.refuse(
        world.creating([
          draft(clock(['9:00'])),
          cycle(21, 7, afterPrevious(10)),
          draft(afterPrevious(10)),
        ]),
      );
      final problem = problems.single;
      expect(problem.code, ProblemCode.restInSequence);
      expect(problem.draft, 1);
    });

    test('П66.2 почивка за Б, което вече е в поредица: отказ', () async {
      final it = await _drops();
      final rest = cycle(21, 7, afterPrevious(10));
      for (final change in <PlanChange>[
        it.world.editing(it.b, rest),
        it.world.editingSequence(it.a, [
          (it.a, draft(clock(['9:00']))),
          (it.b, rest),
          (it.c, draft(afterPrevious(10))),
        ]),
      ]) {
        final problems = await it.world.refuse(change);
        expect(
          [for (final one in problems) one.code],
          [ProblemCode.restInSequence],
        );
      }
    });

    test('П66.3 почивката е на А: записва се и в дните ѝ повторение '
        'няма', () async {
      final world = World('1.01 0:30');
      final [a, b, c] = await world.createAll([
        cycle(21, 7, clock(['9:00'])),
        draft(afterPrevious(10)),
        draft(afterPrevious(10)),
      ]);
      final intakes = await world.intakes('1.01 0:00', '3.02 0:00');
      expect(rows(intakes, names: {a: 'А', b: 'Б', c: 'В'}), [
        for (final date in [...dates('1.01', 21), ...dates('29.01', 5)])
          'А $date 9:00, доза 1',
      ]);
      expect(plansAfter(intakes.first), [b, c]);
      world.moveTo('21.01 23:00');
      expect(rows(await world.takeAllFrom('21.01 0:00')), [
        '21.01 9:00, доза 1',
        '21.01 9:10, доза 1',
        '21.01 9:20, доза 1',
      ]);
      world.moveTo('22.01 23:00');
      expect(await world.takeAllFrom('22.01 0:00'), isEmpty);
    });
  });

  group('П81 лекарство излиза от поредица', () {
    Future<Sequence> beforeLeaving() async {
      final it = await _drops();
      it.world.moveTo('5.01 14:00');
      await it.world.takeAllFrom('5.01 0:30');
      return it;
    }

    final fresh = draft(sinceLast(8), chosen: {Chosen.kind, Chosen.interval});

    test('П81.1 Б става „според последния прием“ без първи час: отказ с полето firstAt', () async {
      final it = await beforeLeaving();
      final problems = await it.world.refuse(it.world.leaving(it.b, fresh));
      expect(codes(problems), [(ProblemCode.noFirstTime, 'firstAt')]);
    });

    test('П81.2 същото с първи час утре в 14:00: първият прием на Б е '
        'тогава', () async {
      final it = await beforeLeaving();
      await it.world.apply(
        it.world.leaving(it.b, fresh, firstAt: at('6.01 14:00')),
      );

      final [first, left] = await it.world.intakes('6.01 0:00', '7.01 0:00');
      expect(rows([first, left], names: it.names), [
        'А 6.01 9:00, доза 1',
        'Б 6.01 14:00, доза 1',
      ]);
      expect(plansAfter(first), [it.c]);
      expect(left.key, isA<NumberedKey>());
      expect((left.followRule! as IntervalFollow).everyMinutes, 480);
    });

    test('П81.3 от поредица с две лекарства остава обикновен план в същите '
        'дни и с началния час', () async {
      final days = onDays({Weekday.tuesday, Weekday.thursday});
      for (final leavesFirst in [true, false]) {
        final world = World('5.01 0:30');
        final [a, b] = await world.createAll([
          draft(clock(['9:00'], days: days)),
          draft(afterPrevious(10, dose: pills(2))),
        ]);
        world.moveTo('5.01 14:00');
        expect(await world.takeAllFrom('5.01 0:30'), hasLength(2));
        final (gone, kept, dose) = leavesFirst ? (a, b, 2) : (b, a, 1);
        await world.apply(
          world.leaving(
            gone,
            draft(
              clock(['15:00'], dose: pills(3)),
              chosen: {Chosen.kind, Chosen.times},
            ),
          ),
        );

        final version = await world.newest(kept);
        expect(version.effectiveFrom, at('6.01 0:00'));
        expect(version.sequence, isNull);
        expect((await world.newest(gone)).sequence, isNull);
        final rule =
            (version.timetable!.phases.single as IntakePhase).rule as ClockRule;
        expect(
          rule.days,
          OnWeekdays(weekdays: {Weekday.tuesday, Weekday.thursday}),
        );
        expect(rule.slots.single.at, slotTime('9:00'));
        expect(rule.slots.single.dose, SameDose(dose: storedPills(dose)));

        // 7.01 е четвъртък, 12.01 е вторник.
        final intakes = await world.intakes(
          '6.01 0:00',
          '13.01 0:00',
          plan: kept,
        );
        expect(
          rows(intakes),
          daily(['7.01', '12.01'], ['9:00'], dose: 'доза $dose'),
        );
        for (final one in intakes) {
          expect(one.setTime, hour('9:00'));
          expect(one.startedBy, isNull);
          expect(one.followRule, isNull);
        }
        expect(
          await world.rings('6.01 0:00', '13.01 0:00', plan: gone),
          daily(dates('6.01', 7), ['15:00'], dose: 'доза 3'),
        );
      }
    });
  });

  group('П82 мястото на тялото остава при всеки вид график', () {
    test('П82.1 капки 10 минути след А, „ляво око“', () async {
      final world = World('5.01 0:30');
      final details = SlotDetails(bodySites: ['ляво око']);
      DraftRule drops(int dose) => DraftAfterPrevious(
        waitMinutes: 10,
        dose: pills(dose),
        details: details,
      );
      final [_, b] = await world.createAll([
        draft(clock(['9:00'])),
        draft(drops(1)),
      ]);
      expect(_details(await world.newest(b)), [details]);
      world.moveTo('5.01 8:00');
      await world.edit(b, draft(drops(2)));

      final versions = (await world.plan(b)).versions;
      expect(versions, hasLength(2));
      expect(
        [for (final one in versions) ..._details(one)],
        [details, details],
      );
    });

    test('П82.2 капки на 8 часа, „дясно око“', () async {
      final world = World('5.01 0:30');
      final details = SlotDetails(bodySites: ['дясно око']);
      DraftRule drops(int dose) => DraftEveryHours(
        everyMinutes: 480,
        firstTime: hour('7:00'),
        dose: pills(dose),
        details: details,
      );
      final plan = await world.create(draft(drops(1)));
      // 7:00, 15:00 и 23:00 са три места.
      expect(_details(await world.newest(plan)), List.filled(3, details));
      world.moveTo('5.01 6:00');
      await world.edit(plan, draft(drops(2)));

      final versions = (await world.plan(plan)).versions;
      expect(versions, hasLength(2));
      for (final one in versions) {
        expect(_details(one), List.filled(3, details));
      }
    });
  });
}
