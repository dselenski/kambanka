import 'dart:math';

import 'package:schedule/schedule.dart';

import 'wall_clock.dart';

/// Един прием по план според обхождането.
final class Walked {
  const Walked({
    required this.key,
    required this.at,
    required this.decisive,
    required this.date,
    required this.time,
    required this.isMoved,
    required this.version,
    required this.dose,
  });

  final DueKey key;
  final int at;

  /// По него се дели старо от ново: при „преди лягане“ след полунощ е
  /// последната минута от деня на приема (BR6.3).
  final int decisive;

  /// Денят по плана.
  final LocalDate date;

  /// Зададеният час; празен при изминало време.
  final LocalTime? time;

  /// Часът липсва този ден и приемът е след него (BR2.2).
  final bool isMoved;
  final PlanVersionId version;
  final Dose? dose;

  bool get isAfterMidnight => decisive != at;

  /// Старият час с новата доза (BR6.3).
  Walked withDoseOf(Walked fresh) => Walked(
    key: key,
    at: at,
    decisive: decisive,
    date: date,
    time: time,
    isMoved: isMoved,
    version: fresh.version,
    dose: fresh.dose,
  );
}

/// Какво намира обхождането за един план или поредица.
final class Walk {
  Walk({required this.given, required this.planned, required this.doubts});

  /// Приемите, които трябва да дойдат, по момент.
  final List<Walked> given;

  /// Всички по план, и отговорените, и онези в пауза.
  final List<Walked> planned;

  /// Защо планът не се сравнява: правилата не казват еднозначно какво следва
  /// или видът е извън обхвата на сравнението.
  final Set<String> doubts;
}

/// Записаните отговори по ключ.
final class Answers {
  Answers(Iterable<LastIntake> history)
    : _byKey = {for (final one in history) ?one.key: one};

  final Map<DueKey, LastIntake> _byKey;

  Iterable<DueKey> get keys => _byKey.keys;
  LastIntake? operator [](DueKey key) => _byKey[key];

  bool isClosed(DueKey key) => switch (_byKey[key]?.state) {
    Taken() || Skipped() || NoAnswer() => true,
    Waiting() || Snoozed() || null => false,
  };
  bool isSnoozed(DueKey key) => _byKey[key]?.state is Snoozed;
  bool isWaiting(DueKey key) => _byKey[key]?.state is Waiting;
  bool isOpen(DueKey key) => isSnoozed(key) || isWaiting(key);

  /// Звънял е преди промяната в [start]: промяна отпреди това вече е решила
  /// часа и дозата му.
  bool isWaitingAt(DueKey key, int start) =>
      isWaiting(key) && (_byKey[key]!.plannedAt?.ms ?? start) < start;

  /// Затворен или отложен е по [one]: оттам нататък промяна не го мести. Звънял
  /// ли е в друг час или по друга версия, тя е дошла преди отговора и важи
  /// (BR1.2: „по версията, по която е звъннал“).
  bool isSettled(Walked one) {
    if (!isClosed(one.key) && !isSnoozed(one.key)) return false;
    final LastIntake(:version, :plannedAt) = _byKey[one.key]!;
    return (version ?? one.version) == one.version &&
        (plannedAt?.ms ?? one.at) == one.at;
  }
}

/// Версиите без отменените, по начало и после по номер.
List<PlanVersion> liveVersions(Plan plan) {
  final cancelled = {for (final one in plan.versions) ...one.cancels};
  return _inOrder([
    for (final one in plan.versions)
      if (!cancelled.contains(one.id)) one,
  ], (one) => (one.effectiveFrom.ms, one.changeNumber));
}

/// Подредба, която пази реда на записване при равни.
List<T> _inOrder<T>(List<T> items, (int, int) Function(T) placeOf) {
  final sorted = [...items.indexed]
    ..sort((a, b) {
      final (first, second) = (placeOf(a.$2), placeOf(b.$2));
      for (final order in [
        first.$1.compareTo(second.$1),
        first.$2.compareTo(second.$2),
        a.$1.compareTo(b.$1),
      ]) {
        if (order != 0) return order;
      }
      return 0;
    });
  return [for (final (_, one) in sorted) one];
}

