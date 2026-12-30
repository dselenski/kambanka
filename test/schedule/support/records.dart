import 'package:schedule/schedule.dart';

import 'walk.dart';
import 'walk_sequence.dart';
import 'wall_clock.dart';

/// Предвидими номера: `id-1`, `id-2` и нататък.
final class Ids implements IdSource {
  Ids([this.count = 0]);

  int count;

  @override
  String newId() => 'id-${++count}';
}

/// Записаното в паметта. Същото прави `PlanStore` на приемните тестове, но
/// неговият файл внася `flutter_test`, а оттук чете и `tool/`, което се пуска
/// без Flutter.
final class Records {
  var _all = const <PlanRecord>[];
  late PlanSet set = _setOf(_all);

  /// Невъзможен запис се проваля, преди да е сменил нещо.
  void append(List<PlanRecord> records) {
    final resumed = {for (final one in records.whereType<PersonStop>()) one.id};
    _replace([
      for (final one in _all)
        if (one is! PersonStop || !resumed.contains(one.id)) one,
      ...records,
    ]);
  }

  /// „Изтрий завинаги“.
  void delete(PlanId plan) => _replace([
    for (final one in _all)
      if (!(one is PlanHead && one.id == plan) &&
          !(one is PlanVersion && one.plan == plan))
        one,
  ]);

  void _replace(List<PlanRecord> records) {
    set = _setOf(records);
    _all = records;
  }

  static PlanSet _setOf(List<PlanRecord> records) {
    final versions = <PlanId, List<PlanVersion>>{};
    for (final one in records.whereType<PlanVersion>()) {
      (versions[one.plan] ??= []).add(one);
    }
    return PlanSet(
      plans: [
        for (final head in records.whereType<PlanHead>())
          Plan(head: head, versions: versions[head.id] ?? const []),
      ],
      activities: [...records.whereType<Activity>()],
      hours: [...records.whereType<DayPartHours>()],
      stops: [...records.whereType<PersonStop>()],
    );
  }
}

PlanId planOf(DueKey key) => key.plan;

/// Точно приемите, които К6 иска за смятане от [from] нататък: петте заявки.
/// [isChange] е за `check`, `preview` и `change`: те искат повече дни назад.
List<LastIntake> neededIntakes(
  PlanSet set,
  List<LastIntake> history,
  int from,
  KnownZones zones, {
  bool isChange = false,
}) {
  final since = from - (isChange ? 5 : 1) * dayMs;
  final byPlan = <PlanId, List<LastIntake>>{};
  for (final one in history) {
    (byPlan[one.plan] ??= []).add(one);
  }
  final needed = Set<LastIntake>.identity();
  for (final plan in set.plans) {
    final own = byPlan[plan.head.id];
    if (own == null) continue;
    needed
      ..addAll(own.where((one) => _isOpen(one) || _hourOf(one) >= since))
      ..addAll(isChange ? _ofLastDay(plan, own, zones) : const [])
      ..addAll(_forSinceLast(plan, own))
      ..addAll(_forCount(plan, own, zones))
      ..addAll(_forNumbers(own));
  }
  for (final plans in sequencesOf(set)) {
    needed.addAll(_forSequence(plans, byPlan));
  }
  return [
    for (final one in history)
      if (needed.contains(one)) one,
  ];
}

bool _isOpen(LastIntake one) => one.state is Waiting || one.state is Snoozed;

/// Часът на приема, а при „Друг прием“ кога е взет.
int _hourOf(LastIntake one) => switch (one) {
  LastIntake(:final plannedAt?) => plannedAt.ms,
  LastIntake(state: Taken(:final takenAt)) => takenAt.ms,
  _ => one.recordedAt.ms,
};

/// Заявка 2: всички от последния ден на плана с отговорен прием.
Iterable<LastIntake> _ofLastDay(
  Plan plan,
  List<LastIntake> own,
  KnownZones zones,
) {
  LocalDate dayOf(LastIntake one) => switch (one.key) {
    DatedKey(:final date) => date,
    _ =>
      zones
          .clockOf(
            (plan.versions.where((it) => it.id == one.version).firstOrNull ??
                    plan.versions.last)
                .zone,
          )
          .dateAt(_hourOf(one)),
  };
  final byDay = <LocalDate, List<LastIntake>>{};
  for (final one in own) {
    if (one.key != null) (byDay[dayOf(one)] ??= []).add(one);
  }
  if (byDay.isEmpty) return const [];
  return byDay[byDay.keys.reduce((a, b) => a.isAfter(b) ? a : b)]!;
}

