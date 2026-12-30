@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'change_desk.dart';

/// А в 9:00 с край [end], Б и В след него без край; на 15.01 А е свършило.
Future<(Desk, PlanId, PlanId, PlanId)> _finishedFirst(DraftEnd end) async {
  final desk = Desk('1.01 0:30');
  final [a, b, c] = await desk.create([
    draft(clock(['9:00']), end: end),
    draft(afterPrevious(10)),
    draft(afterPrevious(20)),
  ]);
  desk.moveTo('15.01 8:00');
  return (desk, a, b, c);
}

final _ends = <DraftEnd>[
  const DraftDays(days: 7),
  DraftDate(lastDate: day('7.01')),
  const DraftCount(count: 7),
];

HoursSet _mornings(String workday, String restDay) => hoursSet(
  fourHours(workday, '13:00', '20:00', '22:00'),
  restDay: fourHours(restDay, '13:00', '20:00', '22:00'),
);

void main() {
  group('свършило лекарство в поредица (BR5.9)', () {
    test('друг ред или изчакване на останалите: остава свършило', () async {
      for (final end in _ends) {
        for (final isSwap in [true, false]) {
          final (desk, a, b, c) = await _finishedFirst(end);
          final first = (a, draft(clock(['9:00']), end: end));
          await desk.apply(
            desk.arranging(
              a,
              isSwap
                  ? [
                      first,
                      (c, draft(afterPrevious(20))),
                      (b, draft(afterPrevious(10))),
                    ]
                  : [
                      first,
                      (b, draft(afterPrevious(15))),
                      (c, draft(afterPrevious(20))),
                    ],
            ),
          );
          final timetable = (await desk.newest(a)).timetable!;
          expect(timetable.startDate, day('1.01'));
          expect(
            await desk.rings('15.01 8:00', '25.01 0:00', plan: a),
            isEmpty,
          );
          expect(
            await desk.rings('15.01 8:00', '16.01 0:00', plan: isSwap ? c : b),
            ['15.01 9:00, доза 1'],
          );
        }
      }
    });

    test('само сменя мястото си: остава свършило', () async {
      for (final end in _ends) {
        final (desk, a, b, c) = await _finishedFirst(end);
        await desk.apply(
          desk.arranging(a, [
            (b, draft(clock(['9:00']))),
            (a, draft(afterPrevious(10), end: end)),
            (c, draft(afterPrevious(20))),
          ]),
        );
        desk.moveTo('15.01 9:05');
        await desk.take(b, '15.01 9:00');
        expect(await desk.rings('15.01 8:00', '16.01 0:00', plan: a), isEmpty);
        expect(await desk.rings('15.01 8:00', '16.01 0:00', plan: c), [
          '15.01 9:20, доза 1',
        ]);
      }
    });

    test('с нов край се връща на реда си', () async {
      final (desk, a, b, c) = await _finishedFirst(const DraftDays(days: 7));
      await desk.apply(
        desk.arranging(a, [
          (
            a,
            draft(
              clock(['9:00']),
              end: const DraftDays(days: 7),
              chosen: {Chosen.end},
            ),
          ),
          (c, draft(afterPrevious(20))),
          (b, draft(afterPrevious(10))),
        ]),
      );
      expect(
        await desk.rings('15.01 8:00', '25.01 0:00', plan: a),
        daily(dates('15.01', 7), ['9:00']),
      );
    });

    test('нови часове: сборът е с всички, а местени са само онези, които '
        'звънят (BR7.4)', () async {
      final desk = Desk('1.01 0:30');
      final [a, b, c] = await desk.create([
        draft(clock(['сутрин']), end: const DraftDays(days: 7)),
        draft(afterPrevious(600)),
        draft(afterPrevious(600)),
      ]);
      desk.moveTo('13.01 0:30');
      final problem = (await desk.refuse(
        desk.hoursOf(_mornings('7:00', '12:00')),
      )).single;
      expect(problem.code, ProblemCode.sequenceTooLong);
      expect(problem.plans, [a, b, c]);

      final outcome = await desk.apply(desk.hoursOf(_mornings('9:00', '9:00')));
      expect(outcome.affectedPlans, [b, c]);
      expect(await desk.rings('13.01 0:30', '14.01 0:00', plan: b), [
        '13.01 9:00, доза 1',
      ]);
    });

    test('свърши ли цялата поредица, новите часове не я гледат', () async {
      final desk = Desk('1.01 0:30');
      await desk.create([
        for (final one in [
          clock(['сутрин']),
          afterPrevious(600),
          afterPrevious(600),
        ])
          draft(one, end: const DraftDays(days: 7)),
      ]);
      desk.moveTo('13.01 0:30');
      final outcome = await desk.apply(
        desk.hoursOf(_mornings('7:00', '12:00')),
      );
      expect(outcome.affectedPlans, isEmpty);
    });
  });

  test('размяна на реда пази броенето „през 2 дни“, а нова минала дата се '
      'отказва (BR4.4, BR4.7)', () async {
    for (final isFinished in [true, false]) {
      final desk = Desk('1.01 0:30');
      DraftClock every2(String first) => clock([
        '9:00',
      ], days: DraftEveryNDays(every: 2, anchorDate: day(first)));
      final end = isFinished
          ? DraftDate(lastDate: day('3.01'))
          : const DraftNoEnd();
      final [a, b] = await desk.create([
        draft(every2('1.01')),
        draft(afterPrevious(10), end: end),
      ]);
      desk.moveTo('5.01 20:00');
      EditSequence swapped(String first) => desk.arranging(a, [
        (b, draft(every2(first), chosen: {Chosen.end})),
        (a, draft(afterPrevious(10))),
      ]);
      expect(codes(await desk.refuse(swapped('3.01'))), [
        (ProblemCode.firstDayPassed, 'anchorDate'),
      ]);
      await desk.apply(swapped('1.01'));
      expect(
        await desk.rings('5.01 21:00', '12.01 0:00', plan: b),
        daily(['7.01', '9.01', '11.01'], ['9:00']),
      );
    }
  });

  group('приключил план', () {
    test('избран е и часът: нови места и интервал от последния прием '
        '(BR3.5, BR6.2)', () async {
      final desk = Desk('1.01 0:30');
      final [plan] = await desk.create([
        draft(everyHours(12, '11:00'), end: const DraftDays(days: 5)),
      ]);
      for (final date in dates('1.01', 5)) {
        await desk.take(plan, '$date 11:00');
        await desk.take(plan, '$date 23:00');
      }
      desk
        ..phone = tokyo
        ..moveTo('6.01 7:05');
      await desk.apply(
        desk.editing(
          plan,
          draft(
            everyHours(12, '11:00'),
            end: const DraftDays(days: 7),
            chosen: {Chosen.times, Chosen.end},
          ),
        ),
      );
      // 11:00 в Токио е на 5 часа от последния прием.
      expect(await desk.rings('6.01 0:05', '7.01 20:00'), [
        '6.01 16:00, доза 1',
        '7.01 4:00, доза 1',
        '7.01 16:00, доза 1',
      ]);
    });

    test('„според последния прием“: след минал час се иска първи час '
        '(BR5.6)', () async {
      for (final chosen in [
        {Chosen.end},
        {Chosen.interval, Chosen.end},
      ]) {
        final desk = Desk('5.01 0:30');
        final [plan] = await desk.create([
          draft(sinceLast(8), end: DraftDate(lastDate: day('5.01'))),
        ], firstAt: at('5.01 20:00'));
        await desk.take(plan, '5.01 20:00');
        desk.moveTo('8.01 10:00');
        EditPlan longer(Moment? firstAt) => desk.editing(
          plan,
          draft(
            sinceLast(8),
            end: DraftDate(lastDate: day('15.01')),
            chosen: chosen,
          ),
          firstAt: firstAt,
        );
        expect(codes(await desk.refuse(longer(null))), [
          (ProblemCode.noFirstTime, 'firstAt'),
        ]);
        await desk.apply(longer(at('8.01 12:00')));
        expect(await desk.rings('8.01 10:00', '9.01 0:00'), [
          '8.01 12:00, доза 1',
        ]);
      }
    });

    test('спрян план с друг час пази мястото си, а с друг час в двете зони '
        'не (BR6.2, BR6.13)', () async {
      SlotId slotOf(PlanVersion version) =>
          (phaseOf(version).rule as ClockRule).slots.single.id;
      for (final (phone, isKept) in [(sofia, true), ('Asia/Tokyo', false)]) {
        final desk = Desk('3.01 0:30');
        final [plan] = await desk.create([
          draft(clock(['9:00'])),
        ]);
        final before = slotOf(await desk.newest(plan));
        desk.moveTo('4.01 10:00');
        await desk.apply(desk.stopping(plan));
        desk
          ..phone = phone
          ..moveTo('5.01 7:00');
        await desk.apply(
          desk.editing(plan, draft(clock(['10:00']), chosen: {Chosen.times})),
        );
        expect(slotOf(await desk.newest(plan)) == before, isKept);
      }
    });

    test('спрян план, на който местата остават: „преди лягане“ след полунощ не '
        'идва към зает ден (BR6.2)', () async {
      final desk = Desk('4.01 12:00');
      await desk.apply(
        desk.hoursOf(hoursSet(fourHours('8:00', '13:00', '20:00', '0:30'))),
      );
      final [plan] = await desk.create([
        draft(clock(['8:00', 'вечер'])),
      ]);
      List<SlotId> slotsOf(PlanVersion version) => [
        for (final one in (phaseOf(version).rule as ClockRule).slots) one.id,
      ];
      final before = slotsOf(await desk.newest(plan));
      await desk.take(plan, '5.01 8:00');
      desk.moveTo('5.01 9:00');
      await desk.apply(desk.stopping(plan));
      desk.moveTo('5.01 10:00');
      await desk.apply(
        desk.editing(
          plan,
          draft(clock(['9:00', 'преди лягане']), chosen: {Chosen.times}),
        ),
      );
      expect(slotsOf(await desk.newest(plan)), before);
      expect(await desk.rings('5.01 10:00', '7.01 12:00'), [
        '6.01 9:00, доза 1',
        '7.01 0:30, доза 1',
        '7.01 9:00, доза 1',
      ]);
    });

    test('„според последния прием“: свърши ли курсът преди началото на новото, '
        'трябва първи час', () async {
      for (final (now, from) in <(String, StartFrom)>[
        // Още не е свършил, но новото е чак от 7.01.
        ('5.01 10:00', FromDate(date: day('7.01'))),
        // Свършил е, макар че осем часа след последния прием са в 4:00.
        ('6.01 1:00', const FromToday()),
      ]) {
        final desk = Desk('5.01 0:30');
        final [plan] = await desk.create([
          draft(sinceLast(8), end: DraftDate(lastDate: day('5.01'))),
        ], firstAt: at('5.01 1:00'));
        await desk.take(plan, '5.01 1:00');
        desk.moveTo(now);
        EditPlan longer({Moment? firstAt, StartFrom? start}) => desk.editing(
          plan,
          draft(
            sinceLast(8),
            end: DraftDate(lastDate: day('10.01')),
            chosen: {Chosen.end},
          ),
          from: start ?? from,
          firstAt: firstAt,
        );
        expect(codes(await desk.refuse(longer())), [
          (ProblemCode.noFirstTime, 'firstAt'),
        ]);
        await desk.apply(longer(firstAt: at('7.01 12:00')));
        final version = await desk.newest(plan);
        final rule = phaseOf(version).rule as SinceLastRule;
        expect(rule.countFrom, at('7.01 12:00'));
        expect(version.timetable!.startDate, day('7.01'));
        expect(await desk.rings('7.01 0:00', '8.01 0:00'), [
          '7.01 12:00, доза 1',
        ]);
      }
    });

    test('„според последния прием“: докато курсът тече, новият край не иска '
        'първи час', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(sinceLast(8), end: DraftDate(lastDate: day('5.01'))),
      ], firstAt: at('5.01 20:00'));
      await desk.take(plan, '5.01 20:00');
      desk.moveTo('5.01 21:00');
      await desk.apply(
        desk.editing(
          plan,
          draft(
            sinceLast(8),
            end: DraftDate(lastDate: day('10.01')),
            chosen: {Chosen.end},
          ),
        ),
      );
      expect(await desk.rings('5.01 21:00', '6.01 5:00'), [
        '6.01 4:00, доза 1',
      ]);
    });

    test('празен знаменател и 1 са една доза: сменен е само краят '
        '(BR6.2)', () async {
      for (final denominator in [null, 1]) {
        final desk = Desk('4.01 10:00');
        DraftRule rule() => everyHours(
          48,
          '8:00',
          dose: DraftAmountDose(
            numerator: 1,
            denominator: denominator,
            measure: pieces,
          ),
        );
        final [plan] = await desk.create([
          draft(rule(), end: const DraftCount(count: 2)),
        ]);
        desk.moveTo('9.01 10:00');
        await desk.apply(
          desk.editing(plan, draft(rule(), end: const DraftCount(count: 5))),
        );
        expect(
          await desk.rings('9.01 10:00', '25.01 0:00'),
          daily(['11.01', '13.01', '15.01', '17.01', '19.01'], ['8:00']),
        );
      }
    });
  });
}
