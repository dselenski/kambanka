import '../changes/date_limits.dart';
import '../changes/stored_draft.dart';
import '../local_time.dart';
import '../model/dose.dart';
import '../model/draft.dart';
import '../model/limits.dart';
import '../model/outcome.dart';
import '../model/records.dart';

/// Чернова за проверка.
///
/// `position` е мястото ѝ в поредица, от 1, а извън поредица е празно. `known`
/// са вече записаните стойности на плана: границите спират само новото.
typedef DraftToCheck = ({
  PlanDraft draft,
  int index,
  int? position,
  Set<(String, Object?)> known,
});

/// Всички липси и стойности извън границите наведнъж, всяка веднъж (BR7.1).
///
/// Гледа само въведеното: без записаните планове и без часовник. С
/// [needsFirstAt] липсва и първият час при „според последния прием“. При
/// [isWholeSequence] черновите са цялата поредица, а не едно лекарство от нея.
List<ScheduleProblem> checkDrafts(
  List<DraftToCheck> drafts, {
  required LocalDate today,
  required bool needsFirstAt,
  bool isWholeSequence = false,
}) => {
  if (isWholeSequence && drafts.length < 2)
    ScheduleProblem(code: ProblemCode.sequenceTooShort, field: 'drafts'),
  for (final one in drafts)
    ...(_DraftCheck(
      today: today,
      index: one.index,
      position: one.position,
      known: one.known,
      needsFirstAt: needsFirstAt,
    )..check(one.draft)).problems,
}.toList();

/// Стойностите на записан график, които границите не спират.
Set<(String, Object?)> knownValues(PlanDraft stored, LocalDate today) =>
    (_DraftCheck(
      today: today,
      index: 0,
      position: null,
      known: const {},
      needsFirstAt: false,
    )..check(stored)).seen;

final class _DraftCheck {
  _DraftCheck({
    required this.today,
    required this.index,
    required this.position,
    required this.known,
    required this.needsFirstAt,
  });

  final LocalDate today;
  final int index;
  final int? position;
  final Set<(String, Object?)> known;
  final bool needsFirstAt;
  final problems = <ScheduleProblem>[];
  final seen = <(String, Object?)>{};

  void check(PlanDraft draft) {
    final phases = draft.phases;
    _number('phases', phases.length, ScheduleLimits.phases);
    if (position != null && !_fitsInSequence(phases)) return;
    // Решение на архитекта, 30.12.2026.
    final isSinceLast = phases.any(
      (one) => one is DraftIntakes && one.rule is DraftSinceLast,
    );
    if (isSinceLast && phases.length > 1) {
      _add(ProblemCode.sinceLastPhases, 'phases');
    }
    for (final (place, phase) in phases.indexed) {
      switch (phase) {
        case DraftIntakes(:final end, :final rule):
          if (end is DraftNoEnd && place < phases.length - 1) {
            _add(ProblemCode.noEnd, 'end');
          }
          _end(end);
          _rule(rule);
        case DraftRest(:final end):
          _end(end);
      }
    }
    draft.constraints.forEach(_constraint);
  }

  void _add(ProblemCode code, String field, {AllowedRange? range}) =>
      problems.add(
        ScheduleProblem(code: code, field: field, draft: index, range: range),
      );

  bool _isKnown(String name, Object? value) {
    seen.add((name, value));
    return known.contains((name, value));
  }

  /// С [name] стойността се познава само сред същите: полето на екрана може да
  /// е едно, а границите различни, като „през 60“ дни и „през 60“ месеца.
  void _number(String field, int value, NumberRange range, {String? name}) {
    if (_isKnown(name ?? field, value)) return;
    if (value < range.min || value > range.max) {
      _add(ProblemCode.outOfRange, field, range: range);
    }
  }

  // Поредица (BR7.4)