/// Часът, от който се брои при „според последния прием“ (BR5.5).
int _countedFrom(LastIntake one) => switch (one.state) {
  Taken(:final takenAt) => takenAt.ms,
  _ => (one.countFrom ?? one.plannedAt ?? one.recordedAt).ms,
};

Iterable<TimeRule> _rulesOf(Plan plan) => plan.versions
    .expand((one) => one.timetable?.phases ?? const <Phase>[])
    .whereType<IntakePhase>()
    .map((one) => one.rule);

LastIntake? _latest(Iterable<LastIntake> intakes, int Function(LastIntake) by) {
  LastIntake? found;
  for (final one in intakes) {
    if (found == null || by(one) > by(found)) found = one;
  }
  return found;
}

/// Заявка 3: последният взет и последният затворен.
Iterable<LastIntake> _forSinceLast(Plan plan, List<LastIntake> own) => [
  if (_rulesOf(plan).any((one) => one is SinceLastRule)) ...[
    ?_latest(own.where((one) => one.state is Taken), _countedFrom),
    ?_latest(
      own.where((one) => one.state is! Waiting && one.state is! Snoozed),
      _countedFrom,
    ),
  ],
];

/// Заявка 3: при край по брой всички от деня преди началото на броенето, а при
/// „според последния прием“ всички на плана: ранните приеми също се броят.
Iterable<LastIntake> _forCount(
  Plan plan,
  List<LastIntake> own,
  KnownZones zones,
) {
  final cancelled = {for (final one in plan.versions) ...one.cancels};
  final starts = [
    for (final version in plan.versions)
      if (!cancelled.contains(version.id))
        for (final phase in version.timetable?.phases ?? const <Phase>[])
          if (phase case IntakePhase(end: CountEnd(:final countFrom)))
            countFrom?.ms ??
                zones
                    .clockOf(version.zone)
                    .momentOf(
                      version.timetable!.startDate,
                      const LocalTime(0, 0),
                    ),
  ];
  if (starts.isEmpty) return const [];
  if (_rulesOf(plan).any((one) => one is SinceLastRule)) return own;
  final start = starts.reduce((a, b) => a < b ? a : b) - dayMs;
  return own.where((one) => _hourOf(one) >= start);
}

/// Заявка 4: приемът с най-голям номер.
Iterable<LastIntake> _forNumbers(List<LastIntake> own) => [
  ?_latest(
    own.where((one) => one.key is NumberedKey),
    (one) => (one.key! as NumberedKey).ordinal,
  ),
];

/// Заявка 5: последните две повторения и всяко по-старо, в което някое от
/// лекарствата няма запис.
Iterable<LastIntake> _forSequence(
  List<Plan> plans,
  Map<PlanId, List<LastIntake>> byPlan,
) {
  final rounds = <LocalDate, Map<PlanId, LastIntake>>{};
  for (final plan in plans) {
    for (final one in byPlan[plan.head.id] ?? const <LastIntake>[]) {
      if (one.key case DatedKey(:final date)) {
        (rounds[date] ??= {})[plan.head.id] = one;
      }
    }
  }
  final dates = rounds.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final (index, date) in dates.indexed)
      if (index < 2 || rounds[date]!.length < plans.length)
        ...rounds[date]!.values,
  ];
}

/// Последната неотменена версия с минало начало, а без такава първата.
PlanVersion effectiveVersion(Plan plan, int now) {
  final live = liveVersions(plan);
  return live.lastWhere(
    (one) => one.effectiveFrom.ms <= now,
    orElse: () => live.first,
  );
}

bool hasUpcoming(Plan plan, int now) =>
    liveVersions(plan).any((one) => one.effectiveFrom.ms > now);

