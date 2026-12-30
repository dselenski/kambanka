@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/world.dart';

/// Най-голямото цяло число.
const _huge = 0x7fffffffffffffff;
const _now = '5.01 0:30';

/// Всяка стойност от [allowed] се записва, а всяка от [refused] дава само
/// `outOfRange` за [field] с границите [range]. Действието се прави на нов
/// телефон от [enter].
Future<void> _expectRange(
  String field,
  AllowedRange range, {
  required List<int> allowed,
  required List<int> refused,
  required PlanChange Function(World world, int value) enter,
  String now = _now,
  int draft = 0,
}) async {
  for (final value in allowed) {
    final world = World(now);
    final outcome = await world.apply(enter(world, value));
    expect(
      outcome.records.whereType<PlanVersion>(),
      isNotEmpty,
      reason: '$field = $value',
    );
  }
  for (final value in refused) {
    final world = World(now);
    final problems = await world.refuse(enter(world, value));
    expect(
      [for (final one in problems) (one.code, one.field, one.draft, one.range)],
      [(ProblemCode.outOfRange, field, draft, range)],
      reason: '$field = $value',
    );
  }
}

/// Същото за нов план с една чернова.
Future<void> _expectDraftRange(
  String field,
  AllowedRange range, {
  required List<int> allowed,
  required List<int> refused,
  required PlanDraft Function(int value) entered,
}) => _expectRange(
  field,
  range,
  allowed: allowed,
  refused: refused,
  enter: (world, value) => world.creating([entered(value)]),
);

/// Толкова различни часа в един ден, през 10 минути.
DraftClock _manyTimes(int count) =>
    clock([for (var i = 0; i < count; i++) '${i ~/ 6}:${i % 6}0']);

DraftDose _amount(int? numerator, int? denominator, MeasureKind kind) =>
    DraftAmountDose(
      numerator: numerator,
      denominator: denominator,
      measure: DoseMeasure(kind: kind),
    );

/// Дозата е над 0 и до [max] за мярката.
Future<void> _expectDose(MeasureKind kind, int max) async {
  final range = NumberRange(min: 0, max: max, isAboveMin: true);
  await _expectDraftRange(
    'dose',
    range,
    allowed: [1, max],
    refused: [0, -1, max + 1, _huge],
    entered: (value) => draft(clock(['9:00'], dose: _amount(value, 1, kind))),
  );
  // Дробите се сравняват точно: най-малката минава, половинка над края не.
  await _expectDraftRange(
    'dose',
    range,
    allowed: [2 * max],
    refused: [2 * max + 1],
    entered: (value) => draft(clock(['9:00'], dose: _amount(value, 2, kind))),
  );
}

/// График на определени дни в 9:00 с първи ден [first].
PlanDraft _everyTwoDaysFrom(LocalDate first) =>
    draft(clock(['9:00'], days: DraftEveryNDays(every: 2, anchorDate: first)));

PlanDraft _until(LocalDate last) =>
    draft(clock(['9:00']), end: DraftDate(lastDate: last));

Future<void> _expectOutOfDates(
  World world,
  PlanDraft entered,
  String field,
  DateRange range,
) async {
  final problem = (await world.refuse(world.creating([entered]))).single;
  expect(problem.code, ProblemCode.outOfRange);
  expect(problem.field, field);
  expect(problem.range, range);
}

IntakePhase _onlyPhase(PlanVersion version) =>
    version.timetable!.phases.single as IntakePhase;

