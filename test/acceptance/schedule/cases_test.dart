@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/world.dart';

const _monWedFri = {Weekday.monday, Weekday.wednesday, Weekday.friday};

/// Понеделник, 4.01.2027, малко след полунощ: днешните часове са напред.
World _world() => World('4.01 0:30');

/// Приемите за 30 дни от записа, без отговорите: както са по план.
Future<List<String>> _month(World world, {PlanId? plan}) =>
    world.rings('4.01 0:30', '3.02 0:30', plan: plan, history: const []);

/// Номерата на местата във версията, по ред.
List<SlotId> _slots(PlanVersion version) => [
  for (final phase in version.timetable?.phases ?? const <Phase>[])
    if (phase case IntakePhase(:final rule))
      ...switch (rule) {
        ClockRule(:final slots) => slots.map((one) => one.id),
        FixedHoursRule(:final slots) => slots.map((one) => one.id),
        DatesRule(:final slots) => slots.map((one) => one.slot.id),
        ElapsedHoursRule(:final slot) ||
        SinceLastRule(:final slot) ||
        AfterPreviousRule(:final slot) ||
        EventRule(:final slot) ||
        AsNeededRule(:final slot) => [slot.id],
      },
];

/// Записаното е точно въведеното: всяко поле на графика, указанието, границите
/// и зоната. Номерата на местата ги дава пакетът; тук само са различни.
Future<void> _expectStored(
  World world,
  PlanId plan,
  Timetable Function(List<SlotId> slots, LocalDate start) expected, {
  MealNote meal = MealNote.none,
  List<PlanConstraint> constraints = const [],
  int? position,
}) async {
  final stored = await world.plan(plan);
  final version = stored.versions.single;
  final slots = _slots(version);
  expect(slots.toSet(), hasLength(slots.length));
  expect(version.timetable, expected(slots, version.timetable!.startDate));
  expect(version.mealNote, meal);
  expect(version.constraints, constraints);
  expect(version.sequence?.position, position);
  expect(stored.head.person, person);
  expect(version.zone, const ZoneId(sofia));
  expect(version.status, PlanStatus.active);
  expect(version.changeNumber, 1);
  expect(version.cancels, isEmpty);
  expect(version.recordedAt, world.now);
}

ClockSlot _slot(
  SlotId id,
  String at, {
  Dose? dose,
  Set<Weekday>? weekdays,
  SlotDetails details = const SlotDetails.none(),
}) => ClockSlot(
  id: id,
  at: slotTime(at),
  dose: SameDose(dose: dose ?? storedPills(1)),
  weekdays: weekdays,
  details: details,
);

Timetable _table(LocalDate start, TimeRule rule, {PhaseEnd? end}) => Timetable(
  startDate: start,
  phases: [IntakePhase(end: end ?? const NoEnd(), rule: rule)],
);