  /// Дали лекарството може да е на това място. Когато не може, останалото в
  /// черновата не се гледа.
  bool _fitsInSequence(List<DraftPhase> phases) {
    final rules = [
      for (final one in phases.whereType<DraftIntakes>()) one.rule,
    ];
    if (position == 1) {
      final isClock =
          rules.isNotEmpty &&
          rules.every((one) => one is DraftClock && one.slots.length <= 1);
      if (!isClock) _add(ProblemCode.sequenceFirstNotClock, 'phases');
      return isClock;
    }
    if (phases.any((one) => one is DraftRest)) {
      _add(ProblemCode.restInSequence, 'phases');
      return false;
    }
    final isAfter =
        rules.isNotEmpty && rules.every((one) => one is DraftAfterPrevious);
    if (!isAfter) _add(ProblemCode.noWait, 'waitMinutes');
    return isAfter;
  }

  // Край

  void _end(DraftEnd end) {
    switch (end) {
      case DraftNoEnd() || DraftPackageEmpty():
        break;
      case DraftCount(count: null):
        _add(ProblemCode.noEnd, 'count');
      case DraftCount(:final count?):
        _number('count', count, ScheduleLimits.count);
      case DraftDays(days: null):
        _add(ProblemCode.noEnd, 'days');
      case DraftDays(:final days?):
        _number('days', days, ScheduleLimits.days);
      case DraftDate(lastDate: null):
        _add(ProblemCode.noEnd, 'lastDate');
      case DraftDate(:final lastDate?):
        // Минал ден е невъзможен график, а не граница (BR7.2), стига да може
        // да се запише.
        if (_isKnown('lastDate', lastDate)) return;
        if (lastDate.isAfter(_dates.max) ||
            ScheduleLimits.storedDates.min.isAfter(lastDate)) {
          _add(ProblemCode.outOfRange, 'lastDate', range: _dates);
        }
    }
  }

  late final DateRange _dates = enteredDates(today);

  // Кога

  void _rule(DraftRule rule) {
    switch (rule) {
      case DraftClock(:final days, :final slots):
        _days(days);
        if (slots.isEmpty) {
          _add(ProblemCode.noTimes, 'slots');
        } else {
          _number('slots', slots.length, ScheduleLimits.slotsPerDay);
        }
        for (final slot in slots) {
          if (slot.at == null) _add(ProblemCode.noTimes, 'at');
          if (slot.weekdays?.isEmpty ?? false) {
            _add(ProblemCode.noDays, 'weekdays');
          }
          _slotDose(slot.dose);
        }
      case DraftEveryHours(:final everyMinutes, :final firstTime, :final dose):
        _interval(everyMinutes);
        if (firstTime == null) _add(ProblemCode.noFirstTime, 'firstTime');
        _dose(dose);
      case DraftSinceLast(:final everyMinutes, :final dose):
        _interval(everyMinutes);
        if (needsFirstAt) _add(ProblemCode.noFirstTime, 'firstAt');
        _dose(dose);
      case DraftAfterPrevious(:final waitMinutes, :final dose):
        if (position == null) _add(ProblemCode.sequenceTooShort, 'phases');
        if (waitMinutes != null) {
          _number('waitMinutes', waitMinutes, ScheduleLimits.waitMinutes);
        } else if (position != null) {
          _add(ProblemCode.noWait, 'waitMinutes');
        }
        _dose(dose);
      case DraftEvent(:final event, :final offsetMinutes, :final dose):
        if (event == null) _add(ProblemCode.noTimes, 'event');
        _number(
          'offsetMinutes',
          offsetMinutes ?? 0,
          ScheduleLimits.eventOffsetMinutes,
        );
        _dose(dose);
      case DraftAsNeeded(:final dose):
        _dose(dose);
      case DraftDates(:final slots):
        if (slots.isEmpty) {
          _add(ProblemCode.noTimes, 'slots');
        } else {
          _number('slots', slots.length, ScheduleLimits.slotsPerDay);
        }
        for (final slot in slots) {
          if (slot.time == null) _add(ProblemCode.noTimes, 'time');
          if (slot.dates.isEmpty) _add(ProblemCode.noDays, 'dates');
          for (final date in slot.dates) {
            _date('dates', date);
          }
          _dose(slot.dose);
        }
    }
  }