bool isHiddenAt(PlanSet set, PersonId person, int moment) => set.stops.any(
  (one) =>
      one.person == person &&
      one.stoppedFrom.ms <= moment &&
      (one.resumedFrom == null || moment < one.resumedFrom!.ms),
);

/// Спрян или на пауза е планът в този момент, или човекът е скрит.
bool isSilentAt(PlanSet set, Plan plan, List<PlanVersion> live, int moment) =>
    live
            .lastWhere(
              (one) => one.effectiveFrom.ms <= moment,
              orElse: () => live.first,
            )
            .status !=
        PlanStatus.active ||
    isHiddenAt(set, plan.head.person, moment);

/// Дните на правилото (BR4.4, BR4.5).
bool isDayOf(Days days, LocalDate date) => switch (days) {
  EveryDay() => true,
  OnWeekdays(:final weekdays) => weekdays.contains(weekdayOf(date)),
  EveryNDays(:final every, :final anchorDate) =>
    !anchorDate.isAfter(date) && daysBetween(anchorDate, date) % every == 0,
  EveryNWeeks(:final every, :final weekdays, :final anchorDate) =>
    !anchorDate.isAfter(date) &&
        weekdays.contains(weekdayOf(date)) &&
        daysBetween(_mondayOf(anchorDate), _mondayOf(date)) ~/ 7 % every == 0,
  EveryNMonths(:final every, :final anchorDate) =>
    !anchorDate.isAfter(date) &&
        _monthsBetween(anchorDate, date) % every == 0 &&
        date.day == _sameDayIn(date, anchorDate.day),
};

LocalDate _mondayOf(LocalDate date) => date.addDays(-weekdayOf(date).index);

int _monthsBetween(LocalDate first, LocalDate second) =>
    (second.year - first.year) * 12 + second.month - first.month;

/// Числото [day] в месеца на [date] или последният ден, когато го няма.
int _sameDayIn(LocalDate date, int day) {
  final last = LocalDate(date.year, date.month + 1, 1).addDays(-1).day;
  return day < last ? day : last;
}

const _firstHours = FourHours(
  morning: LocalTime(8, 0),
  noon: LocalTime(13, 0),
  evening: LocalTime(20, 0),
  bedtime: LocalTime(22, 0),
);

/// Обхожда плана ден по ден до [lastDate], промяна по промяна (W1).
Walk walkPlan(
  Plan plan, {
  required PlanSet set,
  required List<LastIntake> history,
  required KnownZones zones,
  required LocalDate lastDate,
}) => _PlanWalk(
  plan,
  set,
  Answers(history.where((one) => one.plan == plan.head.id)),
  zones,
  lastDate,
).run();

final class _PlanWalk {
  _PlanWalk(this.plan, this.set, this.answers, this.zones, this.lastDate)
    : live = liveVersions(plan);

  final Plan plan;
  final PlanSet set;
  final Answers answers;
  final KnownZones zones;
  final LocalDate lastDate;
  final List<PlanVersion> live;
  final doubts = <String>{};

  Walk run() {
    var state = <DueKey, Walked>{};
    PlanVersion? current;
    for (final (:start, version: changed) in _changes()) {
      final version = changed ?? current!;
      if (changed != null && current != null) {
        state.removeWhere(
          (_, one) =>
              one.at > version.recordedAt.ms &&
              _isUntouched(one.key) &&
              _isTooClose(one.at, current!, version),
        );
      }
      _look(version);
      state = _Step(this, state, current, version, start).run();
      current = version;
    }
    if (live.any((one) => _hasCount(one.timetable)) &&
        answers.keys.any((key) => !state.containsKey(key))) {
      doubts.add('отговорен прием извън графика при край по брой');
    }
    if (answers.keys.any(
      (key) => answers.isOpen(key) && !state.containsKey(key),
    )) {
      doubts.add('чакащ прием извън графика');
    }
    // Дава се по версията, по която е звънял (BR1.2), а отменената вече я няма
    // в обхождането: така става само при върнат часовник.
    if (answers.keys.any(
      (key) =>
          answers.isOpen(key) &&
          plan.versions.any(
            (one) => one.id == answers[key]!.version && !live.contains(one),
          ),
    )) {
      doubts.add('чакащ прием по отменена версия');
    }
    final planned = _sorted(state.values);
    return Walk(
      planned: planned,
      given: [
        for (final one in planned)
          if (answers.isOpen(one.key) ||
              !answers.isClosed(one.key) &&
                  !isSilentAt(set, plan, live, one.at))
            one,
      ],
      doubts: doubts,
    );
  }

