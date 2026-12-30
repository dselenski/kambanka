import '../local_time.dart';
import 'dose.dart';
import 'keys.dart';
import 'value.dart';

/// Отговорът на смятането за период.
final class IntakeForecast extends Value {
  IntakeForecast({
    required List<DueIntake> intakes,
    List<DueIntake> expired = const [],
    required List<NotComputed> notComputed,
  }) : intakes = List.unmodifiable(intakes),
       expired = List.unmodifiable(expired),
       notComputed = List.unmodifiable(notComputed);

  /// По момент, после по план.
  final List<DueIntake> intakes;

  /// Приеми от свършило повторение, които няма да звънят и нямат отговор
  /// (BR5.4).
  final List<DueIntake> expired;
  final List<NotComputed> notComputed;

  @override
  List<Object?> get props => [intakes, expired, notComputed];
}

/// Защо план не може да се сметне (BR1.4).
enum NotComputedReason {
  needsFirstTime,
  eventRule,
  packageEmpty,
  unknownZone,
  zoneRangeMissing,

  /// Само от `next`: 10 години напред няма прием.
  searchLimit,
}

final class NotComputed extends Value {
  const NotComputed({required this.plan, required this.reason});

  final PlanId plan;
  final NotComputedReason reason;

  @override
  List<Object?> get props => [plan, reason];
}

/// Един сметнат прием.
final class DueIntake extends Value {
  const DueIntake({
    required this.key,
    required this.version,
    this.slot,
    required this.plannedAt,
    this.planDate,
    this.setTime,
    required this.zone,
    this.dose,
    this.nextIntakeAt,
    this.startedBy,
    this.followRule,
  });

  final DueKey key;
  final PlanVersionId version;

  /// Празно при ключ с номер.
  final SlotId? slot;
  final Moment plannedAt;

  /// Денят по плана (BR2.3).
  final LocalDate? planDate;

  /// Зададеният час; празен, когато се брои изминало време.
  final LocalTime? setTime;
  final ZoneId zone;
  final Dose? dose;

  /// Следващият прием по същия план (BR5.8).
  final Moment? nextIntakeAt;

  /// Приемът, от чийто отговор е сметнат часът (BR5.1, BR5.5).
  final DueKey? startedBy;
  final FollowRule? followRule;

  @override
  List<Object?> get props => [
    key,
    version,
    slot,
    plannedAt,
    planDate,
    setTime,
    zone,
    dose,
    nextIntakeAt,
    startedBy,
    followRule,
  ];
}

/// Как се насрочва следващият след отговор. Носи го картата (К1).
sealed class FollowRule extends Value {
  const FollowRule({required this.startsAfter});

  /// Приемът, който носи правилото.
  final DueKey startsAfter;
}

/// Следващите в поредица.
final class SequenceFollow extends FollowRule {
  SequenceFollow({
    required super.startsAfter,
    required List<FollowStep> steps,
    this.endsBefore,
  }) : steps = List.unmodifiable(steps);

  /// Всички неотговорени след приема, по ред.
  final List<FollowStep> steps;

  /// Новото начало на поредицата (BR5.4).
  final Moment? endsBefore;

  @override
  List<Object?> get props => [startsAfter, steps, endsBefore];
}

/// Следващият при „според последния прием“ (BR5.5).
final class IntervalFollow extends FollowRule {
  const IntervalFollow({
    required super.startsAfter,
    required this.version,
    required this.everyMinutes,
    this.newBase,
    this.later,
    this.endsAt,
    this.remaining,
  });

  /// Версията на следващия прием, а при нова основа нейната.
  final PlanVersionId version;
  final int everyMinutes;

  /// Когато следващият е по нова основа: началото ѝ и въведеният първи час.
  final ({Moment baseFrom, Moment notBefore})? newBase;

  /// По-късна версия със същата основа: откога важи и коя е.
  final ({Moment from, PlanVersionId version})? later;

  /// След него приеми няма.
  final Moment? endsAt;

  /// Колко приема остават при край по брой.
  final int? remaining;

  @override
  List<Object?> get props => [
    startsAfter,
    version,
    everyMinutes,
    newBase,
    later,
    endsAt,
    remaining,
  ];
}

/// Едно следващо лекарство в поредица. Полетата са като в К1.
final class FollowStep extends Value {
  const FollowStep({
    required this.key,
    required this.slot,
    required this.plan,
    required this.version,
    this.dose,
    required this.afterTakenMinutes,
    required this.afterMissedMinutes,
    this.nextIntakeAt,
  });

  final DueKey key;
  final SlotId slot;
  final PlanId plan;
  final PlanVersionId version;
  final Dose? dose;

  /// Минути след отговор „взето“.
  final int afterTakenMinutes;

  /// Минути след записа на пропуснат или без отговор.
  final int afterMissedMinutes;
  final Moment? nextIntakeAt;

  @override
  List<Object?> get props => [
    key,
    slot,
    plan,
    version,
    dose,
    afterTakenMinutes,
    afterMissedMinutes,
    nextIntakeAt,
  ];
}
