import '../local_time.dart';
import '../model/keys.dart';
import '../model/timetable.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';
import '../time/zone_clock.dart';

/// Интервалът, чиито часове се повтарят, или null, когато се брои изминало
/// време (BR3.1 до BR3.3). По него се избира `FixedHoursRule` или
/// `ElapsedHoursRule`.
FixedInterval? fixedIntervalOf(int everyMinutes) {
  for (final one in FixedInterval.values) {
    if (one.hours * 60 == everyMinutes) return one;
  }
  return null;
}

/// Дали часовете са повече от един на ден (BR3.1).
bool isDaily(FixedInterval interval) => interval.hours < 24;

/// Часовете на местата, от първия нататък. При 24, 48 и 72 часа е само първият
/// (BR3.1, BR3.2).
List<LocalTime> timesOf(FixedInterval interval, LocalTime firstTime) {
  final first = minutesOf(firstTime);
  return [
    for (var hours = 0; hours < 24; hours += interval.hours)
      if ((first + hours * 60) % (24 * 60) case final minutes)
        LocalTime(minutes ~/ 60, minutes % 60),
  ];
}

/// Дали от [earlier] до [later] има по-малко от интервала (BR3.5).
///
/// Когато часовете се повтарят, разликата е по часовника [clock] на новата
/// версия, а иначе е изминалото време. Хвърля `ZoneGap.zoneRangeMissing`,
/// когато по часовника се мери момент извън таблицата.
bool isCloserThanInterval(
  int everyMinutes, {
  required ZoneClock clock,
  required Moment earlier,
  required Moment later,
}) {
  final between = fixedIntervalOf(everyMinutes) == null
      ? later.ms - earlier.ms
      : clock.wallAt(later) - clock.wallAt(earlier);
  return between < everyMinutes * minuteMs;
}