  /// След „Спри“ графикът е нов: приемите преди началото му не влизат в края по
  /// брой, и когато са в първия му ден (BR6.2).
  int countedSince(PlanVersion version) {
    var since = live.first.effectiveFrom.ms;
    for (final (index, one) in live.indexed.skip(1)) {
      if (live[index - 1].status == PlanStatus.stopped) {
        since = one.effectiveFrom.ms;
      }
      if (one == version) break;
    }
    return since;
  }

  bool _isUntouched(DueKey key) => answers[key] == null;

  /// Спрян или приключил план с нов дневен интервал: кой е последният стар
  /// прием, който вече е звънял или има отговор. Новите часове на по-малко от
  /// интервала след него не идват (BR3.5). Важи, докато местата са същите.
  int? _lastBeforeNew;

  void _measureNew(PlanVersion version, PlanVersion? before, bool isNew) {
    // Само нови часове за частите от деня.
    if (version == before) return;
    if (!isNew) {
      if (before != null && !_hasSameSlots(before, version)) {
        _lastBeforeNew = null;
      }
      return;
    }
    final own = live.indexOf(version);
    _lastBeforeNew = null;
    for (final key in answers.keys) {
      final LastIntake(version: by, :plannedAt) = answers[key]!;
      if (plannedAt == null) continue;
      final index = live.indexWhere((one) => one.id == by);
      // Без позната версия решава часът.
      final isOld = index < 0
          ? plannedAt.ms < version.effectiveFrom.ms
          : index < own;
      if (isOld) {
        _lastBeforeNew = max(_lastBeforeNew ?? plannedAt.ms, plannedAt.ms);
      }
    }
  }

  static bool _hasSameSlots(PlanVersion a, PlanVersion b) {
    Set<SlotId> slotsOf(PlanVersion one) => switch (_firstRule(one)) {
      FixedHoursRule(:final slots) => {for (final slot in slots) slot.id},
      _ => const {},
    };
    return slotsOf(a).intersection(slotsOf(b)).isNotEmpty;
  }

  /// Дали нов прием по [version] в [moment] е твърде близо след последния стар.
  bool isTooSoon(int moment, PlanVersion version) {
    final last = _lastBeforeNew;
    final rule = _firstRule(version);
    if (last == null || rule is! FixedHoursRule || rule.interval.hours >= 24) {
      return false;
    }
    final clock = zones.clockOf(version.zone);
    return clock.wallAt(moment) - clock.wallAt(last) <
        rule.interval.hours * hourMs;
  }

  /// Версиите и новите часове за частите от деня, по начало.
  List<({int start, PlanVersion? version})> _changes() {
    final first = live.first.effectiveFrom.ms;
    return _inOrder([
      for (final one in live) (start: one.effectiveFrom.ms, version: one),
      for (final one in _hours)
        if (one.effectiveFrom.ms > first)
          (start: one.effectiveFrom.ms, version: null),
    ], (one) => (one.start, 0));
  }

  late final List<DayPartHours> _hours = _inOrder([
    for (final one in set.hours)
      if (one.person == plan.head.person) one,
  ], (one) => (one.effectiveFrom.ms, one.changeNumber));

