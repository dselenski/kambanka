import '../changes/schedule_edit.dart';
import '../local_time.dart';
import '../model/keys.dart';
import '../model/limits.dart';
import '../model/outcome.dart';
import '../model/plan_set.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import '../rules/schedule_rules.dart';

/// Невъзможните версии сред [records], точно преди да се върнат за запис.
///
/// Въведеното вече е проверено, затова тук не бива да се намира нищо. Проверката
/// пази записът да не излезе невъзможен заради случай, който смятането не е
/// предвидило: такъв график не би звънял, без някой да разбере. Графикът на
/// версия, която само повтаря записана, не се гледа, за да не спира „Пауза“ и
/// „Спри“.
List<ScheduleProblem> checkRecords(
  PlanSet plans,
  ScheduleRules rules,
  List<PlanRecord> records,
) {
  final stored = {for (final one in plans.plans) one.head.id: one.versions};
  final fresh = [
    for (final one in records.whereType<PlanVersion>())
      if (!(stored[one.plan] ?? const []).any(
        (old) => old.sequence == one.sequence && old.timetable == one.timetable,
      ))
        one,
  ];
  if (fresh.isEmpty) return const [];
  final after = rules.withRecords(records);
  final ids = {
    ...stored.keys,
    for (final one in records.whereType<PlanHead>()) one.id,
  };
  return {
    for (final one in fresh) ...[?_ruleProblem(one), ?_dateProblem(one)],
    for (final (id, from) in {
      for (final one in fresh)
        if (one.sequence case final place?) (place.id, one.effectiveFrom),
    })
      if (!_isWhole(after, ids, id, from))
        ScheduleProblem(code: ProblemCode.sequenceTooShort, field: 'phases'),
  }.toList();
}

/// Правилото според мястото: първото в поредица е по часовник, следващите са
/// „след предишното“, а извън поредица предишно няма (BR7.4).
ScheduleProblem? _ruleProblem(PlanVersion version) {
  final rules = [
    for (final phase in version.timetable?.phases ?? const <Phase>[])
      if (phase is IntakePhase) phase.rule,
  ];
  final (code, field) = switch (version.sequence?.position) {
    null when rules.any((one) => one is AfterPreviousRule) => (
      ProblemCode.sequenceTooShort,
      'phases',
    ),
    1 when rules.isEmpty || !rules.every((one) => one is ClockRule) => (
      ProblemCode.sequenceFirstNotClock,
      'phases',
    ),
    final position?
        when position != 1 &&
            (rules.isEmpty ||
                !rules.every((one) => one is AfterPreviousRule)) =>
      (ProblemCode.noWait, 'waitMinutes'),
    _ => (null, ''),
  };
  return code == null ? null : ScheduleProblem(code: code, field: field);
}

/// Всяка записана дата, и сметнатата, трябва да може да се пази.
ScheduleProblem? _dateProblem(PlanVersion version) {
  final timetable = version.timetable;
  if (timetable == null) return null;
  final range = ScheduleLimits.storedDates;
  final dates = <LocalDate>[
    timetable.startDate,
    ...anchorsOf(timetable),
    for (final phase in timetable.phases) ...[
      ?switch (phase) {
        IntakePhase(:final end) => _lastDateOf(end),
        RestPhase(:final end) => _lastDateOf(end),
      },
      if (phase case IntakePhase(rule: DatesRule(:final slots)))
        for (final one in slots) ...one.dates,
    ],
  ];
  return dates.any((one) => one.isAfter(range.max) || range.min.isAfter(one))
      ? ScheduleProblem(
          code: ProblemCode.outOfRange,
          field: 'days',
          range: range,
        )
      : null;
}

LocalDate? _lastDateOf(PhaseEnd end) => switch (end) {
  DateEnd(:final lastDate) => lastDate,
  DaysEnd(:final lastDate) => lastDate,
  _ => null,
};

/// Дали от [from] в поредицата има поне две лекарства, на места 1, 2, 3 и така
/// нататък, без дупка и без повторение.
bool _isWhole(
  ScheduleRules rules,
  Set<PlanId> plans,
  SequenceId sequence,
  Moment from,
) {
  final positions = [
    for (final plan in plans)
      if (rules.versionsAt(plan, from).current case final version
          when version.effectiveFrom.ms <= from.ms &&
              version.sequence?.id == sequence)
        version.sequence!.position,
  ]..sort();
  return positions.length > 1 &&
      positions.indexed.every((one) => one.$2 == one.$1 + 1);
}
