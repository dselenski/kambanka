import '../changes/change_context.dart';
import '../changes/person_changes.dart';
import '../changes/schedule_edit.dart';
import '../local_time.dart';
import '../model/draft.dart';
import '../model/keys.dart';
import '../model/limits.dart';
import '../model/outcome.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import '../rules/clock_times.dart';
import '../rules/schedule_rules.dart';
import '../time/zone_clock.dart';

/// Невъзможните графици сред предложените (BR7.2 до BR7.4). Лекарство, което
/// човекът не е сменил, само участва в сбора на поредицата.
List<ScheduleProblem> checkPossible(ChangeContext context, Proposal proposal) {
  final rules = proposal.rules!;
  return {
    for (final one in proposal.schedules)
      if (one.index != null) ..._checkOne(context, rules, one),
    ..._checkSequences(rules, proposal.schedules),
  }.toList();
}

Iterable<ScheduleProblem> _checkOne(
  ChangeContext context,
  ScheduleRules rules,
  ProposedSchedule one,
) sync* {
  final version = one.version;
  final timetable = version.timetable;
  if (timetable == null) return;
  final clock = context.clockOf(version.zone);
  final today = clock.dateAt(context.now);

  yield* _sameTimes(rules, one, timetable);
  // Краят на свършилото лекарство е минал, преди човекът да смени другите.
  if (one.staysFinished) return;
  if (_hasPhaseOverBeforeStart(
    one,
    timetable,
    clock.dateAt(version.effectiveFrom),
  )) {
    yield ScheduleProblem(
      code: ProblemCode.endBeforeStart,
      field: 'lastDate',
      draft: one.index,
    );
    return;
  }
  final impossible = one.isNew
      ? _impossibleNew(context, rules, one, timetable, clock, today)
      : _impossibleChange(one, timetable, clock, today);
  if (impossible != null) yield impossible;
}

/// При няколко фази: дали някоя свършва преди деня, в който започва (BR7.2).
///
/// Всяка започва в деня след края на предишната (BR4.6). След край по брой той
/// не се знае предварително. Непипната фаза с минал край не пречи.
bool _hasPhaseOverBeforeStart(
  ProposedSchedule one,
  Timetable timetable,
  LocalDate from,
) {
  if (timetable.phases.length < 2) return false;
  final old = one.was?.phases ?? const <DraftPhase>[];
  LocalDate? start = timetable.startDate;
  for (final (index, phase) in timetable.phases.indexed) {
    final end = switch (phase) {
      IntakePhase(:final end) => end,
      RestPhase(:final end) => end,
    };
    switch (end) {
      case DateEnd(:final lastDate):
        final isKept =
            index < old.length &&
            switch (old[index]) {
                  DraftIntakes(:final end) => end,
                  DraftRest(:final end) => end,
                } ==
                DraftDate(lastDate: lastDate);
        // Часовете за днес може да са минали; краят пак може да е днес.
        final first = index == 0 && start!.isAfter(from) ? from : start;
        if (!isKept && first != null && first.isAfter(lastDate)) return true;
        if (start == null || !start.isAfter(lastDate)) {
          start = lastDate.addDays(1);
        }
      case DaysEnd(:final days):
        start = start?.addDays(days);
      case NoEnd() || CountEnd() || PackageEmptyEnd():
        start = null;
    }
  }
  return false;
}

/// Нов график: първият ден, краят и поне един прием (BR4.7, BR7.2).
ScheduleProblem? _impossibleNew(
  ChangeContext context,
  ScheduleRules rules,
  ProposedSchedule one,
  Timetable timetable,
  ZoneClock clock,
  LocalDate today,
) {
  final version = one.version;
  ScheduleProblem problem(
    ProblemCode code,
    String field, {
    AllowedRange? range,
  }) =>
      ScheduleProblem(code: code, field: field, draft: one.index, range: range);

  final anchor = _anchorOf(timetable);
  if (anchor != null &&
      !one.isKeptCourse &&
      !one.knownAnchors.contains(anchor)) {
    // Денят е избран от човека, затова не се прескача мълчаливо.
    final isPassed =
        today.isAfter(anchor) ||
        anchor == today &&
            _haveAllPassed(
              rules.momentsOn(_startingOn(version, today), today),
              context.now,
            );
    if (isPassed) return problem(ProblemCode.firstDayPassed, 'anchorDate');
  }
  final last = _lastDateOf(timetable);
  if (last != null) {
    if (last.isAfter(ScheduleLimits.storedDates.max)) {
      return problem(
        ProblemCode.outOfRange,
        'days',
        range: ScheduleLimits.storedDates,
      );
    }
    final start = clock.dateAt(version.effectiveFrom);
    final isBefore = anchor != null
        ? anchor.isAfter(last)
        : start.isAfter(last) && timetable.startDate.isAfter(last);
    if (isBefore) return problem(ProblemCode.endBeforeStart, 'lastDate');
  }
  return rules.givesIntakes(version)
      ? null
      : problem(ProblemCode.noIntakes, 'phases');
}

/// Смяна: краят може да е и днес, а при избран по-късен ден най-рано денят
/// пред него (BR7.2).
ScheduleProblem? _impossibleChange(
  ProposedSchedule one,
  Timetable timetable,
  ZoneClock clock,
  LocalDate today,
) {
  if (!timetable.phases.any((phase) => phase is IntakePhase)) {
    return ScheduleProblem(
      code: ProblemCode.noIntakes,
      field: 'phases',
      draft: one.index,
    );
  }
  final last = _lastDateOf(timetable);
  if (last == null) return null;
  if (last.isAfter(ScheduleLimits.storedDates.max)) {
    return ScheduleProblem(
      code: ProblemCode.outOfRange,
      field: 'days',
      draft: one.index,
      range: ScheduleLimits.storedDates,
    );
  }
  final start = clock.dateAt(one.version.effectiveFrom);
  final earliest = one.isLaterDay ? start.addDays(-1) : today;
  return earliest.isAfter(last)
      ? ScheduleProblem(
          code: ProblemCode.endBeforeStart,
          field: 'lastDate',
          draft: one.index,
        )
      : null;
}

