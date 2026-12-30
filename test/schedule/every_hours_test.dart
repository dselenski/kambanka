// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/every_hours.dart';
import 'package:schedule/src/time/zone_clock.dart';

import '../acceptance/schedule/support/zones.dart';
import 'rules_data.dart';

/// Зона, в която на 28.03 часовникът отива от 23:00 на 0:00.
final class _Midnight implements ZoneSource {
  static Moment utc(int day, int hour, [int minute = 0]) =>
      Moment(DateTime.utc(2027, 3, day, hour, minute).millisecondsSinceEpoch);

  static final change = utc(28, 1);

  @override
  ZoneChanges? changesFor(ZoneId zone) => ZoneChanges(
    zone: zone,
    offsets: [
      const ZoneOffset(from: Moment(0), seconds: -7200),
      ZoneOffset(from: change, seconds: -3600),
    ],
    coversFrom: const Moment(0),
    coversUntil: utc(365, 0),
  );
}

void main() {
  test('кои интервали имат часове, които се повтарят', () {
    expect(
      [
        for (var hours = 1; hours <= 72; hours++)
          if (fixedIntervalOf(hours * 60) != null) hours,
      ],
      [1, 2, 3, 4, 6, 8, 12, 24, 48, 72],
    );
    expect(fixedIntervalOf(90), isNull);
  });

  test('часовете са от първия нататък, докато се затвори денонощието', () {
    expect(timesOf(FixedInterval.h8, hour('22:15')), [
      hour('22:15'),
      hour('6:15'),
      hour('14:15'),
    ]);
    expect(timesOf(FixedInterval.h1, hour('0:00')), hasLength(24));
    for (final one in [
      FixedInterval.h24,
      FixedInterval.h48,
      FixedInterval.h72,
    ]) {
      expect(timesOf(one, hour('9:00')), [hour('9:00')]);
    }
  });

  test('дневният интервал дава еднакви часове и през лятното време', () {
    final rules = rulesFor(
      fixed(FixedInterval.h8, ['7:00', '15:00', '23:00'], from: '1.01 7:00'),
    );
    expect(times(rules, '27.03 12:00', '28.03 20:00'), [
      '27.03 15:00',
      '27.03 23:00',
      '28.03 7:00',
      '28.03 15:00',
    ]);
  });

  test('при 48 и 72 часа датите се броят от деня на първия час', () {
    expect(
      times(
        rulesFor(fixed(FixedInterval.h48, ['8:00'], from: '3.01 8:00')),
        '1.01 0:00',
        '9.01 0:00',
      ),
      each(['3.01', '5.01', '7.01'], '8:00'),
    );
    expect(
      times(
        rulesFor(fixed(FixedInterval.h72, ['8:00'], from: '27.03 8:00')),
        '27.03 0:00',
        '3.04 0:00',
      ),
      each(['27.03', '30.03', '2.04'], '8:00'),
    );
  });

  test('при останалите се брои изминалото време и номерът расте', () {
    final rules = rulesFor(elapsed(5, from: '27.03 20:00', ordinal: 7));
    final found = rules.intakes(at('27.03 0:00'), at('28.03 13:00')).intakes;
    // През нощта часовникът отива с час напред.
    expect(
      [for (final one in found) local(one.plannedAt)],
      ['27.03 20:00', '28.03 1:00', '28.03 7:00', '28.03 12:00'],
    );
    expect(
      [for (final one in found) one.key],
      [for (var n = 7; n <= 10; n++) numbered(n)],
    );
    expect(found[1].setTime, isNull);
    expect(found[1].slot, isNull);
    expect(found[1].planDate, day('28.03'));
  });

  test('отговорът с друг час не мести следващите', () {
    final rules = rulesOf(
      [version(single(elapsed(5, from: '5.01 8:00')))],
      last: [entry(numbered(1), '5.01 8:00', taken('5.01 10:30'))],
    );
    expect(times(rules, '5.01 0:00', '5.01 20:00'), [
      '5.01 13:00',
      '5.01 18:00',
    ]);
  });

  test('разликата е по часовника, когато часовете се повтарят, а иначе е '
      'изминалото време', () {
    final clock = ZoneClock.of(const TestZones(), const ZoneId(sofia));
    bool isCloser(int hours, String earlier, String later) =>
        isCloserThanInterval(
          hours * 60,
          clock: clock,
          earlier: at(earlier),
          later: at(later),
        );
    // В нощта на 28.03 часът се мести с един напред.
    expect(isCloser(8, '27.03 23:00', '28.03 7:00'), isFalse);
    expect(isCloser(7, '27.03 23:00', '28.03 6:00'), isTrue);
    expect(isCloser(8, '5.01 23:00', '6.01 6:59'), isTrue);
    expect(isCloser(7, '5.01 23:00', '6.01 6:00'), isFalse);
  });

  test('първият ден е денят на първия възможен прием след началото', () {
    final rules = rulesOf([
      version(single(atTimes(['9:00', '21:00']))),
    ]);
    LocalDate? first(TimeRule rule, String from) => rules.firstDay(
      version(single(rule, start: '9.01'), number: 2, from: from),
    );
    expect(first(atTimes(['9:00', '21:00']), '5.01 10:00'), day('5.01'));
    expect(first(atTimes(['9:00']), '5.01 10:00'), day('6.01'));
    expect(first(elapsed(5, from: '6.01 1:00'), '5.01 10:00'), day('6.01'));
    expect(
      first(fixed(FixedInterval.h48, ['8:00'], from: '7.01 8:00'), '5.01 9:00'),
      day('7.01'),
    );
    expect(first(since(8, from: '6.01 2:00'), '5.01 10:00'), day('6.01'));
    expect(first(AsNeededRule(slot: doseSlot()), '5.01 10:00'), day('5.01'));
    expect(
      first(
        DatesRule(
          slots: [
            DatedSlot(
              slot: TimedSlot(id: const SlotId('м'), time: hour('9:00')),
              dates: [day('4.01')],
            ),
          ],
        ),
        '5.01 10:00',
      ),
      isNull,
    );
  });

  test('първият час липсва през полунощ: дните се броят от вечерта '
      '(BR2.2, BR3.2)', () {
    for (final (interval, others) in [
      (FixedInterval.h24, [29, 30, 31]),
      (FixedInterval.h48, [30]),
      (FixedInterval.h72, [31]),
    ]) {
      final shifted = version(
        single(
          FixedHoursRule(
            interval: interval,
            firstTime: hour('23:30'),
            // 23:30 на 27.03 идва в 0:00 на 28.03.
            countFrom: _Midnight.change,
            slots: [TimedSlot(id: const SlotId('м'), time: hour('23:30'))],
          ),
          start: '27.03',
        ),
        from: '27.03 18:00',
        zone: 'Измислена/Зона',
      );
      final rules = rulesOf([shifted], zones: _Midnight());
      expect(rules.firstDay(shifted), day('27.03'));
      expect(
        [
          for (final one
              in rules
                  .intakes(_Midnight.utc(27, 16), _Midnight.utc(31, 12))
                  .intakes)
            one.plannedAt,
        ],
        [
          _Midnight.change,
          // 23:30 предната вечер.
          for (final date in others) _Midnight.utc(date, 0, 30),
        ],
      );
    }
  });
}
