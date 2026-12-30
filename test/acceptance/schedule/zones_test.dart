@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/scenes.dart';

const _hour = 60 * 60 * 1000;
const _minute = 60 * 1000;
const _times = {Chosen.times};

/// 8:00 и 20:00 по София, записани вкъщи. После телефонът е в [phone], там е
/// 9:00 на 5.01, а всичко дотогава е взето.
Future<(World, PlanId)> _travelled(String phone) async {
  final world = World('4.01 12:00');
  final plan = await world.create(draft(clock(['8:00', '20:00'])));
  world.moveTo('5.01 9:00', phone: phone);
  await world.takeAllFrom('4.01 12:00');
  return (world, plan);
}

/// Приемите от сега до края на 6.01 по часовника на [phone].
Future<List<String>> _twoDays(World world, String phone) =>
    world.rings('5.01 9:00', '7.01 0:00', zone: phone);

Set<SlotId> _slots(PlanVersion version) {
  final rule = (version.timetable!.phases.single as IntakePhase).rule;
  return {for (final one in (rule as ClockRule).slots) one.id};
}

/// „Избери пак 8:00“ на телефон в друга зона: какво се казва и какво звъни.
Future<void> _expectMoved(
  String phone, {
  required String today,
  required int hoursBetween,
}) async {
  final (world, plan) = await _travelled(phone);
  final old = await world.newest(plan);
  final entered = draft(clock(['8:00', '20:00']), chosen: _times);
  final problems = await world.refuse(world.editing(plan, entered));
  expect([for (final one in problems) one.code], [ProblemCode.zoneFromToday]);

  final change = world.editing(plan, entered, from: const FromTomorrow());
  final shown = await world.preview(change);
  final expected = [
    '5.01 $today, доза 1',
    '6.01 8:00, доза 1',
    '6.01 20:00, доза 1',
  ];
  expect(rows(shown.intakes, zone: phone), expected);
  expect(
    shown.intakes[1].plannedAt.ms - shown.intakes[0].plannedAt.ms,
    hoursBetween * _hour,
  );

  final outcome = await world.apply(change);
  expect(outcome.effectiveFrom, at('6.01 0:00', zone: phone));
  final fresh = await world.newest(plan);
  expect(fresh.zone, ZoneId(phone));
  expect(_slots(fresh).intersection(_slots(old)), isEmpty);
  expect(await _twoDays(world, phone), expected);
}

DraftClock _at(
  LocalTime time, {
  DraftDaysOf days = const DraftEveryDay(),
  bool alsoAtTen = false,
  int dose = 1,
}) => DraftClock(
  days: days,
  slots: [
    for (final one in [time, if (alsoAtTen) hour('10:00')])
      DraftSlot(
        at: ExactTime(time: one),
        dose: DraftSameDose(dose: pills(dose)),
      ),
  ],
);

DraftEveryHours _every(int hours, LocalTime first) =>
    DraftEveryHours(everyMinutes: hours * 60, firstTime: first, dose: pills(1));

List<Moment> _moments(Object? node) => [
  for (final one in node! as List<Object?>) Moment(one! as int),
];

