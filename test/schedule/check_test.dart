@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/check/draft_check.dart';
import 'package:schedule/src/check/record_check.dart';
import 'package:schedule/src/rules/schedule_rules.dart';

import 'change_desk.dart';

/// Липсите и границите на едно въвеждане на 5.01, без записани планове.
List<ScheduleProblem> _found(
  List<PlanDraft> drafts, {
  Set<(String, Object?)> known = const {},
  bool isSequence = false,
}) => checkDrafts(
  [
    for (final (index, one) in drafts.indexed)
      (
        draft: one,
        index: index,
        position: isSequence || drafts.length > 1 ? index + 1 : null,
        known: known,
      ),
  ],
  today: day('5.01'),
  needsFirstAt: false,
  isWholeSequence: isSequence,
);

HoursSet _mornings(String workday, String restDay) => hoursSet(
  fourHours(workday, '13:00', '20:00', '22:00'),
  restDay: fourHours(restDay, '13:00', '20:00', '22:00'),
);

void main() {
  group('липси и граници, без записани данни', () {
    test('всички липси се връщат наведнъж, всяка веднъж (BR7.1)', () {
      final problems = _found([
        draftOf([
          DraftIntakes(
            end: const DraftDays(),
            rule: DraftClock(
              days: onDays({}),
              slots: [DraftSlot(), DraftSlot()],
            ),
          ),
          const DraftIntakes(end: DraftNoEnd(), rule: DraftEveryHours()),
          DraftIntakes(
            end: const DraftDate(),
            rule: clock(['9:00'], days: const DraftEveryNDays(every: 2)),
          ),
        ]),
      ]);
      expect(
        codes(problems),
        unorderedEquals([
          (ProblemCode.noEnd, 'days'),
          (ProblemCode.noDays, 'weekdays'),
          (ProblemCode.noTimes, 'at'),
          (ProblemCode.noEnd, 'end'),
          (ProblemCode.noInterval, 'everyMinutes'),
          (ProblemCode.noFirstTime, 'firstTime'),
          (ProblemCode.noEnd, 'lastDate'),
          (ProblemCode.noFirstDay, 'anchorDate'),
        ]),
      );
    });

    test('„според последния прием“ с няколко фази или почивка се отказва при '
        'всяко действие с чернова (решение от 30.12.2026)', () async {
      DraftIntakes phase(DraftRule rule) =>
          DraftIntakes(end: const DraftDays(days: 5), rule: rule);
      const refused = [(ProblemCode.sinceLastPhases, 'phases')];
      final several = [
        draftOf([phase(sinceLast(8)), phase(sinceLast(12))]),
        draftOf([
          phase(clock(['9:00'])),
          phase(sinceLast(8)),
        ]),
        cycle(21, 7, sinceLast(8)),
      ];
      final desk = Desk('5.01 8:00');
      final [alone] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      final [_, second] = await desk.create([
        draft(clock(['10:00'])),
        draft(afterPrevious(10)),
      ]);
      final firstAt = at('6.01 9:00');
      const from = FromTomorrow();
      for (final one in several) {
        expect(codes(_found([one])), refused);
        for (final change in [
          desk.creating([one], firstAt: firstAt),
          desk.editing(alone, one, from: from, firstAt: firstAt),
          desk.leaving(second, one, firstAt: firstAt),
        ]) {
          expect(codes(await desk.refuse(change)), refused);
        }
      }
      // Липсващият първи час се казва заедно с това (BR7.1).
      expect(
        codes(
          await desk.refuse(
            desk.editing(alone, cycle(21, 7, sinceLast(8)), from: from),
          ),
        ),
        unorderedEquals([...refused, (ProblemCode.noFirstTime, 'firstAt')]),
      );
    });

    test('при дати: без час, без дата и без нито едно място', () {
      final dated = DraftDates(slots: [DraftDatedSlot(dates: const [])]);
      expect(codes(_found([draft(dated)])), [
        (ProblemCode.noTimes, 'time'),
        (ProblemCode.noDays, 'dates'),
      ]);
      expect(codes(_found([draft(DraftDates(slots: const []))])), [
        (ProblemCode.noTimes, 'slots'),
      ]);
    });

    test('дробната доза се сравнява точно, а без знаменател е цяла', () {
      List<(ProblemCode, String)> dose(int? numerator, int? denominator) =>
          codes(
            _found([
              draft(
                clock(
                  ['9:00'],
                  dose: DraftAmountDose(
                    numerator: numerator,
                    denominator: denominator,
                    measure: pieces,
                  ),
                ),
              ),
            ]),
          );
      expect(dose(100, 2), isEmpty);
      expect(dose(50, null), isEmpty);
      expect(dose(null, null), isEmpty);
      expect(dose(101, 2), [(ProblemCode.outOfRange, 'dose')]);
      expect(dose(1, 0), [(ProblemCode.outOfRange, 'denominator')]);
    });

    test('записана стойност над границата минава, а новата не', () {
      final entered = draft(clock(['9:00']), end: const DraftDays(days: 400));
      expect(_found([entered], known: {('days', 400)}), isEmpty);
      final problem = _found([entered], known: {('days', 500)}).single;
      expect((problem.code, problem.field), (ProblemCode.outOfRange, 'days'));
      expect(problem.range, ScheduleLimits.days);
    });

    test('датите: от днес до същата дата след 10 години', () {
      List<ProblemCode> first(String date) => [
        for (final one in _found([
          draft(
            clock([
              '9:00',
            ], days: DraftEveryNDays(every: 2, anchorDate: day(date))),
          ),
        ]))
          one.code,
      ];
      expect(first('4.01'), [ProblemCode.firstDayPassed]);
      expect(first('5.01'), isEmpty);
      expect(first('5.01.2037'), isEmpty);
      expect(first('6.01.2037'), [ProblemCode.outOfRange]);
    });

    test('поредица: къса, без изчакване, с почивка и първо не по '
        'часовник', () {
      final first = draft(clock(['9:00']));
      final second = draft(afterPrevious(10));
      for (final (drafts, code, index) in [
        ([first], ProblemCode.sequenceTooShort, null),
        ([first, first], ProblemCode.noWait, 1),
        (
          [first, cycle(21, 7, afterPrevious(10))],
          ProblemCode.restInSequence,
          1,
        ),
        ([second, second], ProblemCode.sequenceFirstNotClock, 0),
        ([draftOf([]), second], ProblemCode.sequenceFirstNotClock, 0),
      ]) {
        final problem = _found(drafts, isSequence: true).single;
        expect((problem.code, problem.draft), (code, index));
      }
    });
  });

  group('невъзможен график', () {
    test('край преди началото и край без нито един прием (BR7.2)', () async {
      final desk = Desk('5.01 10:00');
      Future<List<(ProblemCode, String)>> until(
        String last,
        DraftDaysOf days,
      ) async => codes(
        await desk.refuse(
          desk.creating([
            draft(
              clock(['9:00'], days: days),
              end: DraftDate(lastDate: day(last)),
            ),
          ]),
        ),
      );
      expect(await until('4.01', const DraftEveryDay()), [
        (ProblemCode.endBeforeStart, 'lastDate'),
      ]);
      expect(await until('5.01', const DraftEveryDay()), [
        (ProblemCode.noIntakes, 'phases'),
      ]);
      expect(
        await until('8.01', DraftEveryNDays(every: 2, anchorDate: day('9.01'))),
        [(ProblemCode.endBeforeStart, 'lastDate')],
      );
    });

    test('избраният първи ден е днес, но часът му е минал (BR4.7)', () async {
      final entered = draft(
        clock([
          '9:00',
        ], days: DraftEveryNDays(every: 2, anchorDate: day('5.01'))),
      );
      final late = Desk('5.01 9:01');
      expect(codes(await late.refuse(late.creating([entered]))), [
        (ProblemCode.firstDayPassed, 'anchorDate'),
      ]);
      final early = Desk('5.01 9:00');
      expect(await early.create([entered]), hasLength(1));
    });

    test('същото при „през N седмици“ (решение от 30.12.2026)', () async {
      final entered = draft(
        clock(
          ['9:00'],
          days: DraftEveryNWeeks(
            every: 2,
            weekdays: const {Weekday.tuesday, Weekday.thursday},
            anchorDate: day('5.01'),
          ),
        ),
      );
      final late = Desk('5.01 10:00');
      expect(codes(await late.refuse(late.creating([entered]))), [
        (ProblemCode.firstDayPassed, 'anchorDate'),
      ]);
      final early = Desk('5.01 8:00');
      expect(await early.create([entered]), hasLength(1));
    });

    test('съществуващ план може да се скъси до днес, но не до вчера', () async {
      final desk = Desk('3.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      desk.moveTo('5.01 10:00');
      EditPlan until(String last) => desk.editing(
        plan,
        draft(clock(['9:00']), end: DraftDate(lastDate: day(last))),
      );
      expect(codes(await desk.refuse(until('4.01'))), [
        (ProblemCode.endBeforeStart, 'lastDate'),
      ]);
      await desk.apply(until('5.01'));
    });

    test('смяна от минала дата (BR7.2)', () async {
      final desk = Desk('3.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      desk.moveTo('5.01 10:00');
      expect(
        codes(
          await desk.refuse(
            desk.editing(
              plan,
              draft(clock(['9:00'], dose: pills(2))),
              from: FromDate(date: day('4.01')),
            ),
          ),
        ),
        [(ProblemCode.changeDatePassed, 'date')],
      );
    });

    test('непозната зона е проблем, а „Пауза“ минава и без нея', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      final blind = Desk('5.01 8:00', zones: const TestZones.without({sofia}));
      await blind.store.append([
        for (final one in (await desk.store.load(null)).plans) ...[
          one.head,
          ...one.versions,
        ],
      ]);
      final edit = blind.editing(plan, draft(clock(['10:00'])));
      expect(codes(await blind.refuse(edit)), [
        (ProblemCode.unknownZone, 'zone'),
      ]);
      expect((await blind.ask(blind.pausing(plan))).problems, isEmpty);
    });
  });

  group('смяна без нито един прием до края (К6, решение от 30.12.2026)', () {
    const noIntakes = [(ProblemCode.noIntakes, 'phases')];
    final sundays = onDays({Weekday.sunday});
    DraftDate until(String last) => DraftDate(lastDate: day(last));

    /// Всеки ден в 9:00 от понеделник, 4.01, до петък, 8.01; сега е [now] и
    /// всичко дотогава е взето.
    Future<(Desk, PlanId)> weekAt(String now) async {
      final desk = Desk('4.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['9:00']), end: until('8.01')),
      ]);
      await desk.takeUntil(now);
      return (desk, plan);
    }

    test('други дни: отказ от днес, от утре и от избран ден, а с по-късен '
        'край не', () async {
      final (desk, plan) = await weekAt('6.01 10:00');
      for (final from in [
        const FromToday(),
        const FromTomorrow(),
        FromDate(date: day('8.01')),
      ]) {
        EditPlan to(String last) => desk.editing(
          plan,
          draft(clock(['9:00'], days: sundays), end: until(last)),
          from: from,
        );
        expect(codes(await desk.refuse(to('8.01'))), noIntakes);
        expect((await desk.ask(to('10.01'))).problems, isEmpty);
      }
    });

    test('в последния ден след последния прием: доза, хранене и край минават, '
        'а друг час не', () async {
      final (desk, plan) = await weekAt('8.01 10:00');
      for (final from in [const FromToday(), const FromTomorrow()]) {
        Future<ChangeOutcome> ask(PlanDraft entered) =>
            desk.ask(desk.editing(plan, entered, from: from));
        for (final entered in [
          draft(clock(['9:00'], dose: pills(2)), end: until('8.01')),
          draft(clock(['9:00']), end: until('8.01'), meal: MealNote.after),
          draft(clock(['9:00']), end: until('8.01'), chosen: {Chosen.end}),
          draft(clock(['9:00']), end: until('9.01'), chosen: {Chosen.end}),
        ]) {
          expect((await ask(entered)).problems, isEmpty);
        }
        final earlier = draft(clock(['8:00']), end: until('8.01'));
        expect(codes((await ask(earlier)).problems), noIntakes);
      }
    });

    test('прием, който още предстои в стария си час с новата доза, е прием '
        '(BR6.3)', () async {
      final (desk, plan) = await weekAt('8.01 8:30');
      await desk.apply(
        desk.editing(
          plan,
          draft(clock(['8:00'], dose: pills(2)), end: until('8.01')),
        ),
      );
      expect(await desk.rings('8.01 8:30', '1.02 0:00'), ['8.01 9:00, доза 2']);
    });

    test('излизане от поредица със свой график', () async {
      final desk = Desk('4.01 0:30');
      final [_, second] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10), end: until('8.01')),
      ]);
      await desk.takeUntil('6.01 10:00');
      LeaveSequence to(DraftDaysOf days) => desk.leaving(
        second,
        draft(clock(['12:00'], days: days), end: until('8.01')),
      );
      expect(codes(await desk.refuse(to(sundays))), noIntakes);
      await desk.apply(to(const DraftEveryDay()));
    });

    test('свършило лекарство в поредица не спира смяната, докато друго '
        'звъни', () async {
      final desk = Desk('4.01 0:30');
      final [first, second, third] = await desk.create([
        draft(clock(['9:00']), end: until('5.01')),
        draft(afterPrevious(10), end: until('5.01')),
        draft(afterPrevious(10), end: until('8.01')),
      ]);
      await desk.takeUntil('6.01 10:00');
      EditSequence to(DraftClock lead) => desk.arranging(first, [
        (first, draft(lead, end: until('5.01'))),
        (second, draft(afterPrevious(10), end: until('5.01'))),
        (third, draft(afterPrevious(10), end: until('8.01'))),
      ]);
      // Часът и дните са на поредицата: без прием за никое е отказ.
      expect(
        codes(await desk.refuse(to(clock(['9:00'], days: sundays)))),
        noIntakes,
      );
      await desk.apply(to(clock(['12:00'])));
      expect(await desk.rings('7.01 0:00', '1.02 0:00'), [
        '7.01 12:00, доза 1',
        '8.01 12:00, доза 1',
      ]);
    });

    test('непипнато лекарство в поредица, което новите дни махат, спира '
        'смяната', () async {
      final desk = Desk('4.01 0:30');
      final [first, second] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10), end: until('8.01')),
      ]);
      await desk.takeUntil('6.01 10:00');
      final lead = draft(clock(['9:00'], days: sundays));
      final whole = await desk.refuse(
        desk.arranging(first, [
          (first, lead),
          (second, draft(afterPrevious(10), end: until('8.01'))),
        ]),
      );
      expect(whole, [
        ScheduleProblem(code: ProblemCode.noIntakes, field: 'phases', draft: 1),
      ]);
      // Второто няма чернова: сочи го планът.
      final alone = await desk.refuse(desk.editing(first, lead));
      expect(alone, [
        ScheduleProblem(
          code: ProblemCode.noIntakes,
          field: 'phases',
          plans: [second],
        ),
      ]);
      // С нов край до неделя прием има.
      await desk.apply(
        desk.arranging(first, [
          (first, lead),
          (second, draft(afterPrevious(10), end: until('10.01'))),
        ]),
      );
    });

    test('лекарство в поредица, на което и по досегашния график не остава '
        'прием, не спира смяната', () async {
      final desk = Desk('4.01 0:30');
      final [first, second] = await desk.create([
        draft(clock(['9:00']), end: until('6.01')),
        draft(afterPrevious(10)),
      ]);
      await desk.takeUntil('6.01 10:00');
      EditSequence to(StartFrom from) => desk.arranging(first, [
        (first, draft(clock(['12:00']), end: until('6.01'))),
        (second, draft(afterPrevious(10))),
      ], from: from);
      expect((await desk.ask(to(const FromTomorrow()))).problems, isEmpty);
      await desk.apply(to(const FromToday()));
      expect(await desk.rings('6.01 10:00', '8.01 0:00'), [
        '7.01 12:00, доза 1',
      ]);
    });

    test('в поредица се гледа досегашният график с новия край', () async {
      final desk = Desk('4.01 0:30');
      final [first, second] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10)),
      ]);
      await desk.takeUntil('6.01 10:00');
      EditSequence to(String last) => desk.arranging(first, [
        (first, draft(clock(['9:00'], days: sundays))),
        (second, draft(afterPrevious(10), end: until(last))),
      ]);
      expect((await desk.refuse(to('8.01'))).single.draft, 1);
      // До края днес и по досегашния график прием няма.
      await desk.apply(to('6.01'));
    });

    test('в последния ден по-късен час: взетият прием не идва пак, а чакащият '
        'минава на него (BR6.3)', () async {
      for (final isTaken in [true, false]) {
        final (desk, plan) = await weekAt('8.01 8:00');
        final due = await desk.ring(plan);
        if (isTaken) {
          desk.history.removeLast();
          desk.hold(due, Taken(takenAt: desk.now));
        }
        desk.moveTo('8.01 9:30');
        final later = desk.editing(
          plan,
          draft(clock(['20:00']), end: until('8.01')),
        );
        expect(codes((await desk.ask(later)).problems), [
          if (isTaken) ...noIntakes,
        ]);
        if (isTaken) continue;
        await desk.apply(later);
        expect(
          (await desk.rules)
              .next(plan, desk.now)
              .intakes
              .map((one) => local(one.plannedAt)),
          ['8.01 20:00'],
        );
      }
    });

    test('паузата и отговорите не решават', () async {
      for (final isPaused in [true, false]) {
        final (desk, plan) = await weekAt('8.01 8:00');
        if (isPaused) {
          await desk.apply(desk.pausing(plan));
        } else {
          await desk.take(plan, '8.01 9:00');
        }
        desk.moveTo('8.01 8:30');
        // В 9:00 още предстои по стария час (BR6.3).
        final earlier = draft(clock(['8:00']), end: until('8.01'));
        expect((await desk.ask(desk.editing(plan, earlier))).problems, isEmpty);
        final other = draft(clock(['9:00'], days: sundays), end: until('8.01'));
        expect(codes(await desk.refuse(desk.editing(plan, other))), noIntakes);
      }
    });

    test('„според последния прием“ с първи час след края', () async {
      final (desk, plan) = await weekAt('6.01 10:00');
      EditPlan at_(String first) => desk.editing(
        plan,
        draft(sinceLast(8), end: until('8.01')),
        from: const FromTomorrow(),
        firstAt: at(first),
      );
      expect(codes(await desk.refuse(at_('9.01 9:00'))), noIntakes);
      await desk.apply(at_('8.01 9:00'));
      // Нов интервал с първи час след същия край.
      final longer = desk.editing(
        plan,
        draft(sinceLast(12), end: until('8.01')),
        from: const FromTomorrow(),
        firstAt: at('9.01 9:00'),
      );
      expect(codes(await desk.refuse(longer)), noIntakes);
    });
  });

  group('нови часове за частите от деня', () {
    test('два приема в един час: планът и двете места (BR7.3)', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['сутрин', '9:00'])),
      ]);
      final problem = (await desk.refuse(
        desk.hoursOf(_mornings('9:00', '8:00')),
      )).single;
      final rule = phaseOf(await desk.newest(plan)).rule as ClockRule;
      expect(problem.code, ProblemCode.sameTime);
      expect(problem.plans, [plan]);
      expect(problem.slots, [for (final one in rule.slots) one.id]);
    });

    test('поредица, която не се събира в новите часове, спира записа '
        '(BR7.4)', () async {
      final desk = Desk('5.01 0:30');
      final plans = await desk.create([
        draft(clock(['сутрин'])),
        draft(afterPrevious(600)),
        draft(afterPrevious(600)),
      ]);
      // От неделя 12:00 до понеделник 7:00 са 19 часа, а сборът е 20.
      final problem = (await desk.refuse(
        desk.hoursOf(_mornings('7:00', '12:00')),
      )).single;
      expect(problem.code, ProblemCode.sequenceTooLong);
      expect(problem.plans, plans);

      final outcome = await desk.apply(desk.hoursOf(_mornings('7:00', '8:00')));
      expect(outcome.affectedPlans, unorderedEquals(plans));
      expect(outcome.records.single, isA<DayPartHours>());
    });
  });

  group('граници при промяна', () {
    test('„през 60 дни“ не освобождава 60 месеца или седмици, а край по брой '
        'не освобождава най-много на ден', () async {
      final desk = Desk('5.01 0:30');
      final first = day('6.01');
      DraftDaysOf weeks(int every) => DraftEveryNWeeks(
        every: every,
        weekdays: const {Weekday.wednesday},
        anchorDate: first,
      );
      for (final (before, after, range) in [
        (
          DraftEveryNDays(every: 60, anchorDate: first),
          DraftEveryNMonths(every: 60, anchorDate: first),
          ScheduleLimits.everyMonths,
        ),
        (
          DraftEveryNDays(every: 60, anchorDate: first),
          weeks(60),
          ScheduleLimits.everyWeeks,
        ),
        (
          weeks(1),
          DraftEveryNDays(every: 1, anchorDate: first),
          ScheduleLimits.everyDays,
        ),
      ]) {
        final [plan] = await desk.create([
          draft(clock(['9:00'], days: before)),
        ]);
        final problem = (await desk.refuse(
          desk.editing(plan, draft(clock(['9:00'], days: after))),
        )).single;
        expect(
          (problem.code, problem.field, problem.range),
          (ProblemCode.outOfRange, 'every', range),
        );
      }
      final [counted] = await desk.create([
        draft(clock(['9:00']), end: const DraftCount(count: 200)),
      ]);
      final limited = draft(
        clock(['9:00']),
        end: const DraftCount(count: 200),
        constraints: [MaxPerDay(count: 200)],
      );
      expect(codes(await desk.refuse(desk.editing(counted, limited))), [
        (ProblemCode.outOfRange, 'count'),
      ]);
    });

    test('фаза, която свършва преди началото си, и дата преди 1900 г. '
        '(BR7.2)', () async {
      final desk = Desk('5.01 0:30');
      PlanDraft until(LocalDate first, LocalDate? second) => draftOf([
        DraftIntakes(
          end: DraftDate(lastDate: first),
          rule: clock(['8:00']),
        ),
        DraftIntakes(
          end: second == null
              ? const DraftNoEnd()
              : DraftDate(lastDate: second),
          rule: clock(['9:00']),
        ),
      ]);
      for (final (entered, code) in [
        (until(LocalDate(1800, 1, 1), null), ProblemCode.outOfRange),
        (until(day('4.01'), null), ProblemCode.endBeforeStart),
        (until(day('20.01'), day('10.01')), ProblemCode.endBeforeStart),
        (until(day('20.01'), day('20.01')), ProblemCode.endBeforeStart),
      ]) {
        expect(codes(await desk.refuse(desk.creating([entered]))), [
          (code, 'lastDate'),
        ]);
      }
      await desk.create([until(day('20.01'), day('21.01'))]);

      // Записана фаза с минал край не спира следващите промени.
      final [plan] = await desk.create([until(day('6.01'), null)]);
      desk.moveTo('9.01 10:00');
      final later = until(day('6.01'), day('30.01'));
      await desk.apply(desk.editing(plan, later));
    });

    test('сметнатите дати също са до 31.12.2100', () async {
      final late = Desk('31.12.2100 21:00');
      final entered = draft(clock(['8:00']));
      final computed = (await late.refuse(late.creating([entered]))).single;
      expect(computed.code, ProblemCode.outOfRange);
      expect(computed.range, ScheduleLimits.storedDates);

      final desk = Desk('5.01.2095 0:30');
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      final chosen = (await desk.refuse(
        desk.editing(
          plan,
          draft(clock(['9:00'], days: onDays({Weekday.monday}))),
          from: FromDate(date: day('5.01.2103')),
        ),
      )).single;
      expect((chosen.code, chosen.field), (ProblemCode.outOfRange, 'date'));
      expect((chosen.range! as DateRange).max, ScheduleLimits.storedDates.max);
    });

    test('всички липси наведнъж и при смяна на „според последния прием“ '
        '(BR7.1)', () async {
      final desk = Desk('5.01 0:30');
      const both = [
        (ProblemCode.noInterval, 'everyMinutes'),
        (ProblemCode.noFirstTime, 'firstAt'),
      ];
      final [a, b] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10)),
      ]);
      const empty = DraftSinceLast();
      expect(codes(await desk.refuse(desk.leaving(b, draft(empty)))), both);
      expect(codes(await desk.refuse(desk.leaving(a, draft(empty)))), both);

      final [plan] = await desk.create([
        draft(sinceLast(8)),
      ], firstAt: at('5.01 9:00'));
      expect(codes(await desk.refuse(desk.editing(plan, draft(empty)))), both);
      // Същият интервал: първи час не се иска, липсва само броят дни.
      final same = draft(sinceLast(8), end: const DraftDays());
      expect(codes(await desk.refuse(desk.editing(plan, same))), [
        (ProblemCode.noEnd, 'days'),
      ]);
    });

    test('първият час е най-късно до 10 години', () async {
      final desk = Desk('5.01 0:30');
      final far = at('5.01.2057 9:00');
      final [a, b] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10)),
      ]);
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      final [waiting] = await desk.create([
        draft(sinceLast(8)),
      ], firstAt: at('5.01 9:00'));
      final entered = draft(sinceLast(8));
      for (final change in [
        desk.creating([entered], firstAt: far),
        desk.editing(plan, entered, firstAt: far),
        desk.leaving(b, entered, firstAt: far),
        desk.leaving(a, entered, firstAt: far),
        desk.resuming(waiting, firstAt: far),
        SetFirstTime(plan: waiting, firstAt: far, phoneZone: desk.phoneZone),
      ]) {
        final problem = (await desk.refuse(change)).single;
        expect(
          (problem.code, problem.field),
          (ProblemCode.outOfRange, 'firstAt'),
        );
        expect(
          problem.range,
          DateRange(min: day('5.01'), max: day('5.01.2037')),
        );
      }
      await desk.create([entered], firstAt: at('5.01.2037 9:00'));
    });
  });

  test('прегледът не показва лекарство, на което само е отпаднала '
      'предстоящата поредица (BR7.5, К6)', () async {
    final desk = Desk('5.01 0:30');
    final [a] = await desk.create([
      draft(clock(['8:00'])),
    ]);
    final [b] = await desk.create([
      draft(clock(['12:00'])),
    ]);
    await desk.apply(
      desk.arranging(a, [
        (a, draft(clock(['8:00']))),
        (b, draft(afterPrevious(10))),
      ], from: FromDate(date: day('10.01'))),
    );
    desk.moveTo('5.01 10:00');
    final change = desk.editing(
      a,
      draft(clock(['9:00'])),
      from: const FromTomorrow(),
    );
    expect(await desk.preview(change), [
      '5.01 8:00, доза 1',
      ...daily(['6.01', '7.01'], ['9:00']),
    ]);
    expect(await desk.preview(desk.pausing(a)), isEmpty);
  });

  group('последната проверка преди записа', () {
    /// Проблемите, когато лекарствата в поредицата са с тези правила и места.
    Future<List<(ProblemCode, String)>> found(
      List<(TimeRule, int?)> parts, {
      LocalDate? startDate,
    }) async {
      final desk = Desk('5.01 0:30');
      final now = desk.now;
      final records = <PlanRecord>[
        for (final (index, (rule, position)) in parts.indexed) ...[
          PlanHead(
            id: PlanId('plan-$index'),
            person: person,
            subject: MedicineSubject(id: MedicineId('medicine-$index')),
            recordedAt: now,
          ),
          PlanVersion(
            id: PlanVersionId('version-$index'),
            plan: PlanId('plan-$index'),
            changeNumber: 1,
            effectiveFrom: now,
            zone: desk.phoneZone,
            status: PlanStatus.active,
            sequence: position == null
                ? null
                : SequencePlace(
                    id: const SequenceId('sequence'),
                    position: position,
                  ),
            timetable: Timetable(
              startDate: startDate ?? day('5.01'),
              phases: [IntakePhase(end: const NoEnd(), rule: rule)],
            ),
            recordedAt: now,
          ),
        ],
      ];
      final plans = await desk.store.load(null);
      return codes(
        checkRecords(
          plans,
          createRules(plans: plans, last: desk.last, zones: desk.zones),
          records,
        ),
      );
    }

    TimeRule first(int index) => ClockRule(
      days: const EveryDay(),
      slots: [
        ClockSlot(
          id: SlotId('slot-$index'),
          at: slotTime('9:00'),
          dose: const SameDose(dose: null),
        ),
      ],
    );
    TimeRule after(int index) => AfterPreviousRule(
      waitMinutes: 10,
      slot: DoseSlot(id: SlotId('slot-$index')),
    );

    test('невъзможната версия не излиза', () async {
      const short = (ProblemCode.sequenceTooShort, 'phases');
      const notClock = (ProblemCode.sequenceFirstNotClock, 'phases');
      const noWait = (ProblemCode.noWait, 'waitMinutes');
      expect(await found([(first(1), null)]), isEmpty);
      expect(await found([(first(1), 1), (after(2), 2)]), isEmpty);
      expect(await found([(after(1), null)]), [short]);
      expect(await found([(first(1), 1)]), [short]);
      expect(await found([(after(1), 1), (after(2), 2)]), [notClock]);
      expect(await found([(first(1), 1), (first(2), 2)]), [noWait]);
      expect(await found([(first(1), 1), (after(2), 3)]), [short]);
      expect(await found([(first(1), 1), (after(2), 2), (after(3), 2)]), [
        short,
      ]);
      for (final date in [LocalDate(1899, 12, 31), LocalDate(2101, 1, 1)]) {
        expect(await found([(first(1), null)], startDate: date), [
          (ProblemCode.outOfRange, 'days'),
        ]);
      }
    });
  });

  test('прегледът на отказана промяна е празен, а на нов план са три '
      'приема (BR7.5)', () async {
    final desk = Desk('5.01 10:00');
    Future<List<String>> preview(PlanDraft entered) async => rows(
      desk.changes
          .preview(
            await desk.store.load(null),
            desk.creating([entered]),
            desk.now,
            desk.last,
          )
          .intakes,
    );
    expect(await preview(draft(clock([]))), isEmpty);
    expect(
      await preview(draft(clock(['9:00']))),
      daily(dates('6.01', 3), ['9:00']),
    );
  });
}
