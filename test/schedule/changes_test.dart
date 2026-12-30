@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/changes/difference.dart';
import 'package:schedule/src/changes/slot_match.dart';
import 'package:schedule/src/rules/schedule_rules.dart';

import 'change_desk.dart';

const _times = {Chosen.times};

/// Измислена зона, в която на 28.03 часовникът отива от 23:00 на 0:00.
final class _MidnightZones implements ZoneSource {
  static Moment utc(int day, int hour, [int minute = 0]) =>
      Moment(DateTime.utc(2027, 3, day, hour, minute).millisecondsSinceEpoch);

  @override
  ZoneChanges? changesFor(ZoneId zone) => ZoneChanges(
    zone: zone,
    offsets: [
      const ZoneOffset(from: Moment(0), seconds: -7200),
      ZoneOffset(from: utc(28, 1), seconds: -3600),
    ],
    coversFrom: const Moment(0),
    coversUntil: utc(5000, 0),
  );
}

/// „Преди лягане“ е след полунощ.
final _lateHours = hoursSet(fourHours('8:00', '13:00', '20:00', '0:30'));

/// План с [times] от 3.01, на който приемите в [taken] са взети.
Future<(Desk, PlanId)> _lateBedtime(
  List<String> times, {
  required List<String> taken,
  String now = '5.01 10:00',
}) async {
  final desk = Desk('3.01 12:00');
  await desk.apply(desk.hoursOf(_lateHours));
  final [plan] = await desk.create([draft(clock(times))]);
  for (final one in taken) {
    desk.moveTo(one);
    await desk.take(plan, one);
  }
  desk.moveTo(now);
  return (desk, plan);
}

/// Кое старо място продължава всеки нов час; „нов“ е ново място.
List<String> _matched(List<String> before, List<String> after) {
  final ids = CountingIds();
  final slots = matchSlots(
    old: [
      for (final time in before)
        (id: SlotId(time), at: slotTime(time), weekdays: null),
    ],
    fresh: [for (final time in after) (at: slotTime(time), weekdays: null)],
    order: DayOrder(_lateHours, day('5.01')),
    ids: ids,
  );
  return [
    for (final one in slots) before.contains(one.value) ? one.value : 'нов',
  ];
}

Difference _between(DraftRule before, DraftRule after) =>
    Difference.between(draft(before), draft(after));

/// А е сама в 9:00, а Б сама в 12:00; от 10.01 са в поредица Б, А.
Future<(Desk, PlanId, PlanId)> _upcomingSequence() async {
  final desk = Desk('4.01 0:30');
  final [a] = await desk.create([
    draft(clock(['9:00'])),
  ]);
  final [b] = await desk.create([
    draft(clock(['12:00'])),
  ]);
  desk.moveTo('4.01 13:00');
  await desk.apply(
    desk.arranging(b, [
      (b, draft(clock(['12:00']))),
      (a, draft(afterPrevious(10))),
    ], from: FromDate(date: day('10.01'))),
  );
  desk.moveTo('5.01 8:00');
  return (desk, a, b);
}

