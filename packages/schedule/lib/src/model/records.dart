import '../local_time.dart';
import 'checks.dart';
import 'defect.dart';
import 'keys.dart';
import 'slots.dart';
import 'timetable.dart';
import 'value.dart';

/// Запис за базата. Само се добавя (BR6.1); единствено скриването получава
/// по-късно край. Автора го попълва приложението.
sealed class PlanRecord extends Value {
  const PlanRecord({required this.recordedAt});

  final Moment recordedAt;
}

/// Едно назначение на един човек. Всичко, което се сменя, е във версиите му.
final class PlanHead extends PlanRecord {
  const PlanHead({
    required this.id,
    required this.person,
    required this.subject,
    required super.recordedAt,
  });

  final PlanId id;
  final PersonId person;
  final PlanSubject subject;

  @override
  List<Object?> get props => [id, person, subject, recordedAt];
}

/// За какво е планът.
sealed class PlanSubject extends Value {
  const PlanSubject();
}

final class MedicineSubject extends PlanSubject {
  const MedicineSubject({required this.id});

  final MedicineId id;

  @override
  List<Object?> get props => [id];
}

final class ActivitySubject extends PlanSubject {
  const ActivitySubject({required this.id});

  final ActivityId id;

  @override
  List<Object?> get props => [id];
}

enum PlanStatus { active, paused, stopped }

/// Указание за храненето. Не мести часа (BR8.2).
enum MealNote { none, before, during, after }

/// Графикът от даден момент нататък.
final class PlanVersion extends PlanRecord {
  PlanVersion({
    required this.id,
    required this.plan,
    required this.changeNumber,
    required this.effectiveFrom,
    List<PlanVersionId> cancels = const [],
    required this.zone,
    required this.status,
    this.mealNote = MealNote.none,
    this.sequence,
    this.timetable,
    List<PlanConstraint> constraints = const [],
    required super.recordedAt,
  }) : cancels = List.unmodifiable(cancels),
       constraints = List.unmodifiable(constraints) {
    final rules = [
      for (final phase in timetable?.phases ?? const <Phase>[])
        if (phase is IntakePhase) phase.rule,
    ];
    checkUnique(rules.expand(_slotIds), DefectCode.repeatedSlot, 'slots.id');
    // Броенето от последния прием не знае кога започва следваща фаза.
    checkFact(
      timetable == null ||
          timetable!.phases.length == 1 ||
          !rules.any((rule) => rule is SinceLastRule),
      DefectCode.sinceLastPhases,
      'phases',
    );
    // Първото в поредица идва в началния час, а извън поредица няма
    // предишно: там изчакването не се гледа (BR5.9).
    if ((sequence?.position ?? 1) > 1) {
      for (final rule in rules.whereType<AfterPreviousRule>()) {
        checkNumber(rule.waitMinutes, 'waitMinutes');
      }
    }
  }

  final PlanVersionId id;
  final PlanId plan;

  /// Расте с всяка промяна в плана. Версиите от една промяна имат един номер.
  final int changeNumber;
  final Moment effectiveFrom;

  /// Предстоящите версии, които тази промяна отменя (BR6.7).
  final List<PlanVersionId> cancels;
  final ZoneId zone;
  final PlanStatus status;
  final MealNote mealNote;
  final SequencePlace? sequence;

  /// Празно значи „Засега без график“.
  final Timetable? timetable;
  final List<PlanConstraint> constraints;

  @override
  List<Object?> get props => [
    id,
    plan,
    changeNumber,
    effectiveFrom,
    cancels,
    zone,
    status,
    mealNote,
    sequence,
    timetable,
    constraints,
    recordedAt,
  ];
}

Iterable<SlotId> _slotIds(TimeRule rule) => switch (rule) {
  ClockRule(:final slots) => slots.map((one) => one.id),
  FixedHoursRule(:final slots) => slots.map((one) => one.id),
  DatesRule(:final slots) => slots.map((one) => one.slot.id),
  ElapsedHoursRule(:final slot) ||
  SinceLastRule(:final slot) ||
  AfterPreviousRule(:final slot) ||
  EventRule(:final slot) ||
  AsNeededRule(:final slot) => [slot.id],
};