/// Всеки вид график в [zone] около една смяна на часа, с телефон другаде.
Future<void> _expectAcross(String zone, String change) async {
  final all = expectedMoments[zone]! as Map<String, Object?>;
  final node = all[change]! as Map<String, Object?>;
  final expected = node['moments']! as Map<String, Object?>;
  final date = LocalDate.parse(node['day']! as String);
  final time = hour(node['time']! as String);
  final weekday =
      Weekday.values[DateTime.utc(date.year, date.month, date.day).weekday - 1];
  final newYear = LocalDate(2027, 1, 1);

  final world = World('31.12.2026 12:00', phone: zone);
  await world.newPerson();
  final ordinary = fourHours('8:00', '13:00', '20:00', '22:00');
  await world.hours(
    hoursSet(
      FourHours(
        morning: ordinary.morning,
        noon: ordinary.noon,
        evening: ordinary.evening,
        bedtime: time,
      ),
    ),
  );

  final rules = <String, DraftRule>{
    'everyDay': _at(time, alsoAtTen: true),
    'weekday': _at(time, days: onDays({weekday})),
    'everyTwoDays': _at(
      hour('10:00'),
      days: DraftEveryNDays(every: 2, anchorDate: newYear),
    ),
    'everyTwoWeeks': _at(
      time,
      days: DraftEveryNWeeks(
        every: 2,
        weekdays: {weekday},
        anchorDate: date.addDays(-56),
      ),
    ),
    'everyMonth': _at(
      time,
      days: DraftEveryNMonths(
        every: 1,
        anchorDate: LocalDate(2027, 1, date.day),
      ),
    ),
    'dates': DraftDates(
      slots: [
        DraftDatedSlot(
          time: time,
          dose: pills(1),
          dates: [date, date.addDays(1)],
        ),
      ],
    ),
    'bedtime': clock(['преди лягане']),
    'every8Hours': _every(8, hour('7:00')),
    'everyHour': _every(1, hour('0:00')),
    'every24Hours': _every(24, time),
    'every48Hours': _every(48, time),
    'every72Hours': _every(72, time),
    'every5Hours': _every(5, hour('8:00')),
  };
  final plans = {
    for (final MapEntry(:key, :value) in rules.entries)
      key: await world.create(draft(value)),
  };
  final taken = _moments(expected['sinceLastTaken']).single;
  final sinceLastPlan = await world.create(draft(sinceLast(8)), firstAt: taken);
  final [first, second] = await world.createAll([
    draft(_at(time)),
    draft(afterPrevious(10)),
  ]);

  // Телефонът е другаде и там се сменя само дозата: зоната на графика остава.
  final elsewhere = zone == tokyo ? newYork : tokyo;
  world.moveTo('2.01 12:00', phone: elsewhere);
  await world.edit(
    plans['everyDay']!,
    draft(_at(time, alsoAtTen: true, dose: 2)),
  );
  await world.edit(
    plans['every5Hours']!,
    draft(everyHours(5, '8:00', dose: pills(2))),
  );

  // Минута по-рано: полунощ в началото влиза, а полунощ след края не.
  final result = await world.between(
    Moment((node['from']! as int) - _minute),
    Moment((node['until']! as int) - _minute),
  );
  expect(result.notComputed, isEmpty);
  List<DueIntake> of(PlanId plan) => [
    for (final one in result.intakes)
      if (planOf(one.key) == plan) one,
  ];
  for (final MapEntry(key: kind, value: plan) in plans.entries) {
    final intakes = of(plan);
    expect(
      [for (final one in intakes) one.plannedAt],
      _moments(expected[kind]),
      reason: '$zone, $change, $kind',
    );
    expect({for (final one in intakes) one.zone}, {ZoneId(zone)});
    expect(
      {for (final one in intakes) one.dose},
      {storedPills(kind == 'everyDay' || kind == 'every5Hours' ? 2 : 1)},
    );
  }
  // „Преди лягане“ след полунощ е към предишния ден (BR2.3).
  expect(
    [for (final one in of(plans['bedtime']!)) one.planDate],
    [for (var i = -3; i < 2; i++) date.addDays(i)],
  );
  expect({for (final one in of(plans['bedtime']!)) one.setTime}, {time});

  // Според последния прием: 8 часа изминало време, и през смяната.
  final started = of(sinceLastPlan).single;
  expect(started.plannedAt, taken);
  world.answer(started, Taken(takenAt: taken), taken);
  final start = _moments(expected['sequenceFirst']).single;
  final a = of(first).singleWhere((one) => one.plannedAt == start);
  world.answer(a, Taken(takenAt: start), start);
  final after = await world.between(
    Moment(taken.ms),
    Moment((node['until']! as int) - _minute),
  );
  expect([
    for (final one in after.intakes)
      if (planOf(one.key) == sinceLastPlan) one.plannedAt,
  ], _moments(expected['sinceLastNext']));
  expect([
    for (final one in after.intakes)
      if (planOf(one.key) == second) one.plannedAt,
  ], _moments(expected['sequenceSecond']));
}

