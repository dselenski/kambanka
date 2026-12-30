import '../model/records.dart';
import '../model/timetable.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';
import 'days.dart';

/// Часовете на едно правило само по часовника: без момент и без таблица за
/// зоната, затова тук `ZoneGap` няма. „Преди лягане“ след полунощ е по BR2.3.

/// Понеделник: от него се вземат седем дни, по един за всеки ден от седмицата.
const _monday = 4;

/// Границата за търсене на две поредни начала: 10 години.
const _searchDays = 3653;

/// Двойките места, които се падат на една дата в един час, с номерата им в
/// `slots`, от 0 (BR7.3).
///
/// Гледат се местата, които правилото може да даде в един ден или в два
/// съседни, в делник и в почивен ден. Всяка двойка е веднъж, с по-малкия номер
/// отпред. Празно е, когато съвпадение няма, и при правило без часове.
List<(int, int)> sameTimeSlots(TimeRule rule, HoursSet hours) => switch (rule) {
  ClockRule() => _sameClockSlots(rule, hours),
  FixedHoursRule(:final slots) => _pairs(
    slots.length,
    (a, b) => slots[a].time == slots[b].time,
  ),
  DatesRule(:final slots) => _pairs(
    slots.length,
    (a, b) =>
        slots[a].slot.time == slots[b].slot.time &&
        slots[a].dates.any(slots[b].dates.contains),
  ),
  _ => const [],
};

List<(int, int)> _pairs(int count, bool Function(int a, int b) isSame) => [
  for (var a = 0; a < count; a++)
    for (var b = a + 1; b < count; b++)
      if (isSame(a, b)) (a, b),
];

/// Местата, които правилото дава в деня: номерът и минутата от [_monday].
Iterable<(int, int)> _onDay(ClockRule rule, HoursSet hours, int day) sync* {
  final weekday = weekdayOf(day);
  for (final (index, one) in rule.slots.indexed) {
    if (one.weekdays?.contains(weekday) ?? true) {
      final wall = wallTimeOf(one.at, hours, day);
      yield (index, wall.day * 24 * 60 + minutesOf(wall.time));
    }
  }
}

List<(int, int)> _sameClockSlots(ClockRule rule, HoursSet hours) {
  final found = <(int, int)>{};
  for (final weekday in weekdaysOf(rule.days)) {
    final day = _monday + weekday.index;
    final slots = {
      // Минутата, после местата в нея: през ден със сто места има 5000 двойки.
      for (final (_, minute) in _onDay(rule, hours, day)) minute: <int>[],
    };
    for (final (index, minute) in _onDay(rule, hours, day)) {
      final others = slots[minute]!;
      found.addAll([for (final other in others) (other, index)]);
      others.add(index);
    }
    if (!givesNeighbours(rule.days, weekday)) continue;
    for (final (index, minute) in _onDay(rule, hours, day + 1)) {
      for (final other in slots[minute] ?? const <int>[]) {
        if (other != index) {
          found.add(other < index ? (other, index) : (index, other));
        }
      }
    }
  }
  return found.toList()..sort((a, b) {
    final first = a.$1.compareTo(b.$1);
    return first == 0 ? a.$2.compareTo(b.$2) : first;
  });
}

/// Най-краткото време в минути между две поредни начала на поредица, по
/// графика на лекарството с позиция 1 (BR7.4).
///
/// Гледа се и смяната на часа между делник и почивен ден и между две фази.
/// Часът, който К6 вади, още не е изваден. Празно е, когато второ начало няма.
/// Всяка фаза с прием трябва да е по часовник с едно място; това се проверява
/// преди извикването (`sequenceFirstNotClock`).
int? minutesBetweenStarts(Timetable first, HoursSet hours) {
  final limit = firstDayOf(first) + _searchDays;
  int? previous;
  int? shortest;
  for (final (day, rule) in _ruleDays(first, limit)) {
    if (!givesDay(rule.days, day)) continue;
    for (final (_, minute) in _onDay(rule, hours, day)) {
      if (previous != null) {
        final between = minute - previous;
        if (shortest == null || between < shortest) shortest = between;
      }
      previous = minute;
    }
  }
  return shortest;
}

/// Дните на графика до [limit] с правилото за всеки. Приемите са по един на
/// ден, затова край по брой се брои по дадените дни.
Iterable<(int, ClockRule)> _ruleDays(Timetable timetable, int limit) sync* {
  var day = dayNumber(timetable.startDate);
  do {
    final before = day;
    for (final phase in timetable.phases) {
      final (end, count) = switch (phase) {
        IntakePhase(end: CountEnd(:final count)) => (limit, count),
        IntakePhase(end: final DayEnd end) ||
        RestPhase(:final end) => (_lastDay(end, day), null),
        IntakePhase() => (limit, null),
      };
      if (phase case IntakePhase(:final ClockRule rule)) {
        var given = 0;
        for (; day <= end && day <= limit && given != count; day++) {
          if (givesDay(rule.days, day)) given++;
          yield (day, rule);
        }
      } else if (end >= day) {
        day = end + 1;
      }
    }
    if (day == before) return;
  } while (timetable.repeats && day <= limit);
}

int _lastDay(DayEnd end, int start) => switch (end) {
  DaysEnd(:final lastDate?) || DateEnd(:final lastDate) => dayNumber(lastDate),
  DaysEnd(:final days) => start + days - 1,
};

/// Дали новите часове за частите от деня местят някой прием по правилото
/// (BR6.12). Гледат се само дните, които то дава. Без място по част от деня
/// отговорът е „не“.
bool areTimesMoved(
  TimeRule rule, {
  required HoursSet before,
  required HoursSet after,
}) {
  if (rule is! ClockRule) return false;
  return weekdaysOf(rule.days).any((weekday) {
    final day = _monday + weekday.index;
    final old = _onDay(rule, before, day).toList();
    return _onDay(rule, after, day).indexed.any((one) => one.$2 != old[one.$1]);
  });
}