/// Мястото на лекарството в поредица, от 1.
final class SequencePlace extends Value {
  const SequencePlace({required this.id, required this.position});

  final SequenceId id;
  final int position;

  @override
  List<Object?> get props => [id, position];
}

/// Граница, въведена от човека по указание. Само се пази и не мести приеми.
sealed class PlanConstraint extends Value {
  const PlanConstraint();
}

/// Поне [minutes] минути от прием по друг план. Него може вече да го няма.
final class DistanceFromPlan extends PlanConstraint {
  DistanceFromPlan({required this.other, required this.minutes});

  final PlanId other;
  final int minutes;

  @override
  List<Object?> get props => [other, minutes];
}

final class MaxPerDay extends PlanConstraint {
  MaxPerDay({required this.count});

  final int count;

  @override
  List<Object?> get props => [count];
}

final class MinBetween extends PlanConstraint {
  MinBetween({required this.minutes});

  final int minutes;

  @override
  List<Object?> get props => [minutes];
}

final class OnTimeWindow extends PlanConstraint {
  OnTimeWindow({required this.minutes});

  final int minutes;

  @override
  List<Object?> get props => [minutes];
}

enum ActivityKind { exercise, therapy, measurement }

/// Упражнение, терапия или измерване. Записва го приложението.
final class Activity extends PlanRecord {
  const Activity({
    required this.id,
    required this.person,
    required this.kind,
    required this.name,
    this.instructions,
    required super.recordedAt,
  });

  final ActivityId id;
  final PersonId person;
  final ActivityKind kind;
  final String name;
  final String? instructions;

  @override
  List<Object?> get props => [id, person, kind, name, instructions, recordedAt];
}

/// Скриване и връщане на човек. Спира плановете му, без да пипа версиите им.
final class PersonStop extends PlanRecord {
  const PersonStop({
    required this.id,
    required this.person,
    required this.stoppedFrom,
    this.resumedFrom,
    required super.recordedAt,
  });

  final PersonStopId id;
  final PersonId person;
  final Moment stoppedFrom;

  /// Празно, докато е скрит. При преместен часовник може да не е след
  /// [stoppedFrom].
  final Moment? resumedFrom;

  @override
  List<Object?> get props => [id, person, stoppedFrom, resumedFrom, recordedAt];
}

/// Часовете за частите от деня на един човек от даден момент.
final class DayPartHours extends PlanRecord {
  const DayPartHours({
    required this.id,
    required this.person,
    required this.changeNumber,
    required this.effectiveFrom,
    required this.hours,
    required super.recordedAt,
  });

  final DayPartHoursId id;
  final PersonId person;

  /// Расте за човека.
  final int changeNumber;
  final Moment effectiveFrom;
  final HoursSet hours;

  @override
  List<Object?> get props => [
    id,
    person,
    changeNumber,
    effectiveFrom,
    hours,
    recordedAt,
  ];
}

/// Часовете в делник и в почивен ден и кои дни са почивни.
final class HoursSet extends Value {
  HoursSet({
    required this.workday,
    required this.restDay,
    required Set<Weekday> restDays,
  }) : restDays = Set.unmodifiable(restDays);

  final FourHours workday;
  final FourHours restDay;
  final Set<Weekday> restDays;

  @override
  List<Object?> get props => [workday, restDay, restDays];
}

/// По един час за всяка част от деня.
final class FourHours extends Value {
  const FourHours({
    required this.morning,
    required this.noon,
    required this.evening,
    required this.bedtime,
  });

  final LocalTime morning;
  final LocalTime noon;
  final LocalTime evening;
  final LocalTime bedtime;

  @override
  List<Object?> get props => [morning, noon, evening, bedtime];
}