/// На всеки час в нощта, когато 3:00 липсва: 3:00 и 4:00 се падат в един миг и
/// остава само приемът за 4:00 (BR2.2).
Future<void> _expectOneAtMissingHour() async {
  const change = Moment(1806195600000);
  const nextDay = Moment(1806282000000);
  final world = World('27.03 12:00');
  await world.create(draft(everyHours(1, '0:00')));
  Future<List<DueIntake>> night() => world.intakes('28.03 0:00', '30.03 0:00');
  List<(DueKey, Moment, LocalTime?)> summary(Iterable<DueIntake> intakes) => [
    for (final one in intakes) (one.key, one.plannedAt, one.setTime),
  ];

  final before = await night();
  final only = before.singleWhere((one) => one.plannedAt == change);
  final usual = before.singleWhere((one) => one.plannedAt == nextDay);
  expect(only.setTime, hour('4:00'));
  expect(usual.setTime, hour('4:00'));
  expect(only.slot, isNotNull);
  expect(only.slot, usual.slot);

  world.answer(only, const Taken(takenAt: change), change);
  expect(
    summary(await night()),
    summary(before.where((one) => one.key != only.key)),
  );
}

void main() {
  group('П47 графикът е от София, телефонът е другаде', () {
    test('П47.1 Ню Йорк, избрано пак 8:00: днес в 13:00, утре в 8:00 и '
        '20:00', () async {
      await _expectMoved(newYork, today: '13:00', hoursBetween: 19);
    });

    test('П47.2 Токио, избрано пак 8:00: днес в 15:00, приемът в 3:00 не '
        'идва', () async {
      await _expectMoved(tokyo, today: '15:00', hoursBetween: 17);
    });

    test('П47.3 Атина, същият час под друго име: сменя се и от '
        'днес', () async {
      final (world, plan) = await _travelled(athens);
      final old = await world.newest(plan);
      await world.edit(plan, draft(clock(['8:00', '21:00']), chosen: _times));

      final fresh = await world.newest(plan);
      expect(fresh.zone, const ZoneId(athens));
      expect(_slots(fresh), _slots(old));
      expect(await _twoDays(world, athens), [
        '5.01 21:00, доза 1',
        '6.01 8:00, доза 1',
        '6.01 21:00, доза 1',
      ]);
    });

    test('П47.4 Ню Йорк, сменена само дозата: 13:00, утре 1:00 и '
        '13:00', () async {
      final (world, plan) = await _travelled(newYork);
      await world.edit(plan, draft(clock(['8:00', '20:00'], dose: pills(2))));

      expect((await world.newest(plan)).zone, const ZoneId(sofia));
      expect(await _twoDays(world, newYork), [
        '5.01 13:00, доза 2',
        '6.01 1:00, доза 2',
        '6.01 13:00, доза 2',
      ]);
    });
  });

  group('П62 двете смени на часа през 2027 г.', () {
    const zones = [
      sofia,
      'Europe/London',
      newYork,
      'America/St_Johns',
      'Asia/Kolkata',
      'Asia/Kathmandu',
      tokyo,
      'Australia/Adelaide',
      'Australia/Lord_Howe',
      'Pacific/Chatham',
      'Pacific/Kiritimati',
      'Pacific/Pago_Pago',
    ];
    for (final (index, zone) in zones.indexed) {
      test('П62.${index + 1} $zone: всеки вид график звъни в точния '
          'момент', () async {
        await _expectAcross(zone, 'gap');
        await _expectAcross(zone, 'overlap');
        if (zone == sofia) await _expectOneAtMissingHour();
      });
    }
  });

  test('П63 чакащ прием в 9:00 остава същият след рестарт в Ню '
      'Йорк', () async {
    final world = World('5.01 0:30');
    final plan = await world.create(draft(clock(['9:00'])));
    world.moveTo('5.01 9:10');
    final waiting = await world.wait(plan, '5.01 9:00');
    world.moveTo('5.01 2:15', phone: newYork);

    final result = await world.between(world.now, at('6.01 0:00'));
    final after = result.intakes.single;
    expect(after.key, waiting.key);
    expect(after.plannedAt, at('5.01 9:00'));
    expect(after.version, waiting.version);
    expect(result.expired, isEmpty);
  });

  group('П68 „няма отговор“ след върнат часовник', () {
    test('П68.1 в 8:00 редът не се подава: приемът е за 9:00', () async {
      final world = World('5.01 0:30');
      final plan = await world.create(draft(clock(['9:00'])));
      world.moveTo('5.01 10:05');
      await world.noAnswer(plan, '5.01 9:00', recorded: '5.01 10:00');
      expect(await world.ringsOn('5.01'), isEmpty);

      world.moveTo('5.01 8:00');
      world.history = [];
      expect(await world.ringsOn('5.01'), ['5.01 9:00, доза 1']);
    });

    test('П68.2 в 9:20 се подава като чакащ: остава за 9:00', () async {
      final world = World('5.01 0:30');
      final plan = await world.create(draft(clock(['9:00'])));
      world.moveTo('5.01 9:20');
      final due = await world.due(plan, '5.01 9:00');
      world.answer(due, const Waiting(), at('5.01 10:00'));

      final [again] = await world.intakes('5.01 9:20', '6.01 0:00');
      expect(again.key, due.key);
      expect(again.plannedAt, at('5.01 9:00'));
    });
  });

  group('П70 таблицата за зоната стига само 30 дни напред', () {
    final monthly = draft(
      clock([
        '9:00',
      ], days: DraftEveryNMonths(every: 1, anchorDate: day('15.01'))),
    );
    final short = TestZones.until(at('9.02 12:00'));
    final long = TestZones.until(at('10.03.2028 12:00'));

    test('П70.1 прием на 15-о число всеки месец', () async {
      final world = World('10.01 12:00');
      final plan = await world.create(monthly);
      world.zones = short;
      final before = await world.forecast('10.01 12:00', '9.02 12:00');
      expect(rows(before.intakes), ['15.01 9:00, доза 1']);
      expect(before.intakes.single.nextIntakeAt, isNull);
      expect(before.notComputed, [
        NotComputed(plan: plan, reason: NotComputedReason.zoneRangeMissing),
      ]);

      world.zones = long;
      final [after] = await world.intakes('10.01 12:00', '9.02 12:00');
      expect(after.key, before.intakes.single.key);
      expect(after.nextIntakeAt, at('15.02 9:00'));
    });

    test('П70.2 поредица от веднъж месечно', () async {
      final world = World('10.01 12:00');
      final [a, _] = await world.createAll([monthly, draft(afterPrevious(10))]);
      world.zones = short;
      final before = await world.forecast('10.01 12:00', '9.02 12:00');
      expect(rows(before.intakes), ['15.01 9:00, доза 1']);
      expect(before.intakes.single.nextIntakeAt, isNull);
      expect(
        (before.intakes.single.followRule! as SequenceFollow).endsBefore,
        isNull,
      );
      expect(
        before.notComputed,
        contains(
          NotComputed(plan: a, reason: NotComputedReason.zoneRangeMissing),
        ),
      );
      expect(
        {for (final one in before.notComputed) one.reason},
        {NotComputedReason.zoneRangeMissing},
      );

      world.zones = long;
      final [after] = await world.intakes('10.01 12:00', '9.02 12:00');
      expect(after.nextIntakeAt, at('15.02 9:00'));
      expect(
        (after.followRule! as SequenceFollow).endsBefore,
        at('15.02 9:00'),
      );
    });
  });

  group('П71 месец без тази дата ползва последния си ден', () {
    Future<List<String>> monthly(int every, String first, String until) async {
      final world = World('1.01 12:00');
      await world.create(
        draft(
          clock([
            '9:00',
          ], days: DraftEveryNMonths(every: every, anchorDate: day(first))),
        ),
      );
      return world.rings('1.01 12:00', '$until 0:00');
    }

    test('П71.1 всеки месец от 31.01.2027', () async {
      expect(
        await monthly(1, '31.01', '1.06'),
        daily(['31.01', '28.02', '31.03', '30.04', '31.05'], ['9:00']),
      );
    });

    test('П71.2 веднъж на 12 месеца от 29.02.2028', () async {
      expect(
        await monthly(12, '29.02.2028', '1.03.2032'),
        daily(
          [
            '29.02.2028',
            '28.02.2029',
            '28.02.2030',
            '28.02.2031',
            '29.02.2032',
          ],
          ['9:00'],
        ),
      );
    });

    test('П71.3 на 6 месеца от 31.08.2027', () async {
      expect(
        await monthly(6, '31.08', '1.09.2029'),
        daily(
          ['31.08', '29.02.2028', '31.08.2028', '28.02.2029', '31.08.2029'],
          ['9:00'],
        ),
      );
    });
  });
}
