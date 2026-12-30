@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/scenes.dart';

/// Приемите на [plan] в смятане, в което други планове може и да липсват.
List<String> _of(IntakeForecast result, PlanId plan) => rows([
  for (final one in result.intakes)
    if (planOf(one.key) == plan) one,
]);

void main() {
  group('П49 странни, но възможни графици', () {
    test('П49.1 две предстоящи версии: всяка важи от началото си', () async {
      final (world, _) = await twoUpcoming();
      expect(await world.rings('2.01 10:00', '21.01 0:00'), [
        ...daily(dates('3.01', 7), ['9:00']),
        ...daily(dates('10.01', 5), ['9:00'], dose: 'доза 2'),
        ...daily(dates('15.01', 6), ['9:00'], dose: 'доза 3'),
      ]);
    });

    test('П49.2 върнат преди да е скрит: скриването не спира нищо', () async {
      final world = World('3.01 0:30');
      await world.create(draft(clock(['9:00'])));
      world.moveTo('5.01 10:00');
      await world.hide();
      expect(await world.rings('5.01 10:00', '9.01 0:00'), isEmpty);
      world.moveTo('4.01 12:00');
      await world.show();

      final stop = (await world.store.load(null)).stops.single;
      expect(stop.stoppedFrom, at('5.01 10:00'));
      expect(stop.resumedFrom, at('4.01 12:00'));
      expect(
        await world.rings('4.01 12:00', '9.01 0:00'),
        daily(dates('5.01', 4), ['9:00']),
      );
    });

    test('П49.3 версии извън реда на записване: по начало, после по '
        'номер', () async {
      final world = World('3.01 0:30');
      final plan = await world.create(draft(clock(['9:00'])));
      final first = await world.newest(plan);
      PlanVersion later(int number, String from, int dose) => versionAfter(
        first,
        id: 'version-$number',
        changeNumber: first.changeNumber + number,
        from: '$from 0:00',
        recorded: '3.01 1:00',
        timetable: withDose(first.timetable!, dose),
      );
      await world.store.append([
        later(1, '10.01', 2),
        later(2, '6.01', 3),
        later(4, '12.01', 5),
        later(3, '12.01', 4),
      ]);

      expect(await world.rings('3.01 0:30', '14.01 0:00'), [
        ...daily(dates('3.01', 3), ['9:00']),
        ...daily(dates('6.01', 4), ['9:00'], dose: 'доза 3'),
        ...daily(dates('10.01', 2), ['9:00'], dose: 'доза 2'),
        ...daily(dates('12.01', 2), ['9:00'], dose: 'доза 5'),
      ]);
    });

    test('П49.4 момент преди първия набор часове: важи първият', () async {
      final world = World('4.01 0:30');
      await world.store.append([
        DayPartHours(
          id: const DayPartHoursId('hours-1'),
          person: person,
          changeNumber: 1,
          effectiveFrom: at('5.01 12:00'),
          hours: hoursSet(fourHours('7:00', '13:00', '20:00', '22:00')),
          recordedAt: at('5.01 12:00'),
        ),
      ]);
      await world.create(draft(clock(['сутрин'])));

      expect(
        await world.rings('4.01 0:30', '7.01 0:00'),
        daily(dates('4.01', 3), ['7:00']),
      );
    });

    test('П49.5 последен ден преди първия: приеми няма и причина '
        'няма', () async {
      final world = World('3.01 10:00');
      final plan = await world.create(draft(clock(['9:00'])));
      expect(
        await world.rings('3.01 10:00', '6.01 0:00'),
        daily(['4.01', '5.01'], ['9:00']),
      );
      final first = await world.newest(plan);
      final rule = (first.timetable!.phases.single as IntakePhase).rule;
      await world.store.append([
        versionAfter(
          first,
          id: 'version-2',
          changeNumber: first.changeNumber + 1,
          from: '3.01 12:00',
          timetable: Timetable(
            startDate: day('6.01'),
            phases: [
              IntakePhase(
                end: DateEnd(lastDate: day('4.01')),
                rule: rule,
              ),
            ],
          ),
        ),
      ]);

      // `rings` проверява и че в notComputed няма нищо.
      expect(await world.rings('3.01 10:00', '20.01 0:00'), isEmpty);
    });

    test('П49.6 първото в поредица е излязло и изтрито: Б и В се '
        'смятат', () async {
      final it = await Sequence.create('3.01 0:30');
      for (final date in ['3.01', '4.01', '5.01']) {
        expect(await it.takeDay(date), hasLength(3));
      }
      await it.world.apply(it.world.leaving(it.a, null));
      it.world.store.delete(it.a);

      expect(await it.world.rings('3.01 0:00', '7.01 0:00', names: it.names), [
        'Б 6.01 9:00, доза 1',
      ]);
      it.world.moveTo('6.01 9:05');
      await it.world.take(it.b, '6.01 9:00');
      expect(await it.on('6.01'), ['В 6.01 9:10, доза 1']);
    });

    test('П49.7 граница, събитие и стар прием сочат изтрит план', () async {
      final world = World('5.01 0:30');
      final gone = await world.create(draft(clock(['7:00'])));
      final limited = await world.create(
        draft(
          clock(['9:00']),
          constraints: [DistanceFromPlan(other: gone, minutes: 120)],
        ),
      );
      final event = await world.create(
        draft(
          DraftEvent(
            event: OtherIntake(plan: gone),
            offsetMinutes: 30,
            dose: pills(1),
          ),
        ),
      );
      world.moveTo('5.01 7:05');
      await world.take(gone, '5.01 7:00');
      world.store.delete(gone);

      final result = await world.forecast('5.01 0:30', '7.01 0:00');
      expect(rows(result.intakes), daily(['5.01', '6.01'], ['9:00']));
      expect({for (final one in result.intakes) planOf(one.key)}, {limited});
      expect(result.notComputed, [
        NotComputed(plan: event, reason: NotComputedReason.eventRule),
      ]);
    });
  });

  group('П50 странни, но възможни приеми', () {
    /// „Според последния прием“ на 8 часа с първи прием на 5.01 в [first].
    Future<(World, PlanId)> everyEight(String first) async {
      final world = World('5.01 0:30');
      final plan = await world.create(
        draft(sinceLast(8)),
        firstAt: at('5.01 $first'),
      );
      return (world, plan);
    }

    Future<List<String>> rest(World world) =>
        world.rings('5.01 0:30', '8.01 0:00');

    test('П50.1 взет след часа на записа: важи часът, както е '
        'записан', () async {
      final (world, plan) = await everyEight('14:00');
      await world.take(
        plan,
        '5.01 14:00',
        takenAt: '5.01 15:00',
        recorded: '5.01 14:30',
      );
      expect(await rest(world), ['5.01 23:00, доза 1']);
    });

    test('П50.2 часът по план е след записа: брои се от часа по '
        'план', () async {
      final (world, plan) = await everyEight('14:00');
      await world.skip(plan, '5.01 14:00', recorded: '5.01 13:00');
      expect(await rest(world), ['5.01 22:00, доза 1']);
    });

    test('П50.3 записите не са по реда на часовете', () async {
      final (world, plan) = await everyEight('6:00');
      await world.take(plan, '5.01 6:00', recorded: '5.01 16:00');
      await world.take(plan, '5.01 14:00', recorded: '5.01 14:00');
      final expected = ['5.01 22:00, доза 1'];
      expect(await rest(world), expected);
      world.history = [...world.history.reversed];
      expect(await rest(world), expected);
    });

    test('П50.4 countFrom при друг вид не се гледа', () async {
      final world = World('5.01 0:30');
      final byClock = await world.create(draft(clock(['9:00'])));
      final everyFive = await world.create(draft(everyHours(5, '8:00')));
      await world.take(byClock, '5.01 9:00');
      await world.take(everyFive, '5.01 8:00');
      world.history = [
        for (final one in world.history)
          LastIntake(
            plan: one.plan,
            key: one.key,
            version: one.version,
            plannedAt: one.plannedAt,
            state: one.state,
            recordedAt: one.recordedAt,
            countFrom: at('5.01 11:30'),
          ),
      ];

      final result = await world.forecast('5.01 0:30', '6.01 12:00');
      expect(_of(result, byClock), ['6.01 9:00, доза 1']);
      expect(_of(result, everyFive), [
        ...daily(['5.01'], ['13:00', '18:00', '23:00']),
        ...daily(['6.01'], ['4:00', '9:00']),
      ]);
    });

    test('П50.5 план, версия или място, които ги няма: приемът не участва, '
        'ключът остава зает', () async {
      final world = World('5.01 0:30');
      final plan = await world.create(draft(clock(['9:00'])));
      final due = await world.due(plan, '5.01 9:00');
      LastIntake taken(PlanId plan, DueKey key, PlanVersionId version) =>
          LastIntake(
            plan: plan,
            key: key,
            version: version,
            plannedAt: at('5.01 9:00'),
            state: Taken(takenAt: at('5.01 9:00')),
            recordedAt: at('5.01 9:00'),
          );
      const gone = PlanId('missing-plan');
      const slot = SlotId('missing-slot');
      world.history = [
        taken(
          gone,
          DatedKey(plan: gone, date: day('5.01'), slot: slot),
          const PlanVersionId('missing-version'),
        ),
        taken(
          plan,
          DatedKey(plan: plan, date: day('6.01'), slot: slot),
          due.version,
        ),
      ];
      expect(await rest(world), daily(dates('5.01', 3), ['9:00']));

      world.history = [
        ...world.history,
        taken(plan, due.key, const PlanVersionId('missing-version')),
      ];
      expect(await rest(world), daily(['6.01', '7.01'], ['9:00']));
    });

    test('П50.6 номер, по-голям от всеки сметнат: следващият е след '
        'него', () async {
      final (world, plan) = await everyEight('14:00');
      world.history = [
        LastIntake(
          plan: plan,
          key: NumberedKey(plan: plan, ordinal: 50),
          version: (await world.newest(plan)).id,
          plannedAt: at('5.01 12:00'),
          state: Taken(takenAt: at('5.01 12:00')),
          recordedAt: at('5.01 12:00'),
        ),
      ];
      final [next] = await world.intakes('5.01 0:30', '8.01 0:00');
      expect(rows([next]), ['5.01 20:00, доза 1']);
      expect(next.key, NumberedKey(plan: plan, ordinal: 51));
    });

    test('П50.7 отговор в пауза, след „Спри“ и след края: остава '
        'затворен', () async {
      final world = World('5.01 0:30');
      final paused = await world.create(draft(clock(['9:00'])));
      final stopped = await world.create(draft(clock(['9:00'])));
      final finished = await world.create(
        draft(clock(['9:00']), end: const DraftDays(days: 1)),
      );
      final inPause = await world.due(paused, '6.01 9:00');
      final afterStop = await world.due(stopped, '6.01 9:00');
      final last = await world.due(finished, '5.01 9:00');
      world.moveTo('5.01 10:00');
      expect(await world.takeAllFrom('5.01 0:30'), hasLength(3));
      await world.pause(paused);
      await world.stop(stopped);

      world.moveTo('6.01 8:00');
      world.answer(inPause, Taken(takenAt: world.now), world.now);
      world.answer(afterStop, const Skipped(), world.now);
      world.history = [
        ...world.history,
        LastIntake(
          plan: finished,
          key: DatedKey(plan: finished, date: day('6.01'), slot: last.slot!),
          version: last.version,
          plannedAt: at('6.01 9:00'),
          state: Taken(takenAt: world.now),
          recordedAt: world.now,
        ),
      ];
      await world.resume(paused);

      // Без отговора продълженият план щеше да звънне на 6.01 в 9:00.
      final result = await world.forecast('5.01 0:30', '8.01 0:00');
      expect(rows(result.intakes), ['7.01 9:00, доза 1']);
      expect(planOf(result.intakes.single.key), paused);
      expect(result.expired, isEmpty);
      expect(result.notComputed, isEmpty);
    });

    test('П50.8 един и същ запис, подаден два пъти, се брои '
        'веднъж', () async {
      final world = World('5.01 0:30');
      final plan = await world.create(
        draft(clock(['9:00']), end: const DraftCount(count: 3)),
      );
      await world.take(plan, '5.01 9:00');
      world.history = [...world.history, ...world.history];
      expect(await rest(world), daily(['6.01', '7.01'], ['9:00']));
      expect(await world.rings('8.01 0:00', '20.01 0:00'), isEmpty);
    });

    test('П50.9 „Друг прием“ участва само при „според последния '
        'прием“', () async {
      final world = World('5.01 0:30');
      final byClock = await world.create(
        draft(clock(['9:00']), end: const DraftCount(count: 3)),
      );
      final everyFive = await world.create(draft(everyHours(5, '14:00')));
      final last = await world.create(
        draft(sinceLast(8)),
        firstAt: at('5.01 14:00'),
      );
      for (final plan in [byClock, everyFive, last]) {
        world.other(plan, takenAt: '5.01 12:00');
      }

      final result = await world.forecast('5.01 0:30', '20.01 0:00');
      expect(_of(result, byClock), daily(dates('5.01', 3), ['9:00']));
      expect(_of(result, everyFive).take(3), [
        ...daily(['5.01'], ['14:00', '19:00']),
        '6.01 0:00, доза 1',
      ]);
      expect(_of(result, last), ['5.01 20:00, доза 1']);
    });
  });

  group('П78 график, който не може да се сметне, не пречи на '
      'останалите', () {
    /// Здравият план се смята, а [broken] е с причината си.
    Future<void> check(
      World world,
      PlanId broken,
      NotComputedReason reason,
    ) async {
      final healthy = await world.create(draft(clock(['9:00'])));
      final result = await world.forecast('6.01 0:00', '8.01 0:00');
      expect(rows(result.intakes), daily(['6.01', '7.01'], ['9:00']));
      expect({for (final one in result.intakes) planOf(one.key)}, {healthy});
      expect(result.notComputed, [NotComputed(plan: broken, reason: reason)]);
    }

    test('П78.1 зона, която телефонът не познава', () async {
      final world = World('5.01 12:00', phone: athens);
      final broken = await world.create(draft(clock(['8:00'])));
      world
        ..moveTo('5.01 12:00', phone: sofia)
        ..zones = const TestZones.without({athens});
      await check(world, broken, NotComputedReason.unknownZone);
    });

    test('П78.2 чака първи час', () async {
      final world = World('5.01 10:00');
      final broken = await world.create(
        draft(sinceLast(8)),
        firstAt: at('5.01 14:00'),
      );
      await world.pause(broken);
      world.moveTo('5.01 12:00');
      await world.resume(broken);
      await check(world, broken, NotComputedReason.needsFirstTime);
    });

    test('П78.3 правило със събитие', () async {
      final world = World('5.01 12:00');
      final broken = await world.create(
        draft(
          DraftEvent(event: const WakeUp(), offsetMinutes: 30, dose: pills(1)),
        ),
      );
      await check(world, broken, NotComputedReason.eventRule);
    });

    test('П78.4 1 ден прием и 11 почивки по 365 дни: next спира след 10 '
        'години', () async {
      final world = World('5.01 0:30');
      const plan = PlanId('plan-1');
      final start = at('5.01 0:30');
      await world.store.append([
        PlanHead(
          id: plan,
          person: person,
          subject: const MedicineSubject(id: MedicineId('medicine-1')),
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
            startDate: day('5.01'),
            repeats: true,
            phases: [
              IntakePhase(
                end: DaysEnd(days: 1),
                rule: ClockRule(
                  days: const EveryDay(),
                  slots: [
                    ClockSlot(
                      id: const SlotId('slot-1'),
                      at: slotTime('9:00'),
                      dose: SameDose(dose: storedPills(1)),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < 11; i++) RestPhase(end: DaysEnd(days: 365)),
            ],
          ),
          recordedAt: start,
        ),
      ]);

      final [only] = await world.intakes('5.01 0:30', '4.02 0:30');
      expect(rows([only]), ['5.01 9:00, доза 1']);
      expect(only.nextIntakeAt, isNull);

      final next = await world.next(plan, '5.01 12:00');
      expect(next.intakes, isEmpty);
      expect(next.notComputed, [
        const NotComputed(plan: plan, reason: NotComputedReason.searchLimit),
      ]);
    });
  });
}
