@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/world.dart';

/// Прегледът, записът и всички приеми на нов график в София.
Future<void> _expectNew(
  String now,
  PlanDraft entered, {
  required List<String> preview,
  required String firstDay,
  required String lastDay,
  required List<String> all,
}) async {
  final world = World(now);
  final shown = await world.preview(world.creating([entered]));
  expect(rows(shown.intakes), preview);
  expect(shown.notComputed, isEmpty);

  final plan = await world.create(entered);
  final timetable = (await world.newest(plan)).timetable!;
  expect(timetable.startDate, day(firstDay));
  final end = (timetable.phases.single as IntakePhase).end;
  expect((end as DaysEnd).lastDate, day(lastDay));
  final intakes = await world.intakes(now, '1.02 0:00');
  expect(rows(intakes), all);
  expect(intakes.last.nextIntakeAt, isNull);
}

/// П37: нов график по таблицата в W3. П53 до П55 и П57 до П60: от историите.
/// П83: редуване на доза в цикъл (BR4.4).
void main() {
  group('П37 нов график', () {
    test('П37.1 8:00 за 7 дни, въведен в 21:00: от утре до 5.01', () async {
      await _expectNew(
        '29.12.2026 21:00',
        draft(clock(['8:00']), end: const DraftDays(days: 7)),
        preview: [
          '30.12.2026 8:00, доза 1',
          '31.12.2026 8:00, доза 1',
          '1.01 8:00, доза 1',
        ],
        firstDay: '30.12.2026',
        lastDay: '5.01',
        all: daily(dates('30.12.2026', 7), ['8:00']),
      );
    });

    test('П37.2 8:00 и 20:00 за 7 дни, въведен в 14:00: 13 приема', () async {
      await _expectNew(
        '29.12.2026 14:00',
        draft(clock(['8:00', '20:00']), end: const DraftDays(days: 7)),
        preview: [
          '29.12.2026 20:00, доза 1',
          '30.12.2026 8:00, доза 1',
          '30.12.2026 20:00, доза 1',
        ],
        firstDay: '29.12.2026',
        lastDay: '4.01',
        all: [
          '29.12.2026 20:00, доза 1',
          ...daily(dates('30.12.2026', 6), ['8:00', '20:00']),
        ],
      );
    });

    test(
      'П37.3 8:00 за 14 дни, въведен в 7:00: последният е на 11.01',
      () async {
        await _expectNew(
          '29.12.2026 7:00',
          draft(clock(['8:00']), end: const DraftDays(days: 14)),
          preview: daily(dates('29.12.2026', 3), ['8:00']),
          firstDay: '29.12.2026',
          lastDay: '11.01',
          all: daily(dates('29.12.2026', 14), ['8:00']),
        );
      },
    );

    test('П37.4 през ден от днес, но часът е минал: отказ', () async {
      final world = World('29.12.2026 9:00');
      final problems = await world.refuse(
        world.creating([
          draft(
            clock([
              '8:00',
            ], days: DraftEveryNDays(every: 2, anchorDate: day('29.12.2026'))),
          ),
        ]),
      );
      expect(codes(problems), [(ProblemCode.firstDayPassed, 'anchorDate')]);
    });

    test('П37.5 край преди началото: отказ', () async {
      final world = World('29.12.2026 7:00');
      final problems = await world.refuse(
        world.creating([
          draft(clock(['8:00']), end: DraftDate(lastDate: day('28.12.2026'))),
        ]),
      );
      expect(codes(problems), [(ProblemCode.endBeforeStart, 'lastDate')]);
    });

    test('П37.6 само в петък, а краят е в четвъртък: отказ', () async {
      final world = World('29.12.2026 9:00');
      final problems = await world.refuse(
        world.creating([
          draft(
            clock(['8:00'], days: onDays({Weekday.friday})),
            end: DraftDate(lastDate: day('31.12.2026')),
          ),
        ]),
      );
      expect([for (final one in problems) one.code], [ProblemCode.noIntakes]);
    });

    /// Във вторник през 2 седмици, 9:00, с първи ден вторник, 5.01.
    PlanDraft everyTwoWeeks() => draft(
      clock(
        ['9:00'],
        days: DraftEveryNWeeks(
          every: 2,
          weekdays: {Weekday.tuesday},
          anchorDate: day('5.01'),
        ),
      ),
    );

    test('П37.7 през 2 седмици от днес, но часът е минал: отказ', () async {
      final world = World('5.01 10:00');
      final problems = await world.refuse(world.creating([everyTwoWeeks()]));
      expect(codes(problems), [(ProblemCode.firstDayPassed, 'anchorDate')]);
    });

    test('П37.8 през 2 седмици от днес, а часът предстои: започва '
        'днес', () async {
      final world = World('5.01 8:30');
      await world.create(everyTwoWeeks());
      expect(
        await world.rings('5.01 0:00', '3.02 0:00'),
        daily(['5.01', '19.01', '2.02'], ['9:00']),
      );
    });
  });

  test('П53 „след хранене“ не мести точния час 9:15', () async {
    for (final meal in [MealNote.after, MealNote.none]) {
      final world = World('5.01 0:30');
      final plan = await world.create(draft(clock(['9:15']), meal: meal));

      expect((await world.newest(plan)).mealNote, meal);
      expect(await world.ringsOn('5.01'), ['5.01 9:15, доза 1']);
    }
  });

  test('П54 на 8 часа от 15:00: закъснял прием не мести следващия', () async {
    final world = World('5.01 10:00');
    final entered = draft(everyHours(8, '15:00'));
    final shown = await world.preview(world.creating([entered]));
    expect(rows(shown.intakes), [
      '5.01 15:00, доза 1',
      '5.01 23:00, доза 1',
      '6.01 7:00, доза 1',
    ]);

    final plan = await world.create(entered);
    world.moveTo('5.01 16:00');
    final taken = await world.take(plan, '5.01 15:00', takenAt: '5.01 16:00');
    expect(taken.nextIntakeAt, at('5.01 23:00'));
    expect(rows((await world.next(plan, '5.01 16:00')).intakes), [
      '5.01 23:00, доза 1',
    ]);
    expect(await world.rings('5.01 0:00', '7.01 0:00'), [
      '5.01 23:00, доза 1',
      ...daily(['6.01'], ['7:00', '15:00', '23:00']),
    ]);
  });

  test('П55 на 5 часа от 8:00: часовете са различни всеки ден', () async {
    final world = World('5.01 7:00');
    final entered = draft(everyHours(5, '8:00'));
    final shown = await world.preview(world.creating([entered]));
    expect(rows(shown.intakes), daily(['5.01'], ['8:00', '13:00', '18:00']));

    await world.create(entered);
    expect(
      await world.ringsOn('5.01'),
      daily(['5.01'], ['8:00', '13:00', '18:00', '23:00']),
    );
    expect(
      await world.ringsOn('6.01'),
      daily(['6.01'], ['4:00', '9:00', '14:00', '19:00']),
    );
  });

  test('П57 понеделник, сряда и петък за 30 дни, с дозата за часа', () async {
    const weekdays = {Weekday.monday, Weekday.wednesday, Weekday.friday};
    final world = World('4.01 0:30');
    await world.create(
      draft(
        clock(
          ['8:00', '20:00'],
          doses: [pills(1), pills(2)],
          days: onDays(weekdays),
        ),
      ),
    );

    final expected = [
      for (final date in dates('4.01', 30, weekdays: weekdays)) ...[
        '$date 8:00, доза 1',
        '$date 20:00, доза 2',
      ],
    ];
    expect(expected, hasLength(26));
    expect(await world.rings('4.01 0:30', '3.02 0:30'), expected);
  });

  test('П58 през ден от 29.01: броенето минава през края на месеца', () async {
    final world = World('28.01 12:00');
    await world.create(
      draft(
        clock([
          '9:00',
        ], days: DraftEveryNDays(every: 2, anchorDate: day('29.01'))),
      ),
    );
    expect(
      await world.rings('28.01 12:00', '6.02 0:00'),
      daily(['29.01', '31.01', '2.02', '4.02'], ['9:00']),
    );
  });

  test('П59 определени дни без избран ден: отказ, въведеното стои', () async {
    PlanDraft entered() => draft(
      clock(['8:00', '20:00'], days: onDays({})),
      end: const DraftDays(days: 14),
    );
    final world = World('5.01 9:00');
    final change = world.creating([entered()]);
    final problems = await world.refuse(change);

    expect(codes(problems), [(ProblemCode.noDays, 'weekdays')]);
    final left = change.drafts.single;
    expect(left.phases, entered().phases);
    expect(left.chosen, entered().chosen);
    expect((await world.store.load(null)).plans, isEmpty);
  });

  test(
    'П60 сутрин, обед и вечер, въведени в 14:00: първият е в 20:00',
    () async {
      final world = World('5.01 14:00');
      await world.newPerson();
      await world.create(draft(clock(['сутрин', 'обед', 'вечер'])));

      expect(await world.ringsOn('5.01'), ['5.01 20:00, доза 1']);
      expect(
        await world.ringsOn('6.01'),
        daily(['6.01'], ['8:00', '13:00', '20:00']),
      );
    },
  );

  test('П83 21 дни прием и 7 почивка, един ден 1, следващия 2: всеки кръг '
      'започва с 1', () async {
    final world = World('1.01 0:30');
    await world.create(
      cycle(
        21,
        7,
        DraftClock(
          days: const DraftEveryDay(),
          slots: [
            DraftSlot(
              at: slotTime('9:00'),
              dose: DraftDoseByDay(doses: [pills(1), pills(2)]),
            ),
          ],
        ),
      ),
    );

    // Кръговете са от 1.01, 29.01 и 26.02; 21.01 и 18.02 са с 1 таблетка.
    expect(await world.rings('1.01 0:30', '19.03 0:00'), [
      for (final start in ['1.01', '29.01', '26.02'])
        for (final (index, date) in dates(start, 21).indexed)
          '$date 9:00, доза ${index.isEven ? 1 : 2}',
    ]);
  });
}
