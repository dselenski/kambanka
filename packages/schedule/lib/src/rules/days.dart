import 'dart:math';

import '../model/slots.dart';
import '../model/timetable.dart';
import '../time/dates.dart';

/// Първият ден на графика: `startDate` или по-късен `anchorDate`. От него се
/// мери докъде се търси (NFR7.11).
int firstDayOf(Timetable timetable) => [
  dayNumber(timetable.startDate),
  for (final phase in timetable.phases)
    if (phase case IntakePhase(rule: ClockRule(:final days)))
      if (days
          case EveryNDays(:final anchorDate) ||
              EveryNWeeks(:final anchorDate) ||
              EveryNMonths(:final anchorDate))
        dayNumber(anchorDate),
].reduce(max);

/// Дали правилото дава този ден (BR4.4, BR4.5). Преди `anchorDate` ден няма.
bool givesDay(Days days, int day) {
  switch (days) {
    case EveryDay():
      return true;
    case OnWeekdays(:final weekdays):
      return weekdays.contains(weekdayOf(day));
    case EveryNDays(:final every, :final anchorDate):
      final since = day - dayNumber(anchorDate);
      return since >= 0 && since % every == 0;
    case EveryNWeeks(:final every, :final weekdays, :final anchorDate):
      final anchor = dayNumber(anchorDate);
      return day >= anchor &&
          weekdays.contains(weekdayOf(day)) &&
          (day - _mondayOf(anchor)) ~/ 7 % every == 0;
    case final EveryNMonths months:
      final index = _monthsBefore(months, day);
      return _monthlyDay(months, index) == day;
  }
}

/// Колко дни дава правилото от [from] до преди [day]. По този номер се редува
/// дозата (BR4.4).
int givenBefore(Days days, int from, int day) {
  if (day <= from) return 0;
  int each(int first, int step) => _stepsBefore(first, step, from, day);
  switch (days) {
    case EveryDay():
      return day - from;
    case OnWeekdays(:final weekdays):
      return weekdays.fold(0, (sum, one) {
        final first = from + (one.index - weekdayOf(from).index) % 7;
        return sum + each(first, 7);
      });
    case EveryNDays(:final every, :final anchorDate):
      return each(dayNumber(anchorDate), every);
    case EveryNWeeks(:final every, :final weekdays, :final anchorDate):
      final anchor = dayNumber(anchorDate);
      final monday = _mondayOf(anchor);
      return weekdays.fold(0, (sum, one) {
        final first = monday + one.index;
        return sum +
            each(first < anchor ? first + 7 * every : first, 7 * every);
      });
    case final EveryNMonths months:
      return _monthsBefore(months, day) - _monthsBefore(months, from);
  }
}

/// Дните от седмицата, които правилото може да даде някога.
Set<Weekday> weekdaysOf(Days days) => switch (days) {
  OnWeekdays(:final weekdays) || EveryNWeeks(:final weekdays) => weekdays,
  EveryNDays(:final every, :final anchorDate) when every % 7 == 0 => {
    weekdayOf(dayNumber(anchorDate)),
  },
  _ => Weekday.values.toSet(),
};

/// Дали правилото може да даде [weekday] и деня веднага след него.
bool givesNeighbours(Days days, Weekday weekday) {
  final next = Weekday.values[(weekday.index + 1) % 7];
  return switch (days) {
    EveryDay() => true,
    EveryNDays(:final every) => every == 1,
    EveryNMonths() => false,
    OnWeekdays(:final weekdays) =>
      weekdays.contains(weekday) && weekdays.contains(next),
    // След неделя идва друга седмица.
    EveryNWeeks(:final every, :final weekdays) =>
      weekdays.contains(weekday) &&
          weekdays.contains(next) &&
          (every == 1 || weekday != Weekday.sunday),
  };
}

int _mondayOf(int day) => day - weekdayOf(day).index;

/// Колко от числата [first], [first] + [step] и нататък са в [from, to).
int _stepsBefore(int first, int step, int from, int to) {
  int before(int limit) => limit <= first ? 0 : (limit - first - 1) ~/ step + 1;
  return max(0, before(to) - before(from));
}

int _monthlyDay(EveryNMonths days, int index) =>
    dayNumber(addMonths(days.anchorDate, index * days.every));

/// Колко от месечните дни са преди [day].
int _monthsBefore(EveryNMonths days, int day) {
  final EveryNMonths(:every, anchorDate: anchor) = days;
  if (day <= dayNumber(anchor)) return 0;
  final date = dateOfDay(day);
  final months = (date.year - anchor.year) * 12 + date.month - anchor.month;
  final index = months ~/ every;
  return _monthlyDay(days, index) < day ? index + 1 : index;
}
