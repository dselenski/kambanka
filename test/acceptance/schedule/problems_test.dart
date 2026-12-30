@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/scenes.dart';

const _now = '5.01 0:30';

/// Проблемите при запис на нов план или нова поредица; записи няма.
Future<List<ScheduleProblem>> _refused(
  List<PlanDraft> drafts, {
  Moment? firstAt,
}) {
  final world = World(_now);
  return world.refuse(world.creating(drafts, firstAt: firstAt));
}

List<ProblemCode> _codesOf(List<ScheduleProblem> problems) => [
  for (final one in problems) one.code,
];

/// График в 9:00 в дните, при които първият не е избран.
PlanDraft _noFirstDay(DraftDaysOf days) => draft(clock(['9:00'], days: days));

/// П77: точният код за всеки непълен или невъзможен график.
void main() {
  test('П77.1 липсва час: noTimes', () async {
    final empty = draft(
      DraftClock(
        days: const DraftEveryDay(),
        slots: [DraftSlot(dose: DraftSameDose(dose: pills(1)))],
      ),
    );
    expect(codes(await _refused([empty])), [(ProblemCode.noTimes, 'at')]);
    expect(_codesOf(await _refused([draft(clock([]))])), [ProblemCode.noTimes]);
  });

  test('П77.2 липсва интервал: noInterval', () async {
    expect(
      codes(
        await _refused([
          draft(DraftEveryHours(firstTime: hour('9:00'), dose: pills(1))),
        ]),
      ),
      [(ProblemCode.noInterval, 'everyMinutes')],
    );
    expect(
      codes(
        await _refused([
          draft(DraftSinceLast(dose: pills(1))),
        ], firstAt: at('5.01 9:00')),
      ),
      [(ProblemCode.noInterval, 'everyMinutes')],
    );
  });

  test('П77.3 липсва първи час: noFirstTime', () async {
    expect(
      codes(
        await _refused([
          draft(DraftEveryHours(everyMinutes: 480, dose: pills(1))),
        ]),
      ),
      [(ProblemCode.noFirstTime, 'firstTime')],
    );
    expect(codes(await _refused([draft(sinceLast(8))])), [
      (ProblemCode.noFirstTime, 'firstAt'),
    ]);
  });

  test('П77.4 липсва изчакване в поредица: noWait', () async {
    final problem = (await _refused([
      draft(clock(['9:00'])),
      draft(DraftAfterPrevious(dose: pills(1))),
    ])).single;
    expect(problem.code, ProblemCode.noWait);
    expect(problem.field, 'waitMinutes');
    expect(problem.draft, 1);
  });

  test('П77.5 избран край без брой или дата: noEnd', () async {
    for (final (end, field) in const <(DraftEnd, String)>[
      (DraftDays(), 'days'),
      (DraftCount(), 'count'),
      (DraftDate(), 'lastDate'),
    ]) {
      expect(
        codes(
          await _refused([
            draft(clock(['9:00']), end: end),
          ]),
        ),
        [(ProblemCode.noEnd, field)],
      );
    }
  });

  test('П77.6 липсва първи ден: noFirstDay', () async {
    for (final days in <DraftDaysOf>[
      const DraftEveryNDays(every: 2),
      DraftEveryNWeeks(every: 2, weekdays: {Weekday.monday}),
      const DraftEveryNMonths(every: 1),
    ]) {
      expect(codes(await _refused([_noFirstDay(days)])), [
        (ProblemCode.noFirstDay, 'anchorDate'),
      ]);
    }
  });

  test('П77.7 два приема в един час: sameTime', () async {
    final problem = (await _refused([
      draft(clock(['9:00', '9:00'])),
    ])).single;
    expect(problem.code, ProblemCode.sameTime);
    expect(problem.draftSlots, unorderedEquals([0, 1]));
  });

  test('П77.8 поредица с едно лекарство: sequenceTooShort', () async {
    final it = await Sequence.create(_now);
    final problems = await it.world.refuse(
      it.world.editingSequence(it.a, [
        (it.a, draft(clock(['9:00']))),
      ]),
    );
    expect(_codesOf(problems), [ProblemCode.sequenceTooShort]);
  });

  test('П77.9 първото в поредица не е по часовник с един час: '
      'sequenceFirstNotClock', () async {
    for (final first in [
      everyHours(8, '9:00'),
      clock(['9:00', '15:00']),
    ]) {
      expect(
        _codesOf(await _refused([draft(first), draft(afterPrevious(10))])),
        [ProblemCode.sequenceFirstNotClock],
      );
    }
  });

  test('П77.10 поредицата не свършва преди следващото си начало: '
      'sequenceTooLong', () async {
    List<PlanDraft> waiting(
      int second,
      int third, {
      DraftDaysOf days = const DraftEveryDay(),
    }) => [
      draft(clock(['9:00'], days: days)),
      draft(afterPrevious(second)),
      draft(afterPrevious(third)),
    ];
    Future<void> expectFits(
      List<PlanDraft> drafts, {
      String zone = sofia,
    }) async {
      expect(await World(_now, phone: zone).createAll(drafts), hasLength(3));
    }

    Future<void> expectTooLong(
      List<PlanDraft> drafts, {
      String zone = sofia,
    }) async {
      final world = World(_now, phone: zone);
      expect(_codesOf(await world.refuse(world.creating(drafts))), [
        ProblemCode.sequenceTooLong,
      ]);
    }

    // Сборът е под времето между две начала по часовника без един час, и в
    // зона, в която часът не се сменя. Всеки ден: до 1379 минути.
    for (final zone in [sofia, tokyo]) {
      await expectFits(waiting(720, 659), zone: zone);
      await expectTooLong(waiting(720, 660), zone: zone);
    }
    await expectTooLong(waiting(720, 720));

    // Понеделник и сряда: най-краткото е две денонощия, затова до 2819.
    final days = onDays({Weekday.monday, Weekday.wednesday});
    await expectFits(waiting(720, 720, days: days));
    await expectFits(waiting(1440, 1379, days: days));
    await expectTooLong(waiting(1440, 1380, days: days));
  });

  test('П77.11 смяна от минала дата: changeDatePassed', () async {
    final world = World('3.01 12:00');
    final plan = await world.create(draft(clock(['9:00'])));
    world.moveTo(_now);
    final problems = await world.refuse(
      world.editing(
        plan,
        draft(clock(['9:00'], dose: pills(2))),
        from: FromDate(date: day('4.01')),
      ),
    );
    expect(_codesOf(problems), [ProblemCode.changeDatePassed]);
  });

  test('П77.12 нов вид „от днес“ при друг местен час: '
      'zoneFromToday', () async {
    final world = World('3.01 12:00');
    final plan = await world.create(draft(clock(['9:00'])));
    world.moveTo('5.01 1:00', phone: newYork);
    final problems = await world.refuse(
      world.editing(
        plan,
        draft(clock(['9:00'], days: onDays(weekend)), chosen: {Chosen.kind}),
      ),
    );
    expect(_codesOf(problems), [ProblemCode.zoneFromToday]);
  });

  test('П77.13 повтарят се само почивки: noIntakes', () async {
    final problems = await _refused([
      draftOf([const DraftRest(end: DraftDays(days: 7))], repeats: true),
    ]);
    expect(_codesOf(problems), [ProblemCode.noIntakes]);
  });

  test('П77.14 първият прием е след края на таблицата: '
      'zoneRangeMissing', () async {
    final world = World(_now, zones: TestZones.until(at('20.01 0:00')));
    final problems = await world.refuse(
      world.creating([
        _noFirstDay(DraftEveryNMonths(every: 1, anchorDate: day('1.03'))),
      ]),
    );
    expect(_codesOf(problems), [ProblemCode.zoneRangeMissing]);
  });

  test('П77.15 зона, която телефонът не познава: unknownZone', () async {
    final world = World(
      _now,
      phone: athens,
      zones: const TestZones.without({athens}),
    );
    final problems = await world.refuse(
      world.creating([
        draft(clock(['9:00'])),
      ]),
    );
    expect(_codesOf(problems), [ProblemCode.unknownZone]);
  });

  test('П77.16 фаза без край преди друга фаза: noEnd', () async {
    final problems = await _refused([
      draftOf([
        DraftIntakes(end: const DraftNoEnd(), rule: clock(['9:00'])),
        DraftIntakes(
          end: const DraftDays(days: 5),
          rule: clock(['9:00'], dose: pills(2)),
        ),
      ]),
    ]);
    expect(_codesOf(problems), [ProblemCode.noEnd]);
  });

  test('П77.17 „след предишното“ извън поредица: sequenceTooShort', () async {
    expect(_codesOf(await _refused([draft(afterPrevious(10))])), [
      ProblemCode.sequenceTooShort,
    ]);
  });

  test('П77.18 второто в поредица не е „след предишното“: noWait', () async {
    final problem = (await _refused([
      draft(clock(['9:00'])),
      draft(clock(['10:00'])),
    ])).single;
    expect(problem.code, ProblemCode.noWait);
    expect(problem.draft, 1);
  });

  test('П77.19 всички липси се връщат наведнъж', () async {
    final problems = await _refused([
      draftOf([
        DraftIntakes(
          end: const DraftDays(),
          rule: DraftClock(days: onDays({}), slots: [DraftSlot()]),
        ),
        const DraftIntakes(end: DraftCount(), rule: DraftEveryHours()),
        DraftIntakes(
          end: const DraftNoEnd(),
          rule: clock(['9:00'], days: const DraftEveryNDays(every: 2)),
        ),
      ]),
    ]);
    expect(_codesOf(problems).toSet(), {
      ProblemCode.noDays,
      ProblemCode.noTimes,
      ProblemCode.noInterval,
      ProblemCode.noFirstTime,
      ProblemCode.noEnd,
      ProblemCode.noFirstDay,
    });
    expect(
      {
        for (final one in problems)
          if (one.code == ProblemCode.noEnd) one.field,
      },
      {'days', 'count'},
    );
  });

  test('П77.20 „според последния прием“ с две фази или почивка: '
      'sinceLastPhases', () async {
    const fiveDays = DraftDays(days: 5);
    final firstAt = at('5.01 9:00');
    for (final (index, entered) in [
      draftOf([
        DraftIntakes(end: fiveDays, rule: sinceLast(8)),
        DraftIntakes(end: const DraftNoEnd(), rule: sinceLast(12)),
      ]),
      draftOf([
        DraftIntakes(end: fiveDays, rule: clock(['9:00'])),
        DraftIntakes(end: const DraftNoEnd(), rule: sinceLast(8)),
      ]),
      cycle(21, 7, sinceLast(8)),
    ].indexed) {
      const expected = [(ProblemCode.sinceLastPhases, 'phases')];
      expect(
        codes(await _refused([entered], firstAt: firstAt)),
        expected,
        reason: 'нов план, чернова $index',
      );

      // И при смяна на записан план.
      final world = World(_now);
      final plan = await world.create(draft(clock(['9:00'])));
      expect(
        codes(
          await world.refuse(world.editing(plan, entered, firstAt: firstAt)),
        ),
        expected,
        reason: 'смяна, чернова $index',
      );
    }
  });
}