  /// Преди първия набор важи първият.
  HoursSet hoursAt(int moment) {
    if (_hours.isEmpty) {
      return HoursSet(
        workday: _firstHours,
        restDay: _firstHours,
        restDays: {Weekday.saturday, Weekday.sunday},
      );
    }
    return _hours
        .lastWhere(
          (one) => one.effectiveFrom.ms <= moment,
          orElse: () => _hours.first,
        )
        .hours;
  }

  /// Каквото правилата не решават еднозначно или не е в сравнението.
  void _look(PlanVersion version) {
    final timetable = version.timetable;
    if (timetable == null) return;
    final rules = [
      for (final one in timetable.phases.whereType<IntakePhase>()) one.rule,
    ];
    if (rules.any((one) => one is SinceLastRule || one is AfterPreviousRule)) {
      doubts.add('според последния прием или след предишното');
    }
    if (_isSingle(timetable)) return;
    if (rules.whereType<ClockRule>().any(
      (rule) => rule.slots.any((slot) => slot.dose is DoseByDay),
    )) {
      doubts.add('редуване на доза в няколко фази или цикъл');
    }
    for (final phase in timetable.phases) {
      switch (phase) {
        case IntakePhase(end: DateEnd()) || RestPhase(end: DateEnd())
            when timetable.repeats:
          doubts.add('край на дата в цикъл');
        case IntakePhase(end: CountEnd(countFrom: _?)):
          doubts.add('начало на броенето в няколко фази или цикъл');
        default:
      }
    }
  }

  bool _isTooClose(int moment, PlanVersion before, PlanVersion version) =>
      isTooClose(zones, moment, before, version);

  /// Прием, спрян от версия, която после е отменена, не се връща (BR6.7).
  late final _stoppedForGood = [
    for (final gone in plan.versions)
      for (final by in plan.versions)
        if (by.cancels.contains(gone.id))
          if (_beforeCancelled(gone) case final before?)
            (from: gone.recordedAt.ms, until: by.recordedAt.ms, before, gone),
  ];

  PlanVersion? _beforeCancelled(PlanVersion gone) {
    final known = [
      for (final one in plan.versions)
        if (one != gone && one.changeNumber <= gone.changeNumber) one,
    ];
    final cancelled = {for (final one in known) ...one.cancels};
    return _inOrder(known, (one) => (one.effectiveFrom.ms, one.changeNumber))
        .where(
          (one) =>
              !cancelled.contains(one.id) &&
              one.effectiveFrom.ms <= gone.effectiveFrom.ms,
        )
        .lastOrNull;
  }

  bool isStoppedForGood(Walked one) =>
      _isUntouched(one.key) &&
      _stoppedForGood.any(
        (stop) =>
            one.at > stop.from &&
            one.at < stop.until &&
            _isTooClose(one.at, stop.$1, stop.$2),
      );
}

/// Дали [version] спира старите приеми, които са твърде близо до началото ѝ
/// („Не сближава два приема“, BR3.5).
bool isTooClose(
  KnownZones zones,
  int moment,
  PlanVersion before,
  PlanVersion version,
) {
  final start = version.effectiveFrom.ms;
  if (moment >= start) return false;
  final old = _firstRule(before);
  switch (_firstRule(version)) {
    case FixedHoursRule(:final interval, :final slots):
      final isNew = switch (old) {
        FixedHoursRule(interval: final was) when was != interval => true,
        FixedHoursRule(slots: final were) =>
          interval.hours < 24 &&
              !were.any((one) => slots.any((slot) => slot.id == one.id)),
        _ => true,
      };
      final clock = zones.clockOf(version.zone);
      return isNew &&
          clock.wallAt(start) - clock.wallAt(moment) < interval.hours * hourMs;
    case ElapsedHoursRule(:final everyMinutes, :final countFrom):
      final isNew = switch (old) {
        ElapsedHoursRule(
          everyMinutes: final was,
          countFrom: final countedFrom,
        ) =>
          was != everyMinutes || countedFrom != countFrom,
        _ => true,
      };
      return isNew && start - moment < everyMinutes * minuteMs;
    default:
      return false;
  }
}