/// Същият график от избрания ден: ден 1 във версията вече го е прескочил,
/// когато часовете му са минали. Номерът е друг, за да не се намери записаната.
PlanVersion _startingOn(PlanVersion version, LocalDate day) => PlanVersion(
  id: PlanVersionId('${version.id.value}|probe'),
  plan: version.plan,
  changeNumber: version.changeNumber,
  effectiveFrom: version.effectiveFrom,
  zone: version.zone,
  status: version.status,
  sequence: version.sequence,
  timetable: Timetable(
    startDate: day,
    phases: version.timetable!.phases,
    repeats: version.timetable!.repeats,
  ),
  recordedAt: version.recordedAt,
);

bool _haveAllPassed(List<Moment> moments, Moment now) =>
    moments.isNotEmpty && moments.every((one) => one.ms < now.ms);

/// Избраният първи ден на първата фаза с прием, когато планът започва с нея.
LocalDate? _anchorOf(Timetable timetable) => switch (timetable.phases.first) {
  IntakePhase(rule: ClockRule(:final days)) => anchorOf(days),
  _ => null,
};

/// Последният ден, когато е записан: при една фаза или краят на последната.
LocalDate? _lastDateOf(Timetable timetable) => timetable.repeats
    ? null
    : switch (timetable.phases.last) {
        IntakePhase(end: DateEnd(:final lastDate)) ||
        RestPhase(end: DateEnd(:final lastDate)) => lastDate,
        IntakePhase(end: DaysEnd(:final lastDate)) ||
        RestPhase(end: DaysEnd(:final lastDate)) => lastDate,
        IntakePhase() => null,
      };

/// Два приема в един час, във всяка фаза поотделно (BR7.3).
Iterable<ScheduleProblem> _sameTimes(
  ScheduleRules rules,
  ProposedSchedule one,
  Timetable timetable,
) sync* {
  final hours = rules.hoursAt(one.person, one.version.effectiveFrom);
  for (final phase in timetable.phases.whereType<IntakePhase>()) {
    for (final (first, second) in sameTimeSlots(phase.rule, hours)) {
      yield ScheduleProblem(
        code: ProblemCode.sameTime,
        field: 'slots',
        draft: one.index,
        draftSlots: [first, second],
      );
    }
  }
}

/// Всяка поредица, в която има въведено, трябва да свършва преди следващото си
/// начало (BR7.4).
Iterable<ScheduleProblem> _checkSequences(
  ScheduleRules rules,
  List<ProposedSchedule> schedules,
) sync* {
  final groups = <SequenceId, List<ProposedSchedule>>{};
  for (final one in schedules) {
    if (one.version.sequence case final place?) {
      (groups[place.id] ??= []).add(one);
    }
  }
  for (final group in groups.values) {
    if (group.every((one) => one.index == null)) continue;
    final lead = group.first;
    if (isSequenceTooLong([
      for (final one in group) one.version,
    ], rules.hoursAt(lead.person, lead.version.effectiveFrom))) {
      yield ScheduleProblem(
        code: ProblemCode.sequenceTooLong,
        field: 'waitMinutes',
      );
    }
  }
}

/// Между две начала трябва да остава и час: толкова може да скъси денонощието
/// смяната на времето (К6).
const _spareMinutes = 60;

/// Дали изчакванията в поредицата не свършват преди следващото ѝ начало. При
/// лекарство с няколко фази се гледа най-дългото му изчакване.
bool isSequenceTooLong(List<PlanVersion> sequence, HoursSet hours) {
  final between = minutesBetweenStarts(sequence.first.timetable!, hours);
  if (between == null) return false;
  var waits = 0;
  for (final version in sequence.skip(1)) {
    waits += [
      for (final phase in version.timetable?.phases ?? const <Phase>[])
        if (phase case IntakePhase(rule: AfterPreviousRule(:final waitMinutes)))
          waitMinutes,
    ].fold(0, (longest, one) => one > longest ? one : longest);
  }
  return waits >= between - _spareMinutes;
}

/// Нови часове за частите от деня: два приема в един час или поредица, която
/// вече не се събира, спират записа (BR7.3, BR7.4).
List<ScheduleProblem> checkHours(
  ChangeContext context,
  PersonId person,
  HoursSet hours,
) {
  final problems = <ScheduleProblem>{};
  for (final version in versionsByDayPart(context, person)) {
    // Свършилото вече не звъни; тук е само заради часа на поредицата си.
    final phases = isFinished(context, version)
        ? const <Phase>[]
        : version.timetable!.phases;
    for (final phase in phases) {
      if (phase case IntakePhase(rule: final ClockRule rule)) {
        for (final (first, second) in sameTimeSlots(rule, hours)) {
          problems.add(
            ScheduleProblem(
              code: ProblemCode.sameTime,
              field: 'hours',
              plans: [version.plan],
              slots: [rule.slots[first].id, rule.slots[second].id],
            ),
          );
        }
      }
    }
    if (version.sequence == null) continue;
    final sequence = sequenceOf(context, version);
    if (sequence.first == version && isSequenceTooLong(sequence, hours)) {
      problems.add(
        ScheduleProblem(
          code: ProblemCode.sequenceTooLong,
          field: 'hours',
          plans: [for (final one in sequence) one.plan],
        ),
      );
    }
  }
  return problems.toList();
}