void main() {
  group('кой нов час кой стар продължава (BR6.13)', () {
    test('еднаквите часове първо, останалите по ред', () {
      expect(_matched(['8:00', '20:00'], ['14:00', '20:00']), [
        '8:00',
        '20:00',
      ]);
      expect(_matched(['8:00', '12:00'], ['12:00', '16:00']), [
        '12:00',
        '8:00',
      ]);
    });

    test('частите от деня се сдвояват по часа си, а „преди лягане“ след '
        'полунощ е последно', () {
      expect(_matched(['сутрин', '9:00'], ['10:00', 'обед']), [
        'сутрин',
        '9:00',
      ]);
      expect(_matched(['сутрин', '20:00'], ['9:00', 'вечер']), [
        'сутрин',
        '20:00',
      ]);
      expect(_matched(['9:00', 'преди лягане'], ['21:00', 'обед']), [
        'преди лягане',
        '9:00',
      ]);
    });

    test('добавен час е ново място', () {
      expect(_matched(['9:00'], ['14:00', '9:00']), ['нов', '9:00']);
    });
  });

  group('какво е различно (BR6.4)', () {
    test('друг час, доза или ден не е друг вид', () {
      final time = _between(clock(['9:00']), clock(['10:00']));
      expect((time.times, time.isBig), (true, false));
      final dose = _between(clock(['9:00']), clock(['9:00'], dose: pills(2)));
      expect((dose.times, dose.isBig), (false, false));
      final added = _between(clock(['9:00']), clock(['14:00', '9:00']));
      expect((added.times, added.isBig), (true, false));
      // Решение на архитекта, 30.12.2026.
      final exact = _between(clock(['сутрин']), clock(['8:00']));
      expect((exact.times, exact.isBig), (true, false));
    });

    test('друг вид, брой и интервал', () {
      for (final (before, after) in [
        (clock(['9:00']), clock(['9:00'], days: onDays(weekend))),
        (clock(['8:00', '20:00']), clock(['9:00', '14:00', '21:00'])),
        (clock(['8:00', '20:00']), clock(['8:00'])),
        (sinceLast(8), sinceLast(6)),
        (clock(['9:00']), everyHours(8, '9:00')),
      ]) {
        expect(_between(before, after).isBig, isTrue);
      }
    });
  });

  group('смяна на графика', () {
    test('нов план: главата, версията и ден 1', () async {
      final desk = Desk('5.01 10:00');
      final outcome = await desk.apply(
        desk.creating([
          draft(clock(['9:00']), end: const DraftDays(days: 7)),
        ]),
      );

      final [head as PlanHead, version as PlanVersion] = outcome.records;
      expect(version.plan, head.id);
      expect(version.changeNumber, 1);
      expect(version.effectiveFrom, desk.now);
      expect(version.timetable!.startDate, day('6.01'));
      expect(phaseOf(version).end, DaysEnd(days: 7, lastDate: day('12.01')));
    });

    test('само доза: мястото остава същото при всеки вид график '
        '(BR6.4, BR6.13)', () async {
      final kinds = <DraftRule Function(DraftDose)>[
        (dose) => DraftEvent(
          event: const WakeUp(),
          offsetMinutes: 30,
          windowStart: hour('6:00'),
          windowEnd: hour('10:00'),
          dose: dose,
        ),
        (dose) => DraftAsNeeded(dose: dose),
        (dose) => DraftDates(
          slots: [
            DraftDatedSlot(
              time: hour('9:00'),
              dose: dose,
              dates: [day('7.01'), day('9.01')],
            ),
          ],
        ),
        (dose) => everyHours(8, '9:00', dose: dose),
      ];
      (SlotId, Dose?) slotOf(PlanVersion version) =>
          switch (phaseOf(version).rule) {
            EventRule(:final slot) ||
            AsNeededRule(:final slot) => (slot.id, slot.dose),
            DatesRule(:final slots) => (
              slots.single.slot.id,
              slots.single.slot.dose,
            ),
            FixedHoursRule(:final slots) => (slots.first.id, slots.first.dose),
            _ => throw StateError('друг вид'),
          };
      for (final kind in kinds) {
        final desk = Desk('5.01 0:30');
        final [plan] = await desk.create([draft(kind(pills(1)))]);
        final before = slotOf(await desk.newest(plan));
        desk.moveTo('5.01 8:30');
        await desk.apply(desk.editing(plan, draft(kind(pills(2)))));

        final after = slotOf(await desk.newest(plan));
        expect(after.$1, before.$1);
        expect(after.$2, isNot(before.$2));
      }
    });

    test('само час: същото място и начало сега', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      final before = await desk.newest(plan);
      desk.moveTo('5.01 8:30');
      final outcome = await desk.apply(
        desk.editing(plan, draft(clock(['9:40']), chosen: _times)),
      );

      expect(outcome.effectiveFrom, desk.now);
      expect(outcome.affectedPlans, [plan]);
      final after = await desk.newest(plan);
      expect(after.changeNumber, 2);
      expect(
        (phaseOf(after).rule as ClockRule).slots.single.id,
        (phaseOf(before).rule as ClockRule).slots.single.id,
      );
    });

    test('друг вид в зает ден е от утре, с нови места', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['8:00', '20:00'])),
      ]);
      await desk.take(plan, '5.01 8:00');
      desk.moveTo('5.01 10:00');
      final outcome = await desk.apply(
        desk.editing(plan, draft(clock(['9:00', '14:00', '21:00']))),
      );

      expect(outcome.movedToNextDay, isTrue);
      expect(outcome.effectiveFrom, at('6.01 0:00'));
      expect(await desk.rings('5.01 10:00', '7.01 0:00'), [
        '5.01 20:00, доза 1',
        ...daily(['6.01'], ['9:00', '14:00', '21:00']),
      ]);
    });

    test('нов първи час на 8 часа не сближава два приема (BR3.5)', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([draft(everyHours(8, '7:00'))]);
      await desk.take(plan, '5.01 15:00');
      desk.moveTo('5.01 20:00');
      final outcome = await desk.apply(
        desk.editing(
          plan,
          draft(everyHours(8, '9:00'), chosen: _times),
          from: const FromTomorrow(),
        ),
      );
      expect(outcome.effectiveFrom, at('6.01 9:00'));
      final rule = phaseOf(await desk.newest(plan)).rule as FixedHoursRule;
      expect(rule.countFrom, at('6.01 9:00'));
    });

    test('нов час при 48 и 72 часа пази дните, и когато първият прием е '
        'преместен през полунощ (BR2.2, BR3.2)', () async {
      for (final (hours, next) in [(48, 29), (72, 30)]) {
        final desk = Desk('5.01 0:30', zones: _MidnightZones())
          ..phone = 'Измислена/Зона'
          ..now = _MidnightZones.utc(27, 16);
        final [plan] = await desk.create([draft(everyHours(hours, '23:30'))]);
        final before = phaseOf(await desk.newest(plan)).rule as FixedHoursRule;
        // 23:30 на 27.03 липсва и идва в 0:00 на 28.03.
        expect(before.countFrom, _MidnightZones.utc(28, 1));

        desk.now = _MidnightZones.utc(28, 11);
        await desk.apply(
          desk.editing(
            plan,
            draft(everyHours(hours, '22:00'), chosen: _times),
            from: const FromTomorrow(),
          ),
        );
        final after = phaseOf(await desk.newest(plan)).rule as FixedHoursRule;
        // 27.03 в 22:00 по стария час.
        expect(after.countFrom, _MidnightZones.utc(28, 0));
        final rules = createRules(
          plans: await desk.store.load(null),
          last: desk.last,
          zones: desk.zones,
        );
        final first = rules
            .intakes(desk.now, _MidnightZones.utc(32, 0))
            .intakes
            .first;
        expect(first.plannedAt, _MidnightZones.utc(next, 23));
      }
    });

    test('спрян план на 8 часа започва след интервала от последния '
        'прием', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['14:00'])),
      ]);
      await desk.take(plan, '5.01 14:00');
      desk.moveTo('5.01 14:30');
      await desk.apply(desk.stopping(plan));
      desk.moveTo('5.01 15:00');
      await desk.apply(desk.editing(plan, draft(everyHours(8, '7:00'))));

      expect((await desk.newest(plan)).status, PlanStatus.active);
      expect(await desk.rings('5.01 15:00', '6.01 8:00', plan: plan), [
        '5.01 23:00, доза 1',
        '6.01 7:00, доза 1',
      ]);
    });

    test('спрян план на 8 часа: началото е избраният ден, затова смяна „от '
        'утре“ не маха днешния прием (BR3.5)', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['14:00'])),
      ]);
      await desk.take(plan, '5.01 14:00');
      desk.moveTo('5.01 14:30');
      await desk.apply(desk.stopping(plan));
      desk.moveTo('5.01 15:00');
      final fresh = await desk.apply(
        desk.editing(plan, draft(everyHours(8, '7:00'))),
      );
      expect(fresh.effectiveFrom, at('5.01 15:00'));

      desk.moveTo('5.01 15:10');
      final outcome = await desk.apply(
        desk.editing(
          plan,
          draft(everyHours(8, '7:00', dose: pills(2))),
          from: const FromTomorrow(),
        ),
      );
      expect(outcome.cancelsUpcomingFrom, isNull);
      expect(await desk.rings('5.01 15:00', '6.01 16:00', plan: plan), [
        '5.01 23:00, доза 1',
        '6.01 7:00, доза 2',
        '6.01 15:00, доза 2',
      ]);
    });

    test('ден 1 на спрян план е на първия прием, който звъни '
        '(BR4.1)', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['18:00'])),
      ]);
      await desk.take(plan, '5.01 18:00');
      desk.moveTo('5.01 18:30');
      await desk.apply(desk.stopping(plan));
      desk.moveTo('5.01 19:00');
      await desk.apply(
        desk.editing(
          plan,
          draft(everyHours(8, '7:00'), end: const DraftDays(days: 3)),
        ),
      );
      final version = await desk.newest(plan);
      expect(version.effectiveFrom, at('5.01 19:00'));
      expect(version.timetable!.startDate, day('6.01'));
      expect(phaseOf(version).end, DaysEnd(days: 3, lastDate: day('8.01')));
      expect(
        await desk.rings('5.01 19:00', '12.01 0:00', plan: plan),
        daily(['6.01', '7.01', '8.01'], ['7:00', '15:00', '23:00']),
      );
    });

    test('други фази или редуване започват от деня на смяната, а не от '
        'предишната вечер (BR4.2)', () async {
      final phases = draftOf([
        for (final dose in [3, 2])
          DraftIntakes(
            end: const DraftDays(days: 3),
            rule: clock(['преди лягане'], dose: pills(dose)),
          ),
      ]);
      final turns = draft(
        DraftClock(
          days: const DraftEveryDay(),
          slots: [
            DraftSlot(
              at: slotTime('преди лягане'),
              dose: DraftDoseByDay(doses: [pills(1), pills(2)]),
            ),
          ],
        ),
        end: const DraftDays(days: 2),
      );
      for (final (entered, expected) in [
        (
          phases,
          [
            for (final date in ['7.01', '8.01', '9.01']) '$date 0:30, доза 3',
            for (final date in ['10.01', '11.01', '12.01'])
              '$date 0:30, доза 2',
          ],
        ),
        (turns, ['7.01 0:30, доза 1', '8.01 0:30, доза 2']),
      ]) {
        final desk = Desk('4.01 12:00');
        await desk.apply(
          desk.hoursOf(hoursSet(fourHours('8:00', '13:00', '20:00', '0:30'))),
        );
        final [plan] = await desk.create([
          draft(clock(['вечер'])),
        ]);
        await desk.take(plan, '4.01 20:00');
        await desk.take(plan, '5.01 20:00');
        desk.moveTo('5.01 21:00');
        await desk.apply(
          desk.editing(plan, entered, from: const FromTomorrow()),
        );
        expect((await desk.newest(plan)).timetable!.startDate, day('6.01'));
        expect(await desk.rings('5.01 21:00', '15.01 0:00'), expected);
      }
    });

    test('друг местен час: новата зона и отказ „от днес“', () async {
      final desk = Desk('4.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['8:00'])),
      ]);
      desk
        ..phone = newYork
        ..moveTo('5.01 10:00');
      final entered = draft(clock(['8:00']), chosen: _times);
      expect(codes(await desk.refuse(desk.editing(plan, entered))), [
        (ProblemCode.zoneFromToday, 'from'),
      ]);
      await desk.apply(desk.editing(plan, entered, from: const FromTomorrow()));
      final after = await desk.newest(plan);
      expect(after.zone, const ZoneId(newYork));
      expect(after.effectiveFrom, at('6.01 0:00', zone: newYork));
    });

    test('друг местен час при „през 48 часа“: датите остават, часът е местен '
        '(BR3.2)', () async {
      final desk = Desk('4.01 7:00', phone: tokyo);
      final [plan] = await desk.create([draft(everyHours(48, '5:00'))]);
      desk
        ..phone = sofia
        ..moveTo('4.01 12:00');
      await desk.apply(
        desk.editing(
          plan,
          draft(everyHours(48, '5:00'), chosen: _times),
          from: const FromTomorrow(),
        ),
      );
      expect(await desk.rings('4.01 12:00', '12.01 0:00'), [
        '4.01 22:00, доза 1',
        ...daily(['5.01', '7.01', '9.01', '11.01'], ['5:00']),
      ]);
    });

    test('друг местен час: заетият ден се гледа по новата зона '
        '(BR6.5)', () async {
      final desk = Desk('4.01 12:00', phone: tokyo);
      final [plan] = await desk.create([
        draft(clock(['1:00'])),
      ]);
      desk.phone = sofia;
      await desk.takeUntil('5.01 20:00');
      final outcome = await desk.apply(
        desk.editing(
          plan,
          draft(clock(['1:00']), chosen: _times),
          from: const FromTomorrow(),
        ),
      );
      // Приемът от 6.01 по Токио тук е бил на 5.01.
      expect(outcome.movedToNextDay, isFalse);
      expect(outcome.effectiveFrom, at('6.01 0:00'));
    });

    test('друг местен час и „преди лягане“ след полунощ: ден 1 е вечерта '
        'преди началото (BR2.3)', () async {
      final desk = Desk('5.01 12:00', phone: tokyo);
      await desk.apply(desk.hoursOf(_lateHours));
      final [plan] = await desk.create([
        draft(clock(['сутрин'])),
      ]);
      desk
        ..phone = sofia
        ..moveTo('5.01 12:00');
      await desk.apply(
        desk.editing(
          plan,
          draft(clock(['преди лягане']), chosen: _times),
          from: const FromTomorrow(),
        ),
      );
      expect((await desk.newest(plan)).timetable!.startDate, day('5.01'));
      expect(await desk.rings('6.01 0:00', '8.01 0:00'), [
        '6.01 0:30, доза 1',
        '7.01 0:30, доза 1',
      ]);
    });

    test('краят в дни се брои по зоната на плана, а не на телефона', () async {
      final desk = Desk('4.01 7:00');
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      await desk.takeUntil('5.01 18:00');
      desk.phone = tokyo;
      await desk.apply(
        desk.editing(
          plan,
          draft(
            clock(['9:00']),
            end: const DraftDays(days: 3),
            chosen: {Chosen.end},
          ),
        ),
      );
      expect(
        phaseOf(await desk.newest(plan)).end,
        DaysEnd(days: 3, lastDate: day('7.01')),
      );
    });

    test('разменени места с един час и други дни: взетият по-рано днес не '
        'звъни пак (BR6.13)', () async {
      DraftClock two(List<(Weekday, int)> places) => DraftClock(
        days: const DraftEveryDay(),
        slots: [
          for (final (weekday, dose) in places)
            DraftSlot(
              at: slotTime('9:00'),
              dose: DraftSameDose(dose: pills(dose)),
              weekdays: {weekday},
            ),
        ],
      );
      final desk = Desk('4.01 7:00');
      final [plan] = await desk.create([
        draft(two([(Weekday.tuesday, 1), (Weekday.friday, 2)])),
      ]);
      desk.moveTo('5.01 8:30');
      final due = (await desk.rules).next(plan, desk.now).intakes.single;
      desk.hold(due, Taken(takenAt: desk.now));
      desk.moveTo('5.01 8:40');
      await desk.apply(
        desk.editing(
          plan,
          draft(two([(Weekday.friday, 3), (Weekday.tuesday, 1)])),
        ),
      );
      expect(await desk.rings('5.01 0:00', '9.01 0:00'), ['8.01 9:00, доза 3']);
    });

    test('само доза пази края, а избраният край се брои от днес', () async {
      for (final (chosen, last) in [
        (<Chosen>{}, '7.01'),
        ({Chosen.end}, '10.01'),
      ]) {
        final desk = Desk('1.01 0:30');
        final [plan] = await desk.create([
          draft(clock(['8:00']), end: const DraftDays(days: 7)),
        ]);
        desk.moveTo('4.01 7:00');
        await desk.apply(
          desk.editing(
            plan,
            draft(
              clock(['8:00'], dose: pills(2)),
              end: const DraftDays(days: 7),
              chosen: chosen,
            ),
          ),
        );
        final after = await desk.newest(plan);
        expect(after.timetable!.startDate, day('1.01'));
        expect(phaseOf(after).end, DaysEnd(days: 7, lastDate: day(last)));
      }
    });

    test('планът е сред засегнатите само когато приемите му се местят '
        '(К6)', () async {
      DraftDaysOf everyDays(int every, String first) =>
          DraftEveryNDays(every: every, anchorDate: day(first));
      DraftDaysOf weeks(int every, Set<Weekday> weekdays, String first) =>
          DraftEveryNWeeks(
            every: every,
            weekdays: weekdays,
            anchorDate: day(first),
          );
      DraftDaysOf months(int every, String first) =>
          DraftEveryNMonths(every: every, anchorDate: day(first));
      const tuesday = {Weekday.tuesday};

      for (final (name, before, after, now, isMoved) in [
        ('дни', everyDays(2, '3.01'), everyDays(2, '7.01'), '5.01', false),
        ('дни', everyDays(2, '3.01'), everyDays(2, '9.01'), '5.01', true),
        ('дни', everyDays(2, '3.01'), everyDays(2, '8.01'), '5.01', true),
        ('дни', everyDays(2, '3.01'), everyDays(4, '7.01'), '5.01', true),
        ('всеки ден', everyDays(2, '3.01'), onDays({}), '5.01', true),
        (
          'седмици',
          weeks(2, tuesday, '5.01'),
          weeks(2, tuesday, '19.01'),
          '5.01',
          false,
        ),
        // Седмицата на 14.01 е другата, а на 20.01 е същата, но след вторника.
        (
          'седмици',
          weeks(2, tuesday, '5.01'),
          weeks(2, tuesday, '14.01'),
          '5.01',
          true,
        ),
        (
          'седмици',
          weeks(2, tuesday, '5.01'),
          weeks(2, tuesday, '20.01'),
          '5.01',
          true,
        ),
        (
          'седмици и дни',
          weeks(2, tuesday, '5.01'),
          everyDays(14, '19.01'),
          '5.01',
          false,
        ),
        (
          'дни от седмицата',
          onDays(tuesday),
          weeks(1, tuesday, '12.01'),
          '5.01',
          false,
        ),
        ('месеци', months(1, '5.01'), months(1, '5.02'), '5.01', false),
        ('месеци', months(2, '5.01'), months(2, '5.02'), '5.01', true),
        ('месеци', months(1, '5.01'), months(1, '5.03'), '5.01', true),
        // На 28.02 е и по двата графика, а през март вече не.
        ('месеци', months(1, '31.01'), months(1, '28.02'), '31.01', true),
      ]) {
        final days = after is DraftOnWeekdays && after.weekdays.isEmpty
            ? const DraftEveryDay()
            : after;
        for (final from in const [FromToday(), FromTomorrow()]) {
          for (final isTaken in [true, false]) {
            final desk = Desk('3.01 0:30');
            final [plan] = await desk.create([
              draft(clock(['9:00'], days: before)),
            ]);
            desk.moveTo('$now 16:30');
            if (isTaken) await desk.take(plan, '$now 9:00');
            final old = await desk.rings('$now 16:30', '1.07 0:00');
            final outcome = await desk.apply(
              desk.editing(
                plan,
                draft(clock(['9:00'], days: days)),
                from: from,
              ),
            );

            final reason = '$name, $from, взет: $isTaken, местят се: $isMoved';
            // Верността на реда в таблицата: самите приеми преди и след.
            expect(
              await desk.rings('$now 16:30', '1.07 0:00'),
              isMoved ? isNot(old) : old,
              reason: reason,
            );
            expect(
              outcome.affectedPlans,
              isMoved ? [plan] : isEmpty,
              reason: reason,
            );
          }
        }
      }
    });

    test('друг запис на същите часове не мести прием, а друг час мести '
        '(К6)', () async {
      const weekend = {Weekday.saturday, Weekday.sunday};
      DraftClock split(String workday, String restDay) => DraftClock(
        days: const DraftEveryDay(),
        slots: [
          for (final (time, days) in [
            (workday, {...Weekday.values}.difference(weekend)),
            (restDay, weekend),
          ])
            DraftSlot(
              at: slotTime(time),
              dose: DraftSameDose(dose: pills(1)),
              weekdays: days,
            ),
        ],
      );
      DraftClock everyTwoDays(String time) => clock([
        time,
      ], days: DraftEveryNDays(every: 2, anchorDate: day('5.01')));
      final nine = clock(['9:00']);
      final two = clock(['8:00', '20:00']);
      for (final (index, (before, after, isMoved))
          in <(DraftRule, DraftRule, bool)>[
            (nine, split('9:00', '9:00'), false),
            (nine, split('9:00', '10:00'), true),
            (split('9:00', '9:00'), nine, false),
            (split('9:00', '10:00'), nine, true),
            (clock(['сутрин']), clock(['8:00']), false),
            (clock(['сутрин']), clock(['8:30']), true),
            (everyHours(8, '7:00'), everyHours(8, '15:00'), false),
            (everyHours(8, '7:00'), everyHours(8, '16:00'), true),
            (two, everyHours(12, '8:00'), false),
            (two, everyHours(12, '9:00'), true),
            (everyHours(12, '20:00'), two, false),
            (clock(['8:00']), everyHours(24, '8:00'), false),
            (clock(['8:00']), everyHours(24, '9:00'), true),
            (everyHours(48, '8:00'), everyTwoDays('8:00'), false),
            (everyHours(48, '8:00'), everyTwoDays('9:00'), true),
          ].indexed) {
        final desk = Desk('5.01 6:00');
        final [plan] = await desk.create([draft(before)]);
        await desk.takeUntil('5.01 12:00');
        List<String> left(List<String> all) => [
          for (final one in all) one.split(',').first,
        ];
        final old = left(await desk.rings('5.01 12:00', '1.02 0:00'));
        final outcome = await desk.apply(
          desk.editing(plan, draft(after), from: const FromTomorrow()),
        );
        expect(
          left(await desk.rings('5.01 12:00', '1.02 0:00')),
          isMoved ? isNot(old) : old,
          reason: '$index',
        );
        expect(
          outcome.affectedPlans,
          isMoved ? [plan] : isEmpty,
          reason: '$index',
        );
      }
    });

    test('днешният прием още е напред: друг първи ден го маха и планът е '
        'засегнат', () async {
      final [morning, bedtime] = [
        ('9:00', '5.01 8:00'),
        ('преди лягане', '5.01 23:00'),
      ];
      for (final (time, now) in [morning, bedtime]) {
        final desk = Desk('3.01 0:30');
        await desk.apply(desk.hoursOf(_lateHours));
        PlanDraft entered(String first) => draft(
          clock([
            time,
          ], days: DraftEveryNDays(every: 2, anchorDate: day(first))),
        );
        final [plan] = await desk.create([entered('5.01')]);
        desk.moveTo(now);
        final old = await desk.rings(now, '1.02 0:00');
        final outcome = await desk.apply(desk.editing(plan, entered('7.01')));

        expect(await desk.rings(now, '1.02 0:00'), isNot(old));
        expect(outcome.affectedPlans, [plan]);
      }
    });

    test('във фаза от цикъл краят по брой е без начало на броенето, и '
        'когато броят е същият (BR4.2, BR4.6)', () async {
      final desk = Desk('3.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['9:00']), end: const DraftCount(count: 3)),
      ]);
      await desk.take(plan, '3.01 9:00');
      await desk.take(plan, '4.01 9:00');
      desk.moveTo('4.01 10:00');
      await desk.apply(
        desk.editing(
          plan,
          draft(
            clock(['9:00']),
            end: const DraftCount(count: 3),
            chosen: {Chosen.end},
          ),
        ),
      );
      expect(
        phaseOf(await desk.newest(plan)).end,
        CountEnd(count: 3, countFrom: at('4.01 10:00')),
      );
      await desk.take(plan, '5.01 9:00');
      desk.moveTo('5.01 10:00');
      await desk.apply(
        desk.editing(
          plan,
          draftOf([
            DraftIntakes(
              end: const DraftCount(count: 3),
              rule: clock(['9:00']),
            ),
            const DraftRest(end: DraftDays(days: 2)),
          ], repeats: true),
        ),
      );

      final timetable = (await desk.newest(plan)).timetable!;
      expect(timetable.startDate, day('5.01'));
      expect((timetable.phases.first as IntakePhase).end, CountEnd(count: 3));
      // Взетият на 5.01 е първият от трите.
      expect(
        await desk.rings('5.01 10:00', '18.01 0:00'),
        daily(
          [
            '6.01',
            '7.01',
            '10.01',
            '11.01',
            '12.01',
            '15.01',
            '16.01',
            '17.01',
          ],
          ['9:00'],
        ),
      );
    });

    test('„според последния прием“: предложеният час и отказът без '
        'него', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(sinceLast(8)),
      ], firstAt: at('5.01 20:00'));
      await desk.take(plan, '5.01 20:00');
      desk.moveTo('5.01 21:00');
      final outcome = await desk.ask(
        desk.editing(plan, draft(sinceLast(6)), from: const FromTomorrow()),
      );
      expect(codes(outcome.problems), [(ProblemCode.noFirstTime, 'firstAt')]);
      expect(outcome.suggestedFirstAt, at('6.01 4:00'));
      expect(outcome.effectiveFrom, at('6.01 0:00'));
    });
  });

  group('част от деня с точен час и обратно (решение от 30.12.2026)', () {
    /// Сутрешното е взето, а в 10:00 „от днес“ часовете стават [after].
    Future<List<String>> ringsAfter(
      List<String> before,
      List<String> after, {
      int count = 1,
    }) async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([draft(clock(before))]);
      await desk.take(plan, '5.01 8:00');
      desk.moveTo('5.01 10:00');
      final outcome = await desk.apply(
        desk.editing(
          plan,
          draft(clock(after, dose: pills(count)), chosen: _times),
        ),
      );
      expect(outcome.movedToNextDay, isFalse);
      expect(outcome.effectiveFrom, desk.now);
      return desk.rings('5.01 10:00', '7.01 0:00');
    }

    test('„вечер“ става точно 21:00: още днес, с новата доза', () async {
      expect(
        await ringsAfter(['сутрин', 'вечер'], ['сутрин', '21:00'], count: 2),
        ['5.01 21:00, доза 2', '6.01 8:00, доза 2', '6.01 21:00, доза 2'],
      );
    });

    test('частта и точният час си сменят местата: сдвояват се по часа '
        'си', () async {
      expect(
        await ringsAfter(['сутрин', '20:00'], ['9:00', 'вечер'], count: 2),
        ['5.01 20:00, доза 2', '6.01 9:00, доза 2', '6.01 20:00, доза 2'],
      );
      expect(await ringsAfter(['8:00', 'вечер'], ['сутрин', '21:00']), [
        '5.01 21:00, доза 1',
        '6.01 8:00, доза 1',
        '6.01 21:00, доза 1',
      ]);
    });

    for (final (before, after) in [
      ('преди лягане', '0:30'),
      ('0:30', 'преди лягане'),
    ]) {
      for (final (from, since) in const <(StartFrom, String)>[
        (FromToday(), 'от днес'),
        (FromTomorrow(), 'от утре'),
      ]) {
        test('$before става $after $since: по един прием всяка нощ', () async {
          final (desk, plan) = await _lateBedtime(
            [before],
            taken: ['4.01 0:30', '5.01 0:30'],
          );
          await desk.apply(
            desk.editing(
              plan,
              draft(clock([after]), chosen: _times),
              from: from,
            ),
          );
          expect(await desk.rings('5.01 10:00', '9.01 0:00'), [
            '6.01 0:30, доза 1',
            '7.01 0:30, доза 1',
            '8.01 0:30, доза 1',
          ]);
        });

        test('$before става $after $since, а 8:00 е взет: пак по един прием '
            'всяка нощ', () async {
          final (desk, plan) = await _lateBedtime(
            [before, '8:00'],
            taken: ['5.01 0:30', '5.01 8:00'],
          );
          await desk.apply(
            desk.editing(
              plan,
              draft(clock([after, '8:00']), chosen: _times),
              from: from,
            ),
          );
          expect(await desk.rings('5.01 10:00', '8.01 0:00'), [
            '6.01 0:30, доза 1',
            '6.01 8:00, доза 1',
            '7.01 0:30, доза 1',
            '7.01 8:00, доза 1',
          ]);
        });
      }

      test('$before става $after в 0:10, преди самия прием: идва '
          'веднъж', () async {
        final (desk, plan) = await _lateBedtime(
          [before],
          taken: ['4.01 0:30'],
          now: '5.01 0:10',
        );
        await desk.apply(
          desk.editing(plan, draft(clock([after]), chosen: _times)),
        );
        expect(await desk.rings('5.01 0:10', '8.01 0:00'), [
          '5.01 0:30, доза 1',
          '6.01 0:30, доза 1',
          '7.01 0:30, доза 1',
        ]);
      });
    }

    test('точният прием в 23:59 същата вечер не се губи', () async {
      for (final (before, after) in [
        ('преди лягане', '0:30'),
        ('0:30', 'преди лягане'),
      ]) {
        for (final from in const <StartFrom>[FromToday(), FromTomorrow()]) {
          final (desk, plan) = await _lateBedtime(
            [before, '8:00', '23:59'],
            taken: ['5.01 0:30', '5.01 8:00'],
          );
          await desk.apply(
            desk.editing(
              plan,
              draft(clock([after, '8:00', '22:00']), chosen: _times),
              from: from,
            ),
          );
          expect(await desk.rings('5.01 10:00', '7.01 1:00'), [
            '5.01 23:59, доза 1',
            '6.01 0:30, доза 1',
            '6.01 8:00, доза 1',
            '6.01 22:00, доза 1',
            '7.01 0:30, доза 1',
          ]);
        }
      }
    });

    for (final (before, after) in [
      (['0:30', '2:00'], ['преди лягане', '3:00']),
      (['преди лягане', '3:00'], ['0:30', '2:00']),
      (['преди лягане', '2:00'], ['0:30', '3:00']),
      (['0:30', '3:00'], ['преди лягане', '2:00']),
    ]) {
      test('$before става $after: нощта след смяната е цялата по стария '
          'план', () async {
        for (final from in const <StartFrom>[FromToday(), FromTomorrow()]) {
          final (desk, plan) = await _lateBedtime(
            [...before, '8:00'],
            taken: ['5.01 0:30', '5.01 ${before.last}', '5.01 8:00'],
          );
          await desk.apply(
            desk.editing(
              plan,
              draft(clock([...after, '8:00']), chosen: _times),
              from: from,
            ),
          );
          expect(await desk.rings('5.01 10:00', '7.01 12:00'), [
            '6.01 0:30, доза 1',
            '6.01 ${before.last}, доза 1',
            '6.01 8:00, доза 1',
            '7.01 0:30, доза 1',
            '7.01 ${after.last}, доза 1',
            '7.01 8:00, доза 1',
          ]);
        }
      });
    }

    test('няколко нощни часа: всяка нощ е цяла по стария или по новия '
        'план', () async {
      const withBedtime = [
        ['преди лягане'],
        ['преди лягане', '2:00'],
        ['преди лягане', '3:00'],
        ['преди лягане', '2:00', '3:00'],
      ];
      const exact = [
        ['0:30'],
        ['2:00'],
        ['3:00'],
        ['0:30', '2:00'],
        ['0:30', '3:00'],
        ['2:00', '3:00'],
        ['0:30', '2:00', '3:00'],
      ];
      List<String> ringing(String date, List<String> times) => [
        for (final one in times)
          '$date ${one == 'преди лягане' ? '0:30' : one}, доза 1',
      ];
      final changes = [
        for (final a in withBedtime)
          for (final b in exact)
            if (a.length == b.length) ...[(a, b), (b, a)],
      ];
      expect(changes, hasLength(20));
      for (final (before, after) in changes) {
        for (final now in ['0:10', '0:45', '2:30', '10:00']) {
          for (final from in const <StartFrom>[FromToday(), FromTomorrow()]) {
            final (desk, plan) = await _lateBedtime(
              [...before, '8:00'],
              taken: const [],
              now: '5.01 $now',
            );
            final past = await desk.rings('5.01 0:00', '5.01 $now');
            for (final one in past) {
              await desk.take(plan, one.split(',').first);
            }
            await desk.apply(
              desk.editing(
                plan,
                draft(clock([...after, '8:00']), chosen: _times),
                from: from,
              ),
            );
            for (final date in dates('5.01', 4)) {
              final isFirst = date == '5.01';
              final rings = [
                if (isFirst) ...past.where((one) => !one.contains(' 8:00')),
                if (!isFirst || now != '10:00')
                  ...await desk.rings(
                    isFirst ? '5.01 $now' : '$date 0:00',
                    '$date 7:00',
                  ),
              ];
              expect(
                rings,
                anyOf(
                  equals(ringing(date, before)),
                  equals(ringing(date, after)),
                ),
                reason: '$before става $after в $now, $from, нощта на $date',
              );
            }
          }
        }
      }
    });

    test('краят в дни се брои от първия нов прием', () async {
      for (final (before, after, last) in [
        ('преди лягане', '0:30', '8.01'),
        ('0:30', 'преди лягане', '8.01'),
      ]) {
        final (desk, plan) = await _lateBedtime(
          [before, '8:00'],
          taken: ['5.01 0:30', '5.01 8:00'],
        );
        await desk.apply(
          desk.editing(
            plan,
            draft(
              clock([after, '8:00']),
              end: const DraftDays(days: 3),
              chosen: const {Chosen.times, Chosen.end},
            ),
          ),
        );
        final end = phaseOf(await desk.newest(plan)).end as DaysEnd;
        expect(end.lastDate, day(last));
      }
    });
  });

  group('поредица', () {
    test('излиза първото: второто получава часа му и нов номер', () async {
      final desk = Desk('5.01 0:30');
      final [a, b, c] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10, dose: pills(2))),
        draft(afterPrevious(15)),
      ]);
      final before = await desk.newest(b);
      desk.moveTo('5.01 8:00');
      await desk.apply(desk.leaving(a, draft(clock(['15:00']))));

      final [alone, first, second] = [
        for (final one in [a, b, c]) await desk.newest(one),
      ];
      expect(alone.sequence, isNull);
      expect(first.sequence!.position, 1);
      expect(second.sequence!.position, 2);
      expect(first.sequence!.id, second.sequence!.id);
      expect(first.sequence!.id, isNot(before.sequence!.id));
      final slot = (phaseOf(first).rule as ClockRule).slots.single;
      expect(slot.at, slotTime('9:00'));
      expect(slot.dose, SameDose(dose: storedPills(2)));
      expect(
        {
          for (final one in [alone, first, second]) one.effectiveFrom,
        },
        {at('6.01 0:00')},
      );
    });

    test('излиза първото, което е с почивка: второто поема фазите му, а '
        'с край е отказ', () async {
      for (final end in const [DraftNoEnd(), DraftDays(days: 90)]) {
        final desk = Desk('1.01 0:30');
        final [a, b] = await desk.create([
          cycle(21, 7, clock(['9:00'])),
          draft(afterPrevious(10, dose: pills(2)), end: end),
        ]);
        desk.moveTo('2.01 8:00');
        final change = desk.leaving(a, draft(clock(['15:00'])));
        if (end is DraftDays) {
          expect(
            [for (final one in await desk.refuse(change)) one.code],
            [ProblemCode.restInSequence],
          );
          continue;
        }
        await desk.apply(change);
        final timetable = (await desk.newest(b)).timetable!;
        expect(timetable.startDate, day('1.01'));
        expect(timetable.repeats, isTrue);
        expect(timetable.phases.last, RestPhase(end: DaysEnd(days: 7)));
      }
    });

    test('липсва чернова за лекарство от поредицата: грешка на '
        'извикващия', () async {
      final desk = Desk('5.01 0:30');
      final [a, b, _] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10)),
        draft(afterPrevious(10)),
      ]);
      await expectLater(
        desk.ask(
          desk.arranging(a, [
            (a, draft(clock(['9:00']))),
            (b, draft(afterPrevious(10))),
          ]),
        ),
        throwsArgumentError,
      );
    });

    test('А се сменя или спира временно преди записаната поредица: тя '
        'отпада и за Б', () async {
      for (final isPause in [true, false]) {
        final (desk, a, b) = await _upcomingSequence();
        final before = await desk.rings('5.01 8:00', '9.01 0:00', plan: b);
        final outcome = await desk.apply(
          isPause
              ? desk.pausing(a)
              : desk.editing(a, draft(clock(['9:00'], dose: pills(2)))),
        );

        expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
        expect(outcome.affectedPlans, isEmpty);
        expect(await desk.rings('5.01 8:00', '9.01 0:00', plan: b), before);
        expect(
          await desk.rings('5.01 8:00', '14.01 0:00', plan: b),
          daily(dates('5.01', 9), ['12:00']),
        );
        expect(
          await desk.rings('5.01 8:00', '14.01 0:00', plan: a),
          isPause ? isEmpty : daily(dates('5.01', 9), ['9:00'], dose: 'доза 2'),
        );
        expect((await desk.newest(b)).sequence, isNull);
      }
    });
  });

  group('пауза, спиране и предстояща промяна', () {
    test('„Пауза“ и „Продължи“ пазят графика, а предстоящата се записва '
        'пак', () async {
      final desk = Desk('3.01 0:30');
      final [plan] = await desk.create([
        draft(clock(['8:00'])),
      ]);
      await desk.apply(
        desk.editing(
          plan,
          draft(clock(['8:00'], dose: pills(2))),
          from: FromDate(date: day('10.01')),
        ),
      );
      final upcoming = await desk.newest(plan);
      desk.moveTo('5.01 10:00');
      final outcome = await desk.apply(desk.pausing(plan));

      final [now as PlanVersion, later as PlanVersion] = outcome.records;
      expect(now.cancels, [upcoming.id]);
      expect(now.effectiveFrom, desk.now);
      expect(later.effectiveFrom, upcoming.effectiveFrom);
      expect(later.timetable, upcoming.timetable);
      expect([now.status, later.status], List.filled(2, PlanStatus.paused));
      expect(now.changeNumber, later.changeNumber);
    });

    test('спрян план с предстояща версия на пауза остава на пауза и след '
        'смяна', () async {
      for (final isPaused in [true, false]) {
        final desk = Desk('3.01 0:30');
        final [plan] = await desk.create([
          draft(clock(['8:00'])),
        ]);
        desk.moveTo('4.01 10:00');
        await desk.apply(desk.stopping(plan));
        await desk.apply(
          desk.editing(
            plan,
            draft(clock(['9:00'])),
            from: FromDate(date: day('10.01')),
          ),
        );
        desk.moveTo('5.01 10:00');
        if (isPaused) await desk.apply(desk.pausing(plan));
        await desk.apply(desk.editing(plan, draft(clock(['11:00']))));
        expect(
          (await desk.newest(plan)).status,
          isPaused ? PlanStatus.paused : PlanStatus.active,
        );
      }
    });

    test('първи час след „Продължи“', () async {
      final desk = Desk('5.01 0:30');
      final [plan] = await desk.create([
        draft(sinceLast(8)),
      ], firstAt: at('5.01 6:00'));
      await desk.apply(desk.pausing(plan));
      await desk.apply(desk.resuming(plan));
      SinceLastRule rule(PlanVersion version) =>
          phaseOf(version).rule as SinceLastRule;
      expect(rule(await desk.newest(plan)).countFrom, isNull);

      SetFirstTime first(String when) => SetFirstTime(
        plan: plan,
        firstAt: at(when),
        phoneZone: desk.phoneZone,
      );
      desk.moveTo('5.01 10:00');
      expect(codes(await desk.refuse(first('5.01 9:00'))), [
        (ProblemCode.noFirstTime, 'firstAt'),
      ]);
      await desk.apply(first('5.01 14:00'));
      expect(rule(await desk.newest(plan)).countFrom, at('5.01 14:00'));
    });

    test('първият час след „Продължи“ минава и към предстоящата в зона с друго '
        'име и същия час (BR6.6)', () async {
      final desk = Desk('29.10 12:00');
      final [plan] = await desk.create([
        draft(sinceLast(12)),
      ], firstAt: at('30.10 10:10'));
      desk
        ..phone = athens
        ..moveTo('29.10 13:00');
      await desk.apply(desk.pausing(plan));
      await desk.apply(
        desk.editing(
          plan,
          draft(sinceLast(12), chosen: {Chosen.interval}),
          from: FromDate(date: day('1.11')),
        ),
      );
      expect((await desk.newest(plan)).zone, const ZoneId(athens));
      desk.moveTo('30.10 9:00');
      final first = at('31.10 4:50');
      final outcome = await desk.apply(desk.resuming(plan, firstAt: first));
      expect(
        [
          for (final one in outcome.records.whereType<PlanVersion>())
            (phaseOf(one).rule as SinceLastRule).countFrom,
        ],
        [first, first],
      );
    });

    test('предстояща, записана пак с „Пауза“ и „Продължи“, е решена при първия '
        'си запис (BR6.8)', () async {
      for (final isPaused in [false, true]) {
        final desk = Desk('1.01 0:35');
        await desk.apply(desk.hoursOf(_lateHours));
        final [plan] = await desk.create([
          draft(clock(['15:30']), end: const DraftDays(days: 5)),
        ]);
        await desk.takeUntil('5.01 12:00');
        await desk.apply(
          desk.editing(
            plan,
            draft(
              clock(['преди лягане']),
              end: const DraftDays(days: 20),
              chosen: {Chosen.times, Chosen.end},
            ),
            from: FromDate(date: day('10.01')),
          ),
        );
        await desk.takeUntil('7.01 12:00');
        if (isPaused) {
          await desk.apply(desk.pausing(plan));
          desk.moveTo('7.01 13:00');
          await desk.apply(desk.resuming(plan));
        }
        // Приемът в 0:30 на 10.01 е към 9.01, преди началото на новото.
        expect(await desk.rings('7.01 13:00', '12.01 0:00'), [
          '11.01 0:30, доза 1',
        ]);
      }
    });

    test('„Продължи“ за едно от двете на пауза, които чакат обща поредица: '
        'тръгват и двете (BR6.7)', () async {
      final desk = Desk('4.01 7:00');
      final [a] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      final [b] = await desk.create([
        draft(clock(['12:00'])),
      ]);
      desk.moveTo('4.01 8:00');
      await desk.apply(desk.pausing(a));
      await desk.apply(desk.pausing(b));
      await desk.apply(
        desk.arranging(a, [
          (a, draft(clock(['9:00']))),
          (b, draft(afterPrevious(10))),
        ], from: FromDate(date: day('10.01'))),
      );
      desk.moveTo('5.01 8:00');
      await desk.apply(desk.resuming(a));

      expect((await desk.newest(b)).status, PlanStatus.active);
      desk.moveTo('10.01 0:00');
      expect(await desk.takeUntil('11.01 0:00'), ['10.01 9:00', '10.01 9:10']);
    });

    test('скриване и връщане са един запис с начало и край', () async {
      final desk = Desk('5.01 9:00');
      final hide = HidePerson(person: person, phoneZone: desk.phoneZone);
      final show = ShowPerson(person: person, phoneZone: desk.phoneZone);
      expect((await desk.ask(show)).records, isEmpty);
      await desk.apply(hide);
      expect((await desk.ask(hide)).records, isEmpty);
      desk.moveTo('6.01 9:00');
      await desk.apply(show);

      final stop = (await desk.store.load(null)).stops.single;
      expect(stop.stoppedFrom, at('5.01 9:00'));
      expect(stop.resumedFrom, at('6.01 9:00'));
      expect(stop.recordedAt, at('5.01 9:00'));
    });
  });
}
