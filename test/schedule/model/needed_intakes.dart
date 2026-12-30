import 'package:schedule/schedule.dart';

import '../support/wall_clock.dart';

/// Приемите точно по петте заявки за `LastIntakes` (К6), написани само по
/// договора: нито един повече. Отговорът трябва да е като с всички.
///
/// [from] е началото на периода, а при `check`, `preview` и `change`
/// ([forChange]) сегашният момент.
LastIntakes neededIntakes(
  PlanSet plans,
  List<LastIntake> all,
  KnownZones zones, {
  required int from,
  bool forChange = false,
}) {
  final needed = Set<LastIntake>.identity();
  for (final plan in plans.plans) {
    final own = [
      for (final one in all)
        if (one.plan == plan.head.id) one,
    ];
    if (own.isEmpty) continue;
    needed
      ..addAll(own.where(_isOpen))
      ..addAll(_recent(plan, own, zones, from: from, forChange: forChange))
      ..addAll(_forSinceLast(plan, own))
      ..addAll(_forCount(plan, own))
      ..addAll(_highest(own));
  }
  needed.addAll(_forSequences(plans, all, {...needed}));
  return LastIntakes(
    intakes: [
      for (final one in all)
        if (needed.contains(one)) one,
    ],
  );
}

bool _isOpen(LastIntake one) => one.state is Waiting || one.state is Snoozed;

/// Часът на приема; при „Друг прием“ е действителният.
int _hourOf(LastIntake one) => switch (one) {
  LastIntake(:final plannedAt?) => plannedAt.ms,
  LastIntake(state: Taken(:final takenAt)) => takenAt.ms,
  _ => one.recordedAt.ms,
};

/// Откога се брои следващият (BR5.5).
int _countedFrom(LastIntake one) => switch (one.state) {
  Taken(:final takenAt) => takenAt.ms,
  _ => one.countFrom?.ms ?? _hourOf(one),
};

/// Заявка 2.
Iterable<LastIntake> _recent(
  Plan plan,
  List<LastIntake> own,
  KnownZones zones, {
  required int from,
  required bool forChange,
}) {
  final since = from - (forChange ? 5 : 1) * dayMs;
  LocalDate dayOf(LastIntake one) {
    if (one.key case DatedKey(:final date)) return date;
    final version = plan.versions.firstWhere(
      (version) => version.id == one.version,
      orElse: () => plan.versions.last,
    );
    return zones.clockOf(version.zone).dateAt(_hourOf(one));
  }

  final days = [
    if (forChange)
      for (final one in own)
        if (one.key != null) dayOf(one),
  ]..sort();
  return own.where(
    (one) =>
        _hourOf(one) >= since || days.isNotEmpty && dayOf(one) == days.last,
  );
}

Iterable<IntakePhase> _phasesOf(Plan plan) => plan.versions
    .expand((one) => one.timetable?.phases ?? const <Phase>[])
    .whereType<IntakePhase>();

bool _isSinceLast(Plan plan) =>
    _phasesOf(plan).any((one) => one.rule is SinceLastRule);

/// Заявка 3: последният взет и последният затворен.
Iterable<LastIntake> _forSinceLast(Plan plan, List<LastIntake> own) sync* {
  if (!_isSinceLast(plan)) return;
  final closed = own.where((one) => !_isOpen(one)).toList()
    ..sort((a, b) => _countedFrom(a).compareTo(_countedFrom(b)));
  yield* closed.reversed.take(1);
  yield* closed.reversed.where((one) => one.state is Taken).take(1);
}

/// Заявка 3 при край по брой: всички от деня преди началото на броенето, а
/// когато планът е бил „според последния прием“, всички негови.
Iterable<LastIntake> _forCount(Plan plan, List<LastIntake> own) {
  final starts = [
    for (final version in plan.versions)
      for (final phase in version.timetable?.phases ?? const <Phase>[])
        if (phase case IntakePhase(end: CountEnd(:final countFrom)))
          (countFrom ?? version.effectiveFrom).ms,
  ]..sort();
  if (starts.isEmpty) return const [];
  if (_isSinceLast(plan)) return own;
  return own.where((one) => _hourOf(one) >= starts.first - dayMs);
}

/// Заявка 4.
Iterable<LastIntake> _highest(List<LastIntake> own) {
  final numbered = own.where((one) => one.key is NumberedKey).toList()
    ..sort(
      (a, b) => (a.key! as NumberedKey).ordinal.compareTo(
        (b.key! as NumberedKey).ordinal,
      ),
    );
  return numbered.reversed.take(1);
}

/// Заявка 5: последните две повторения, всяко по-старо, в което някое от
/// лекарствата няма запис, и цялото повторение на всеки прием от [given], тоест
/// от другите заявки.
Iterable<LastIntake> _forSequences(
  PlanSet plans,
  List<LastIntake> all,
  Set<LastIntake> given,
) sync* {
  final members = <SequenceId, Set<PlanId>>{};
  // Поредицата на всяка версия: прием на излязло лекарство не е повторение.
  final sequenceOf = <PlanVersionId, SequenceId>{};
  for (final plan in plans.plans) {
    for (final version in plan.versions) {
      if (version.sequence case final place?) {
        (members[place.id] ??= {}).add(plan.head.id);
        sequenceOf[version.id] = place.id;
      }
    }
  }
  for (final MapEntry(key: sequence, value: meds) in members.entries) {
    final rounds = <LocalDate, List<LastIntake>>{};
    for (final one in all) {
      if (one.key case DatedKey(:final date)
          when sequenceOf[one.version] == sequence) {
        (rounds[date] ??= []).add(one);
      }
    }
    final days = rounds.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final (index, date) in days.indexed) {
      final round = rounds[date]!;
      if (index < 2 ||
          round.length < meds.length ||
          round.any(given.contains)) {
        yield* round;
      }
    }
  }
}
