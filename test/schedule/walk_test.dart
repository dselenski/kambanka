@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import '../acceptance/schedule/support/world.dart';
import 'support/stored.dart';
import 'support/walk.dart';
import 'support/walk_sequence.dart';
import 'support/wall_clock.dart';

final _zones = KnownZones(const TestZones());

String _row(Walked one, String zone) =>
    '${local(Moment(one.at), zone: zone)}, ${doseText(one.dose)}';

/// Приемите на плана от [from] до [to] като „5.01 9:00, доза 1“.
List<String> _rings(
  List<PlanVersion> versions,
  String from,
  String to, {
  List<LastIntake> history = const [],
  List<DayPartHours> hours = const [],
  List<PersonStop> stops = const [],
  String zone = sofia,
}) {
  final plan = storedPlan(versions.first.plan.value, versions);
  final walk = walkPlan(
    plan,
    set: storedSet([plan], hours: hours, stops: stops),
    history: history,
    zones: _zones,
    lastDate: day(to),
  );
  expect(walk.doubts, isEmpty);
  final (first, last) = (at(from, zone: zone).ms, at(to, zone: zone).ms);
  return [
    for (final one in walk.given)
      if (one.at >= first && one.at < last) _row(one, zone),
  ];
}

DayPartHours _hours(int number, String from, HoursSet hours) => DayPartHours(
  id: DayPartHoursId('hours-$number'),
  person: person,
  changeNumber: number,
  effectiveFrom: at(from),
  hours: hours,
  recordedAt: at(from),
);

HoursSet _set({String morning = '8:00', String bedtime = '22:00'}) =>
    hoursSet(fourHours(morning, '13:00', '20:00', bedtime));

