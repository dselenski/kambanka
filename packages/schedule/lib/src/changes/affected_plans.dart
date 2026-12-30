import 'dart:math';

import '../local_time.dart';
import '../model/keys.dart';
import '../model/records.dart';
import '../model/slots.dart';
import '../model/timetable.dart';
import '../model/value.dart';
import '../rules/days.dart';
import '../rules/every_hours.dart';
import '../rules/schedule_rules.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';
import '../time/zone_clock.dart';

/// Докъде се търси първият ден на място, което се пада рядко: 10 години.
const _searchDays = 3653;

/// Колко еднакви дни с прием стигат: при „всеки ден“ са две години, с всяка
/// смяна на часовника в тях.
const _sameDays = 731;

/// Поредиците по ред и отделните планове, с правила, които знаят версиите им.
typedef EditedGroups = ({List<List<PlanVersion>> groups, ScheduleRules rules});

/// Плановете, чиито приеми се местят: друг час, дни, вид, интервал или местен
/// час, а в поредица и друго време от началото ѝ до тях.
///
/// Гледат се приемите от началото на новата версия до по-ранния от двата края.
/// Смяна само на доза, хранене или свой край не мести прием, нито друг първи
/// ден на същата редица дати, а краят на друго лекарство в поредицата мести
/// следващите след него. [hoursOf] дава часовете на човека.
List<PlanId> affectedBy({
  required EditedGroups before,
  required EditedGroups after,
  required ZoneClock Function(ZoneId zone) clockOf,
  required HoursSet Function(PlanId plan) hoursOf,
  required Moment now,
}) {
  final old = {
    for (final group in before.groups)
      for (final (index, one) in group.indexed) one.plan: (group, index),
  };
  return [
    for (final group in after.groups)
      for (final (index, one) in group.indexed)
        if (old[one.plan] case (final oldGroup, final oldIndex))
          if (_isMoved(
            _Course(
              before.rules,
              oldGroup,
              oldIndex,
              clock: clockOf(oldGroup.first.zone),
              hours: hoursOf(one.plan),
              start: one.effectiveFrom,
              now: now,
            ),
            _Course(
              after.rules,
              group,
              index,
              clock: clockOf(group.first.zone),
              hours: hoursOf(one.plan),
              start: one.effectiveFrom,
              now: now,
            ),
          ))
            one.plan,
  ];
}

bool _isMoved(_Course old, _Course fresh) {
  final first = max(old.today, fresh.today);
  final limit = first + _searchDays;
  final end = switch ((old.lastDay, fresh.lastDay)) {
    (final a?, final b?) => min(a, b),
    (final a, final b) => a ?? b,
  };
  if (end != null && end < first) return false;
  if (!old.isByClock || !fresh.isByClock) {
    return old.timingFrom(first) != fresh.timingFrom(first);
  }
  // Докато някое лекарство още не е започнало или не е свършило, часовете на
  // другите зависят от него: тези дни се сравняват един по един.
  final settled = [...old.turns, ...fresh.turns, ?end].fold(first - 1, max);
  // Друг час с друго изчакване или в друга зона може да дава същия прием, но не
  // и когато часовникът се мести: тогава се сравняват всички дни.
  final isEveryDay =
      old.group.first.zone != fresh.group.first.zone ||
      old._waitOn(settled + 1) != fresh._waitOn(settled + 1);
  final until = end ?? (isEveryDay ? limit : min(settled, limit));
  var same = 0;
  for (var day = first; day <= until && same < _sameDays; day++) {
    if (day == first && old.isStopped) continue;
    final (was, now) = day == first
        ? (old.leftOn(day), fresh.leftOn(day))
        : (old.momentsOn(day), fresh.momentsOn(day));
    if (was.length != now.length || !was.containsAll(now)) return true;
    if (end == null && day > settled && was.isNotEmpty) same++;
  }
  return end == null &&
      !isEveryDay &&
      old.timingFrom(settled + 1) != fresh.timingFrom(settled + 1);
}

/// Приемите на едно лекарство: по графика на първото в [group] и времето до
/// него, ако всеки прием е в часа си.
final class _Course {
  _Course(
    this.rules,
    this.group,
    this.index, {
    required this.clock,
    required this.hours,
    required this.start,
    required this.now,
  });

  final ScheduleRules rules;
  final List<PlanVersion> group;
  final int index;
  final ZoneClock clock;
  final HoursSet hours;
  final Moment start;
  final Moment now;

  late final int today = clock.nearDayAt(start);
  late final Timetable? _lead = group.first.timetable;
  late final List<int?> _ends = [
    for (final one in group)
      // Повторението няма последен ден.
      if (one.timetable?.repeats ?? true)
        null
      else if (rules.lastDay(one, dateOfDay(today + _searchDays))
          case final last?)
        dayNumber(last)
      else
        null,
  ];

