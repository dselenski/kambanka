import '../model/keys.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import 'change_context.dart';

/// „Пауза“ за плана или цялата поредица (BR6.8).
///
/// Предстояща поредица с други лекарства отпада за всички в нея и не се
/// записва пак (решение на архитекта, 30.12.2026).
Proposal pausePlan(ChangeContext context, PlanId plan) {
  final group = context.groupOf(plan);
  final companions = context.companionsOf(group);
  return _proposal(context, group, companions, [
    for (final one in group)
      ..._rerecorded(
        context,
        one,
        status: PlanStatus.paused,
        keepsUpcoming: companions.isEmpty,
      ),
  ], unchanged: context.dropUpcoming(companions));
}

/// „Спри“: предстоящото се отменя и не се записва пак (BR6.9).
Proposal stopPlan(ChangeContext context, PlanId plan) {
  final group = context.groupOf(plan);
  final companions = context.companionsOf(group);
  return _proposal(context, group, companions, [
    for (final one in group)
      context.again(
        context.currentOf(one),
        from: context.now,
        status: PlanStatus.stopped,
        cancels: _upcomingIds(context, one),
      ),
  ], unchanged: context.dropUpcoming(companions));
}

/// „Продължи“ (BR6.8). Предстоящата поредица остава, и за другите лекарства в
/// нея: състоянието ѝ е едно.
Proposal resumePlan(ChangeContext context, PlanId plan, Moment? firstAt) {
  final group = context.groupOf(plan);
  if (firstAt != null) {
    final zone = context.currentOf(plan).zone;
    if (context.firstAtProblem(firstAt, zone: zone) case final problem?) {
      return Proposal(problems: [problem]);
    }
  }
  final companions = [
    for (final one in context.companionsOf(group))
      if (context
          .upcomingOf(one)
          .any((later) => later.status == PlanStatus.paused))
        one,
  ];
  return _proposal(context, group, companions, [
    for (final one in group)
      ..._rerecorded(
        context,
        one,
        status: PlanStatus.active,
        base: (firstAt: firstAt),
      ),
    for (final one in companions)
      ..._rerecorded(
        context,
        one,
        status: PlanStatus.active,
        keepsCurrent: true,
      ),
  ]);
}

/// Първи час при „според последния прием“, който го чака (BR5.6).
Proposal setFirstTime(ChangeContext context, PlanId plan, Moment firstAt) {
  final current = context.currentOf(plan);
  if (_sinceLastOf(current) == null) {
    throw ArgumentError('Графикът не е „според последния прием“.');
  }
  if (context.firstAtProblem(firstAt, zone: current.zone) case final problem?) {
    return Proposal(problems: [problem]);
  }
  return _proposal(
    context,
    [plan],
    const [],
    [..._rerecorded(context, plan, base: (firstAt: firstAt))],
  );
}

/// [unchanged] са копията, които само махат предстоящото на [companions].
Proposal _proposal(
  ChangeContext context,
  List<PlanId> group,
  List<PlanId> companions,
  List<PlanVersion> versions, {
  List<PlanVersion> unchanged = const [],
}) => Proposal(
  records: [...versions, ...unchanged],
  unchanged: {for (final one in unchanged) one.id},
  effectiveFrom: context.now,
  cancelsUpcomingFrom: context.firstUpcomingOf([...group, ...companions]),
);

List<PlanVersionId> _upcomingIds(ChangeContext context, PlanId plan) => [
  for (final one in context.upcomingOf(plan)) one.id,
];