/// Обхождането се проверява с отговори от одобрените таблици, преписани на
/// ръка. Версиите също са написани на ръка: пакетът не смята нищо тук.
void main() {
  final nineOnly = storedClock([slotAt('9:00')]);

  group('един график', () {
    test('8:00 и 20:00 за 7 дни от 14:00 на 29.12: 13 приема (П37.2)', () {
      final version = storedVersion(
        1,
        '29.12.2026 14:00',
        timetable(
          '29.12.2026',
          storedClock([slotAt('8:00'), slotAt('20:00')]),
          end: DaysEnd(days: 7, lastDate: day('4.01')),
        ),
      );
      expect(_rings([version], '29.12.2026 0:00', '1.02'), [
        '29.12.2026 20:00, доза 1',
        ...daily(dates('30.12.2026', 6), ['8:00', '20:00']),
      ]);
    });

    test('през ден от 29.01 и през две седмици (П36.10, П58)', () {
      final everyOther = timetable(
        '29.01',
        storedClock([
          slotAt('9:00'),
        ], days: EveryNDays(every: 2, anchorDate: day('29.01'))),
      );
      expect(
        _rings([storedVersion(1, '28.01 12:00', everyOther)], '28.01', '5.02'),
        daily(['29.01', '31.01', '2.02', '4.02'], ['9:00']),
      );
      // 6.01 е сряда: понеделникът от същата седмица вече е минал.
      final everySecondWeek = timetable(
        '6.01',
        storedClock(
          [slotAt('9:00')],
          days: EveryNWeeks(
            every: 2,
            weekdays: {Weekday.monday, Weekday.friday},
            anchorDate: day('6.01'),
          ),
        ),
      );
      expect(
        _rings(
          [storedVersion(1, '5.01 12:00', everySecondWeek)],
          '5.01',
          '6.02',
        ),
        daily(['8.01', '18.01', '22.01', '1.02', '5.02'], ['9:00']),
      );
    });

    test('всеки месец от 31.01 и веднъж на 12 месеца от 29.02 (П71)', () {
      List<String> monthly(int every, String anchor, String to) => _rings(
        [
          storedVersion(
            1,
            '5.01 12:00',
            timetable(
              anchor,
              storedClock([
                slotAt('9:00'),
              ], days: EveryNMonths(every: every, anchorDate: day(anchor))),
            ),
          ),
        ],
        '5.01',
        to,
      );
      expect(
        monthly(1, '31.01', '1.05'),
        daily(['31.01', '28.02', '31.03', '30.04'], ['9:00']),
      );
      expect(
        monthly(12, '29.02.2028', '1.04.2032'),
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
      expect(
        monthly(6, '31.08', '1.09.2028'),
        daily(['31.08', '29.02.2028', '31.08.2028'], ['9:00']),
      );
    });

    test('доза 1 и 2 през ден: броят се дните на правилото (П36.12)', () {
      final rule = storedClock([
        ClockSlot(
          id: const SlotId('9:00'),
          at: slotTime('9:00'),
          dose: DoseByDay(doses: [storedPills(1), storedPills(2)]),
        ),
      ], days: OnWeekdays(weekdays: {Weekday.monday, Weekday.friday}));
      expect(
        _rings(
          [storedVersion(1, '4.01 0:30', timetable('4.01', rule))],
          '4.01',
          '19.01',
        ),
        [
          '4.01 9:00, доза 1',
          '8.01 9:00, доза 2',
          '11.01 9:00, доза 1',
          '15.01 9:00, доза 2',
          '18.01 9:00, доза 1',
        ],
      );
    });

    test('на 8, 48 и 5 часа (П54, П55, П41.5)', () {
      final eight = timetable(
        '5.01',
        storedHours(FixedInterval.h8, '15:00', countFrom: '5.01 15:00'),
      );
      expect(_rings([storedVersion(1, '5.01 10:00', eight)], '5.01', '7.01'), [
        ...daily(['5.01'], ['15:00', '23:00']),
        ...daily(['6.01'], ['7:00', '15:00', '23:00']),
      ]);
      final two = timetable(
        '5.01',
        storedHours(FixedInterval.h48, '8:00', countFrom: '5.01 8:00'),
      );
      expect(
        _rings([storedVersion(1, '5.01 7:00', two)], '5.01', '10.01'),
        daily(['5.01', '7.01', '9.01'], ['8:00']),
      );
      final five = ElapsedHoursRule(
        everyMinutes: 300,
        firstTime: hour('8:00'),
        countFrom: at('5.01 8:00'),
        startOrdinal: 1,
        slot: DoseSlot(id: const SlotId('five'), dose: storedPills(1)),
      );
      expect(
        _rings(
          [storedVersion(1, '5.01 7:00', timetable('5.01', five))],
          '5.01',
          '7.01',
        ),
        [
          ...daily(['5.01'], ['8:00', '13:00', '18:00', '23:00']),
          ...daily(['6.01'], ['4:00', '9:00', '14:00', '19:00']),
        ],
      );
    });

    test('части от деня, и „преди лягане“ след полунощ', () {
      // 8.01 е петък: приемът в 0:30 в събота е към петък.
      final rule = storedClock([
        slotAt('сутрин'),
        slotAt('преди лягане'),
      ], days: OnWeekdays(weekdays: {Weekday.friday}));
      expect(
        _rings(
          [storedVersion(1, '5.01 12:00', timetable('8.01', rule))],
          '5.01',
          '17.01',
          hours: [_hours(1, '1.01', _set(bedtime: '0:30'))],
        ),
        [
          '8.01 8:00, доза 1',
          '9.01 0:30, доза 1',
          '15.01 8:00, доза 1',
          '16.01 0:30, доза 1',
        ],
      );
    });
  });

  group('смяна на часа', () {
    test('липсващ час е първата минута след него, повторен е първият', () {
      final clock = _zones.clockOf(const ZoneId(sofia));
      // София, 28.03.2027: 3:00 става 4:00; 31.10.2027: 4:00 става 3:00.
      const spring = 1806195600000;
      const autumn = 1824944400000;
      expect(clock.momentOf(day('28.03'), hour('3:30')), spring);
      expect(
        clock.momentOf(day('28.03'), hour('4:15')),
        spring + 15 * minuteMs,
      );
      expect(
        clock.momentOf(day('31.10'), hour('3:30')),
        autumn - 30 * minuteMs,
      );
      expect(clock.momentOf(day('31.10'), hour('4:00')), autumn + hourMs);
      expect(clock.isMoved(day('28.03'), hour('3:30')), isTrue);
      expect(clock.isMoved(day('28.03'), hour('4:00')), isFalse);
    });

    test('моментите за П62 са тези от Java, във всички зони', () {
      var checked = 0;
      for (final MapEntry(key: zone, value: changes)
          in expectedMoments.entries) {
        final clock = _zones.clockOf(ZoneId(zone));
        for (final change in (changes! as Map<String, Object?>).values) {
          final node = change! as Map<String, Object?>;
          final date = LocalDate.parse(node['day']! as String);
          final moments = node['moments']! as Map<String, Object?>;
          final weekday = [
            for (final one in moments['weekday']! as List<Object?>) one! as int,
          ];
          final time = hour(node['time']! as String);
          expect(weekday, contains(clock.momentOf(date, time)), reason: zone);
          checked++;
        }
      }
      expect(checked, 24);
    });

    test('два приема, станали един, се броят за един (BR2.2)', () {
      final rule = storedClock([slotAt('3:30'), slotAt('4:00', dose: 2)]);
      final version = storedVersion(
        1,
        '27.03 0:30',
        timetable('27.03', rule, end: CountEnd(count: 5)),
      );
      expect(_rings([version], '27.03', '5.04'), [
        '27.03 3:30, доза 1',
        '27.03 4:00, доза 2',
        '28.03 4:00, доза 2',
        '29.03 3:30, доза 1',
        '29.03 4:00, доза 2',
      ]);
    });
  });

  group('смени', () {
    /// 9:00 с доза 1, а от [now] нататък [next] в същото място.
    List<String> changed(
      String now,
      ClockSlot next, {
      LastIntakeState? state,
    }) => _rings(
      [
        storedVersion(1, '4.01 0:30', timetable('4.01', nineOnly)),
        storedVersion(2, now, timetable('4.01', storedClock([next]))),
      ],
      '5.01',
      '7.01',
      history: [
        if (state != null)
          answered('5.01', '9:00', state, planned: '5.01 9:00'),
      ],
    );
    ClockSlot same(String time, [int dose = 1]) =>
        slotAt(time, id: '9:00', dose: dose);

    test('само час или доза, от днес (П38)', () {
      expect(changed('5.01 8:30', same('8:00', 2)), [
        '5.01 9:00, доза 2',
        '6.01 8:00, доза 2',
      ]);
      expect(
        changed('5.01 8:30', same('9:40')),
        daily(['5.01', '6.01'], ['9:40']),
      );
      expect(
        changed('5.01 9:20', same('9:40'), state: const Waiting()),
        daily(['5.01', '6.01'], ['9:40']),
      );
      expect(changed('5.01 9:20', same('9:10', 2), state: const Waiting()), [
        '5.01 9:00, доза 1',
        '6.01 9:10, доза 2',
      ]);
      expect(changed('5.01 10:00', same('14:00'), state: taken('5.01 9:00')), [
        '6.01 14:00, доза 1',
      ]);
      expect(changed('5.01 9:30', same('11:00', 2), state: const Snoozed()), [
        '5.01 9:00, доза 1',
        '6.01 11:00, доза 2',
      ]);
    });

    test('отложен след смяната е по новата версия, по която е звъннал', () {
      LastIntake snoozed(int version, String planned) => LastIntake(
        plan: const PlanId('plan'),
        key: DatedKey(
          plan: const PlanId('plan'),
          date: day('5.01'),
          slot: const SlotId('9:00'),
        ),
        version: PlanVersionId('plan-$version'),
        plannedAt: at(planned),
        state: const Snoozed(),
        recordedAt: at('5.01 11:30'),
      );
      List<String> rings(LastIntake answer) => _rings(
        [
          storedVersion(1, '4.01 0:30', timetable('4.01', nineOnly)),
          storedVersion(
            2,
            '5.01 8:30',
            timetable('4.01', storedClock([same('11:00', 2)])),
          ),
        ],
        '5.01',
        '6.01',
        history: [answer],
      );
      expect(rings(snoozed(2, '5.01 11:00')), ['5.01 11:00, доза 2']);
      expect(rings(snoozed(1, '5.01 9:00')), ['5.01 9:00, доза 1']);
    });

    test('три смени в един ден се прилагат една върху друга (П42)', () {
      expect(
        _rings(
          [
            storedVersion(1, '4.01 0:30', timetable('4.01', nineOnly)),
            for (final (index, (now, slot)) in [
              ('5.01 8:30', same('8:00')),
              ('5.01 8:45', same('8:00', 2)),
              ('5.01 8:50', same('9:30', 2)),
            ].indexed)
              storedVersion(
                index + 2,
                now,
                timetable('4.01', storedClock([slot])),
              ),
          ],
          '5.01',
          '7.01',
        ),
        daily(['5.01', '6.01'], ['9:30'], dose: 'доза 2'),
      );
    });

    test(
      'нови места: старите свършват в началото на новите (П41.1, П41.10)',
      () {
        expect(
          _rings(
            [
              storedVersion(
                1,
                '4.01 0:30',
                timetable(
                  '4.01',
                  storedClock([slotAt('8:00'), slotAt('20:00')]),
                ),
              ),
              storedVersion(
                2,
                '6.01',
                recorded: '5.01 10:00',
                timetable(
                  '6.01',
                  storedClock([slotAt('9:00'), slotAt('14:00')]),
                ),
              ),
            ],
            '5.01 10:00',
            '7.01',
          ),
          [
            '5.01 20:00, доза 1',
            ...daily(['6.01'], ['9:00', '14:00']),
          ],
        );
        expect(
          _rings(
            [
              storedVersion(
                1,
                '4.01 12:00',
                timetable('4.01', storedClock([slotAt('преди лягане')])),
              ),
              storedVersion(
                2,
                '6.01',
                recorded: '5.01 10:00',
                timetable('6.01', storedClock([slotAt('22:00')])),
              ),
            ],
            '5.01 10:00',
            '8.01',
            hours: [_hours(1, '1.01', _set(bedtime: '0:30'))],
          ),
          [
            '6.01 0:30, доза 1',
            ...daily(['6.01', '7.01'], ['22:00']),
          ],
        );
      },
    );

    test('нов първи час не сближава два приема (П41.3, П41.4), и след '
        'отмяна', () {
      Timetable every(String first, String from, String mark) => timetable(
        '4.01',
        storedHours(
          FixedInterval.h8,
          first,
          countFrom: '$from $first',
          mark: mark,
        ),
      );
      final old = storedVersion(1, '4.01 0:30', every('7:00', '4.01', 'a'));
      final atNine = storedVersion(
        2,
        '6.01 9:00',
        recorded: '5.01 20:00',
        every('9:00', '6.01', 'b'),
      );
      expect(_rings([old, atNine], '5.01 20:00', '7.01 2:00'), [
        '5.01 23:00, доза 1',
        ...daily(['6.01'], ['9:00', '17:00']),
        '7.01 1:00, доза 1',
      ]);
      expect(
        _rings(
          [
            old,
            storedVersion(
              2,
              '6.01 22:00',
              recorded: '5.01 20:00',
              every('22:00', '6.01', 'b'),
            ),
          ],
          '5.01 20:00',
          '7.01',
        ),
        [
          '5.01 23:00, доза 1',
          ...daily(['6.01'], ['7:00', '22:00']),
        ],
      );
      // Отменена в 8:00: приемът в 7:00, който е спряла, не се връща, а този в
      // 15:00 идва.
      final cancelling = storedVersion(
        3,
        '6.01 8:00',
        every('7:00', '4.01', 'a'),
        cancels: [2],
      );
      expect(_rings([old, atNine, cancelling], '5.01 20:00', '7.01'), [
        '5.01 23:00, доза 1',
        ...daily(['6.01'], ['15:00', '23:00']),
      ]);
    });

    test('две предстоящи версии и отменена версия (П49.1, П67)', () {
      PlanVersion dose(
        int number,
        String from, {
        List<int> cancels = const [],
      }) => storedVersion(
        number,
        from,
        recorded: '4.01 1:00',
        cancels: cancels,
        timetable('4.01', storedClock([same('9:00', number)])),
      );
      expect(
        _rings(
          [dose(1, '4.01 0:30'), dose(2, '6.01'), dose(3, '8.01')],
          '5.01',
          '10.01',
        ),
        [
          '5.01 9:00, доза 1',
          ...daily(['6.01', '7.01'], ['9:00'], dose: 'доза 2'),
          ...daily(['8.01', '9.01'], ['9:00'], dose: 'доза 3'),
        ],
      );
      expect(
        _rings(
          [
            dose(1, '4.01 0:30'),
            dose(2, '6.01'),
            dose(3, '8.01', cancels: [2]),
          ],
          '5.01',
          '10.01',
        ),
        [
          ...daily(['5.01', '6.01', '7.01'], ['9:00']),
          ...daily(['8.01', '9.01'], ['9:00'], dose: 'доза 3'),
        ],
      );
    });

    test('нови часове за частите от деня (П48)', () {
      List<String> hoursFrom(
        String now,
        String morning, {
        bool isTaken = false,
      }) => _rings(
        [
          storedVersion(
            1,
            '4.01 0:30',
            timetable('4.01', storedClock([slotAt('сутрин')])),
          ),
        ],
        '5.01',
        '7.01',
        hours: [
          _hours(1, '1.01', _set(morning: morning == '9:00' ? '8:00' : '9:00')),
          _hours(2, now, _set(morning: morning)),
        ],
        history: [
          if (isTaken)
            answered(
              '5.01',
              'сутрин',
              taken('5.01 8:00'),
              planned: '5.01 8:00',
            ),
        ],
      );
      expect(hoursFrom('5.01 8:30', '9:00', isTaken: true), [
        '6.01 9:00, доза 1',
      ]);
      expect(hoursFrom('5.01 8:30', '8:00'), [
        '5.01 9:00, доза 1',
        '6.01 8:00, доза 1',
      ]);
    });

    test('след „Спри“ не идва час на по-малко от интервала след последния '
        'отговорен, а доза после не го връща (BR3.5)', () {
      TimeRule every(String first, String mark, {int dose = 1}) => storedHours(
        FixedInterval.h8,
        first,
        countFrom: '6.01 $first',
        mark: mark,
        dose: storedPills(dose),
      );
      final old = timetable('5.01', every('7:30', 'a'));
      final versions = [
        storedVersion(1, '5.01 0:30', old),
        storedVersion(2, '5.01 20:56', old, status: PlanStatus.stopped),
        storedVersion(3, '5.01 20:58', timetable('6.01', every('5:25', 'b'))),
      ];
      // Приемът в 3:30 е пропуснат след „Спри“: до 5:25 са под 2 часа.
      final history = [
        LastIntake(
          plan: versions.first.plan,
          key: DatedKey(
            plan: versions.first.plan,
            date: day('6.01'),
            slot: const SlotId('missing-slot'),
          ),
          version: versions.first.id,
          plannedAt: at('6.01 3:30'),
          state: const Skipped(),
          recordedAt: at('5.01 20:57'),
        ),
      ];
      expect(_rings(versions, '6.01 4:00', '7.01 14:00', history: history), [
        ...daily(['6.01'], ['13:25', '21:25']),
        ...daily(['7.01'], ['5:25', '13:25']),
      ]);
      final dosed = storedVersion(
        4,
        '5.01 21:30',
        timetable('6.01', every('5:25', 'b', dose: 2)),
      );
      expect(
        _rings(
          [...versions, dosed],
          '6.01 4:00',
          '6.01 22:00',
          history: history,
        ),
        ['6.01 13:25, доза 2', '6.01 21:25, доза 2'],
      );
    });

    test('пауза, скриване и „Спри“ (П43)', () {
      final all = timetable('4.01', nineOnly);
      expect(
        _rings(
          [
            storedVersion(1, '4.01 0:30', all),
            storedVersion(2, '5.01 10:00', all, status: PlanStatus.paused),
            storedVersion(3, '8.01 10:00', all),
            storedVersion(4, '11.01 10:00', all, status: PlanStatus.stopped),
          ],
          '4.01',
          '20.01',
        ),
        daily(['4.01', '5.01', '9.01', '10.01', '11.01'], ['9:00']),
      );
      PersonStop stop(String from, String to) => PersonStop(
        id: const PersonStopId('stop-1'),
        person: person,
        stoppedFrom: at(from),
        resumedFrom: at(to),
        recordedAt: at(from),
      );
      List<String> hidden(String from, String to) => _rings(
        [storedVersion(1, '4.01 0:30', all)],
        '4.01',
        '9.01',
        stops: [stop(from, to)],
      );
      expect(
        hidden('5.01 10:00', '7.01 10:00'),
        daily(['4.01', '5.01', '8.01'], ['9:00']),
      );
      expect(
        hidden('5.01 10:00', '4.01 12:00'),
        daily(dates('4.01', 5), ['9:00']),
        reason: 'върнат преди да е скрит (П49.2)',
      );
    });
  });

  group('край и фази', () {
    test('10 приема, а денят на отговорения е махнат (П64)', () {
      final allDays = OnWeekdays(weekdays: Weekday.values.toSet());
      final friday = OnWeekdays(weekdays: {Weekday.friday});
      Timetable ten(Days days) => timetable(
        '1.01',
        storedClock([slotAt('9:00')], days: days),
        end: CountEnd(count: 10),
      );
      final fridays = daily(
        ['8.01', '15.01', '22.01', '29.01', '5.02'],
        ['9:00'],
      );
      for (final (now, state, expected) in [
        ('5.01 8:40', taken('5.01 8:30'), fridays),
        ('5.01 9:10', const Waiting(), ['5.01 9:00, доза 1', ...fridays]),
      ]) {
        expect(
          _rings(
            [
              storedVersion(1, '1.01 0:30', ten(allDays)),
              storedVersion(2, now, ten(friday)),
            ],
            '5.01',
            '1.04',
            history: [
              for (final date in dates('1.01', 4))
                answered(
                  date,
                  '9:00',
                  taken('$date 9:00'),
                  planned: '$date 9:00',
                ),
              answered('5.01', '9:00', state, planned: '5.01 9:00'),
            ],
          ),
          expected,
        );
      }
    });

    test('броят се и пропуснатите, и онези в пауза; ново начало на '
        'броенето', () {
      final three = timetable('4.01', nineOnly, end: CountEnd(count: 3));
      expect(
        _rings(
          [
            storedVersion(1, '4.01 0:30', three),
            storedVersion(2, '4.01 10:00', three, status: PlanStatus.paused),
            storedVersion(3, '5.01 10:00', three),
          ],
          '4.01',
          '20.01',
        ),
        daily(['4.01', '6.01'], ['9:00']),
      );
      expect(
        _rings(
          [
            storedVersion(1, '4.01 0:30', three),
            storedVersion(
              2,
              '5.01 10:00',
              timetable(
                '4.01',
                nineOnly,
                end: CountEnd(count: 3, countFrom: at('5.01 10:00')),
              ),
            ),
          ],
          '4.01',
          '20.01',
        ),
        daily(dates('4.01', 5), ['9:00']),
      );
    });

    test('21 дни прием и 7 почивка, с пауза от 10 до 12.01 (П72)', () {
      final cycle = Timetable(
        startDate: day('1.01'),
        repeats: true,
        phases: [
          IntakePhase(end: DaysEnd(days: 21), rule: nineOnly),
          RestPhase(end: DaysEnd(days: 7)),
        ],
      );
      expect(
        _rings(
          [
            storedVersion(1, '1.01 0:30', cycle),
            storedVersion(2, '10.01 10:00', cycle, status: PlanStatus.paused),
            storedVersion(3, '12.01 10:00', cycle),
          ],
          '10.01 10:00',
          '27.02',
        ),
        daily([...dates('13.01', 9), ...dates('29.01', 21), '26.02'], ['9:00']),
      );
    });

    test('3 таблетки за 5 дни, после 2, после 1 (П80.1)', () {
      final phases = Timetable(
        startDate: day('1.01'),
        phases: [
          for (final (index, dose) in [3, 2, 1].indexed)
            IntakePhase(
              end: DaysEnd(days: 5),
              rule: storedClock([slotAt('9:00', id: '$index', dose: dose)]),
            ),
        ],
      );
      expect(
        _rings(
          [
            storedVersion(1, '1.01 0:30', phases),
            storedVersion(2, '7.01 7:00', phases),
          ],
          '1.01',
          '1.03',
        ),
        [
          ...daily(dates('1.01', 5), ['9:00'], dose: 'доза 3'),
          ...daily(dates('6.01', 5), ['9:00'], dose: 'доза 2'),
          ...daily(dates('11.01', 5), ['9:00']),
        ],
      );
    });

    test('цикъл: 3 приема в 9:00 и 20:00, после 2 дни почивка', () {
      // 4.01 и 5.01 в 9:00 са първите три приема; почивката е на 6 и 7.01.
      final cycle = Timetable(
        startDate: day('4.01'),
        repeats: true,
        phases: [
          IntakePhase(
            end: CountEnd(count: 3),
            rule: storedClock([slotAt('9:00'), slotAt('20:00')]),
          ),
          RestPhase(end: DaysEnd(days: 2)),
        ],
      );
      expect(_rings([storedVersion(1, '4.01 0:30', cycle)], '4.01', '13.01'), [
        ...daily(['4.01'], ['9:00', '20:00']),
        '5.01 9:00, доза 1',
        ...daily(['8.01'], ['9:00', '20:00']),
        '9.01 9:00, доза 1',
        ...daily(['12.01'], ['9:00', '20:00']),
      ]);
    });
  });

  group('поредица А в 9:00, Б и В през 10 минути', () {
    /// Какво идва в деня [date], когато всеки прием се взима в часа си.
    List<String> takenOn(
      String date, {
      PhaseEnd endA = const NoEnd(),
      PhaseEnd endB = const NoEnd(),
      List<LastIntake> history = const [],
      List<PersonStop> stops = const [],
      String? newDoses,
    }) {
      final plans = [
        for (final (index, (name, rule, end)) in [
          ('А', nineOnly, endA),
          for (final (name, end) in [('Б', endB), ('В', const NoEnd())])
            (
              name,
              AfterPreviousRule(
                waitMinutes: 10,
                slot: DoseSlot(id: SlotId(name), dose: storedPills(1)),
              ),
              end,
            ),
        ].indexed)
          storedPlan(name, [
            storedVersion(
              1,
              '1.01 0:30',
              timetable('1.01', rule, end: end),
              plan: name,
              position: index + 1,
            ),
            if (newDoses != null)
              storedVersion(
                2,
                newDoses,
                timetable('1.01', switch (rule) {
                  AfterPreviousRule(:final waitMinutes) => AfterPreviousRule(
                    waitMinutes: waitMinutes,
                    slot: DoseSlot(id: SlotId(name), dose: storedPills(2)),
                  ),
                  _ => storedClock([slotAt('9:00', dose: 2)]),
                }, end: end),
                plan: name,
                position: index + 1,
              ),
          ]),
      ];
      final answers = [...history];
      final rows = <String>[];
      while (true) {
        final walk = walkSequence(
          plans,
          set: storedSet(plans, stops: stops),
          history: answers,
          zones: _zones,
          lastDate: day(date),
        );
        expect(walk.doubts, isEmpty);
        final due = walk.given
            .where((one) => one.date == day(date))
            .firstOrNull;
        if (due == null) return rows;
        final key = due.key as DatedKey;
        rows.add('${key.plan.value} ${_row(due, sofia)}');
        answers.add(
          LastIntake(
            plan: key.plan,
            key: key,
            plannedAt: Moment(due.at),
            state: Taken(takenAt: Moment(due.at)),
            recordedAt: Moment(due.at),
          ),
        );
      }
    }

    test('Б с край след 10 приема: на единадесетия ден е без нея (П65)', () {
      final ten = CountEnd(count: 10);
      expect(takenOn('10.01', endB: ten), [
        'А 10.01 9:00, доза 1',
        'Б 10.01 9:10, доза 1',
        'В 10.01 9:20, доза 1',
      ]);
      expect(takenOn('11.01', endB: ten), [
        'А 11.01 9:00, доза 1',
        'В 11.01 9:10, доза 1',
      ]);
    });

    test('свършил курс на А: Б идва в началния час (П45)', () {
      final week = DaysEnd(days: 7, lastDate: day('7.01'));
      expect(takenOn('8.01', endA: week), [
        'Б 8.01 9:00, доза 1',
        'В 8.01 9:10, доза 1',
      ]);
      expect(takenOn('8.01', endA: week, endB: week), ['В 8.01 9:00, доза 1']);
    });

    test('започнато с ранен отговор повторение е със старите дози (BR5.3)', () {
      final early = answered(
        '5.01',
        '9:00',
        taken('5.01 8:00'),
        plan: 'А',
        planned: '5.01 9:00',
        recorded: '5.01 8:00',
      );
      expect(takenOn('5.01', newDoses: '5.01 8:30', history: [early]), [
        'Б 5.01 8:10, доза 1',
        'В 5.01 8:20, доза 1',
      ]);
      expect(takenOn('5.01', newDoses: '5.01 8:30'), [
        'А 5.01 9:00, доза 2',
        'Б 5.01 9:10, доза 2',
        'В 5.01 9:20, доза 2',
      ]);
    });

    test('брои се от отговора, а скриване спира повторението (П44)', () {
      final late = answered(
        '5.01',
        '9:00',
        const Skipped(),
        plan: 'А',
        planned: '5.01 9:00',
        recorded: '5.01 9:30',
      );
      expect(takenOn('5.01', history: [late]), [
        'Б 5.01 9:40, доза 1',
        'В 5.01 9:50, доза 1',
      ]);
      final hidden = PersonStop(
        id: const PersonStopId('stop-1'),
        person: person,
        stoppedFrom: at('5.01 9:35'),
        resumedFrom: at('5.01 9:38'),
        recordedAt: at('5.01 9:35'),
      );
      expect(takenOn('5.01', history: [late], stops: [hidden]), isEmpty);
      expect(takenOn('6.01', stops: [hidden]), hasLength(3));
      // Изключен телефон: записът е чак на другия ден.
      final off = answered(
        '5.01',
        '9:00',
        const NoAnswer(late: true),
        plan: 'А',
        planned: '5.01 9:00',
        recorded: '6.01 8:00',
      );
      expect(takenOn('5.01', history: [off]), isEmpty);
    });
  });
}