  void _interval(int? minutes) {
    if (minutes == null) return _add(ProblemCode.noInterval, 'everyMinutes');
    if (_isKnown('everyMinutes', minutes)) return;
    const range = ScheduleLimits.everyMinutes;
    if (minutes < range.min ||
        minutes > range.max ||
        minutes % ScheduleLimits.everyMinutesStep != 0) {
      _add(ProblemCode.outOfRange, 'everyMinutes', range: range);
    }
  }

  void _days(DraftDaysOf days) {
    void every(int? value, NumberRange range, String name) => value == null
        ? _add(ProblemCode.noDays, 'every')
        : _number('every', value, range, name: name);
    void anchor(LocalDate? date) {
      if (date == null) return _add(ProblemCode.noFirstDay, 'anchorDate');
      if (_isKnown('anchorDate', date)) return;
      if (today.isAfter(date)) {
        _add(ProblemCode.firstDayPassed, 'anchorDate');
      } else if (date.isAfter(_dates.max)) {
        _add(ProblemCode.outOfRange, 'anchorDate', range: _dates);
      }
    }

    switch (days) {
      case DraftEveryDay():
        break;
      case DraftOnWeekdays(:final weekdays):
        if (weekdays.isEmpty) _add(ProblemCode.noDays, 'weekdays');
      case DraftEveryNDays(every: final value, :final anchorDate):
        every(value, ScheduleLimits.everyDays, 'everyDays');
        anchor(anchorDate);
      case DraftEveryNWeeks(
        every: final value,
        :final weekdays,
        :final anchorDate,
      ):
        every(value, ScheduleLimits.everyWeeks, 'everyWeeks');
        if (weekdays.isEmpty) _add(ProblemCode.noDays, 'weekdays');
        anchor(anchorDate);
      case DraftEveryNMonths(every: final value, :final anchorDate):
        every(value, ScheduleLimits.everyMonths, 'everyMonths');
        anchor(anchorDate);
    }
  }

  /// Изброена дата: минала не пречи, но извън базата не се пази.
  void _date(String field, LocalDate date) {
    if (_isKnown(field, date)) return;
    final range = DateRange(
      min: ScheduleLimits.storedDates.min,
      max: _dates.max,
    );
    if (date.isAfter(range.max) || range.min.isAfter(date)) {
      _add(ProblemCode.outOfRange, field, range: range);
    }
  }

  // Доза

  void _slotDose(DraftSlotDose dose) {
    switch (dose) {
      case DraftSameDose(:final dose):
        _dose(dose);
      case DraftDoseByDay(:final doses):
        _number('doses', doses.length, ScheduleLimits.dosesByDay);
        for (final one in doses) {
          // Празна доза в редуване би разместила следващите.
          if (one is DraftNoDose ||
              one is DraftAmountDose && one.numerator == null) {
            _add(
              ProblemCode.outOfRange,
              'dose',
              range: ScheduleLimits.doseAmount(MeasureKind.other),
            );
          } else {
            _dose(one);
          }
        }
    }
  }

  void _dose(DraftDose dose) {
    if (dose is! DraftAmountDose) return;
    final numerator = dose.numerator;
    if (numerator == null) return;
    final denominator = dose.denominator ?? 1;
    const parts = ScheduleLimits.doseDenominator;
    final range = ScheduleLimits.doseAmount(
      dose.measure?.kind ?? MeasureKind.other,
    );
    if (_isKnown('dose', doseAsStored(dose))) return;
    if (denominator < parts.min || denominator > parts.max) {
      _add(ProblemCode.outOfRange, 'denominator', range: parts);
    } else if (numerator <= range.min || numerator > range.max * denominator) {
      // Точно, без закръгляне: границата се умножава, а не дозата се дели.
      _add(ProblemCode.outOfRange, 'dose', range: range);
    }
  }

  void _constraint(PlanConstraint constraint) {
    switch (constraint) {
      case DistanceFromPlan(:final minutes) ||
          MinBetween(:final minutes) ||
          OnTimeWindow(:final minutes):
        _number('minutes', minutes, ScheduleLimits.constraintMinutes);
      case MaxPerDay(:final count):
        _number(
          'count',
          count,
          ScheduleLimits.constraintCount,
          name: 'maxPerDay',
        );
    }
  }
}