TimeRule? _firstRule(PlanVersion version) =>
    version.timetable?.phases.whereType<IntakePhase>().firstOrNull?.rule;

bool _isSingle(Timetable timetable) =>
    timetable.phases.length == 1 && !timetable.repeats;

bool _hasCount(Timetable? timetable) =>
    timetable != null &&
    timetable.phases.any((one) => one is IntakePhase && one.end is CountEnd);

List<Walked> _sorted(Iterable<Walked> intakes) => _inOrder([
  ...intakes,
], (one) => (one.at, (one.time?.hour ?? 0) * 60 + (one.time?.minute ?? 0)));

/// Една промяна върху сметнатото дотук (BR6.3 до BR6.5).
final class _Step {
  _Step(this.walk, this.old, this.before, this.version, this.start)
    : clock = walk.zones.clockOf(version.zone),
      hours = walk.hoursAt(start),
      // Минаване на местния час: дели се по самия момент (BR6.5).
      isByMoment =
          before != null &&
          before.zone != version.zone &&
          walk.zones.clockOf(before.zone).offsetAt(version.recordedAt.ms) !=
              walk.zones.clockOf(version.zone).offsetAt(version.recordedAt.ms);

  final _PlanWalk walk;
  final Map<DueKey, Walked> old;
  final PlanVersion? before;
  final PlanVersion version;
  final int start;
  final WallClock clock;
  final HoursSet hours;
  final bool isByMoment;

  Map<DueKey, Walked> run() {
    walk._measureNew(version, before, before != null && _startsAnew);
    final timetable = version.status == PlanStatus.stopped
        ? null
        : version.timetable;
    final phases = timetable?.phases ?? const <Phase>[];
    final oldByDate = <LocalDate, List<Walked>>{};
    for (final one in old.values) {
      (oldByDate[one.date] ??= []).add(one);
    }
    final course = phases.isEmpty
        ? null
        : _Course(timetable!, version.id, walk.countedSince(version));
    final found = <Walked>[];
    var date = [
      if (course != null) timetable!.startDate,
      ...oldByDate.keys,
    ].fold<LocalDate?>(null, _earlier);
    for (; date != null && !date.isAfter(walk.lastDate);) {
      final phase = course?.phaseOn(date);
      final fresh = {
        if (phase is IntakePhase)
          for (final one in _on(date, phase.rule, course!))
            if (!walk.isTooSoon(one.at, version)) one.key: one,
      };
      final before = {
        for (final one in oldByDate[date] ?? const <Walked>[]) one.key: one,
      };
      final settled = _merged([
        for (final key in {...before.keys, ...fresh.keys})
          if (_settle(before[key], fresh[key]) case final one?
              when !walk.isStoppedForGood(one))
            one,
      ]);
      found.addAll(course?.counted(settled, date) ?? settled);
      date = date.addDays(1);
    }
    final all = _merged(found);
    return {for (final one in course?.countedAll(all) ?? all) one.key: one};
  }

  static LocalDate? _earlier(LocalDate? a, LocalDate b) =>
      a == null || a.isAfter(b) ? b : a;

  int _decisive(Walked one) => isByMoment ? one.at : one.decisive;

  Walked? _settle(Walked? was, Walked? fresh) {
    if (was != null) {
      final key = was.key;
      if (walk.answers.isSettled(was)) return was;
      final isQuiet =
          version.status != PlanStatus.active ||
          isHiddenAt(walk.set, walk.plan.head.person, start);
      if (walk.answers.isWaitingAt(key, start) && isQuiet) return was;
    }
    // „Спри“ не оставя стар прием, който не е звънял (BR6.2, BR6.9).
    if (version.status == PlanStatus.stopped) {
      final hasRung = was != null && walk.answers[was.key] != null;
      return was != null && (hasRung || was.at < start) ? was : null;
    }
    if (before == null) {
      return fresh != null && fresh.at >= start ? fresh : null;
    }
    if (fresh != null && _decisive(fresh) >= start) return fresh;
    if (was == null) {
      if (fresh != null && fresh.at >= start && _startsAnew) {
        walk.doubts.add('„преди лягане“ след полунощ при нов график');
      }
      return null;
    }
    if (_decisive(was) < start) return was;
    return fresh == null ? null : was.withDoseOf(fresh);
  }

