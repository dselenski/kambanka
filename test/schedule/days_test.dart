// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/clock_times.dart';
import 'package:schedule/src/rules/days.dart';
import 'package:schedule/src/time/dates.dart';

import '../acceptance/schedule/support/drafts.dart' show fourHours, hoursSet;
import '../acceptance/schedule/support/zones.dart';
import 'rules_data.dart';

List<String> _given(Days days, String from, int count) => [
  for (final date in dates(from, count))
    if (givesDay(days, dayNumber(day(date)))) date,
];

void main() {
  test('през N дни е от първия ден и през смяна на месеца и годината', () {
    final days = EveryNDays(every: 3, anchorDate: day('28.12.2026'));
    expect(_given(days, '20.12.2026', 20), [
      '28.12.2026',
      '31.12.2026',
      '3.01',
      '6.01',
    ]);
  });

  test('през N седмици е от понеделника на първата, но не и преди първия '
      'ден', () {
    // 6.01 е сряда; понеделник от същата седмица е минал.
    final days = EveryNWeeks(
      every: 2,
      weekdays: {Weekday.monday, Weekday.friday},
      anchorDate: day('6.01'),
    );
    expect(_given(days, '1.01', 40), [
      '8.01',
      '18.01',
      '22.01',
      '1.02',
      '5.02',
    ]);
  });

  test('през N месеца връща числото, щом месецът го има', () {
    final monthly = EveryNMonths(every: 1, anchorDate: day('31.01'));
    expect(_given(monthly, '1.01', 125), ['31.01', '28.02', '31.03', '30.04']);
    final yearly = EveryNMonths(every: 12, anchorDate: day('29.02.2028'));
    expect(_given(yearly, '1.01', 1200), [
      '29.02.2028',
      '28.02.2029',
      '28.02.2030',
    ]);
  });

  test('поредният номер на деня е колкото дадените преди него', () {
    for (final days in <Days>[
      const EveryDay(),
      OnWeekdays(weekdays: {Weekday.tuesday, Weekday.sunday}),
      EveryNDays(every: 4, anchorDate: day('9.01')),
      EveryNWeeks(
        every: 3,
        weekdays: {Weekday.monday, Weekday.thursday},
        anchorDate: day('6.01'),
      ),
      EveryNMonths(every: 2, anchorDate: day('31.01')),
    ]) {
      for (final from in ['1.01', '12.01']) {
        final start = dayNumber(day(from));
        var given = 0;
        for (var one = start; one < start + 400; one++) {
          expect(givenBefore(days, start, one), given, reason: '$days');
          if (givesDay(days, one)) given++;
        }
      }
    }
  });

  test('редуването на доза се брои по дните на правилото от първия ден', () {
    final rules = rulesFor(
      ClockRule(
        days: OnWeekdays(weekdays: {Weekday.monday, Weekday.thursday}),
        slots: [
          slot('9:00', byDay: [1, 2, 3]),
        ],
      ),
      start: '4.01',
    );
    expect(times(rules, '1.01 0:00', '19.01 0:00', doses: true), [
      '4.01 9:00 x1',
      '7.01 9:00 x2',
      '11.01 9:00 x3',
      '14.01 9:00 x1',
      '18.01 9:00 x2',
    ]);
  });

  test('място само в част от дните', () {
    final rules = rulesFor(
      ClockRule(
        days: const EveryDay(),
        slots: [
          slot('9:00'),
          slot('21:00', id: 'място-2', weekdays: {Weekday.wednesday}),
        ],
      ),
    );
    expect(times(rules, '5.01 0:00', '8.01 0:00'), [
      '5.01 9:00',
      '6.01 9:00',
      '6.01 21:00',
      '7.01 9:00',
    ]);
  });

  test('изброени дати, всяка със своето място', () {
    final rules = rulesFor(
      DatesRule(
        slots: [
          DatedSlot(
            slot: TimedSlot(id: const SlotId('място-1'), time: hour('9:00')),
            dates: [day('7.01'), day('5.01')],
          ),
          DatedSlot(
            slot: TimedSlot(id: const SlotId('място-2'), time: hour('8:00')),
            dates: [day('7.01')],
          ),
        ],
      ),
    );
    final found = rules.intakes(at('1.01 0:00'), at('1.02 0:00'));
    expect(shown(found), ['5.01 9:00', '7.01 8:00', '7.01 9:00']);
    expect(found.intakes[1].key, dated('7.01', id: 'място-2'));
    expect(found.intakes[1].dose, isNull);
    expect(found.intakes.last.nextIntakeAt, isNull);
    expect(found.notComputed, isEmpty);
  });

  test('два приема в един час: и с „преди лягане“ от вечерта преди това', () {
    final hours = hoursSet(fourHours('8:00', '13:00', '20:00', '0:30'));
    ClockRule rule(Days days) =>
        atTimes(['преди лягане', '0:30', '13:00', 'обед'], days: days);
    expect(sameTimeSlots(rule(const EveryDay()), hours), [(0, 1), (2, 3)]);
    // Петък вечер и събота са съседни, а понеделник и петък не са.
    expect(
      sameTimeSlots(
        rule(OnWeekdays(weekdays: {Weekday.friday, Weekday.saturday})),
        hours,
      ),
      [(0, 1), (2, 3)],
    );
    expect(
      sameTimeSlots(
        rule(OnWeekdays(weekdays: {Weekday.monday, Weekday.friday})),
        hours,
      ),
      [(2, 3)],
    );
    expect(sameTimeSlots(since(8), hours), isEmpty);
  });

  test('най-краткото време между две начала', () {
    final hours = hoursSet(
      fourHours('8:00', '13:00', '20:00', '22:00'),
      restDay: fourHours('6:30', '13:00', '20:00', '22:00'),
    );
    expect(
      minutesBetweenStarts(single(atTimes(['сутрин'])), hours),
      24 * 60 - 90,
    );
    expect(
      minutesBetweenStarts(
        Timetable(
          startDate: day('1.01'),
          phases: [
            IntakePhase(end: DaysEnd(days: 3), rule: atTimes(['20:00'])),
            IntakePhase(end: const NoEnd(), rule: atTimes(['7:00'])),
          ],
        ),
        hours,
      ),
      11 * 60,
    );
    expect(
      minutesBetweenStarts(
        single(atTimes(['9:00']), end: CountEnd(count: 1)),
        hours,
      ),
      isNull,
    );
  });

  test('два липсващи часа, които идват в една минута, са един прием '
      '(BR2.2)', () {
    final rules = rulesOf([
      version(single(atTimes(['3:10', '3:40']))),
    ]);
    expect(times(rules, '28.03 0:00', '30.03 0:00'), [
      '28.03 4:00',
      '29.03 3:10',
      '29.03 3:40',
    ]);
  });

  test('новите часове местят само приемите в дните на правилото', () {
    final before = hoursSet(fourHours('8:00', '13:00', '20:00', '22:00'));
    final after = hoursSet(
      fourHours('8:00', '13:00', '20:00', '22:00'),
      restDay: fourHours('10:00', '13:00', '20:00', '22:00'),
    );
    bool moved(TimeRule rule) =>
        areTimesMoved(rule, before: before, after: after);
    expect(moved(atTimes(['сутрин'])), isTrue);
    expect(moved(atTimes(['вечер'])), isFalse);
    expect(moved(atTimes(['8:00'])), isFalse);
    expect(
      moved(atTimes(['сутрин'], days: OnWeekdays(weekdays: {Weekday.monday}))),
      isFalse,
    );
    expect(moved(since(8)), isFalse);
  });
}
