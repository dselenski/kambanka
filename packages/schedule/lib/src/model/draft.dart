import '../local_time.dart';
import 'dose.dart';
import 'keys.dart';
import 'records.dart';
import 'slots.dart';
import 'timetable.dart';
import 'value.dart';

/// Какво е избрал човекът на екрана, и когато стойността е същата като досега:
/// вид, час или част от деня, брой пъти, интервал, край.
enum Chosen { kind, times, count, interval, end }

/// Въведеното, преди да стане версия. Всяко число и всяко поле може да липсва
/// или да е невъзможно; това го казва `check`, а не изключение.
final class PlanDraft extends Value {
  PlanDraft({
    this.plan,
    required this.person,
    this.subject,
    required this.zone,
    this.mealNote = MealNote.none,
    required List<DraftPhase> phases,
    this.repeats = false,
    List<PlanConstraint> constraints = const [],
    Set<Chosen> chosen = const {},
  }) : phases = List.unmodifiable(phases),
       constraints = List.unmodifiable(constraints),
       chosen = Set.unmodifiable(chosen);

  /// Празно при нов план.
  final PlanId? plan;
  final PersonId person;

  /// Попълва се при нов план.
  final PlanSubject? subject;
  final ZoneId zone;
  final MealNote mealNote;

  /// Празен списък значи „Засега без график“.
  final List<DraftPhase> phases;
  final bool repeats;
  final List<PlanConstraint> constraints;

  /// При нов план не се гледа.
  final Set<Chosen> chosen;

  @override
  List<Object?> get props => [
    plan,
    person,
    subject,
    zone,
    mealNote,
    phases,
    repeats,
    constraints,
    chosen,
  ];
}

/// Въведена фаза.
sealed class DraftPhase extends Value {
  const DraftPhase();
}

final class DraftIntakes extends DraftPhase {
  const DraftIntakes({required this.end, required this.rule});

  final DraftEnd end;
  final DraftRule rule;

  @override
  List<Object?> get props => [end, rule];
}

final class DraftRest extends DraftPhase {
  const DraftRest({required this.end});

  final DraftDayEnd end;

  @override
  List<Object?> get props => [end];
}

/// Въведен край.
sealed class DraftEnd extends Value {
  const DraftEnd();
}

final class DraftNoEnd extends DraftEnd {
  const DraftNoEnd();

  @override
  List<Object?> get props => const [];
}

final class DraftCount extends DraftEnd {
  const DraftCount({this.count});

  final int? count;

  @override
  List<Object?> get props => [count];
}

final class DraftPackageEmpty extends DraftEnd {
  const DraftPackageEmpty();

  @override
  List<Object?> get props => const [];
}

/// Край по дни или дата. Само такъв край може да има почивката.
sealed class DraftDayEnd extends DraftEnd {
  const DraftDayEnd();
}

final class DraftDays extends DraftDayEnd {
  const DraftDays({this.days});

  final int? days;

  @override
  List<Object?> get props => [days];
}

final class DraftDate extends DraftDayEnd {
  const DraftDate({this.lastDate});

  final LocalDate? lastDate;

  @override
  List<Object?> get props => [lastDate];
}

/// Въведено правило за времето.
sealed class DraftRule extends Value {
  const DraftRule();
}

final class DraftClock extends DraftRule {
  DraftClock({required this.days, required List<DraftSlot> slots})
    : slots = List.unmodifiable(slots);

  final DraftDaysOf days;
  final List<DraftSlot> slots;

  @override
  List<Object?> get props => [days, slots];
}

/// Дозата и подробностите важат за всички създадени места.
final class DraftEveryHours extends DraftRule {
  const DraftEveryHours({
    this.everyMinutes,
    this.firstTime,
    this.dose = const DraftNoDose(),
    this.details = const SlotDetails.none(),
  });

  final int? everyMinutes;
  final LocalTime? firstTime;
  final DraftDose dose;
  final SlotDetails details;

  @override
  List<Object?> get props => [everyMinutes, firstTime, dose, details];
}

final class DraftSinceLast extends DraftRule {
  const DraftSinceLast({
    this.everyMinutes,
    this.dose = const DraftNoDose(),
    this.details = const SlotDetails.none(),
  });

  final int? everyMinutes;
  final DraftDose dose;
  final SlotDetails details;

  @override
  List<Object?> get props => [everyMinutes, dose, details];
}

final class DraftAfterPrevious extends DraftRule {
  const DraftAfterPrevious({
    this.waitMinutes,
    this.dose = const DraftNoDose(),
    this.details = const SlotDetails.none(),
  });

  final int? waitMinutes;
  final DraftDose dose;
  final SlotDetails details;

  @override
  List<Object?> get props => [waitMinutes, dose, details];
}

final class DraftEvent extends DraftRule {
  const DraftEvent({
    this.event,
    this.offsetMinutes,
    this.windowStart,
    this.windowEnd,
    this.dose = const DraftNoDose(),
    this.details = const SlotDetails.none(),
  });

