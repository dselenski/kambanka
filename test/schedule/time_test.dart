// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/time/dates.dart';
import 'package:schedule/src/time/day_parts.dart' as parts;
import 'package:schedule/src/time/zone_clock.dart';
import 'package:schedule/src/time/zone_gap.dart';

import '../acceptance/schedule/support/drafts.dart';
import '../acceptance/schedule/support/zones.dart';

const _hour = 60 * 60 * 1000;

ZoneClock _clock(String zone) => ZoneClock.of(const TestZones(), ZoneId(zone));

/// Само посочените граници: таблица, направена на ръка.
final class _HandMade implements ZoneSource {
  const _HandMade();

  @override
  ZoneChanges? changesFor(ZoneId zone) => ZoneChanges(
    zone: zone,
    offsets: const [
      ZoneOffset(from: Moment(0), seconds: 0),
      ZoneOffset(from: Moment(100 * _hour), seconds: 3600),
    ],
    coversFrom: const Moment(0),
    coversUntil: const Moment(200 * _hour),
  );
}

void main() {
  test('датата и часът са по зоната, а не по UTC', () {
    final late = at('5.01 1:00');
    expect(_clock(sofia).offsetAt(late), 2 * 3600);
    expect(_clock(sofia).dateAt(late), day('5.01'));
    expect(_clock(newYork).dateAt(late), day('4.01'));
    expect(_clock(tokyo).momentAt(day('5.01'), hour('8:00')), at('5.01 1:00'));
    expect(_clock(sofia).startOf(day('5.01')), at('5.01 0:00'));
  });

  test('липсващ час е първата минута след смяната, а повторен е първият', () {
    for (final MapEntry(key: zone, value: node) in expectedMoments.entries) {
      for (final change in ['gap', 'overlap']) {
        final one = (node! as Map<String, Object?>)[change];
        if (one == null) continue;
        final expected = one as Map<String, Object?>;
        final moments = expected['moments']! as Map<String, Object?>;
        final date = LocalDate.parse(expected['day']! as String);
        expect(
          [_clock(zone).momentAt(date, hour(expected['time']! as String)).ms],
          moments['weekday'],
          reason: '$zone, $change',
        );
      }
    }
  });

  test('около смяната денят е с 23 или 25 часа', () {
    final clock = _clock(sofia);
    int length(String date) =>
        clock.startOf(day(date).addDays(1)).ms - clock.startOf(day(date)).ms;
    expect(length('27.03'), 24 * _hour);
    expect(length('28.03'), 23 * _hour);
    expect(length('31.10'), 25 * _hour);
    expect(clock.momentAt(day('28.03'), hour('3:30')), at('28.03 4:00'));
    expect(
      clock.momentAt(day('31.10'), hour('3:30')).ms,
      at('31.10 2:30').ms + _hour,
    );
  });

  test('извън таблицата не се гадае', () {
    final clock = ZoneClock.of(const _HandMade(), const ZoneId('hand/made'));
    expect(clock.offsetAt(const Moment(0)), 0);
    expect(clock.offsetAt(const Moment(200 * _hour)), 3600);
    for (final outside in <void Function()>[
      () => clock.offsetAt(const Moment(-1)),
      () => clock.dateAt(const Moment(200 * _hour + 1)),
      () => clock.startOf(LocalDate(1969, 12, 31)),
      () => clock.startOf(LocalDate(1970, 1, 12)),
      () => clock.nextTime(hour('10:00'), from: const Moment(199 * _hour)),
    ]) {
      expect(outside, throwsA(ZoneGap.zoneRangeMissing));
    }
  });

  test('непозната зона се назовава', () {
    expect(
      () => ZoneClock.of(const TestZones.without({sofia}), const ZoneId(sofia)),
      throwsA(ZoneGap.unknownZone),
    );
  });

  test('следващото настъпване на час е и самият момент', () {
    final clock = _clock(sofia);
    final nine = at('5.01 9:00');
    expect(clock.nextTime(hour('9:00'), from: nine), nine);
    expect(
      clock.nextTime(hour('9:00'), from: Moment(nine.ms + 1)),
      at('6.01 9:00'),
    );
    expect(clock.nextTime(hour('0:00'), from: nine), at('6.01 0:00'));
    // Часът се повтаря: второто му идване не е ново настъпване.
    final second = Moment(at('31.10 2:30').ms + 2 * _hour);
    expect(clock.nextTime(hour('3:30'), from: second), at('1.11 3:30'));
  });

  test('месецът без тази дата ползва последния си ден', () {
    expect(addMonths(day('31.01'), 1), day('28.02'));
    expect(addMonths(day('31.01'), 2), day('31.03'));
    expect(addMonths(day('15.11'), 3), day('15.02.2028'));
    expect(addMonths(day('29.02.2028'), 120), day('28.02.2038'));
    expect(addMonths(day('29.02.2028'), 0), day('29.02.2028'));
  });

  test('денят като число и денят от седмицата', () {
    expect(dayNumber(LocalDate(1970, 1, 1)), 0);
    expect(dateOfDay(dayNumber(day('29.02.2028'))), day('29.02.2028'));
    expect(dayNumber(LocalDate(1969, 12, 31)), -1);
    expect(weekdayOf(dayNumber(day('5.01'))), Weekday.tuesday);
    expect(weekdayOf(-1), Weekday.wednesday);
  });

  test('нов човек започва с 8, 13, 20 и 22 часа, а почивни са събота и '
      'неделя', () {
    expect(parts.startHours, startHours);
  });

  test('„преди лягане“ след полунощ е в нощта след деня на плана', () {
    final hours = hoursSet(
      fourHours('8:00', '13:00', '20:00', '23:00'),
      restDay: fourHours('10:00', '13:00', '20:00', '0:30'),
    );
    const bedtime = PartOfDay(part: DayPart.bedtime);
    (int, LocalTime) on(String date, SlotTime slot) {
      final found = parts.wallTimeOf(slot, hours, dayNumber(day(date)));
      return (found.day - dayNumber(day(date)), found.time);
    }

    // Петък е по делничните часове, а събота по почивните.
    expect(on('8.01', bedtime), (0, hour('23:00')));
    expect(on('9.01', bedtime), (1, hour('0:30')));
    expect(on('9.01', slotTime('сутрин')), (0, hour('10:00')));
    expect(on('8.01', slotTime('сутрин')), (0, hour('8:00')));
    expect(on('9.01', slotTime('0:30')), (0, hour('0:30')));
  });
}
