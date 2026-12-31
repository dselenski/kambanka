import '../local_time.dart';
import 'keys.dart';
import 'records.dart';
import 'value.dart';

/// Какво ще се запише и какво трябва да се каже преди това.
final class ChangeOutcome extends Value {
  ChangeOutcome({
    required List<PlanRecord> records,
    required List<ScheduleProblem> problems,
    this.effectiveFrom,
    this.suggestedFirstAt,
    List<PlanId> affectedPlans = const [],
    this.movedToNextDay = false,
    this.cancelsUpcomingFrom,
    this.sequenceFinishesOld = false,
  }) : records = List.unmodifiable(records),
       problems = List.unmodifiable(problems),
       affectedPlans = List.unmodifiable(affectedPlans);

  /// Записват се наведнъж. При проблем списъкът е празен.
  final List<PlanRecord> records;
  final List<ScheduleProblem> problems;
  final Moment? effectiveFrom;

  /// Начална стойност за първия час при „според последния прием“ (BR5.6).
  final Moment? suggestedFirstAt;

  /// Плановете, чиито приеми се местят.
  final List<PlanId> affectedPlans;
  final bool movedToNextDay;

  /// Откога беше предстоящата промяна, която отпада; най-ранното начало.
  final Moment? cancelsUpcomingFrom;

  /// Започнато повторение се довършва по стария план (BR5.3).
  final bool sequenceFinishesOld;

  @override
  List<Object?> get props => [
    records,
    problems,
    effectiveFrom,
    suggestedFirstAt,
    affectedPlans,
    movedToNextDay,
    cancelsUpcomingFrom,
    sequenceFinishesOld,
  ];
}

/// Кодовете на проблемите. [unknownZone] и [zoneRangeMissing] не са за човека:
/// приложението взима нова таблица и опитва пак.
enum ProblemCode {
  noDays,
  noTimes,
  noInterval,
  noFirstTime,
  noWait,
  noEnd,
  noFirstDay,
  firstDayPassed,
  endBeforeStart,
  noIntakes,
  sameTime,
  sequenceTooLong,
  sequenceTooShort,
  sequenceFirstNotClock,
  restInSequence,
  sinceLastPhases,
  changeDatePassed,
  zoneFromToday,
  outOfRange,
  unknownZone,
  zoneRangeMissing,
}

/// Какво пречи на записа.
final class ScheduleProblem extends Value {
  ScheduleProblem({
    required this.code,
    required this.field,
    this.draft,
    this.range,
    List<PlanId> plans = const [],
    List<SlotId> slots = const [],
    List<int> draftSlots = const [],
  }) : plans = List.unmodifiable(plans),
       slots = List.unmodifiable(slots),
       draftSlots = List.unmodifiable(draftSlots);

  final ProblemCode code;

  /// Името на полето, което екранът посочва.
  final String field;

  /// Номерът на черновата с проблема, от 0.
  final int? draft;

  /// Двете граници при [ProblemCode.outOfRange].
  final AllowedRange? range;

  /// Засегнатите планове: при [ProblemCode.sameTime] и
  /// [ProblemCode.sequenceTooLong] от смяна на часовете, а при
  /// [ProblemCode.noIntakes] лекарството, което губи приемите си и няма
  /// чернова.
  final List<PlanId> plans;

  /// Двете места при [ProblemCode.sameTime] от смяна на часовете.
  final List<SlotId> slots;

  /// Двете места при [ProblemCode.sameTime] в чернова: номерата им, от 0.
  final List<int> draftSlots;

  @override
  List<Object?> get props => [
    code,
    field,
    draft,
    range,
    plans,
    slots,
    draftSlots,
  ];
}

/// Позволените стойности на едно поле, с двете граници включително.
sealed class AllowedRange extends Value {
  const AllowedRange();
}

final class NumberRange extends AllowedRange {
  const NumberRange({
    required this.min,
    required this.max,
    this.isAboveMin = false,
  });

  final int min;
  final int max;

  /// Стойността е над [min], а не от него нататък: дозата е над 0.
  final bool isAboveMin;

  @override
  List<Object?> get props => [min, max, isAboveMin];
}

final class DateRange extends AllowedRange {
  const DateRange({required this.min, required this.max});

  final LocalDate min;
  final LocalDate max;

  @override
  List<Object?> get props => [min, max];
}