  int? get lastDay => _ends[index];

  /// Дните, след които някое лекарство е свършило или е започнало.
  Iterable<int> get turns => [
    for (final one in _ends) ?one,
    for (final one in group)
      if (one.timetable case final timetable?)
        min(dayNumber(timetable.startDate), today + _searchDays),
  ];

  late final bool isByClock =
      _lead != null &&
      _rulesOf(_lead).every((one) => one is ClockRule || one is FixedHoursRule);

  /// Времето в минути от началото на поредицата в [day], или празно, когато
  /// лекарството не участва тогава.
  int? _waitOn(int day) {
    final date = dateOfDay(day);
    bool takesPart(PlanVersion one) => rules.phaseOn(one, date) is IntakePhase;

    if (!takesPart(group[index])) return null;
    var isFirst = true;
    var minutes = 0;
    for (final one in group.take(index + 1)) {
      if (!takesPart(one)) continue;
      // Първото, което участва, е в часа на поредицата (BR5.9).
      if (!isFirst) minutes += _waitOf(one);
      isFirst = false;
    }
    return minutes;
  }

  static int _waitOf(PlanVersion one) => [
    for (final rule in _rulesOf(one.timetable))
      if (rule is AfterPreviousRule) rule.waitMinutes,
  ].fold(0, max);

  bool get isStopped => group[index].status == PlanStatus.stopped;

  /// Приемите, които наистина остават от началото до края на [day]. „Преди
  /// лягане“ след полунощ е от предния ден.
  Set<int> leftOn(int day) => {
    for (final date in [dateOfDay(day - 1), dateOfDay(day)])
      for (final one in rules.plannedOn(group[index].plan, date))
        if (one.ms >= start.ms) one.ms,
  };

  /// Приемите в [day] след деня на промяната, ако всеки е в часа си.
  Set<int> momentsOn(int day) {
    final Timetable(:startDate, :phases) = _lead!;
    if (day < dayNumber(startDate)) return const {};
    final wait = _waitOn(day);
    if (wait == null) return const {};
    // Дните и часът на поредицата остават и след курса на първото (BR5.9).
    final phase =
        rules.phaseOn(group.first, dateOfDay(day)) ??
        phases.whereType<IntakePhase>().last;
    if (phase is! IntakePhase) return const {};
    final (:days, :places) = _clockOf(phase.rule, clock)!;
    if (!givesDay(days, day)) return const {};
    return {
      for (final (:at, :weekdays) in places)
        if (weekdays?.contains(weekdayOf(day)) ?? true)
          if (wallTimeOf(at, hours, day) case (day: final wall, :final time))
            // Изчакването е изминало време и когато часовникът се мести (BR5.1).
            clock.nearMomentOn(wall, time).moment.ms + wait * minuteMs,
    };
  }

  /// Описанието на приемите от [day] нататък, когато никое друго лекарство вече
  /// не започва и не свършва.
  _Timing timingFrom(int day) {
    final lead = _lead;
    final phases = lead?.phases ?? const <Phase>[];
    final reach = _Reach(clock, hours, start, day);
    return _Timing([
      clock.offsetAt(now),
      for (final rule in _rulesOf(lead)) ..._partsOf(rule, reach),
      if (lead != null && (phases.length > 1 || lead.repeats)) ...[
        lead.startDate,
        for (final phase in phases)
          if (phase is RestPhase) phase.end,
      ],
      if (group.length > 1) _waitOn(day) ?? 0 else 0,
    ]);
  }
}

List<TimeRule> _rulesOf(Timetable? timetable) => [
  for (final phase in timetable?.phases ?? const <Phase>[])
    if (phase is IntakePhase) phase.rule,
];

/// Кога звъни правилото: без дозите, местата и подробностите.
List<Object?> _partsOf(TimeRule rule, _Reach reach) => switch (rule) {
  ClockRule() ||
  FixedHoursRule() => _clockParts(_clockOf(rule, reach.clock)!, reach),
  ElapsedHoursRule(:final everyMinutes, :final countFrom) => [
    everyMinutes,
    countFrom,
  ],
  SinceLastRule(:final everyMinutes, :final countFrom) => [
    'sinceLast',
    everyMinutes,
    countFrom,
  ],
  AfterPreviousRule() => const ['afterPrevious'],
  EventRule(
    :final event,
    :final offsetMinutes,
    :final windowStart,
    :final windowEnd,
  ) =>
    [event, offsetMinutes, windowStart, windowEnd],
  AsNeededRule() => const ['asNeeded'],
  DatesRule(:final slots) => [
    {
      for (final one in slots)
        _Timing([
          ExactTime(time: one.slot.time),
          {...one.dates},
        ]),
    },
  ],
};