  final PlanEvent? event;
  final int? offsetMinutes;
  final LocalTime? windowStart;
  final LocalTime? windowEnd;
  final DraftDose dose;
  final SlotDetails details;

  @override
  List<Object?> get props => [
    event,
    offsetMinutes,
    windowStart,
    windowEnd,
    dose,
    details,
  ];
}

final class DraftAsNeeded extends DraftRule {
  const DraftAsNeeded({
    this.dose = const DraftNoDose(),
    this.details = const SlotDetails.none(),
  });

  final DraftDose dose;
  final SlotDetails details;

  @override
  List<Object?> get props => [dose, details];
}

final class DraftDates extends DraftRule {
  DraftDates({required List<DraftDatedSlot> slots})
    : slots = List.unmodifiable(slots);

  final List<DraftDatedSlot> slots;

  @override
  List<Object?> get props => [slots];
}

/// Въведено място с точен час и датите му. Част от деня, дни от седмицата и
/// редуване тук няма.
final class DraftDatedSlot extends Value {
  DraftDatedSlot({
    this.time,
    this.dose = const DraftNoDose(),
    this.details = const SlotDetails.none(),
    required List<LocalDate> dates,
  }) : dates = List.unmodifiable(dates);

  final LocalTime? time;
  final DraftDose dose;
  final SlotDetails details;
  final List<LocalDate> dates;

  @override
  List<Object?> get props => [time, dose, details, dates];
}

/// Въведени дни.
sealed class DraftDaysOf extends Value {
  const DraftDaysOf();
}

final class DraftEveryDay extends DraftDaysOf {
  const DraftEveryDay();

  @override
  List<Object?> get props => const [];
}

/// Празно множество значи, че не е избран ден.
final class DraftOnWeekdays extends DraftDaysOf {
  DraftOnWeekdays({Set<Weekday> weekdays = const {}})
    : weekdays = Set.unmodifiable(weekdays);

  final Set<Weekday> weekdays;

  @override
  List<Object?> get props => [weekdays];
}

final class DraftEveryNDays extends DraftDaysOf {
  const DraftEveryNDays({this.every, this.anchorDate});

  final int? every;
  final LocalDate? anchorDate;

  @override
  List<Object?> get props => [every, anchorDate];
}

/// Празно множество значи, че не е избран ден.
final class DraftEveryNWeeks extends DraftDaysOf {
  DraftEveryNWeeks({
    this.every,
    Set<Weekday> weekdays = const {},
    this.anchorDate,
  }) : weekdays = Set.unmodifiable(weekdays);

  final int? every;
  final Set<Weekday> weekdays;
  final LocalDate? anchorDate;

  @override
  List<Object?> get props => [every, weekdays, anchorDate];
}

final class DraftEveryNMonths extends DraftDaysOf {
  const DraftEveryNMonths({this.every, this.anchorDate});

  final int? every;
  final LocalDate? anchorDate;

  @override
  List<Object?> get props => [every, anchorDate];
}

/// Въведено място по часовник. Номера му го дава `change` (BR6.13).
final class DraftSlot extends Value {
  DraftSlot({
    this.at,
    this.dose = const DraftSameDose(),
    Set<Weekday>? weekdays,
    this.details = const SlotDetails.none(),
  }) : weekdays = weekdays == null ? null : Set.unmodifiable(weekdays);

  /// Празно значи, че часът още не е избран.
  final SlotTime? at;
  final DraftSlotDose dose;
  final Set<Weekday>? weekdays;
  final SlotDetails details;

  @override
  List<Object?> get props => [at, dose, weekdays, details];
}

/// Въведената доза на място по часовник.
sealed class DraftSlotDose extends Value {
  const DraftSlotDose();
}

final class DraftSameDose extends DraftSlotDose {
  const DraftSameDose({this.dose = const DraftNoDose()});

  final DraftDose dose;

  @override
  List<Object?> get props => [dose];
}

final class DraftDoseByDay extends DraftSlotDose {
  DraftDoseByDay({required List<DraftDose> doses})
    : doses = List.unmodifiable(doses);

  final List<DraftDose> doses;

  @override
  List<Object?> get props => [doses];
}

/// Въведена доза.
sealed class DraftDose extends Value {
  const DraftDose();
}

/// Не е въведена. Позволено е (BR8.4).
final class DraftNoDose extends DraftDose {
  const DraftNoDose();

  @override
  List<Object?> get props => const [];
}

/// Решава се при приема.
final class DraftDoseAtIntake extends DraftDose {
  const DraftDoseAtIntake();

  @override
  List<Object?> get props => const [];
}

final class DraftAmountDose extends DraftDose {
  const DraftAmountDose({this.numerator, this.denominator, this.measure});

  final int? numerator;
  final int? denominator;
  final DoseMeasure? measure;

  @override
  List<Object?> get props => [numerator, denominator, measure];
}
