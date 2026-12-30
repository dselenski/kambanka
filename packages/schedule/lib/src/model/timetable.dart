import '../local_time.dart';
import 'checks.dart';
import 'defect.dart';
import 'keys.dart';
import 'slots.dart';
import 'value.dart';

/// Дните на правило по часовник.
sealed class Days extends Value {
  const Days();
}

final class EveryDay extends Days {
  const EveryDay();

  @override
  List<Object?> get props => const [];
}

final class OnWeekdays extends Days {
  OnWeekdays({required Set<Weekday> weekdays})
    : weekdays = Set.unmodifiable(weekdays) {
    checkFact(weekdays.isNotEmpty, DefectCode.noWeekdays, 'weekdays');
  }

  final Set<Weekday> weekdays;

  @override
  List<Object?> get props => [weekdays];
}

/// През [every] дни от [anchorDate].
final class EveryNDays extends Days {
  EveryNDays({required this.every, required this.anchorDate}) {
    checkNumber(every, 'every');
  }

  final int every;
  final LocalDate anchorDate;

  @override
  List<Object?> get props => [every, anchorDate];
}

/// През [every] седмици, броени от понеделник. Преди [anchorDate] прием няма.
final class EveryNWeeks extends Days {
  EveryNWeeks({
    required this.every,
    required Set<Weekday> weekdays,
    required this.anchorDate,
  }) : weekdays = Set.unmodifiable(weekdays) {
    checkNumber(every, 'every');
    checkFact(weekdays.isNotEmpty, DefectCode.noWeekdays, 'weekdays');
  }

  final int every;
  final Set<Weekday> weekdays;
  final LocalDate anchorDate;

  @override
  List<Object?> get props => [every, weekdays, anchorDate];
}

/// През [every] месеца. [anchorDate] дава и числото на месеца.
final class EveryNMonths extends Days {
  EveryNMonths({required this.every, required this.anchorDate}) {
    checkNumber(every, 'every');
  }

  final int every;
  final LocalDate anchorDate;

  @override
  List<Object?> get props => [every, anchorDate];
}

/// Кога са приемите във фазата.
sealed class TimeRule extends Value {
  const TimeRule();
}

/// По часовник.
final class ClockRule extends TimeRule {
  ClockRule({required this.days, required List<ClockSlot> slots})
    : slots = List.unmodifiable(slots) {
    checkFact(slots.isNotEmpty, DefectCode.phaseWithoutSlots, 'slots');
  }

  final Days days;
  final List<ClockSlot> slots;

  @override
  List<Object?> get props => [days, slots];
}

/// Интервалите, чиито часове се повтарят.
enum FixedInterval {
  h1(1),
  h2(2),
  h3(3),
  h4(4),
  h6(6),
  h8(8),
  h12(12),
  h24(24),
  h48(48),
  h72(72);

  const FixedInterval(this.hours);

  final int hours;
}

/// През няколко часа, когато часовете се повтарят (BR3.1, BR3.2).
final class FixedHoursRule extends TimeRule {
  FixedHoursRule({
    required this.interval,
    required this.firstTime,
    required this.countFrom,
    required List<TimedSlot> slots,
  }) : slots = List.unmodifiable(slots) {
    checkFact(slots.isNotEmpty, DefectCode.phaseWithoutSlots, 'slots');
  }

  final FixedInterval interval;
  final LocalTime firstTime;
  final Moment countFrom;
  final List<TimedSlot> slots;

  @override
  List<Object?> get props => [interval, firstTime, countFrom, slots];
}

/// През няколко часа, когато се брои изминало време (BR3.3).
final class ElapsedHoursRule extends TimeRule {
  ElapsedHoursRule({
    required this.everyMinutes,
    required this.firstTime,
    required this.countFrom,
    required this.startOrdinal,
    required this.slot,
  }) {
    checkNumber(everyMinutes, 'everyMinutes');
  }

  final int everyMinutes;
  final LocalTime firstTime;
  final Moment countFrom;

  /// Номерът на приема в [countFrom] (BR3.7).
  final int startOrdinal;
  final DoseSlot slot;

  @override
  List<Object?> get props => [
    everyMinutes,
    firstTime,
    countFrom,
    startOrdinal,
    slot,
  ];
}

/// Според последния прием.
final class SinceLastRule extends TimeRule {
  SinceLastRule({
    required this.everyMinutes,
    this.countFrom,
    required this.slot,
  }) {
    checkNumber(everyMinutes, 'everyMinutes');
  }

  final int everyMinutes;

  /// Моментът на първия прием. Празно значи, че се чака първи час (BR5.6).
  final Moment? countFrom;
  final DoseSlot slot;

  @override
  List<Object?> get props => [everyMinutes, countFrom, slot];
}

/// След предишното лекарство в поредица.
final class AfterPreviousRule extends TimeRule {
  AfterPreviousRule({required this.waitMinutes, required this.slot});

  /// Не се гледа, когато лекарството е първото участващо (BR5.9). Затова
  /// числото се проверява във версията, която знае мястото му в поредицата.
  final int waitMinutes;
  final DoseSlot slot;