  /// Дотогава планът е бил спрян, без график или приключил (BR6.2).
  late final _startsAnew =
      before!.status == PlanStatus.stopped ||
      (before!.timetable?.phases.isEmpty ?? true) ||
      !old.values.any((one) => one.at >= start);

  Iterable<Walked> _on(LocalDate date, TimeRule rule, _Course course) sync* {
    switch (rule) {
      case ClockRule(:final days, :final slots):
        if (!isDayOf(days, date)) return;
        final number = course.nextRuleDay();
        for (final slot in slots) {
          if (!(slot.weekdays?.contains(weekdayOf(date)) ?? true)) continue;
          final (time, day) = _timeOf(slot.at, date);
          yield _dated(
            slot.id,
            date,
            time,
            day: day,
            dose: switch (slot.dose) {
              SameDose(:final dose) => dose,
              DoseByDay(:final doses) =>
                doses.isEmpty ? null : doses[number % doses.length],
            },
          );
        }
      case FixedHoursRule(:final interval, :final countFrom, :final slots):
        final step = interval.hours ~/ 24;
        if (step > 1) {
          final since = daysBetween(clock.dateAt(countFrom.ms), date);
          if (since < 0 || since % step != 0) return;
        }
        for (final slot in slots) {
          yield _dated(slot.id, date, slot.time, dose: slot.dose);
        }
      case ElapsedHoursRule(:final slot):
        for (final (number, moment)
            in _elapsed(rule)[date] ?? const <(int, int)>[]) {
          yield Walked(
            key: NumberedKey(plan: version.plan, ordinal: number),
            at: moment,
            decisive: moment,
            date: date,
            time: null,
            isMoved: false,
            version: version.id,
            dose: slot.dose,
          );
        }
      case DatesRule(:final slots):
        for (final DatedSlot(:slot, :dates) in slots) {
          if (dates.contains(date)) {
            yield _dated(slot.id, date, slot.time, dose: slot.dose);
          }
        }
      case SinceLastRule() ||
          AfterPreviousRule() ||
          EventRule() ||
          AsNeededRule():
    }
  }

  /// Часът и датата по календара. „Преди лягане“ преди часа за сутрин е към
  /// вечерта, която свършва (BR2.3).
  (LocalTime, LocalDate) _timeOf(SlotTime at, LocalDate date) {
    if (at is ExactTime) return (at.time, date);
    final four = hours.restDays.contains(weekdayOf(date))
        ? hours.restDay
        : hours.workday;
    final part = (at as PartOfDay).part;
    final time = switch (part) {
      DayPart.morning => four.morning,
      DayPart.noon => four.noon,
      DayPart.evening => four.evening,
      DayPart.bedtime => four.bedtime,
    };
    final isAfterMidnight =
        part == DayPart.bedtime &&
        wallOf(date, time) < wallOf(date, four.morning);
    return (time, isAfterMidnight ? date.addDays(1) : date);
  }

  Walked _dated(
    SlotId slot,
    LocalDate date,
    LocalTime time, {
    LocalDate? day,
    required Dose? dose,
  }) {
    final calendar = day ?? date;
    final moment = clock.momentOf(calendar, time);
    return Walked(
      key: DatedKey(plan: version.plan, date: date, slot: slot),
      at: moment,
      decisive: calendar == date
          ? moment
          : clock.momentOf(date, const LocalTime(23, 59)),
      date: date,
      time: time,
      isMoved: clock.isMoved(calendar, time),
      version: version.id,
      dose: dose,
    );
  }

  final _elapsedByDate =
      Map<ElapsedHoursRule, Map<LocalDate, List<(int, int)>>>.identity();

