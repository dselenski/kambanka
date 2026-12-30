import '../model/keys.dart';
import '../model/records.dart';
import '../model/slots.dart';
import '../model/timetable.dart';
import '../rules/clock_times.dart';
import '../time/day_parts.dart';
import 'change_context.dart';

/// Началните часове за частите от деня на нов човек (BR2.4).
Proposal newPerson(ChangeContext context, PersonId person) => Proposal(
  records: [_hours(context, person, startHours)],
  effectiveFrom: context.now,
);

/// Нови часове за частите от деня: един запис, а версиите не се пипат
/// (BR6.12).
Proposal changeHours(ChangeContext context, PersonId person, HoursSet hours) {
  final before = context.rules.hoursAt(person, context.now);
  final affected = <PlanId>{};
  for (final version in versionsByDayPart(context, person)) {
    final isMoved = _rulesOf(version)
        .any((rule) => areTimesMoved(rule, before: before, after: hours));
    if (!isMoved) continue;
    affected.addAll([
      for (final one in sequenceOf(context, version))
        if (!isFinished(context, one)) one.plan,
    ]);
  }
  return Proposal(
    records: [_hours(context, person, hours)],
    effectiveFrom: context.now,
    affectedPlans: [
      for (final plan in context.plans.plans)
        if (affected.contains(plan.head.id)) plan.head.id,
    ],
  );
}

/// Действащите и предстоящите версии на човека, active или paused, с неминал
/// край и с място по част от деня.
///
/// Началният час на поредица остава от първото ѝ лекарство и след неговия курс
/// (BR5.9), затова то отпада чак когато са свършили всички.
List<PlanVersion> versionsByDayPart(ChangeContext context, PersonId person) => [
  for (final plan in context.plans.plans)
    if (plan.head.person == person)
      for (final version in {
        context.currentOf(plan.head.id),
        ...context.upcomingOf(plan.head.id),
      })
        if (version.status != PlanStatus.stopped &&
            _rulesOf(version).any(_hasDayPart) &&
            !sequenceOf(
              context,
              version,
            ).every((one) => isFinished(context, one)))
          version,
];

/// Версиите, които вървят заедно с [version]: в същата поредица и всички
/// действащи или всички предстоящи от същия момент, по позиция.
List<PlanVersion> sequenceOf(ChangeContext context, PlanVersion version) {
  final sequence = version.sequence?.id;
  if (sequence == null) return [version];
  final isCurrent = version == context.currentOf(version.plan);
  final found = {
    for (final one in context.rules.inSequence(sequence, context.now))
      if (isCurrent
          ? one == context.currentOf(one.plan)
          : one.effectiveFrom == version.effectiveFrom)
        one.plan: one,
  };
  return found.values.toList()
    ..sort((a, b) => a.sequence!.position.compareTo(b.sequence!.position));
}

/// Скриване: плановете спират, без да се пипат версиите им (BR6.10).
Proposal hidePerson(ChangeContext context, PersonId person) => Proposal(
  records: [
    // Вече скрит: няма какво да се запише.
    if (_openStop(context, person) == null)
      PersonStop(
        id: PersonStopId(context.ids.newId()),
        person: person,
        stoppedFrom: context.now,
        recordedAt: context.now,
      ),
  ],
  effectiveFrom: context.now,
);

/// Връщане: същият запис получава край.
Proposal showPerson(ChangeContext context, PersonId person) => Proposal(
  records: [
    if (_openStop(context, person) case final stop?)
      PersonStop(
        id: stop.id,
        person: person,
        stoppedFrom: stop.stoppedFrom,
        resumedFrom: context.now,
        recordedAt: stop.recordedAt,
      ),
  ],
  effectiveFrom: context.now,
);

PersonStop? _openStop(ChangeContext context, PersonId person) => context
    .plans
    .stops
    .where((one) => one.person == person && one.resumedFrom == null)
    .firstOrNull;

DayPartHours _hours(ChangeContext context, PersonId person, HoursSet hours) =>
    DayPartHours(
      id: DayPartHoursId(context.ids.newId()),
      person: person,
      changeNumber:
          1 +
          context.plans.hours
              .where((one) => one.person == person)
              .fold(
                0,
                (highest, one) =>
                    one.changeNumber > highest ? one.changeNumber : highest,
              ),
      effectiveFrom: context.now,
      hours: hours,
      recordedAt: context.now,
    );

bool isFinished(ChangeContext context, PlanVersion version) =>
    context.rules.isFinished(version, context.now);

List<TimeRule> _rulesOf(PlanVersion version) => [
  for (final phase in version.timetable?.phases ?? const <Phase>[])
    if (phase is IntakePhase) phase.rule,
];

bool _hasDayPart(TimeRule rule) =>
    rule is ClockRule && rule.slots.any((slot) => slot.at is PartOfDay);
