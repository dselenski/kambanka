// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/schedule_rules.dart';
import 'package:schedule/src/rules/since_last.dart' show aheadOrdinals;

import '../acceptance/schedule/support/drafts.dart'
    show fourHours, hoursSet, person, storedPills;
import '../acceptance/schedule/support/zones.dart';
import 'rules_data.dart';

final _nine = version(single(atTimes(['9:00'])));

/// „Преди лягане“ след полунощ.
final _lateBedtime = hoursFrom(
  '1.12.2026 0:00',
  hoursSet(fourHours('8:00', '13:00', '20:00', '0:30')),
);

void main() {
  test('нов час: важи, който не е минал; иначе старият с новата доза', () {
    List<String> after(String now, String time) => times(
      rulesOf([
        _nine,
        version(single(atTimes([time], dose: 2)), number: 2, from: '5.01 $now'),
      ]),
      '5.01 0:00',
      '7.01 0:00',
      doses: true,
    );
    expect(after('8:30', '8:00'), ['5.01 9:00 x2', '6.01 8:00 x2']);
    expect(after('8:30', '9:40'), ['5.01 9:40 x2', '6.01 9:40 x2']);
    expect(after('10:00', '8:00'), ['5.01 9:00 x1', '6.01 8:00 x2']);
  });

  test('добавен час и махнат ден', () {
    final both = atTimes(['9:00', '14:00']);
    expect(
      times(
        rulesOf([_nine, version(single(both), number: 2, from: '5.01 14:30')]),
        '5.01 0:00',
        '7.01 0:00',
      ),
      ['5.01 9:00', '6.01 9:00', '6.01 14:00'],
    );
    final fridays = OnWeekdays(weekdays: {Weekday.friday});
    expect(
      times(
        rulesOf([
          _nine,
          version(
            single(atTimes(['9:00'], days: fridays)),
            number: 2,
            from: '5.01 8:30',
          ),
        ]),
        '4.01 0:00',
        '10.01 0:00',
      ),
      ['4.01 9:00', '8.01 9:00'],
    );
  });

  test('чакащ, отложен и затворен прием при нов час', () {
    IntakeForecast given(
      LastIntakeState state,
      String time, {
      PlanStatus status = PlanStatus.active,
    }) => rulesOf(
      [
        _nine,
        version(
          single(atTimes([time], dose: 2)),
          number: 2,
          from: '5.01 9:20',
          status: status,
        ),
      ],
      last: [entry(dated('5.01'), '5.01 9:00', state)],
    ).intakes(at('5.01 9:20'), at('6.01 0:00'));

    expect(shown(given(const Waiting(), '9:40'), doses: true), [
      '5.01 9:40 x2',
    ]);
    // Дава се и с час преди началото на периода.
    expect(shown(given(const Waiting(), '9:10'), doses: true), [
      '5.01 9:00 x1',
    ]);
    expect(shown(given(const Snoozed(), '9:40'), doses: true), [
      '5.01 9:00 x1',
    ]);
    expect(
      shown(
        given(const Waiting(), '9:40', status: PlanStatus.paused),
        doses: true,
      ),
      ['5.01 9:00 x1'],
    );
    expect(shown(given(const Skipped(), '9:40')), isEmpty);
  });

  test('пауза, „Продължи“ и „Спри“', () {
    PlanVersion now(int number, String from, PlanStatus status) => version(
      single(atTimes(['9:00'])),
      number: number,
      from: from,
      status: status,
    );
    final rules = rulesOf([
      _nine,
      now(2, '3.01 10:00', PlanStatus.paused),
      now(3, '5.01 10:00', PlanStatus.active),
      now(4, '8.01 8:00', PlanStatus.stopped),
    ]);
    final found = rules.intakes(at('1.01 0:00'), at('1.02 0:00'));
    expect(
      shown(found),
      each(['1.01', '2.01', '3.01', '6.01', '7.01'], '9:00'),
    );
    expect(found.intakes[2].nextIntakeAt, at('6.01 9:00'));
    expect(found.intakes.last.nextIntakeAt, isNull);
    expect(found.notComputed, isEmpty);
  });

  test('скрит човек; връщане преди скриването не спира нищо', () {
    expect(
      times(
        rulesOf([_nine], stops: [hidden('3.01 9:00', '5.01 9:00')]),
        '1.01 0:00',
        '7.01 0:00',
      ),
      each(['1.01', '2.01', '5.01', '6.01'], '9:00'),
    );
    expect(
      times(
        rulesOf([_nine], stops: [hidden('3.01 9:00', '2.01 9:00')]),
        '1.01 0:00',
        '4.01 0:00',
      ),
      each(dates('1.01', 3), '9:00'),
    );
  });

  test('отменената версия не участва, но спреният от нея прием не се '
      'връща', () {
    final eight = version(
      single(
        fixed(FixedInterval.h8, ['7:00', '15:00', '23:00'], from: '1.01 7:00'),
      ),
    );
    // От 22:00 на 6.01: 15:00 е на по-малко от 8 часа и не идва.
    final cancelled = version(
      single(
        fixed(
          FixedInterval.h8,
          ['22:00', '6:00', '14:00'],
          from: '6.01 22:00',
          prefix: 'нови',
        ),
      ),
      number: 2,
      from: '6.01 22:00',
      recorded: '5.01 20:00',
    );
    PlanVersion back(String recorded) => version(
      eight.timetable,
      number: 3,
      from: recorded,
      cancels: [cancelled],
    );
    List<String> on(List<PlanVersion> versions) =>
        times(rulesOf(versions), '6.01 0:00', '7.01 0:00');
    expect(on([eight, cancelled]), ['6.01 7:00', '6.01 22:00']);
    expect(on([eight, cancelled, back('6.01 16:00')]), [
      '6.01 7:00',
      '6.01 23:00',
    ]);
    expect(on([eight, cancelled, back('6.01 12:00')]), [
      '6.01 7:00',
      '6.01 15:00',
      '6.01 23:00',
    ]);
    final rules = rulesOf([eight, cancelled]);
    expect(
      times(
        rules.withoutVersions([cancelled.id], at('6.01 12:00')),
        '6.01 0:00',
        '7.01 0:00',
      ),
      ['6.01 7:00', '6.01 15:00', '6.01 23:00'],
    );
  });

  test('минаване на местния час: старо и ново се делят по момента', () {
    final rules = rulesOf([
      version(single(atTimes(['8:00', '20:00']))),
      version(
        single(atTimes(['8:00', '20:00'], prefix: 'местни')),
        number: 2,
        from: '6.01 7:00',
        zone: newYork,
      ),
    ]);
    // По София: старите до 7:00 на 6.01, новите в 15:00 и 3:00.
    expect(times(rules, '5.01 0:00', '7.01 4:00'), [
      '5.01 8:00',
      '5.01 20:00',
      '6.01 15:00',
      '7.01 3:00',
    ]);
  });

  test('нови часове за частите от деня и „преди лягане“ след полунощ', () {
    final rules = rulesOf(
      [
        version(single(atTimes(['сутрин', 'преди лягане']))),
      ],
      hours: [
        hoursFrom(
          '1.01 0:00',
          hoursSet(fourHours('9:00', '13:00', '20:00', '0:30')),
        ),
        hoursFrom(
          '5.01 8:30',
          hoursSet(fourHours('8:00', '13:00', '20:00', '23:00')),
          number: 2,
        ),
      ],
    );
    final found = rules.intakes(at('5.01 0:00'), at('7.01 0:00')).intakes;
    expect(
      [for (final one in found) (local(one.plannedAt), one.planDate)],
      [
        // 0:30 е към вечерта на 4.01.
        ('5.01 0:30', day('4.01')),
        ('5.01 9:00', day('5.01')),
        ('5.01 23:00', day('5.01')),
        ('6.01 8:00', day('6.01')),
        ('6.01 23:00', day('6.01')),
      ],
    );
    expect(
      rules.hoursAt(person, at('1.12.2026 0:00')).workday.morning,
      hour('9:00'),
    );
  });

  test('липсващ час, който съвпада с друг прием, отпада', () {
    final rules = rulesOf(
      [
        version(single(atTimes(['3:30', '4:00']))),
      ],
      last: [
        entry(dated('28.03', id: 'място-2'), '28.03 4:00', taken('28.03 4:00')),
      ],
    );
    // Затвореният прием в 4:00 не връща отпадналия.
    expect(times(rules, '27.03 0:00', '29.03 4:00'), [
      '27.03 3:30',
      '27.03 4:00',
      '29.03 3:30',
    ]);
  });

  test('next търси през предстоящите версии и казва защо няма прием', () {
    final rules = rulesOf([
      version(null),
      version(single(atTimes(['9:00'])), number: 2, from: '5.01 0:00'),
      version(
        single(
          EventRule(event: const WakeUp(), offsetMinutes: 5, slot: doseSlot()),
        ),
        plan: plan2,
      ),
      version(
        single(atTimes(['9:00']), end: DateEnd(lastDate: day('3.01'))),
        plan: plan3,
      ),
    ]);
    expect(shown(rules.next(plan1, at('1.01 0:00'))), ['5.01 9:00']);
    expect(shown(rules.next(plan1, at('5.01 9:00'))), ['6.01 9:00']);
    final event = rules.next(plan2, at('1.01 0:00'));
    expect(event.intakes, isEmpty);
    expect(event.notComputed.single.reason, NotComputedReason.eventRule);
    final over = rules.next(plan3, at('3.01 9:00'));
    expect(over.intakes, isEmpty);
    expect(over.notComputed, isEmpty);
  });

  test('къса таблица: приемите дотам се дават и причината се казва', () {
    final rules = rulesOf([_nine], zones: TestZones.until(at('3.01 12:00')));
    final short = rules.intakes(at('1.01 0:00'), at('3.01 12:00'));
    expect(shown(short), each(dates('1.01', 3), '9:00'));
    expect(short.intakes[1].nextIntakeAt, at('3.01 9:00'));
    expect(short.intakes.last.nextIntakeAt, isNull);
    expect(short.notComputed, const [
      NotComputed(plan: plan1, reason: NotComputedReason.zoneRangeMissing),
    ]);
    expect(shown(rules.intakes(at('1.01 0:00'), at('9.01 0:00'))), [
      ...each(dates('1.01', 3), '9:00'),
    ]);
    // В границите причина няма.
    expect(
      rules.intakes(at('1.01 0:00'), at('2.01 12:00')).notComputed,
      isEmpty,
    );
  });

  test('действаща и предстоящи версии, свободен ден и последен стар '
      'прием', () {
    final later = version(
      single(atTimes(['9:00'], dose: 2)),
      number: 2,
      from: '10.01 0:00',
      recorded: '2.01 0:00',
    );
    final rules = rulesOf(
      [later, _nine],
      last: [
        entry(dated('5.01'), '5.01 9:00', taken('5.01 9:00')),
        entry(dated('6.01'), '6.01 9:00', const Waiting()),
        LastIntake(
          plan: plan1,
          state: taken('7.01 9:00'),
          recordedAt: at('7.01 9:00'),
        ),
      ],
    );
    final found = rules.versionsAt(plan1, at('5.01 0:00'));
    expect(found.current.id, versionId(1));
    expect([for (final one in found.upcoming) one.id], [versionId(2)]);
    final before = rules.versionsAt(plan1, at('1.12.2026 0:00'));
    expect(before.current.id, versionId(1));
    expect(before.upcoming, hasLength(2));

    expect(rules.firstFreeDay([plan1], day('5.01')), day('7.01'));
    expect(rules.firstFreeDay([plan1], day('4.01')), day('4.01'));
    expect(
      rules.lastOldIntake(plan1, now: at('6.01 9:30'), everyMinutes: 8 * 60),
      at('6.01 9:00'),
    );
    expect(
      rules.startOrdinal(
        plan2,
        countFrom: at('5.01 0:00'),
        now: at('4.01 0:00'),
      ),
      1,
    );
    expect(
      rulesOf([
        version(single(elapsed(5, from: '5.01 0:00', ordinal: 3))),
      ]).startOrdinal(plan1, countFrom: at('5.01 11:00'), now: at('5.01 6:00')),
      6 + aheadOrdinals,
    );
  });

  test('първи ден след точно 10 години се намира, самичък и в поредица', () {
    final days = EveryNDays(every: 2, anchorDate: day('5.01.2037'));
    final first = version(
      single(atTimes(['9:00'], days: days), start: '5.01'),
      from: '5.01 0:30',
    );
    final alone = rulesOf([first]);
    final group = rulesOf([
      version(
        single(atTimes(['9:00'], days: days), start: '5.01'),
        from: '5.01 0:30',
        sequence: ('поредица-1', 1),
      ),
      version(
        single(
          AfterPreviousRule(waitMinutes: 10, slot: doseSlot()),
          start: '5.01',
        ),
        plan: plan2,
        from: '5.01 0:30',
        sequence: ('поредица-1', 2),
      ),
    ]);
    for (final rules in [alone, group]) {
      final next = rules.next(plan1, at('5.01 0:30'));
      expect(next.notComputed, isEmpty);
      expect(next.intakes.single.plannedAt, at('5.01.2037 9:00'));
    }
    expect(alone.firstDay(first), day('5.01.2037'));
    expect(alone.givesIntakes(first), isTrue);
  });

  test('чакащ прием пази дозата си и когато денят му вече не е в графика', () {
    final fridays = OnWeekdays(weekdays: {Weekday.friday});
    for (final (rule, dose) in <(TimeRule, String)>[
      (atTimes(['9:00'], days: fridays, dose: 3), 'x3'),
      (
        ClockRule(
          days: fridays,
          slots: [
            slot('9:00', byDay: [4, 5]),
          ],
        ),
        'x4',
      ),
      (
        DatesRule(
          slots: [
            DatedSlot(
              slot: TimedSlot(
                id: const SlotId('място-1'),
                time: hour('9:00'),
                dose: storedPills(2),
              ),
              dates: [day('8.01')],
            ),
          ],
        ),
        'x2',
      ),
    ]) {
      final rules = rulesOf(
        [version(single(rule))],
        last: [entry(dated('5.01'), '5.01 9:00', const Waiting())],
      );
      expect(times(rules, '5.01 0:00', '6.01 0:00', doses: true), [
        '5.01 9:00 $dose',
      ]);
    }
  });

  test('приемите в един и същ час не зависят от реда на записите', () {
    final slots = [for (var i = 1; i <= 40; i++) slot('9:00', id: 'място-$i')];
    final rule = ClockRule(days: const EveryDay(), slots: slots);
    final open = [
      for (final one in slots)
        entry(dated('5.01', id: one.id.value), '5.01 9:00', const Waiting()),
    ];
    IntakeForecast given(Iterable<LastIntake> last) => rulesOf(
      [version(single(rule))],
      last: [...last],
    ).intakes(at('5.01 0:00'), at('6.01 0:00'));
    expect(given(open).intakes, hasLength(40));
    expect(given(open.reversed), given(open));
  });

  test('next намира чакащия и при цикъл с край по брой, и в поредица', () {
    // Търсенето на чакащия не обхожда дните напред: такъв цикъл няма край.
    final cycle = Timetable(
      startDate: day('1.01'),
      repeats: true,
      phases: [
        IntakePhase(end: CountEnd(count: 8), rule: atTimes(['9:00'])),
        RestPhase(end: DaysEnd(days: 3)),
      ],
    );
    final alone = rulesOf(
      [version(cycle)],
      last: [entry(dated('5.01'), '5.01 9:00', const Waiting())],
    );
    expect(shown(alone.next(plan1, at('5.01 9:05'))), ['5.01 9:00']);

    final group = rulesOf(
      [
        version(cycle, sequence: ('поредица-1', 1)),
        version(
          single(AfterPreviousRule(waitMinutes: 10, slot: doseSlot())),
          plan: plan2,
          sequence: ('поредица-1', 2),
        ),
      ],
      last: [entry(dated('5.01'), '5.01 9:00', const Waiting())],
    );
    expect(shown(group.next(plan1, at('5.01 9:05'))), ['5.01 9:00']);
  });

  test(
    'следващият час не зависи от това дали старият му отговор е подаден',
    () {
      final rule = atTimes(['9:00', '9:20', '14:00']);
      final open = entry(dated('5.01'), '5.01 9:00', const Snoozed());
      final taken920 = entry(
        dated('5.01', id: 'място-2'),
        '5.01 9:20',
        taken('5.01 9:25'),
      );
      for (final last in [
        [open],
        [open, taken920],
      ]) {
        final rules = rulesOf([version(single(rule))], last: last);
        final found = rules.intakes(at('8.01 0:00'), at('8.01 0:01')).intakes;
        expect(found.single.nextIntakeAt, at('5.01 9:20'));
      }
    },
  );

  test('зает е само денят със старо: прием на самата версия не го заема '
      '(BR5.1, BR6.2)', () {
    final nine = single(atTimes(['9:00'], prefix: 'стари'));
    final rules = rulesOf(
      [
        version(nine),
        version(nine, number: 2, from: '4.01 0:00', status: PlanStatus.stopped),
        version(
          single(atTimes(['преди лягане']), start: '5.01'),
          number: 3,
          from: '6.01 0:00',
          sequence: ('поредица-1', 1),
        ),
        version(
          single(after(10), start: '5.01'),
          plan: plan2,
          from: '6.01 0:00',
          sequence: ('поредица-1', 2),
        ),
      ],
      hours: [_lateBedtime],
      last: [entry(dated('5.01'), '6.01 0:30', taken('6.01 0:31'), number: 3)],
    );
    expect(times(rules, '6.01 0:00', '6.01 12:00'), ['6.01 0:41']);
  });

  test('„преди лягане“ след полунощ става точен час или обратно: нощта се '
      'довършва по стария план (BR2.3, BR6.4)', () {
    // Новото е от минута след последния сменен час през нощта. Третият прием
    // се мести по-късно в същата нощ.
    for (final (old, fresh, start, first, others) in [
      ('преди лягане', '0:30', '0:31', <String>[], <String>[]),
      ('0:30', 'преди лягане', '0:31', <String>[], <String>[]),
      ('преди лягане', '0:30', '3:01', ['2:00'], ['3:00']),
      ('0:30', 'преди лягане', '3:01', ['2:00'], ['3:00']),
    ]) {
      PlanVersion change({required bool isBefore}) => version(
        single(atTimes([old, '8:00', ...first])),
        from: isBefore ? '1.01 12:00' : '1.01 0:00',
      );
      final rules = rulesOf(
        [
          change(isBefore: true),
          version(
            single(atTimes([fresh, '8:00', ...others], prefix: 'нови')),
            number: 2,
            from: '6.01 $start',
            recorded: '5.01 10:00',
          ),
        ],
        hours: [_lateBedtime],
        last: [
          entry(dated('5.01', id: 'място-2'), '5.01 8:00', taken('5.01 8:00')),
        ],
      );
      expect(times(rules, '5.01 10:00', '8.01 0:00'), [
        '6.01 0:30',
        for (final one in first) '6.01 $one',
        '6.01 8:00',
        '7.01 0:30',
        for (final one in others) '7.01 $one',
        '7.01 8:00',
      ]);
    }
  });

  test('спрян план с две места, после с други часове: денят остава зает '
      '(BR6.2)', () {
    final old = single(atTimes(['8:00', '20:00']));
    final rules = rulesOf(
      [
        version(old),
        version(old, number: 2, from: '5.01 10:00', status: PlanStatus.stopped),
        version(
          single(atTimes(['9:00', 'преди лягане']), start: '5.01'),
          number: 3,
          from: '6.01 0:00',
          recorded: '5.01 11:00',
        ),
      ],
      hours: [_lateBedtime],
      last: [entry(dated('5.01'), '5.01 8:00', taken('5.01 8:00'))],
    );
    expect(times(rules, '5.01 11:00', '8.01 0:00'), [
      '6.01 9:00',
      '7.01 0:30',
      '7.01 9:00',
    ]);
  });

  test('запис по по-късна версия не спира приемите на предишната (BR3.5)', () {
    final old = single(atTimes(['14:00']));
    final versions = [
      version(old),
      version(old, number: 2, from: '5.01 14:30', status: PlanStatus.stopped),
      version(
        single(
          fixed(
            FixedInterval.h8,
            ['7:00', '15:00', '23:00'],
            from: '6.01 7:00',
            prefix: 'нови',
          ),
        ),
        number: 3,
        from: '5.01 15:00',
      ),
      version(
        single(atTimes(['8:00', '20:00'], prefix: 'други')),
        number: 4,
        from: '20.01 0:00',
        recorded: '19.01 9:00',
      ),
    ];
    final first = entry(dated('5.01'), '5.01 14:00', taken('5.01 14:00'));
    final after = entry(
      dated('20.01', id: 'други-1'),
      '20.01 8:00',
      taken('20.01 8:00'),
      number: 4,
    );
    for (final last in [
      [first],
      [first, after],
    ]) {
      expect(
        times(rulesOf(versions, last: last), '18.01 12:00', '20.01 0:00'),
        [
          '18.01 15:00',
          '18.01 23:00',
          '19.01 7:00',
          '19.01 15:00',
          '19.01 23:00',
        ],
      );
    }
  });

  test('прием по версия, която я няма, е стар само с час преди началото '
      '(BR3.5)', () {
    final old = single(atTimes(['14:00']));
    final versions = [
      version(old),
      version(old, number: 2, from: '5.01 14:30', status: PlanStatus.stopped),
      version(
        single(
          fixed(
            FixedInterval.h8,
            ['7:00', '15:00', '23:00'],
            from: '6.01 7:00',
            prefix: 'нови',
          ),
          start: '6.01',
        ),
        number: 3,
        from: '6.01 0:00',
      ),
    ];
    for (final (planned, first) in [
      // На 7:30 часа преди 7:00: близкият не идва.
      ('5.01 23:30', <String>[]),
      ('6.01 6:00', ['6.01 7:00']),
    ]) {
      final unknown = entry(numbered(50), planned, taken(planned), number: 9);
      expect(
        times(rulesOf(versions, last: [unknown]), '6.01 0:00', '7.01 0:00'),
        [...first, '6.01 15:00', '6.01 23:00'],
      );
    }
  });

  test('чакащ, минал на нов час, остава там при пауза и скриване (BR6.3)', () {
    final fresh = single(atTimes(['9:40'], dose: 2));
    final moved = [_nine, version(fresh, number: 2, from: '5.01 9:20')];
    final last = [entry(dated('5.01'), '5.01 9:00', const Waiting())];
    for (final rules in [
      rulesOf([
        ...moved,
        version(fresh, number: 3, from: '5.01 9:30', status: PlanStatus.paused),
      ], last: last),
      rulesOf(moved, last: last, stops: [hidden('5.01 9:30')]),
    ]) {
      final one = rules
          .intakes(at('5.01 9:30'), at('6.01 0:00'))
          .intakes
          .single;
      expect(
        (one.version, local(one.plannedAt), one.dose),
        (versionId(2), '5.01 9:40', doseSlot(dose: 2).dose),
      );
    }
  });

  test('чакащ не се мести от часове, сменени, докато човекът е скрит '
      '(BR6.3)', () {
    final rules = rulesOf(
      [
        version(single(atTimes(['сутрин']))),
      ],
      last: [entry(dated('5.01'), '5.01 9:00', const Waiting())],
      stops: [hidden('5.01 9:10', '5.01 9:30')],
      hours: [
        hoursFrom(
          '1.01 0:00',
          hoursSet(fourHours('9:00', '13:00', '20:00', '22:00')),
        ),
        hoursFrom(
          '5.01 9:20',
          hoursSet(fourHours('9:40', '13:00', '20:00', '22:00')),
          number: 2,
        ),
      ],
    );
    expect(times(rules, '5.01 9:20', '6.01 0:00'), ['5.01 9:00']);
  });

  test('скриване от по-късен ден не спира дните преди него (BR6.10)', () {
    final rules = rulesOf([_nine], stops: [hidden('20.01 0:00')]);
    final next = rules.next(plan1, at('15.01 0:00'));
    expect(shown(next), ['15.01 9:00']);
    expect(next.intakes.single.nextIntakeAt, at('16.01 9:00'));
    expect(rules.next(plan1, at('19.01 9:00')).intakes, isEmpty);
  });

  test('причината се казва и когато важи само в част от периода (BR1.4)', () {
    final event = EventRule(
      event: const WakeUp(),
      offsetMinutes: 5,
      slot: doseSlot(id: 'събитие'),
    );
    final phases = rulesOf([
      version(
        Timetable(
          startDate: day('1.01'),
          phases: [
            IntakePhase(end: DaysEnd(days: 1), rule: atTimes(['9:00'])),
            IntakePhase(end: const NoEnd(), rule: event),
          ],
        ),
      ),
    ]);
    List<NotComputedReason> why(
      ScheduleRules rules,
      String from,
      String to,
    ) => [
      for (final one in rules.intakes(at(from), at(to)).notComputed) one.reason,
    ];
    const reason = [NotComputedReason.eventRule];
    expect(why(phases, '1.01 12:00', '2.01 11:00'), reason);
    expect(why(phases, '1.01 12:00', '2.01 0:00'), isEmpty);
    final back = rulesOf(
      [version(single(event))],
      stops: [hidden('3.01 0:00', '5.01 13:00')],
    );
    expect(why(back, '5.01 12:00', '6.01 12:00'), reason);
    expect(why(back, '5.01 12:00', '5.01 13:00'), isEmpty);
  });

  test('чакащ „според последния прием“ по отменена версия се дава в часа си '
      '(BR1.2, BR6.7)', () {
    final cancelled = version(
      single(since(8, from: '5.01 11:00')),
      number: 2,
      from: '5.01 10:00',
    );
    final rules = rulesOf(
      [
        _nine,
        cancelled,
        version(
          _nine.timetable,
          number: 3,
          from: '4.01 12:00',
          cancels: [cancelled],
        ),
      ],
      last: [entry(numbered(1), '5.01 11:00', const Waiting(), number: 2)],
    );
    expect(times(rules, '4.01 12:00', '6.01 0:00'), [
      '5.01 9:00',
      '5.01 11:00',
    ]);
    final next = rules.next(plan1, at('4.01 12:00')).intakes.single;
    expect((next.key, next.version), (numbered(1), versionId(2)));
  });
}