void main() {
  group('П73 границите на числата', () {
    test('П73.1 часове в един ден: от 1 до 100', () async {
      await _expectDraftRange(
        'slots',
        const NumberRange(min: 1, max: 100),
        allowed: [1, 100],
        refused: [101],
        entered: (value) => draft(_manyTimes(value)),
      );
      final world = World(_now);
      final problems = await world.refuse(
        world.creating([draft(_manyTimes(0))]),
      );
      expect([for (final one in problems) one.code], [ProblemCode.noTimes]);
    });

    test('П73.2 интервал: от 1 до 72 часа', () async {
      const range = NumberRange(min: 60, max: 4320);
      const allowed = [60, 120, 4320];
      // И в границите се приемат само цели часове.
      const refused = [59, 61, 90, 4319, 0, -60, 4321, 4380, _huge];
      await _expectDraftRange(
        'everyMinutes',
        range,
        allowed: allowed,
        refused: refused,
        entered: (value) => draft(
          DraftEveryHours(
            everyMinutes: value,
            firstTime: hour('9:00'),
            dose: pills(1),
          ),
        ),
      );
      await _expectRange(
        'everyMinutes',
        range,
        allowed: allowed,
        refused: refused,
        enter: (world, value) => world.creating([
          draft(DraftSinceLast(everyMinutes: value, dose: pills(1))),
        ], firstAt: at('5.01 9:00')),
      );
    });

    test('П73.3 дни на край и на почивка: от 1 до 365', () async {
      const range = NumberRange(min: 1, max: 365);
      const allowed = [1, 365];
      const refused = [0, -1, 366, _huge];
      await _expectDraftRange(
        'days',
        range,
        allowed: allowed,
        refused: refused,
        entered: (value) => draft(clock(['9:00']), end: DraftDays(days: value)),
      );
      await _expectDraftRange(
        'days',
        range,
        allowed: allowed,
        refused: refused,
        entered: (value) => cycle(21, value, clock(['9:00'])),
      );
    });

    test('П73.4 брой приеми: от 1 до 1500', () async {
      await _expectDraftRange(
        'count',
        const NumberRange(min: 1, max: 1500),
        allowed: [1, 1500],
        refused: [0, -1, 1501, _huge],
        entered: (value) =>
            draft(clock(['9:00']), end: DraftCount(count: value)),
      );
    });

    test('П73.5 изчакване в поредица: от 1 до 1440 минути', () async {
      await _expectRange(
        'waitMinutes',
        const NumberRange(min: 1, max: 1440),
        allowed: [1, 1440],
        refused: [0, -1, 1441, _huge],
        draft: 1,
        // През ден, за да се побере и цяло денонощие.
        enter: (world, value) => world.creating([
          _everyTwoDaysFrom(day('5.01')),
          draft(afterPrevious(value)),
        ]),
      );
    });

    test('П73.6 през N дни: от 2 до 365', () async {
      await _expectDraftRange(
        'every',
        const NumberRange(min: 2, max: 365),
        allowed: [2, 365],
        refused: [1, 0, -1, 366, _huge],
        entered: (value) => draft(
          clock([
            '9:00',
          ], days: DraftEveryNDays(every: value, anchorDate: day('5.01'))),
        ),
      );
    });

    test('П73.7 през N седмици: от 1 до 52', () async {
      await _expectDraftRange(
        'every',
        const NumberRange(min: 1, max: 52),
        allowed: [1, 52],
        refused: [0, -1, 53, _huge],
        entered: (value) => draft(
          clock(
            ['9:00'],
            days: DraftEveryNWeeks(
              every: value,
              weekdays: {Weekday.tuesday},
              anchorDate: day('5.01'),
            ),
          ),
        ),
      );
    });

    test('П73.8 през N месеца: от 1 до 12', () async {
      await _expectDraftRange(
        'every',
        const NumberRange(min: 1, max: 12),
        allowed: [1, 12],
        refused: [0, -1, 13, _huge],
        entered: (value) => draft(
          clock([
            '9:00',
          ], days: DraftEveryNMonths(every: value, anchorDate: day('5.01'))),
        ),
      );
    });

    test('П73.9 доза в бройни: над 0 до 50', () async {
      await _expectDose(MeasureKind.piece, 50);
    });

    test('П73.10 доза в мл: над 0 до 1000', () async {
      await _expectDose(MeasureKind.ml, 1000);
    });

    test('П73.11 доза в капки: над 0 до 200', () async {
      await _expectDose(MeasureKind.drops, 200);
    });

    test('П73.12 доза в друга мярка: над 0 до 50', () async {
      await _expectDose(MeasureKind.other, 50);
    });

    test('П73.13 доза в своя мярка: над 0 до 100 000', () async {
      await _expectDose(MeasureKind.own, 100000);
    });

    test('П73.14 знаменател на дозата: от 1 до 1000', () async {
      await _expectDraftRange(
        'denominator',
        const NumberRange(min: 1, max: 1000),
        allowed: [1, 1000],
        refused: [0, -1, 1001, _huge],
        entered: (value) =>
            draft(clock(['9:00'], dose: _amount(1, value, MeasureKind.piece))),
      );
    });

    test('П73.15 фази в един план: от 0 до 100', () async {
      await _expectDraftRange(
        'phases',
        const NumberRange(min: 0, max: 100),
        allowed: [0, 100],
        refused: [101],
        entered: (value) => draftOf([
          for (var i = 0; i < value; i++)
            DraftIntakes(end: const DraftDays(days: 1), rule: clock(['9:00'])),
        ]),
      );
    });

    test('П73.16 дози в едно редуване: от 1 до 365', () async {
      await _expectDraftRange(
        'doses',
        const NumberRange(min: 1, max: 365),
        allowed: [1, 365],
        refused: [0, 366],
        entered: (value) => draft(
          DraftClock(
            days: const DraftEveryDay(),
            slots: [
              DraftSlot(
                at: slotTime('9:00'),
                dose: DraftDoseByDay(doses: List.filled(value, pills(1))),
              ),
            ],
          ),
        ),
      );
    });

    test('П73.17 отместване от събитие: до 1440 минути преди или след '
        'него', () async {
      await _expectDraftRange(
        'offsetMinutes',
        const NumberRange(min: -1440, max: 1440),
        allowed: [-1440, 0, 1440],
        refused: [-1441, 1441, _huge, -_huge],
        entered: (value) => draft(
          DraftEvent(
            event: const WakeUp(),
            offsetMinutes: value,
            dose: pills(1),
          ),
        ),
      );
    });

    test('П73.18 граници по указание: минути до една година и брой до '
        '100', () async {
      PlanDraft limited(PlanConstraint constraint) =>
          draft(clock(['9:00']), constraints: [constraint]);
      for (final constraint in <PlanConstraint Function(int)>[
        (value) => MinBetween(minutes: value),
        (value) => OnTimeWindow(minutes: value),
        (value) =>
            DistanceFromPlan(other: const PlanId('plan-9'), minutes: value),
      ]) {
        await _expectDraftRange(
          'minutes',
          const NumberRange(min: 1, max: 525600),
          allowed: [1, 525600],
          refused: [0, -1, 525601, _huge],
          entered: (value) => limited(constraint(value)),
        );
      }
      await _expectDraftRange(
        'count',
        const NumberRange(min: 1, max: 100),
        allowed: [1, 100],
        refused: [0, -1, 101, _huge],
        entered: (value) => limited(MaxPerDay(count: value)),
      );
    });
  });

  group('П74 границите на датите', () {
    final range = DateRange(min: day('5.01'), max: day('5.01.2037'));

    test('П74.1 първи ден днес се записва, а вчера не', () async {
      final world = World(_now);
      await world.create(_everyTwoDaysFrom(day('5.01')));
      expect(
        await world.rings(_now, '8.01 0:00'),
        daily(['5.01', '7.01'], ['9:00']),
      );

      final other = World(_now);
      final problems = await other.refuse(
        other.creating([_everyTwoDaysFrom(day('4.01'))]),
      );
      expect(codes(problems), [(ProblemCode.firstDayPassed, 'anchorDate')]);
    });

    test('П74.2 първи ден след точно 10 години се намира, а ден по-късно се '
        'отказва', () async {
      final world = World(_now);
      final plan = await world.create(_everyTwoDaysFrom(day('5.01.2037')));
      final next = await world.next(plan, _now);
      expect(rows(next.intakes), ['5.01.2037 9:00, доза 1']);
      expect(next.notComputed, isEmpty);

      await _expectOutOfDates(
        World(_now),
        _everyTwoDaysFrom(day('6.01.2037')),
        'anchorDate',
        range,
      );
    });

    test('П74.3 последен ден: от днес до 10 години напред', () async {
      for (final last in ['5.01', '5.01.2037']) {
        final world = World(_now);
        final plan = await world.create(_until(day(last)));
        expect(
          _onlyPhase(await world.newest(plan)).end,
          DateEnd(lastDate: day(last)),
        );
      }
      final world = World(_now);
      final problems = await world.refuse(
        world.creating([_until(day('4.01'))]),
      );
      expect(codes(problems), [(ProblemCode.endBeforeStart, 'lastDate')]);
      await _expectOutOfDates(
        World(_now),
        _until(day('6.01.2037')),
        'lastDate',
        range,
      );
    });

    test('П74.4 от 29.02.2028 десет години са до 28.02.2038', () async {
      const now = '29.02.2028 0:30';
      final range = DateRange(min: day('29.02.2028'), max: day('28.02.2038'));
      await World(now).create(_everyTwoDaysFrom(day('28.02.2038')));
      await World(now).create(_until(day('28.02.2038')));
      await _expectOutOfDates(
        World(now),
        _everyTwoDaysFrom(day('1.03.2038')),
        'anchorDate',
        range,
      );
      await _expectOutOfDates(
        World(now),
        _until(day('1.03.2038')),
        'lastDate',
        range,
      );
    });

    test('П74.5 край, сметнат след 31.12.2100: отказ за броя дни', () async {
      PlanDraft lasting(int days) =>
          draft(clock(['9:00']), end: DraftDays(days: days));
      final world = World('1.12.2100 0:30');
      final plan = await world.create(lasting(31));
      final end = _onlyPhase(await world.newest(plan)).end as DaysEnd;
      expect(end.lastDate, day('31.12.2100'));

      final other = World('1.12.2100 0:30');
      final problems = await other.refuse(other.creating([lasting(32)]));
      expect(codes(problems), [(ProblemCode.outOfRange, 'days')]);
      expect(
        problems.single.range,
        DateRange(min: day('1.01.1900'), max: day('31.12.2100')),
      );
    });
  });

  group('П75 позволеното празно', () {
    test('П75.1 „Засега без график“', () async {
      final world = World(_now);
      final plan = await world.create(draftOf([]));
      final version = await world.newest(plan);
      expect(version.timetable, isNull);
      expect(version.status, PlanStatus.active);
      // `rings` проверява и че в notComputed няма нищо.
      expect(await world.rings(_now, '4.02 0:30'), isEmpty);
    });

    test('П75.2 цикъл 21 дни прием и 7 почивка', () async {
      final world = World(_now);
      final plan = await world.create(cycle(21, 7, clock(['9:00'])));
      final timetable = (await world.newest(plan)).timetable!;
      expect(timetable.repeats, isTrue);
      expect(timetable.phases, hasLength(2));
      expect(timetable.phases.last, RestPhase(end: DaysEnd(days: 7)));
      expect(
        await world.rings(_now, '4.02 0:30'),
        daily([...dates('5.01', 21), '2.02', '3.02'], ['9:00']),
      );
    });

    test('П75.3 лекарство без доза', () async {
      final world = World(_now);
      final plan = await world.create(
        draft(clock(['9:00'], dose: const DraftNoDose())),
      );
      final rule = _onlyPhase(await world.newest(plan)).rule as ClockRule;
      expect(rule.slots.single.dose, const SameDose());
      expect(
        await world.rings(_now, '7.01 0:00'),
        daily(['5.01', '6.01'], ['9:00'], dose: 'без доза'),
      );
    });

    test('П75.4 първото в поредица е без изчакване', () async {
      final world = World(_now);
      final [first, second] = await world.createAll([
        draft(clock(['9:00'])),
        draft(afterPrevious(10)),
      ]);
      final versions = [await world.newest(first), await world.newest(second)];
      expect([for (final one in versions) one.sequence!.position], [1, 2]);
      expect(versions[0].sequence!.id, versions[1].sequence!.id);
      expect(_onlyPhase(versions[0]).rule, isA<ClockRule>());
      expect(
        (_onlyPhase(versions[1]).rule as AfterPreviousRule).waitMinutes,
        10,
      );
      world.moveTo('5.01 12:00');
      expect(rows(await world.takeAllFrom(_now)), [
        '5.01 9:00, доза 1',
        '5.01 9:10, доза 1',
      ]);
    });
  });

  group('П76 старото не пречи на новото', () {
    test('П76.1 далечен край след върнат часовник: доза, „Пауза“ и „Спри“ '
        'минават', () async {
      Future<(World, PlanId)> back() async {
        final world = World('5.01.2030 0:30');
        final plan = await world.create(_until(day('5.01.2040')));
        world.moveTo('5.01 10:00');
        return (world, plan);
      }

      final (edited, first) = await back();
      await edited.edit(
        first,
        draft(
          clock(['9:00'], dose: pills(2)),
          end: DraftDate(lastDate: day('5.01.2040')),
        ),
      );
      final phase = _onlyPhase(await edited.newest(first));
      expect(phase.end, DateEnd(lastDate: day('5.01.2040')));
      expect(
        (phase.rule as ClockRule).slots.single.dose,
        SameDose(dose: storedPills(2)),
      );

      final (paused, second) = await back();
      await paused.pause(second);
      expect(await paused.rings('5.01.2030 0:00', '8.01.2030 0:00'), isEmpty);

      final (stopped, third) = await back();
      await stopped.stop(third);
      expect((await stopped.newest(third)).status, PlanStatus.stopped);
      expect(await stopped.rings('5.01.2030 0:00', '8.01.2030 0:00'), isEmpty);
    });

    test('П76.2 записани стойности над границата: смятат се и часът се '
        'сменя', () async {
      final start = at('4.01 0:30');
      final last = day(later('4.01', 399));
      for (final (dose, end, entered) in <(int, PhaseEnd, DraftEnd)>[
        (1, DaysEnd(days: 400, lastDate: last), const DraftDays(days: 400)),
        (60, const NoEnd(), const DraftNoEnd()),
        (1, CountEnd(count: 2000), const DraftCount(count: 2000)),
      ]) {
        final world = World('5.01 8:00');
        const plan = PlanId('plan-1');
        await world.store.append([
          PlanHead(
            id: plan,
            person: person,
            subject: const MedicineSubject(id: MedicineId('medicine-9')),
            recordedAt: start,
          ),
          PlanVersion(
            id: const PlanVersionId('version-1'),
            plan: plan,
            changeNumber: 1,
            effectiveFrom: start,
            zone: const ZoneId(sofia),
            status: PlanStatus.active,
            timetable: Timetable(
              startDate: day('4.01'),
              phases: [
                IntakePhase(
                  end: end,
                  rule: ClockRule(
                    days: const EveryDay(),
                    slots: [
                      ClockSlot(
                        id: const SlotId('slot-1'),
                        at: slotTime('9:00'),
                        dose: SameDose(dose: storedPills(dose)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            recordedAt: start,
          ),
        ]);
        await world.takeAllFrom('4.01 0:30');
        expect(
          await world.rings('5.01 8:00', '7.01 0:00'),
          daily(['5.01', '6.01'], ['9:00'], dose: 'доза $dose'),
        );

        await world.edit(
          plan,
          draft(
            clock(['10:00'], dose: pills(dose)),
            end: entered,
            chosen: {Chosen.times},
          ),
        );
        expect(_onlyPhase(await world.newest(plan)).end, end);
        expect(
          await world.rings('5.01 8:00', '7.01 0:00'),
          daily(['5.01', '6.01'], ['10:00'], dose: 'доза $dose'),
        );
      }
    });

    test('П76.3 часът минава между проверката и записа: проблем, а не '
        'изключение', () async {
      final world = World('5.01 8:59');
      final change = world.creating([_everyTwoDaysFrom(day('5.01'))]);
      expect(await world.check(change), isEmpty);

      world.moveTo('5.01 9:01');
      final outcome = await world.tryChange(change);
      expect(codes(outcome.problems), [
        (ProblemCode.firstDayPassed, 'anchorDate'),
      ]);
      expect(outcome.records, isEmpty);
    });
  });
}