typedef _Place = ({SlotTime at, Set<Weekday>? weekdays});
typedef _Clock = ({Days days, List<_Place> places});

/// Дните и местата на правило по часовник: „през 12 часа“ е всеки ден с двата си
/// часа. Празно при друго правило.
_Clock? _clockOf(TimeRule rule, ZoneClock clock) => switch (rule) {
  ClockRule(:final days, :final slots) => (
    days: days,
    places: [for (final one in slots) (at: one.at, weekdays: one.weekdays)],
  ),
  FixedHoursRule(
    :final interval,
    :final firstTime,
    :final countFrom,
    :final slots,
  ) =>
    (
      days: isDaily(interval)
          ? const EveryDay()
          : EveryNDays(
              every: interval.hours ~/ 24,
              anchorDate: dateOfDay(clock.nearDayOf(countFrom, firstTime)),
            ),
      places: [
        for (final one in slots)
          (at: ExactTime(time: one.time), weekdays: null),
      ],
    ),
  _ => null,
};

/// Какво дават местата, а не как са записани: за всеки ден от седмицата първата
/// дата и часът тогава. „Всеки ден в 9:00“ е едно и също с 9:00 в делник и 9:00
/// в почивен ден.
List<Object?> _clockParts(_Clock clock, _Reach reach) => [
  // Дните от седмицата вече казват кога е, освен при по-редките дни.
  if (!_isWeekly(clock.days)) _seriesOf(clock.days),
  {
    for (final (:at, :weekdays) in clock.places)
      for (final weekday in weekdays ?? {...Weekday.values})
        if (reach.firstDay(clock.days, at, weekday) case final day?)
          if (wallTimeOf(at, reach.hours, day) case (
            day: final wallDay,
            :final time,
          ))
            _Timing([day, wallDay, time]),
  },
];

/// Дали седмиците са еднакви.
bool _isWeekly(Days days) => switch (days) {
  EveryDay() || OnWeekdays() => true,
  EveryNDays(:final every) => every == 1 || every == 7,
  EveryNWeeks(:final every) => every == 1,
  EveryNMonths() => false,
};

/// Редицата дати без началото ѝ: еднаква е за два първи дни, които дават едни
/// и същи дати, и за два вида със същите дати.
_Timing _seriesOf(Days days) {
  _Timing every(int period, Iterable<int> given) => _Timing([
    'days',
    period,
    {for (final day in given) day % period},
  ]);
  _Timing weeks(int count, Set<Weekday> weekdays, int monday) =>
      count == 1 && weekdays.length == Weekday.values.length
      ? every(1, const [0])
      : every(7 * count, [for (final one in weekdays) monday + one.index]);

  switch (days) {
    case EveryDay():
      return every(1, const [0]);
    case OnWeekdays(:final weekdays):
      return weeks(1, weekdays, _mondayOf(0));
    case EveryNDays(every: final count, :final anchorDate):
      return every(count, [dayNumber(anchorDate)]);
    case EveryNWeeks(every: final count, :final weekdays, :final anchorDate):
      return weeks(count, weekdays, _mondayOf(dayNumber(anchorDate)));
    case EveryNMonths(every: final count, :final anchorDate):
      final LocalDate(:year, :month, day: number) = anchorDate;
      return _Timing(['months', count, (year * 12 + month) % count, number]);
  }
}

int _mondayOf(int day) => day - weekdayOf(day).index;

/// Откъде нататък се сравняват приемите.
final class _Reach {
  _Reach(this.clock, this.hours, this.start, this._from);

  final ZoneClock clock;
  final HoursSet hours;
  final Moment start;
  final int _from;
  late final int _today = clock.nearDayAt(start);

  /// Първият такъв ден от седмицата, в който се дава и часът [at] не е минал в
  /// [start]; празно, когато няма такъв.
  int? firstDay(Days days, SlotTime at, Weekday weekday) {
    final from = switch (days) {
      EveryDay() || OnWeekdays() => _from,
      EveryNDays(:final anchorDate) ||
      EveryNWeeks(:final anchorDate) ||
      EveryNMonths(:final anchorDate) => max(dayNumber(anchorDate), _from),
    };
    for (var day = from; day <= from + _searchDays; day++) {
      if (weekdayOf(day) == weekday &&
          givesDay(days, day) &&
          !isPast(at, day)) {
        return day;
      }
    }
    return null;
  }

  /// „Преди лягане“ след полунощ още е към своя ден (BR2.3).
  bool isPast(SlotTime at, int day) {
    if (day > _today) return false;
    final wall = wallTimeOf(at, hours, day);
    return wall.day == day &&
        clock.nearMomentOn(day, wall.time).moment.ms < start.ms;
  }
}

final class _Timing extends Value {
  const _Timing(this.parts);

  final List<Object?> parts;

  @override
  List<Object?> get props => [parts];
}