/// Записаната версия, както би стояла на екрана за промяна: празно „избрано“.
PlanDraft draftOfVersion(Plan plan, PlanVersion version, ZoneId phoneZone) =>
    PlanDraft(
      plan: plan.head.id,
      person: plan.head.person,
      zone: phoneZone,
      mealNote: version.mealNote,
      phases: [
        for (final phase in version.timetable?.phases ?? const <Phase>[])
          switch (phase) {
            IntakePhase(:final end, :final rule) => DraftIntakes(
              end: _draftEnd(end),
              rule: _draftRule(rule),
            ),
            RestPhase(:final end) => DraftRest(end: _draftDayEnd(end)),
          },
      ],
      repeats: version.timetable?.repeats ?? false,
      constraints: version.constraints,
    );

DraftEnd _draftEnd(PhaseEnd end) => switch (end) {
  NoEnd() => const DraftNoEnd(),
  CountEnd(:final count) => DraftCount(count: count),
  PackageEmptyEnd() => const DraftPackageEmpty(),
  final DayEnd end => _draftDayEnd(end),
};

DraftDayEnd _draftDayEnd(DayEnd end) => switch (end) {
  DaysEnd(:final days) => DraftDays(days: days),
  DateEnd(:final lastDate) => DraftDate(lastDate: lastDate),
};

DraftDose _draftDose(Dose? dose) => switch (dose) {
  null => const DraftNoDose(),
  DoseAtIntake() => const DraftDoseAtIntake(),
  AmountDose(:final amount, :final measure) => DraftAmountDose(
    numerator: amount.numerator,
    denominator: amount.denominator,
    measure: measure,
  ),
};

DraftRule _draftRule(TimeRule rule) => switch (rule) {
  ClockRule(:final days, :final slots) => DraftClock(
    days: switch (days) {
      EveryDay() => const DraftEveryDay(),
      OnWeekdays(:final weekdays) => DraftOnWeekdays(weekdays: weekdays),
      EveryNDays(:final every, :final anchorDate) => DraftEveryNDays(
        every: every,
        anchorDate: anchorDate,
      ),
      EveryNWeeks(:final every, :final weekdays, :final anchorDate) =>
        DraftEveryNWeeks(
          every: every,
          weekdays: weekdays,
          anchorDate: anchorDate,
        ),
      EveryNMonths(:final every, :final anchorDate) => DraftEveryNMonths(
        every: every,
        anchorDate: anchorDate,
      ),
    },
    slots: [
      for (final one in slots)
        DraftSlot(
          at: one.at,
          dose: switch (one.dose) {
            SameDose(:final dose) => DraftSameDose(dose: _draftDose(dose)),
            DoseByDay(:final doses) => DraftDoseByDay(
              doses: [for (final dose in doses) _draftDose(dose)],
            ),
          },
          weekdays: one.weekdays,
          details: one.details,
        ),
    ],
  ),
  FixedHoursRule(:final interval, :final firstTime, :final slots) =>
    DraftEveryHours(
      everyMinutes: interval.hours * 60,
      firstTime: firstTime,
      dose: _draftDose(slots.first.dose),
      details: slots.first.details,
    ),
  ElapsedHoursRule(:final everyMinutes, :final firstTime, :final slot) =>
    DraftEveryHours(
      everyMinutes: everyMinutes,
      firstTime: firstTime,
      dose: _draftDose(slot.dose),
      details: slot.details,
    ),
  SinceLastRule(:final everyMinutes, :final slot) => DraftSinceLast(
    everyMinutes: everyMinutes,
    dose: _draftDose(slot.dose),
    details: slot.details,
  ),
  AfterPreviousRule(:final waitMinutes, :final slot) => DraftAfterPrevious(
    waitMinutes: waitMinutes,
    dose: _draftDose(slot.dose),
    details: slot.details,
  ),
  EventRule(
    :final event,
    :final offsetMinutes,
    :final windowStart,
    :final windowEnd,
    :final slot,
  ) =>
    DraftEvent(
      event: event,
      offsetMinutes: offsetMinutes,
      windowStart: windowStart,
      windowEnd: windowEnd,
      dose: _draftDose(slot.dose),
      details: slot.details,
    ),
  AsNeededRule(:final slot) => DraftAsNeeded(
    dose: _draftDose(slot.dose),
    details: slot.details,
  ),
  DatesRule(:final slots) => DraftDates(
    slots: [
      for (final DatedSlot(:slot, :dates) in slots)
        DraftDatedSlot(
          time: slot.time,
          dose: _draftDose(slot.dose),
          details: slot.details,
          dates: dates,
        ),
    ],
  ),
};