  /// Номер и момент на всеки прием през изминало време, по дата.
  Map<LocalDate, List<(int, int)>> _elapsed(ElapsedHoursRule rule) =>
      _elapsedByDate.putIfAbsent(rule, () {
        final byDate = <LocalDate, List<(int, int)>>{};
        var number = rule.startOrdinal;
        var moment = rule.countFrom.ms;
        for (;;) {
          final date = clock.dateAt(moment);
          if (date.isAfter(walk.lastDate)) return byDate;
          (byDate[date] ??= []).add((number, moment));
          number++;
          moment += rule.everyMinutes * minuteMs;
        }
      });
}

/// Два приема, станали един заради липсващ час: остава онзи, чийто час е това,
/// а без такъв първият (BR2.2).
List<Walked> _merged(List<Walked> intakes) {
  final byMoment = <int, List<Walked>>{};
  for (final one in _sorted(intakes)) {
    (byMoment[one.at] ??= []).add(one);
  }
  return [
    for (final same in byMoment.values)
      if (same.length > 1 && same.any((one) => one.isMoved))
        same.firstWhere((one) => !one.isMoved, orElse: () => same.first)
      else
        ...same,
  ];
}

/// Фазите на една версия, минавани напред ден по ден (BR4.3, BR4.6).
final class _Course {
  _Course(this.timetable, this.version, this.since)
    : _start = timetable.startDate;

  final Timetable timetable;
  final PlanVersionId version;

  /// Откога приемите влизат в края по брой.
  final int since;
  var _index = 0;
  LocalDate _start;
  var _counted = 0;
  LocalDate? _countedOutOn;
  var _ruleDays = 0;

  Phase get _phase => timetable.phases[_index];

  Phase? phaseOn(LocalDate date) {
    if (timetable.startDate.isAfter(date)) return null;
    while (_index < timetable.phases.length) {
      final last = _lastDay();
      if (last == null || !date.isAfter(last)) return _phase;
      if (last.addDays(1).isAfter(_start)) _start = last.addDays(1);
      _counted = 0;
      _countedOutOn = null;
      _ruleDays = 0;
      _index++;
      if (_index == timetable.phases.length && timetable.repeats) _index = 0;
    }
    return null;
  }

  LocalDate? _lastDay() {
    final end = switch (_phase) {
      IntakePhase(:final end) => end,
      RestPhase(:final end) => end,
    };
    return switch (end) {
      DaysEnd(:final days, :final lastDate) =>
        lastDate ?? _start.addDays(days - 1),
      DateEnd(:final lastDate) => lastDate,
      CountEnd() => _countedOutOn,
      NoEnd() || PackageEmptyEnd() => null,
    };
  }

  /// Поредният номер на деня сред дните на правилото, от 0 (BR4.4).
  int nextRuleDay() => _ruleDays++;

  /// Фаза с край по брой сред няколко: броят се приемите ѝ от първия ден.
  List<Walked> counted(List<Walked> day, LocalDate date) {
    if (_isSingle(timetable) ||
        _index >= timetable.phases.length ||
        _start.isAfter(date)) {
      return day;
    }
    final phase = _phase;
    if (phase is! IntakePhase || phase.end is! CountEnd) return day;
    final count = (phase.end as CountEnd).count;
    final kept = <Walked>[];
    for (final one in day) {
      if (one.at < since) {
        kept.add(one);
        continue;
      }
      _counted++;
      if (_counted <= count || one.version != version) kept.add(one);
      if (_counted == count) _countedOutOn = date;
    }
    return kept;
  }

  /// Една фаза с край по брой: от началото на броенето, прием по прием.
  List<Walked> countedAll(List<Walked> intakes) {
    if (!_isSingle(timetable)) return intakes;
    final phase = timetable.phases.single;
    if (phase is! IntakePhase || phase.end is! CountEnd) return intakes;
    final CountEnd(:count, :countFrom) = phase.end as CountEnd;
    var found = 0;
    return [
      for (final one in intakes)
        if (one.at < since ||
            !(countFrom == null
                ? !timetable.startDate.isAfter(one.date)
                : one.at >= countFrom.ms))
          one
        else if (++found <= count || one.version != version)
          one,
    ];
  }
}