/// Действащата версия пак от сега, а всяка предстояща от своето начало.
///
/// При спряна действаща версия и предстояща се записва само предстоящата, и
/// отмяната е в нея. Така е и когато действаща още няма заради върнат
/// часовник. С [base] се сменя първият час при „според последния прием“, а с
/// [keepsCurrent] действащата версия не се пипа.
List<PlanVersion> _rerecorded(
  ChangeContext context,
  PlanId plan, {
  PlanStatus? status,
  ({Moment? firstAt})? base,
  bool keepsUpcoming = true,
  bool keepsCurrent = false,
}) {
  // Състоянието важи веднага, и когато поредицата е без първото си лекарство;
  // остава ли само една версия, тя е онази с часа и дните.
  final current = keepsUpcoming
      ? context.actingOf(plan)
      : context.currentOf(plan);
  final upcoming = context.upcomingOf(plan);
  final cancels = _upcomingIds(context, plan);
  final isOnlyUpcoming =
      upcoming.isNotEmpty &&
      (keepsCurrent ||
          current.status == PlanStatus.stopped ||
          context.isWaiting(plan) ||
          upcoming.contains(current));
  if (!keepsUpcoming && isOnlyUpcoming) {
    // Състоянието се помни и без график: със стария си график спрян план би
    // тръгнал пак след „Продължи“ (решение на архитекта, 30.12.2026).
    final version = context.withoutUpcoming(plan, status: status);
    return [
      upcoming.contains(current)
          ? version
          : ChangeContext.withoutSchedule(version),
    ];
  }

  final old = _sinceLastOf(current);
  PlanVersion copy(PlanVersion version, Moment from, {required bool isFirst}) {
    final rule = _sinceLastOf(version);
    // Предстоящата взима новия първи час само когато е пренасяла стария.
    final isCarried =
        identical(version, current) ||
        rule != null &&
            old != null &&
            rule.countFrom == old.countFrom &&
            rule.everyMinutes == old.everyMinutes &&
            // Друго име на зоната със същия час пази мястото (BR6.6).
            (version.zone == current.zone || rule.slot.id == old.slot.id);
    final again = context.again(
      version,
      from: from,
      // Спрян план не става активен или на пауза без нов график (BR6.9).
      status: version.status == PlanStatus.stopped ? null : status,
      cancels: isFirst ? cancels : const [],
    );
    return base == null || rule == null || !isCarried
        ? again
        : _withFirstTime(context, again, base.firstAt);
  }

  final again = [if (!isOnlyUpcoming) current, if (keepsUpcoming) ...upcoming];
  return [
    for (final (index, version) in again.indexed)
      copy(
        version,
        index == 0 && !isOnlyUpcoming ? context.now : version.effectiveFrom,
        isFirst: index == 0,
      ),
  ];
}

SinceLastRule? _sinceLastOf(PlanVersion version) => [
  for (final phase in version.timetable?.phases ?? const <Phase>[])
    if (phase case IntakePhase(:final SinceLastRule rule)) rule,
].firstOrNull;

/// Същата версия с друг първи час. Ден 1 се мести само по-рано, за да не се
/// изгуби приемът.
PlanVersion _withFirstTime(
  ChangeContext context,
  PlanVersion version,
  Moment? firstAt,
) {
  final Timetable(:startDate, :phases, :repeats) = version.timetable!;
  final first = firstAt == null
      ? null
      : context.clockOf(version.zone).dateAt(firstAt);
  return PlanVersion(
    id: version.id,
    plan: version.plan,
    changeNumber: version.changeNumber,
    effectiveFrom: version.effectiveFrom,
    cancels: version.cancels,
    zone: version.zone,
    status: version.status,
    mealNote: version.mealNote,
    sequence: version.sequence,
    timetable: Timetable(
      startDate: first != null && startDate.isAfter(first) ? first : startDate,
      phases: [
        for (final phase in phases)
          switch (phase) {
            IntakePhase(:final end, rule: final SinceLastRule rule) =>
              IntakePhase(
                end: end,
                rule: SinceLastRule(
                  everyMinutes: rule.everyMinutes,
                  countFrom: firstAt,
                  slot: rule.slot,
                ),
              ),
            _ => phase,
          },
      ],
      repeats: repeats,
    ),
    constraints: version.constraints,
    recordedAt: version.recordedAt,
  );
}