  @override
  List<Object?> get props => [waitMinutes, slot];
}

/// Спрямо събитие. Само се пази; не се смята (BR1.4).
final class EventRule extends TimeRule {
  const EventRule({
    required this.event,
    required this.offsetMinutes,
    this.windowStart,
    this.windowEnd,
    required this.slot,
  });

  final PlanEvent event;

  /// Минус значи преди събитието.
  final int offsetMinutes;
  final LocalTime? windowStart;
  final LocalTime? windowEnd;
  final DoseSlot slot;

  @override
  List<Object?> get props => [
    event,
    offsetMinutes,
    windowStart,
    windowEnd,
    slot,
  ];
}

/// При нужда: приеми по план няма.
final class AsNeededRule extends TimeRule {
  const AsNeededRule({required this.slot});

  final DoseSlot slot;

  @override
  List<Object?> get props => [slot];
}

/// На изброени дати.
final class DatesRule extends TimeRule {
  DatesRule({required List<DatedSlot> slots})
    : slots = List.unmodifiable(slots) {
    checkFact(slots.isNotEmpty, DefectCode.phaseWithoutSlots, 'slots');
  }

  final List<DatedSlot> slots;

  @override
  List<Object?> get props => [slots];
}

/// Събитието, спрямо което е приемът.
sealed class PlanEvent extends Value {
  const PlanEvent();
}

/// Прием по друг план на същия човек. Другият план може вече да го няма.
final class OtherIntake extends PlanEvent {
  const OtherIntake({required this.plan});

  final PlanId plan;

  @override
  List<Object?> get props => [plan];
}

final class WakeUp extends PlanEvent {
  const WakeUp();

  @override
  List<Object?> get props => const [];
}

enum Meal { breakfast, lunch, dinner }

final class MealEvent extends PlanEvent {
  const MealEvent({required this.meal});

  final Meal meal;

  @override
  List<Object?> get props => [meal];
}

final class Bedtime extends PlanEvent {
  const Bedtime();

  @override
  List<Object?> get props => const [];
}

/// Първото отключване на телефона за деня.
final class FirstUnlock extends PlanEvent {
  const FirstUnlock();

  @override
  List<Object?> get props => const [];
}

/// Част от назначението с един край.
sealed class Phase extends Value {
  const Phase();
}

/// Фаза с приеми.
final class IntakePhase extends Phase {
  const IntakePhase({required this.end, required this.rule});

  final PhaseEnd end;
  final TimeRule rule;

  @override
  List<Object?> get props => [end, rule];
}

/// Почивка: дните се броят, приеми няма.
final class RestPhase extends Phase {
  const RestPhase({required this.end});

  final DayEnd end;

  @override
  List<Object?> get props => [end];
}

/// Краят на фаза.
sealed class PhaseEnd extends Value {
  const PhaseEnd();
}

final class NoEnd extends PhaseEnd {
  const NoEnd();

  @override
  List<Object?> get props => const [];
}

/// Край след [count] приема.
final class CountEnd extends PhaseEnd {
  CountEnd({required this.count, this.countFrom}) {
    checkNumber(count, 'count');
  }

  final int count;

  /// Откога се броят приемите; празно значи от началото на фазата (BR4.3).
  final Moment? countFrom;

  @override
  List<Object?> get props => [count, countFrom];
}

/// До края на опаковката. Кога е, не се смята (BR1.4).
final class PackageEmptyEnd extends PhaseEnd {
  const PackageEmptyEnd();

  @override
  List<Object?> get props => const [];
}

/// Край по дни или дата. Само такъв край може да има почивката.
sealed class DayEnd extends PhaseEnd {
  const DayEnd();
}

/// Край след [days] дни, както са въведени.
final class DaysEnd extends DayEnd {
  DaysEnd({required this.days, this.lastDate}) {
    checkNumber(days, 'days');
  }

  final int days;

  /// Последният ден, включително. Има го само когато фазата е една и не се
  /// повтаря; иначе се смята от началото и дните.
  final LocalDate? lastDate;

  @override
  List<Object?> get props => [days, lastDate];
}

/// Край на дата, включително.
final class DateEnd extends DayEnd {
  const DateEnd({required this.lastDate});

  final LocalDate lastDate;

  @override
  List<Object?> get props => [lastDate];
}

/// Графикът на една версия.
final class Timetable extends Value {
  Timetable({
    required this.startDate,
    required List<Phase> phases,
    this.repeats = false,
  }) : phases = List.unmodifiable(phases) {
    checkFact(
      !phases.reversed
          .skip(1)
          .any((phase) => phase is IntakePhase && phase.end is NoEnd),
      DefectCode.endlessPhaseNotLast,
      'phases.end',
    );
  }

  /// Ден 1 на първата фаза (BR4.1). Всяка следваща започва след предишната.
  final LocalDate startDate;
  final List<Phase> phases;

  /// Цикъл: след последната фаза идва пак първата.
  final bool repeats;

  @override
  List<Object?> get props => [startDate, phases, repeats];
}