/// П36: всеки от 26-те случая от `docs/schedule-cases.md` се записва и прочита
/// без загуба, а където се смята, приемите за 30 дни са верни.
void main() {
  test('П36.1 една таблетка всеки ден в 9:00', () async {
    final world = _world();
    final plan = await world.create(draft(clock(['9:00'])));

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(days: const EveryDay(), slots: [_slot(slots[0], '9:00')]),
      ),
    );
    expect(await _month(world), daily(dates('4.01', 30), ['9:00']));
  });

  test('П36.2 понеделник, сряда и петък: сутрин една, вечер две', () async {
    final world = _world();
    await world.newPerson();
    final plan = await world.create(
      draft(
        clock(
          ['сутрин', 'вечер'],
          doses: [pills(1), pills(2)],
          days: onDays(_monWedFri),
        ),
      ),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(
          days: OnWeekdays(weekdays: _monWedFri),
          slots: [
            _slot(slots[0], 'сутрин'),
            _slot(slots[1], 'вечер', dose: storedPills(2)),
          ],
        ),
      ),
    );
    // 13 дни: от 4.01 до 1.02.
    expect(await _month(world), [
      for (final date in [
        '4.01', '6.01', '8.01', '11.01', '13.01', '15.01', '18.01', //
        '20.01', '22.01', '25.01', '27.01', '29.01', '1.02',
      ]) ...['$date 8:00, доза 1', '$date 20:00, доза 2'],
    ]);
  });

  test('П36.3 една вечер за 14 дни, после спира само', () async {
    final world = _world();
    await world.newPerson();
    final plan = await world.create(
      draft(clock(['вечер']), end: const DraftDays(days: 14)),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(days: const EveryDay(), slots: [_slot(slots[0], 'вечер')]),
        end: DaysEnd(days: 14, lastDate: day('17.01')),
      ),
    );
    expect(await _month(world), daily(dates('4.01', 14), ['20:00']));
  });

  test('П36.4 пауза за неопределено време и продължаване', () async {
    final world = _world();
    final plan = await world.create(draft(clock(['9:00'])));
    final before = await world.newest(plan);
    world.moveTo('10.01 12:00');
    await world.takeAllFrom('4.01 0:30');
    await world.pause(plan);
    world.moveTo('20.01 12:00');
    await world.resume(plan);

    final versions = (await world.plan(plan)).versions;
    expect(versions.first, before);
    expect(
      [for (final one in versions) one.status],
      [PlanStatus.active, PlanStatus.paused, PlanStatus.active],
    );
    expect(
      [for (final one in versions) one.effectiveFrom],
      [versions.first.effectiveFrom, at('10.01 12:00'), at('20.01 12:00')],
    );
    expect({for (final one in versions) one.timetable}, hasLength(1));
    expect(
      await _month(world),
      daily([...dates('4.01', 7), ...dates('21.01', 13)], ['9:00']),
    );
  });

  test('П36.5 при болка, без график: приеми по план няма', () async {
    final world = _world();
    final plan = await world.create(draft(DraftAsNeeded(dose: pills(1))));

    await _expectStored(
      world,
      plan,
      (slots, start) => _table(
        start,
        AsNeededRule(
          slot: DoseSlot(id: slots[0], dose: storedPills(1)),
        ),
      ),
    );
    // Няма причина в notComputed: това не е грешка (BR1.4).
    expect(await _month(world), isEmpty);
  });

  test('П36.6 капки А, след 10 минути Б, след още 10 В', () async {
    final world = _world();
    final [a, b, c] = await world.createAll([
      draft(clock(['9:00'])),
      draft(afterPrevious(10, dose: pills(2))),
      draft(afterPrevious(10, dose: pills(3))),
    ]);

    await _expectStored(
      world,
      a,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(days: const EveryDay(), slots: [_slot(slots[0], '9:00')]),
      ),
      position: 1,
    );
    for (final (plan, dose, position) in [(b, 2, 2), (c, 3, 3)]) {
      await _expectStored(
        world,
        plan,
        (slots, _) => _table(
          day('4.01'),
          AfterPreviousRule(
            waitMinutes: 10,
            slot: DoseSlot(id: slots[0], dose: storedPills(dose)),
          ),
        ),
        position: position,
      );
    }
    final places = [
      for (final id in [a, b, c]) (await world.newest(id)).sequence!,
    ];
    expect({for (final one in places) one.id}, hasLength(1));

    // А е по часовник, а Б и В идват след отговора на предишното.
    final intakes = await world.intakes('4.01 0:30', '3.02 0:30');
    expect(rows(intakes), daily(dates('4.01', 30), ['9:00']));
    // А още може да получи отговор, затова за Б и В нищо не е пропаднало.
    final whole = await world.forecast('4.01 0:30', '3.02 0:30');
    expect(whole.expired, isEmpty);
    for (final (index, one) in intakes.indexed) {
      final date = later('4.01', index);
      final tomorrow = later('4.01', index + 1);
      expect(planOf(one.key), a);
      expect(one.nextIntakeAt, at('$tomorrow 9:00'));
      final rule = one.followRule! as SequenceFollow;
      expect(rule.startsAfter, one.key);
      expect(rule.endsBefore, at('$tomorrow 9:00'));
      expect(rule.steps, [
        for (final (plan, dose, next) in [(b, 2, '9:10'), (c, 3, '9:20')])
          FollowStep(
            key: DatedKey(
              plan: plan,
              date: day(date),
              slot: _slots(await world.newest(plan)).single,
            ),
            slot: _slots(await world.newest(plan)).single,
            plan: plan,
            version: (await world.newest(plan)).id,
            dose: storedPills(dose),
            afterTakenMinutes: 10,
            afterMissedMinutes: 10,
            nextIntakeAt: at('$tomorrow $next'),
          ),
      ]);
    }
  });

  test('П36.7 три лекарства в 9:00, взети две от тях', () async {
    final world = _world();
    final plans = [
      for (var i = 0; i < 3; i++) await world.create(draft(clock(['9:00']))),
    ];
    for (final plan in plans) {
      await _expectStored(
        world,
        plan,
        (slots, _) => _table(
          day('4.01'),
          ClockRule(days: const EveryDay(), slots: [_slot(slots[0], '9:00')]),
        ),
      );
      expect(
        await _month(world, plan: plan),
        daily(dates('4.01', 30), ['9:00']),
      );
    }
    world.moveTo('4.01 9:05');
    await world.take(plans[0], '4.01 9:00', recorded: '4.01 9:05');
    await world.take(plans[1], '4.01 9:00', recorded: '4.01 9:05');

    final today = await world.intakes('4.01 0:00', '5.01 0:00');
    expect([for (final one in today) planOf(one.key)], [plans[2]]);
    final tomorrow = await world.intakes('5.01 0:00', '6.01 0:00');
    expect({for (final one in tomorrow) planOf(one.key)}, plans.toSet());
    expect({for (final one in tomorrow) one.plannedAt}, {at('5.01 9:00')});
  });

  test('П36.8 на всеки 8 часа от последния прием', () async {
    final world = _world();
    final plan = await world.create(
      draft(sinceLast(8)),
      firstAt: at('4.01 14:00'),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        SinceLastRule(
          everyMinutes: 480,
          countFrom: at('4.01 14:00'),
          slot: DoseSlot(id: slots[0], dose: storedPills(1)),
        ),
      ),
    );
    // Един прием: следващият зависи от отговора му.
    final one = (await world.intakes('4.01 0:30', '3.02 0:30')).single;
    expect(rows([one]), ['4.01 14:00, доза 1']);
    expect(one.key, NumberedKey(plan: plan, ordinal: 1));
    expect(one.nextIntakeAt, at('4.01 22:00'));
    final rule = one.followRule! as IntervalFollow;
    expect(rule.startsAfter, one.key);
    expect(rule.everyMinutes, 480);
    expect(rule.version, one.version);
  });

  test('П36.9 21 дни прием, 7 дни почивка, отначало', () async {
    final world = _world();
    final plan = await world.create(cycle(21, 7, clock(['9:00'])));

    await _expectStored(
      world,
      plan,
      (slots, _) => Timetable(
        startDate: day('4.01'),
        phases: [
          IntakePhase(
            end: DaysEnd(days: 21),
            rule: ClockRule(
              days: const EveryDay(),
              slots: [_slot(slots[0], '9:00')],
            ),
          ),
          RestPhase(end: DaysEnd(days: 7)),
        ],
        repeats: true,
      ),
    );
    // Прием от 4 до 24.01, почивка от 25 до 31.01, прием от 1.02.
    expect(
      await _month(world),
      daily([...dates('4.01', 21), '1.02', '2.02'], ['9:00']),
    );
  });

  test('П36.10 през ден; веднъж месечно; на шест месеца', () async {
    final world = _world();
    final everyTwoDays = await world.create(
      draft(
        clock([
          '9:00',
        ], days: DraftEveryNDays(every: 2, anchorDate: day('4.01'))),
      ),
    );
    final monthly = await world.create(
      draft(
        clock([
          '9:00',
        ], days: DraftEveryNMonths(every: 1, anchorDate: day('12.01'))),
      ),
    );
    final halfYear = await world.create(
      draft(
        clock([
          '9:00',
        ], days: DraftEveryNMonths(every: 6, anchorDate: day('10.01'))),
      ),
    );

    for (final (plan, first, days) in [
      (everyTwoDays, '4.01', EveryNDays(every: 2, anchorDate: day('4.01'))),
      (monthly, '12.01', EveryNMonths(every: 1, anchorDate: day('12.01'))),
      (halfYear, '10.01', EveryNMonths(every: 6, anchorDate: day('10.01'))),
    ]) {
      await _expectStored(
        world,
        plan,
        (slots, _) => _table(
          day(first),
          ClockRule(days: days, slots: [_slot(slots[0], '9:00')]),
        ),
      );
    }
    expect(
      await _month(world, plan: everyTwoDays),
      daily([for (var i = 0; i < 15; i++) later('4.01', 2 * i)], ['9:00']),
    );
    expect(await _month(world, plan: monthly), ['12.01 9:00, доза 1']);
    expect(await _month(world, plan: halfYear), ['10.01 9:00, доза 1']);
    expect(
      (await world.due(monthly, '12.01 9:00')).nextIntakeAt,
      at('12.02 9:00'),
    );
    expect(
      (await world.due(halfYear, '10.01 9:00')).nextIntakeAt,
      at('10.07 9:00'),
    );
  });

  test('П36.11 три таблетки 5 дни, после две за 5, после една за 5', () async {
    final world = _world();
    final plan = await world.create(
      draftOf([
        for (final count in [3, 2, 1])
          DraftIntakes(
            end: const DraftDays(days: 5),
            rule: clock(['9:00'], dose: pills(count)),
          ),
      ]),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => Timetable(
        startDate: day('4.01'),
        phases: [
          for (final (index, count) in [3, 2, 1].indexed)
            IntakePhase(
              end: DaysEnd(days: 5),
              rule: ClockRule(
                days: const EveryDay(),
                slots: [_slot(slots[index], '9:00', dose: storedPills(count))],
              ),
            ),
        ],
      ),
    );
    expect(await _month(world), [
      ...daily(dates('4.01', 5), ['9:00'], dose: 'доза 3'),
      ...daily(dates('9.01', 5), ['9:00'], dose: 'доза 2'),
      ...daily(dates('14.01', 5), ['9:00']),
    ]);
  });

  test('П36.12 един ден цяла таблетка, следващия половин', () async {
    final world = _world();
    final plan = await world.create(
      draft(
        DraftClock(
          days: const DraftEveryDay(),
          slots: [
            DraftSlot(
              at: slotTime('9:00'),
              dose: DraftDoseByDay(doses: [pills(1), pills(1, 2)]),
            ),
          ],
        ),
      ),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(
          days: const EveryDay(),
          slots: [
            ClockSlot(
              id: slots[0],
              at: slotTime('9:00'),
              dose: DoseByDay(doses: [storedPills(1), storedPills(1, 2)]),
            ),
          ],
        ),
      ),
    );
    expect(await _month(world), [
      for (final (index, date) in dates('4.01', 30).indexed)
        '$date 9:00, доза ${index.isEven ? '1' : '1/2'}',
    ]);
  });

  test(
    'П36.13 половин час преди закуска: записва се, но не се смята',
    () async {
      final world = _world();
      final plan = await world.create(
        draft(
          DraftEvent(
            event: const MealEvent(meal: Meal.breakfast),
            offsetMinutes: -30,
            dose: pills(1),
          ),
        ),
      );

      await _expectStored(
        world,
        plan,
        (slots, start) => _table(
          start,
          EventRule(
            event: const MealEvent(meal: Meal.breakfast),
            offsetMinutes: -30,
            slot: DoseSlot(id: slots[0], dose: storedPills(1)),
          ),
        ),
      );
      final result = await world.forecast('4.01 0:30', '3.02 0:30');
      expect(result.intakes, isEmpty);
      expect(result.notComputed, [
        NotComputed(plan: plan, reason: NotComputedReason.eventRule),
      ]);
    },
  );

  test('П36.14 поне два часа разстояние от друго лекарство', () async {
    final world = _world();
    final other = await world.create(draft(clock(['9:30'])));
    final constraints = [DistanceFromPlan(other: other, minutes: 120)];
    final plan = await world.create(
      draft(clock(['9:00']), constraints: constraints),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(days: const EveryDay(), slots: [_slot(slots[0], '9:00')]),
      ),
      constraints: constraints,
    );
    // Границата само се пази: 9:00 не се мести заради 9:30.
    expect(await _month(world, plan: plan), daily(dates('4.01', 30), ['9:00']));
    expect(
      await _month(world, plan: other),
      daily(dates('4.01', 30), ['9:30']),
    );
  });

  test('П36.15 при нужда, най-много 3 на ден и през поне 6 часа', () async {
    final world = _world();
    final constraints = [MaxPerDay(count: 3), MinBetween(minutes: 360)];
    final plan = await world.create(
      draft(DraftAsNeeded(dose: pills(1)), constraints: constraints),
    );

    await _expectStored(
      world,
      plan,
      (slots, start) => _table(
        start,
        AsNeededRule(
          slot: DoseSlot(id: slots[0], dose: storedPills(1)),
        ),
      ),
      constraints: constraints,
    );
    expect(await _month(world), isEmpty);
  });

  test('П36.16 лепенка: в понеделник се слага, в четвъртък се сваля', () async {
    final world = _world();
    const both = {Weekday.monday, Weekday.thursday};
    final plan = await world.create(
      draft(
        DraftClock(
          days: onDays(both),
          slots: [
            DraftSlot(
              at: slotTime('9:00'),
              weekdays: {Weekday.monday},
              dose: DraftSameDose(dose: pills(1)),
              details: SlotDetails(action: SlotAction.apply),
            ),
            DraftSlot(
              at: slotTime('9:00'),
              weekdays: {Weekday.thursday},
              details: SlotDetails(action: SlotAction.remove),
            ),
          ],
        ),
      ),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(
          days: OnWeekdays(weekdays: both),
          slots: [
            ClockSlot(
              id: slots[0],
              at: slotTime('9:00'),
              weekdays: {Weekday.monday},
              dose: SameDose(dose: storedPills(1)),
              details: SlotDetails(action: SlotAction.apply),
            ),
            ClockSlot(
              id: slots[1],
              at: slotTime('9:00'),
              weekdays: {Weekday.thursday},
              details: SlotDetails(action: SlotAction.remove),
            ),
          ],
        ),
      ),
    );
    final slots = _slots(await world.newest(plan));
    final intakes = await world.intakes('4.01 0:30', '3.02 0:30');
    expect(rows(intakes), [
      '4.01 9:00, доза 1',
      '7.01 9:00, без доза',
      '11.01 9:00, доза 1',
      '14.01 9:00, без доза',
      '18.01 9:00, доза 1',
      '21.01 9:00, без доза',
      '25.01 9:00, доза 1',
      '28.01 9:00, без доза',
      '1.02 9:00, доза 1',
    ]);
    expect(
      [for (final one in intakes) one.slot],
      [for (var i = 0; i < 9; i++) slots[i % 2]],
    );
  });

  test('П36.17 инжекция всяка седмица, с редуване на мястото', () async {
    final world = _world();
    final details = SlotDetails(bodySites: ['ляво бедро', 'дясно бедро']);
    final plan = await world.create(
      draft(
        DraftClock(
          days: DraftEveryNWeeks(
            every: 1,
            weekdays: {Weekday.tuesday},
            anchorDate: day('5.01'),
          ),
          slots: [
            DraftSlot(
              at: slotTime('9:00'),
              dose: DraftSameDose(dose: pills(1)),
              details: details,
            ),
          ],
        ),
      ),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('5.01'),
        ClockRule(
          days: EveryNWeeks(
            every: 1,
            weekdays: {Weekday.tuesday},
            anchorDate: day('5.01'),
          ),
          slots: [_slot(slots[0], '9:00', details: details)],
        ),
      ),
    );
    expect(
      await _month(world),
      daily(['5.01', '12.01', '19.01', '26.01', '2.02'], ['9:00']),
    );
  });

  test('П36.18 лявото око два пъти, дясното веднъж на ден', () async {
    final world = _world();
    final both = SlotDetails(bodySites: ['ляво и дясно']);
    final left = SlotDetails(bodySites: ['ляво']);
    final plan = await world.create(
      draft(
        DraftClock(
          days: const DraftEveryDay(),
          slots: [
            DraftSlot(
              at: slotTime('8:00'),
              dose: DraftSameDose(dose: pills(1)),
              details: both,
            ),
            DraftSlot(
              at: slotTime('20:00'),
              dose: DraftSameDose(dose: pills(1)),
              details: left,
            ),
          ],
        ),
      ),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(
          days: const EveryDay(),
          slots: [
            _slot(slots[0], '8:00', details: both),
            _slot(slots[1], '20:00', details: left),
          ],
        ),
      ),
    );
    expect(await _month(world), daily(dates('4.01', 30), ['8:00', '20:00']));
  });

  test('П36.19 дозата се решава при самия прием', () async {
    final world = _world();
    final plan = await world.create(
      draft(clock(['9:00'], dose: const DraftDoseAtIntake())),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(
          days: const EveryDay(),
          slots: [_slot(slots[0], '9:00', dose: const DoseAtIntake())],
        ),
      ),
    );
    expect(
      await _month(world),
      daily(dates('4.01', 30), ['9:00'], dose: 'доза при приема'),
    );
  });

  test('П36.20 до свършване на опаковката: часовете да, краят не', () async {
    final world = _world();
    final plan = await world.create(
      draft(clock(['9:00']), end: const DraftPackageEmpty()),
    );

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('4.01'),
        ClockRule(days: const EveryDay(), slots: [_slot(slots[0], '9:00')]),
        end: const PackageEmptyEnd(),
      ),
    );
    final result = await world.forecast('4.01 0:30', '3.02 0:30');
    expect(rows(result.intakes), daily(dates('4.01', 30), ['9:00']));
    expect(result.notComputed, [
      NotComputed(plan: plan, reason: NotComputedReason.packageEmpty),
    ]);
  });

  test('П36.21 пътуване: едно остава по София, друго минава на местния '
      'час, трето е на 5 часа', () async {
    final world = _world();
    final stays = await world.create(draft(clock(['9:00'])));
    final moves = await world.create(draft(clock(['9:00'])));
    final everyFive = await world.create(draft(everyHours(5, '8:00')));
    await _expectStored(
      world,
      everyFive,
      (slots, _) => _table(
        day('4.01'),
        ElapsedHoursRule(
          everyMinutes: 300,
          firstTime: hour('8:00'),
          countFrom: at('4.01 8:00'),
          startOrdinal: 1,
          slot: DoseSlot(id: slots[0], dose: storedPills(1)),
        ),
      ),
    );

    world.moveTo('10.01 12:00', phone: newYork);
    await world.takeAllFrom('4.01 0:30');
    await world.edit(
      moves,
      draft(clock(['9:00']), chosen: {Chosen.times}),
      from: const FromTomorrow(),
    );

    final versions = (await world.plan(moves)).versions;
    expect(
      [for (final one in versions) one.zone],
      [const ZoneId(sofia), const ZoneId(newYork)],
    );
    expect(
      await _month(world, plan: stays),
      daily(dates('4.01', 30), ['9:00']),
    );
    // До 10.01 в 9:00 по София, от 11.01 в 9:00 по Ню Йорк, 16:00 в София.
    expect(await _month(world, plan: moves), [
      ...daily(dates('4.01', 7), ['9:00']),
      ...daily(dates('11.01', 23), ['16:00']),
    ]);
    // Изминалото време не зависи от мястото: прием на всеки 5 часа.
    final elapsed = await world.intakes(
      '4.01 0:30',
      '3.02 0:30',
      plan: everyFive,
      history: const [],
    );
    expect(
      [for (final one in elapsed) one.plannedAt],
      [
        for (
          var moment = at('4.01 8:00').ms;
          moment < at('3.02 0:30').ms;
          moment += 5 * 60 * 60 * 1000
        )
          Moment(moment),
      ],
    );
    expect({for (final one in elapsed) one.setTime}, {null});
  });

  test('П36.22 смяна на часа по време на приема', () async {
    final world = World('15.03 0:30');
    final plan = await world.create(draft(clock(['3:30'])));

    await _expectStored(
      world,
      plan,
      (slots, _) => _table(
        day('15.03'),
        ClockRule(days: const EveryDay(), slots: [_slot(slots[0], '3:30')]),
      ),
    );
    // На 28.03 в София 3:00 става 4:00 и 3:30 го няма.
    final intakes = await world.intakes('15.03 0:30', '14.04 0:30');
    expect(rows(intakes), [
      for (final date in dates('15.03', 30))
        '$date ${date == '28.03' ? '4:00' : '3:30'}, доза 1',
    ]);
    expect({for (final one in intakes) one.setTime}, {hour('3:30')});
    expect(
      [for (final one in intakes) one.planDate],
      [for (final date in dates('15.03', 30)) day(date)],
    );
  });

  test('П36.23 дозата се сменя от утре, а историята остава вярна', () async {
    final world = _world();
    final plan = await world.create(draft(clock(['9:00'])));
    final before = await world.newest(plan);
    world.moveTo('10.01 12:00');
    await world.takeAllFrom('4.01 0:30');
    await world.edit(
      plan,
      draft(clock(['9:00'], dose: pills(2))),
      from: const FromTomorrow(),
    );

    final versions = (await world.plan(plan)).versions;
    expect(versions, hasLength(2));
    expect(versions.first, before);
    expect(versions.last.effectiveFrom, at('11.01 0:00'));
    expect(await _month(world), [
      ...daily(dates('4.01', 7), ['9:00']),
      ...daily(dates('11.01', 23), ['9:00'], dose: 'доза 2'),
    ]);
  });

  test('П36.24 друга марка: старият план спира, новият е за друго '
      'лекарство', () async {
    final world = _world();
    final old = await world.create(draft(clock(['9:00'])));
    world.moveTo('10.01 12:00');
    await world.takeAllFrom('4.01 0:30');
    await world.stop(old);
    final fresh = await world.create(draft(clock(['9:00'], dose: pills(1, 2))));

    final heads = [
      (await world.plan(old)).head,
      (await world.plan(fresh)).head,
    ];
    expect({for (final one in heads) one.subject}, hasLength(2));
    expect((await world.newest(old)).status, PlanStatus.stopped);
    expect(await _month(world, plan: old), daily(dates('4.01', 7), ['9:00']));
    expect(
      await _month(world, plan: fresh),
      daily(dates('11.01', 23), ['9:00'], dose: 'доза 1/2'),
    );
  });

  test('П36.25 упражнение три пъти седмично и мерене на температура', () async {
    final world = _world();
    final activities = [
      Activity(
        id: const ActivityId('activity-1'),
        person: person,
        kind: ActivityKind.exercise,
        name: 'Упражнение 1',
        instructions: '10 минути',
        recordedAt: world.now,
      ),
      Activity(
        id: const ActivityId('activity-2'),
        person: person,
        kind: ActivityKind.measurement,
        name: 'Измерване 1',
        recordedAt: world.now,
      ),
    ];
    // Приложението записва дейността заедно с плана ѝ.
    for (final (index, times, days) in [
      (0, '18:00', onDays(_monWedFri)),
      (1, '7:00', const DraftEveryDay()),
    ]) {
      final outcome = await world.tryChange(
        world.creating([
          draft(
            DraftClock(
              days: days,
              slots: [DraftSlot(at: slotTime(times))],
            ),
            subject: ActivitySubject(id: activities[index].id),
          ),
        ]),
      );
      expect(outcome.problems, isEmpty);
      await world.store.append([activities[index], ...outcome.records]);
    }

    final set = await world.store.load(null);
    expect(set.activities, activities);
    expect(
      [for (final one in set.plans) one.head.subject],
      [for (final one in activities) ActivitySubject(id: one.id)],
    );
    final [exercise, measuring] = [for (final one in set.plans) one.head.id];
    for (final (plan, time, days) in [
      (exercise, '18:00', OnWeekdays(weekdays: _monWedFri)),
      (measuring, '7:00', const EveryDay()),
    ]) {
      await _expectStored(
        world,
        plan,
        (slots, _) => _table(
          day('4.01'),
          ClockRule(
            days: days,
            slots: [ClockSlot(id: slots[0], at: slotTime(time))],
          ),
        ),
      );
    }
    expect(
      await _month(world, plan: exercise),
      daily(dates('4.01', 30, weekdays: _monWedFri), [
        '18:00',
      ], dose: 'без доза'),
    );
    expect(
      await _month(world, plan: measuring),
      daily(dates('4.01', 30), ['7:00'], dose: 'без доза'),
    );
  });

  test('П36.26 при първото отключване след 6:00, най-късно в 10:00: записва '
      'се, но не се смята', () async {
    final world = _world();
    final plan = await world.create(
      draft(
        DraftEvent(
          event: const FirstUnlock(),
          offsetMinutes: 0,
          windowStart: hour('6:00'),
          windowEnd: hour('10:00'),
          dose: pills(1),
        ),
      ),
    );

    await _expectStored(
      world,
      plan,
      (slots, start) => _table(
        start,
        EventRule(
          event: const FirstUnlock(),
          offsetMinutes: 0,
          windowStart: hour('6:00'),
          windowEnd: hour('10:00'),
          slot: DoseSlot(id: slots[0], dose: storedPills(1)),
        ),
      ),
    );
    final result = await world.forecast('4.01 0:30', '3.02 0:30');
    expect(result.intakes, isEmpty);
    expect(result.notComputed, [
      NotComputed(plan: plan, reason: NotComputedReason.eventRule),
    ]);
  });
}
