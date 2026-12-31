import '../local_time.dart';
import '../model/change.dart';
import '../model/draft.dart';
import '../model/keys.dart';
import '../model/outcome.dart';
import '../model/records.dart';
import '../model/slots.dart';
import '../model/timetable.dart';
import '../rules/every_hours.dart';
import '../rules/schedule_rules.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';
import '../time/zone_clock.dart';
import 'affected_plans.dart';
import 'change_context.dart';
import 'date_limits.dart';
import 'difference.dart';
import 'slot_match.dart';
import 'stored_draft.dart';
import 'stored_rule.dart';

/// Едно лекарство в промяната.
final class EditMember {
  EditMember({
    required this.id,
    required this.person,
    required this.draft,
    this.head,
    this.before,
    this.was,
    this.index,
    PlanVersion? course,
  }) : course = course ?? before;

  final PlanId id;
  final PersonId person;
  final PlanDraft draft;

  /// Само при нов план.
  final PlanHead? head;

  /// Действащата версия и тя като чернова; празни при нов план.
  final PlanVersion? before;
  final PlanDraft? was;

  /// Номерът на черновата; празен, когато човекът не е сменял това лекарство.
  final int? index;

  /// Версията, чиито фази и ден 1 продължават. Обичайно е [before].
  final PlanVersion? course;

  late final Difference? difference = switch (was) {
    final was? => Difference.between(was, draft),
    null => null,
  };
}

/// Плановете, които след промяната са заедно: поредица или един план.
final class EditGroup {
  const EditGroup({
    required this.members,
    this.sequence,
    this.isStructural = false,
    this.isRest = false,
  });

  final List<EditMember> members;
  final SequenceId? sequence;

  /// Други лекарства или друг ред (BR6.4).
  final bool isStructural;

  /// Останалите, след като лекарство е излязло от поредицата им.
  final bool isRest;
}

const _picked = {Chosen.kind, Chosen.times, Chosen.count, Chosen.interval};
const _minutesInDay = 24 * 60;

/// Номерата на всяка следваща фаза с изминало време започват толкова по-нагоре,
/// за да не се повтори ключ в един план.
const _ordinalsPerPhase = 1000000;

/// Нов график: създаване, смяна, поредица и излизане от нея (W3, W4).
final class ScheduleEdit {
  ScheduleEdit({
    required this.context,
    required this.target,
    required this.groups,
    this.from,
    this.firstAt,
    this.removed,
  });

  final ChangeContext context;
  final PlanId target;
  final List<EditGroup> groups;

  /// Празно при нов план.
  final StartFrom? from;
  final Moment? firstAt;

  /// Излиза от поредицата, за да се изтрие.
  final PlanId? removed;

  Moment get _now => context.now;

  late final List<EditMember> _members = [
    for (final group in groups) ...group.members,
  ];
  late final List<PlanId> _existing = [
    for (final one in _members)
      if (one.before != null) one.id,
    ?removed,
  ];
  late final List<PlanId> _companions = context.companionsOf(_existing);

  /// „Досегашно“ и „старо“ са без предстоящото, което отпада (BR6.7). План,
  /// чиято действаща версия още не е започнала, пази нея.
  late final ScheduleRules _old = switch ([
    for (final plan in [..._existing, ..._companions])
      for (final one in context.upcomingOf(plan))
        if (one != context.currentOf(plan)) one.id,
  ]) {
    [] => context.rules,
    final cancelled => context.rules.withoutVersions(cancelled, _now),
  };

  Proposal run() {
    var frames = [for (final one in groups) _Frame(this, one)];
    final today = context.phone.dateAt(_now);
    final (:day, :problem) = _chosenDay(today);
    if (problem != null) return Proposal(problems: [problem]);
    final isToday = day == today;
    if (isToday && frames.any((one) => one.isMoving)) {
      return Proposal.refused(
        ProblemCode.zoneFromToday,
        'from',
        draft: _targetIndex,
      );
    }

    var start = isToday ? _now : _startOf(frames, day);
    var moved = false;
    void moveTo(LocalDate free) {
      start = _startOf(frames, free);
      moved = true;
    }

    if (isToday && frames.any((one) => one.isTonightAhead)) {
      moveTo(_freeDay(frames, day.addDays(1)));
    } else if (frames.any((one) => one.needsFreeDay)) {
      final free = _freeDay(frames, day, isNow: isToday);
      if (free != day) {
        moveTo(free);
        // Курсът може да свършва преди преместеното начало (К6).
        frames = [for (final one in groups) _Frame(this, one, start: start)];
      }
    }
    var built = _build(frames, start, isAfterNow: isToday && !moved);
    if (isToday && !moved && frames.any((one) => _isDayOver(one, built))) {
      moveTo(_freeDay(frames, day.addDays(1)));
      built = _build(frames, start, isAfterNow: false);
    }

    final dropped = context.dropUpcoming(_companions);
    final records = [
      ...built.records,
      ...dropped,
      if (removed case final plan?) _stopped(plan, start),
    ];
    final main = built.versions[target];
    final rules = _old.withRecords(records);
    final losing = built.problems.isEmpty
        ? _losing(frames, built, rules)
        : const <PlanId>{};
    return Proposal(
      records: records,
      unchanged: {for (final one in dropped) one.id},
      problems: built.problems,
      schedules: [
        if (built.problems.isEmpty)
          for (final frame in frames)
            for (final one in frame.group.members)
              ProposedSchedule(
                version: built.versions[one.id]!,
                person: one.person,
                was: one.was,
                index: one.index,
                isNew: frame.restarts(one),
                isKeptCourse: frame.keepsCourse(one),
                staysFinished: frame.staysFinished(one),
                knownAnchors: frame.knownAnchors,
                isLaterDay: day.isAfter(today),
                hasOtherRule: _hasOtherRule(frame, one, built),
                loses: losing.contains(one.id),
              ),
      ],
      rules: rules,
      effectiveFrom: main?.effectiveFrom ?? start,
      suggestedFirstAt: _suggested(
        main?.effectiveFrom ?? start,
        isMoving: frames.any((one) => one.isMoving),
      ),
      affectedPlans: from == null
          ? const []
          : affectedBy(
              before: (
                groups: [
                  for (final plan in _existing)
                    [
                      for (final one in context.groupOf(plan))
                        context.currentOf(one),
                    ],
                ],
                rules: _old,
              ),
              after: (
                groups: [
                  for (final one in groups)
                    [for (final each in one.members) built.versions[each.id]!],
                ],
                rules: rules,
              ),
              clockOf: context.clockOf,
              hoursOf: (plan) => context.rules.hoursAt(
                _members.firstWhere((one) => one.id == plan).person,
                _now,
              ),
              now: _now,
            ),
      movedToNextDay: moved,
      cancelsUpcomingFrom: context.firstUpcomingOf([
        ..._existing,
        ..._companions,
      ], start: start),
      sequenceFinishesOld: _existing.any(
        (one) => _old.isRepetitionOpen(one, _now),
      ),
    );
  }

  static bool _hasOtherRule(_Frame frame, EditMember one, _Built built) =>
      built.firstHours.contains(one.id) || frame.hasOtherRule(one);

  /// Лекарствата в поредица с друго правило, които губят всичките си приеми:
  /// по досегашния график с новия край още има, а по новия няма (К6).
  Set<PlanId> _losing(List<_Frame> frames, _Built built, ScheduleRules rules) {
    final silent = [
      for (final frame in frames)
        if (frame.group.sequence != null &&
            frame.group.members.any((one) => _hasOtherRule(frame, one, built)))
          for (final one in frame.group.members)
            if (one.before != null &&
                !frame.restarts(one) &&
                !rules.bringsIntakes(built.versions[one.id]!))
              one,
    ];
    return {
      for (final one in silent)
        if (_wouldRing(one, built.versions[one.id]!)) one.id,
    };
  }

  /// Дали по досегашния график, но с края от [version], от началото ѝ нататък
  /// има прием. Досегашният се записва пак от същия момент, заедно с поредицата
  /// си: часът и дните ѝ са на първото в нея.
  bool _wouldRing(EditMember member, PlanVersion version) {
    PlanVersion again(PlanId plan) {
      final before = context.currentOf(plan);
      return PlanVersion(
        id: PlanVersionId('${before.id.value}|again'),
        plan: plan,
        changeNumber: context.nextNumberOf(plan),
        effectiveFrom: version.effectiveFrom,
        zone: before.zone,
        status: before.status,
        sequence: before.sequence,
        timetable: plan == member.id
            ? _withEndsOf(before.timetable!, version.timetable!)
            : before.timetable,
        recordedAt: _now,
      );
    }

    final all = [for (final plan in context.groupOf(member.id)) again(plan)];
    return _old
        .withRecords(all)
        .bringsIntakes(all.firstWhere((one) => one.plan == member.id));
  }

  /// Фазите на [old] с краищата от [fresh]; при друг брой фази само последният.
  static Timetable _withEndsOf(Timetable old, Timetable fresh) {
    final isSame = old.phases.length == fresh.phases.length;
    return Timetable(
      startDate: old.startDate,
      repeats: old.repeats,
      phases: [
        for (final (index, phase) in old.phases.indexed)
          if (isSame || index == old.phases.length - 1)
            _withEnd(phase, isSame ? fresh.phases[index] : fresh.phases.last)
          else
            phase,
      ],
    );
  }

  static Phase _withEnd(Phase phase, Phase other) => switch ((phase, other)) {
    (IntakePhase(:final rule), IntakePhase(:final end)) => IntakePhase(
      end: end,
      rule: rule,
    ),
    (IntakePhase(:final rule), RestPhase(:final end)) => IntakePhase(
      end: end,
      rule: rule,
    ),
    (
      RestPhase(),
      RestPhase(:final end) || IntakePhase(end: final DayEnd end),
    ) =>
      RestPhase(end: end),
    (RestPhase(), IntakePhase()) => phase,
  };

  /// Дали за някое лекарство трябва първи час (BR5.6). Пита се и при непълна
  /// чернова.
  bool get needsFirstAt => [
    for (final group in groups)
      if (_Frame(this, group) case final frame)
        for (final (index, member) in group.members.indexed)
          _Part(
            edit: this,
            frame: frame,
            member: member,
            position: index + 1,
            start: _now,
          ),
  ].any((one) => one.needsFirstAt);

  int? get _targetIndex => _members
      .where((one) => one.id == target)
      .map((one) => one.index)
      .firstOrNull;

  /// Избраният ден е по телефона (BR2.6), а днешна дата е „от днес“ (BR7.2).
  ({LocalDate day, ScheduleProblem? problem}) _chosenDay(LocalDate today) {
    final day = _dayFrom(today);
    final range = enteredDates(today);
    final problem = today.isAfter(day)
        ? ScheduleProblem(
            code: ProblemCode.changeDatePassed,
            field: 'date',
            draft: _targetIndex,
          )
        : day != today && day.isAfter(range.max)
        ? ScheduleProblem(
            code: ProblemCode.outOfRange,
            field: 'date',
            draft: _targetIndex,
            range: range,
          )
        : null;
    return (day: day, problem: problem);
  }

  LocalDate _dayFrom(LocalDate today) => switch (from) {
    null || FromToday() => today,
    FromTomorrow() => today.addDays(1),
    FromDate(:final date) => date,
  };

  /// Редът на местата в избрания ден, с часовете на човека.
  DayOrder orderFor(PersonId person) => _orders[person] ??= DayOrder(
    context.rules.hoursAt(person, _now),
    _dayFrom(context.phone.dateAt(_now)),
  );
  final _orders = <PersonId, DayOrder>{};

  /// Началото на новото в [day].
  ///
  /// Когато нощен прием става от „преди лягане“ точен час или обратно, то е
  /// минута след него: „преди лягане“ е към вечерта, която свършва (BR2.3), и от
  /// самата полунощ приемът през тази нощ би дошъл два пъти или нито веднъж.
  /// Така цялата нощ се довършва по стария план.
  Moment _startOf(List<_Frame> frames, LocalDate day) {
    var start = context.phone.startOf(day);
    for (final time in frames.expand((one) => one.nightTimes)) {
      final after = Moment(context.phone.momentAt(day, time).ms + minuteMs);
      if (after.ms > start.ms) start = after;
    }
    return start;
  }

  /// Кога започва избраният ден; празно, когато той не може да се избере.
  late final Moment? _chosenStart = () {
    final today = context.phone.dateAt(_now);
    final (:day, :problem) = _chosenDay(today);
    if (problem != null) return null;
    return day == today ? _now : context.phone.startOf(day);
  }();

  /// Първият ден от [from] нататък, в който новото не влиза в зает ден.
  ///
  /// Избраният ден е по телефона, а заетият по зоната на плана, затова без
  /// минаване на местния час се гледа денят на самото начало там. С [isNow]
  /// новото в [from] започва веднага.
  LocalDate _freeDay(
    List<_Frame> frames,
    LocalDate from, {
    bool isNow = false,
  }) {
    if (frames.any((one) => one.isMoving)) {
      return _old.firstFreeDay(_existing, from, movedTo: context.phoneZone);
    }
    bool isBusy(LocalDate day) {
      final start = isNow && day == from ? _now : _startOf(frames, day);
      return frames.any((one) {
        final planDay = one.clock.dateAt(start);
        return _old.firstFreeDay(_existing, planDay) != planDay;
      });
    }

    var day = from;
    while (isBusy(day)) {
      day = day.addDays(1);
    }
    return day;
  }

  /// Дали по досегашния график на [plan] още може да има прием: не е спрян, има
  /// график и той не е приключил.
  bool _isRunning(PlanId plan) {
    final version = context.currentOf(plan);
    return version.status != PlanStatus.stopped &&
        (version.timetable?.phases.isNotEmpty ?? false) &&
        !_old.isFinished(version, _now);
  }

  /// „От днес“, но новите часове за днес са минали, а по стария график днес още
  /// има прием: важи от следващия ден (BR6.4, Q14).
  bool _isDayOver(_Frame frame, _Built built) {
    if (!frame.isBig || frame.isFresh || frame.isCounted) return false;
    final lead = built.versions[frame.group.members.first.id]!;
    final rule = _firstRule(lead.timetable);
    if (rule is! ClockRule && rule is! DatesRule) return false;
    final day = frame.clock.dateAt(_now);
    final moments = _timesOn(_old.withRecords(built.records), lead, day);
    if (moments.isEmpty || moments.any((one) => one.ms >= _now.ms)) {
      return false;
    }
    // „Преди лягане“ след полунощ още е към днес (BR2.3).
    final end = Moment(frame.clock.startOf(day.addDays(1)).ms + dayMs ~/ 2);
    return _old
        .intakes(_now, end, plans: {...frame.sources.expand((one) => one)})
        .intakes
        .any((one) => one.planDate == day);
  }

  /// Часовете на новия график за [day]. В поредица те са нейни, а не само на
  /// първото лекарство: важат и преди ден 1 на курса му, и след края му (BR5.9,
  /// К6). Почивката и дните преди избрания първи ден не са дни на графика.
  List<Moment> _timesOn(ScheduleRules rules, PlanVersion lead, LocalDate day) {
    final own = rules.momentsOn(lead, day);
    if (own.isNotEmpty || lead.sequence == null) return own;
    final Timetable(:startDate, :phases) = lead.timetable!;
    final phase = startDate.isAfter(day)
        ? phases.first
        : rules.isFinished(lead, _now)
        ? phases.whereType<IntakePhase>().last
        : null;
    if (phase is! IntakePhase) return own;
    // Друг номер, за да не се намери записаната версия.
    return rules.momentsOn(
      PlanVersion(
        id: PlanVersionId('${lead.id.value}|day'),
        plan: lead.plan,
        changeNumber: lead.changeNumber,
        effectiveFrom: lead.effectiveFrom,
        zone: lead.zone,
        status: lead.status,
        timetable: Timetable(
          startDate: day,
          phases: [IntakePhase(end: const NoEnd(), rule: phase.rule)],
        ),
        recordedAt: lead.recordedAt,
      ),
      day,
    );
  }

  _Built _build(List<_Frame> frames, Moment start, {required bool isAfterNow}) {
    final built = _Built();
    final parts = [
      for (final frame in frames)
        for (final (index, member) in frame.group.members.indexed)
          _Part(
            edit: this,
            frame: frame,
            member: member,
            position: index + 1,
            start: frame.isCounted
                ? _countedStart(frame, start, isAfterNow: isAfterNow)
                : start,
          ),
    ];
    for (final part in parts) {
      if (part.problem case final problem?) built.problems.add(problem);
      if (part.member.head case final head?) built.heads.add(head);
      if (part.needsFirstAt) built.firstHours.add(part.member.id);
      built.versions[part.member.id] = part.versionFrom(part.usualStartDate);
    }
    if (built.problems.isNotEmpty) return built;
    // Ден 1 се смята с вече записаните останали от поредицата.
    for (final part in parts) {
      final version = built.versions[part.member.id]!;
      final usual = version.timetable?.startDate;
      if (usual == null || !part.asksFirstDay) continue;
      final first = _old.withRecords(built.records).firstDay(version);
      if (first != null && (part.isRestarted || usual.isAfter(first))) {
        built.versions[part.member.id] = part.versionFrom(first);
      }
    }
    return built;
  }

  /// Началото при „през няколко часа“ с ново броене (BR3.5).
  ///
  /// Без стар график за довършване и при дневен интервал е избраният момент:
  /// важат всички часове след него, а близките до последния прием ги маха
  /// смятането.
  Moment _countedStart(_Frame frame, Moment start, {required bool isAfterNow}) {
    if (frame.isFreshDaily) return start;
    final member = frame.group.members.single;
    final rule = _firstDraftRule(member.draft) as DraftEveryHours;
    final everyMinutes = rule.everyMinutes!;
    final isLeaving = member.before!.sequence != null;
    final last = _old.lastOldIntake(
      member.id,
      now: _now,
      everyMinutes: everyMinutes,
      leavesAt: isLeaving ? start : null,
    );
    bool isTooClose(Moment moment) =>
        last != null &&
        isCloserThanInterval(
          everyMinutes,
          clock: frame.clock,
          earlier: last,
          later: moment,
        );

    var moment = frame.clock.nextTime(
      rule.firstTime!,
      from: isAfterNow ? _after(start) : start,
    );
    while (isTooClose(moment)) {
      moment = frame.clock.nextTime(rule.firstTime!, from: _after(moment));
    }
    return moment;
  }

  /// Насроченият прием като начална стойност за първия час (BR5.6).
  Moment? _suggested(Moment start, {required bool isMoving}) {
    final member = _members.where((one) => one.id == target).firstOrNull;
    if (member == null ||
        member.was == null ||
        _firstDraftRule(member.was!) is! DraftSinceLast ||
        _firstDraftRule(member.draft) is! DraftSinceLast ||
        !(member.difference!.interval || isMoving)) {
      return null;
    }
    final next = _old.next(target, _now).intakes.firstOrNull?.plannedAt;
    return next != null && next.ms >= start.ms ? next : null;
  }

  PlanVersion _stopped(PlanId plan, Moment start) {
    final before = context.currentOf(plan);
    final timetable = before.timetable;
    // „След предишното“ без поредица е невъзможен график и записът му би спрял
    // изтриването. Спряното лекарство остава без него.
    final isDependent = _firstRule(timetable) is AfterPreviousRule;
    return PlanVersion(
      id: context.newVersionId(),
      plan: plan,
      changeNumber: context.nextNumberOf(plan),
      effectiveFrom: start,
      cancels: [for (final one in context.droppedFrom(plan, start)) one.id],
      zone: before.zone,
      status: PlanStatus.stopped,
      mealNote: before.mealNote,
      timetable: isDependent ? null : timetable,
      constraints: before.constraints,
      recordedAt: _now,
    );
  }
}

Moment _after(Moment moment) => Moment(moment.ms + 1);

DraftRule? _firstDraftRule(PlanDraft draft) =>
    draft.phases.whereType<DraftIntakes>().firstOrNull?.rule;

TimeRule? _firstRule(Timetable? timetable) =>
    timetable?.phases.whereType<IntakePhase>().firstOrNull?.rule;

/// Избраните от човека първи дни, от които графикът брои.
Set<LocalDate> anchorsOf(Timetable? timetable) => {
  for (final phase in timetable?.phases ?? const <Phase>[])
    if (phase case IntakePhase(rule: ClockRule(:final days))) ?anchorOf(days),
};

LocalDate? anchorOf(Days days) => switch (days) {
  EveryNDays(:final anchorDate) ||
  EveryNWeeks(:final anchorDate) ||
  EveryNMonths(:final anchorDate) => anchorDate,
  EveryDay() || OnWeekdays() => null,
};

final class _Built {
  final heads = <PlanHead>[];
  final versions = <PlanId, PlanVersion>{};
  final problems = <ScheduleProblem>[];

  /// Плановете с току-що въведен първи час.
  final firstHours = <PlanId>{};

  List<PlanRecord> get records => [...heads, ...versions.values];
}

/// Местата по часовник на една фаза, преди и след промяната, и дали по старите
/// още има какво да звъни.
typedef _SlotChange = ({
  List<FreshSlot> old,
  List<FreshSlot> fresh,
  DayOrder order,
  bool isRunning,
});

/// Как започва новото за една група, преди да е избран моментът.
final class _Frame {
  _Frame(this.edit, this.group, {Moment? start})
    : _start = start ?? edit._chosenStart;

  final ScheduleEdit edit;
  final EditGroup group;

  /// Началото на новото, доколкото вече се знае; празно, когато избраният ден не
  /// може да се избере.
  final Moment? _start;

  late final List<EditMember> _existing = [
    for (final one in group.members)
      if (one.before != null) one,
  ];

  late final Map<PlanId, bool> _fresh = {
    for (final one in group.members) one.id: _isFresh(one),
  };

  /// Няма какво да се довършва: нов план или спрян, приключил или без график.
  ///
  /// „Според последния прием“ е приключил и когато курсът свършва, преди новото
  /// да започне: тогава няма от какво да се брои (К6).
  bool _isFresh(EditMember member) {
    final before = member.before;
    if (before == null) return true;
    if (group.isRest) return false;
    if (before.status == PlanStatus.stopped ||
        (before.timetable?.phases.isEmpty ?? true) ||
        edit._old.isFinished(before, edit._now)) {
      return true;
    }
    final start = _start;
    return start != null &&
        _firstRule(before.timetable) is SinceLastRule &&
        _firstDraftRule(member.draft) is DraftSinceLast &&
        edit._old.isFinished(before, start);
  }

  bool isMemberFresh(EditMember member) => _fresh[member.id]!;

  late final bool isFresh = _fresh.values.every((one) => one);
  bool get isNew => _existing.isEmpty;

  /// Приключил план, на който е сменен само краят: местата, зоната и броенето
  /// остават (BR6.2). Избран час или интервал, и същият, вече не е само край.
  bool keepsCourse(EditMember member) {
    final before = member.before;
    return before != null &&
        before.status != PlanStatus.stopped &&
        _fresh[member.id]! &&
        member.difference!.isOnlyEnd &&
        !_picksTime &&
        !group.isStructural;
  }

  /// Първото досега в действащата поредица, която се променя; празно извън
  /// поредица и когато тя е нова.
  late final EditMember? _oldLead = _existing
      .where((one) => one.before!.sequence?.id == group.sequence)
      .where((one) => group.sequence != null)
      .fold(
        null,
        (first, one) =>
            first == null ||
                one.before!.sequence!.position <
                    first.before!.sequence!.position
            ? one
            : first,
      );

  /// Какво е друго между досегашното и новото първо: часът и дните на
  /// поредицата са негови, а важат за всички в нея.
  late final Difference? _leadDifference = switch (_oldLead) {
    final lead? => Difference.between(lead.was!, group.members.first.draft),
    null => null,
  };

  /// Дали поредицата е с друг час или дни.
  late final bool movesLead = switch (_leadDifference) {
    Difference(:final times, :final days) => times || days,
    null => false,
  };

  /// Дали всички в поредицата са свършили и сменено е нещо освен края: тогава
  /// тя започва отначало цяла, и непипнатите (К6).
  late final bool _restartsWhole =
      isFresh &&
      !group.isRest &&
      _oldLead != null &&
      (group.isStructural ||
          movesLead ||
          _existing.any((one) => !one.difference!.isOnlyEnd));

  /// Свършило лекарство, което човекът не е сменил, остава в поредицата и се
  /// връща чак при нов край, и когато другите сменят реда, часа или дните си
  /// (BR5.9, К6).
  bool staysFinished(EditMember member) =>
      !_restartsWhole &&
      _isUntouchedFinished(member) &&
      !group.members.every(_isUntouchedFinished);

  bool _isUntouchedFinished(EditMember member) {
    final before = member.before;
    return before != null &&
        !group.isRest &&
        group.sequence != null &&
        before.sequence?.id == group.sequence &&
        before.status != PlanStatus.stopped &&
        (before.timetable?.phases.isNotEmpty ?? false) &&
        _fresh[member.id]! &&
        member.difference!.isOnlyPlace &&
        !member.draft.chosen.contains(Chosen.end);
  }

  /// Дните, от които вече брои поредица, която продължава (BR4.4). Нейният
  /// първи ден не е избран сега, и когато друго лекарство става първо.
  late final Set<LocalDate> knownAnchors = {
    if (!isFresh && group.sequence != null)
      for (final one in _existing)
        if (one.before!.sequence?.id == group.sequence)
          ...anchorsOf(one.before!.timetable),
  };

  /// Дали графикът се смята като нов. Приключило лекарство от поредица, което
  /// човекът не е сменил, остава приключило.
  bool restarts(EditMember member) {
    final before = member.before;
    return _fresh[member.id]! &&
        !staysFinished(member) &&
        (before == null ||
            before.status == PlanStatus.stopped ||
            before.timetable == null ||
            group.isStructural ||
            _restartsWhole ||
            member.draft != member.was);
  }

  /// Дали човекът сменя правилото или фазите на лекарството (К6). Часът и дните
  /// на поредица, която продължава, са на първото в нея, а другият ред сам не
  /// е друго правило. Влизането е: часът и дните вече са на друга поредица.
  /// Останалите след излизане пазят своето (BR6.11). Ново лекарство няма
  /// досегашно правило, но застане ли първо, часът и дните му важат за всички.
  bool hasOtherRule(EditMember member) {
    if (group.isRest) return false;
    final difference = member.difference;
    if (difference == null) {
      return member == group.members.first && (_leadDifference?.rule ?? false);
    }
    if (isJoining(member)) return true;
    final sequence = member.before!.sequence?.id;
    if (sequence == null || sequence != group.sequence) return difference.rule;
    return member == group.members.first
        ? _leadDifference!.rule
        : difference.ownRule;
  }

  /// Дали лекарството идва отдругаде: дните и часът вече са на друга поредица.
  bool isJoining(EditMember member) =>
      !group.isRest &&
      group.sequence != null &&
      member.before != null &&
      member.before!.sequence?.id != group.sequence;

  /// Избран или друг вид, брой, час или интервал (BR6.2, BR6.5). В поредица
  /// часът е на първото; другото изчакване и другият ред не са избор на час.
  late final bool _picksTime = () {
    if (group.isRest) return false;
    if (_existing.length < group.members.length) return true;
    if (group.members.any(
      (one) =>
          one.index != null &&
          one.draft.chosen.intersection(_picked).isNotEmpty,
    )) {
      return true;
    }
    final Difference difference;
    if (group.sequence == null) {
      difference = group.members.single.difference!;
    } else {
      if (_existing.any((one) => one.before!.sequence?.id != group.sequence)) {
        return true;
      }
      difference = _leadDifference!;
    }
    return difference.isBig || difference.times;
  }();

  late final ZoneId zone = _picksTime
      ? edit.context.phoneZone
      : _existing
            .firstWhere(
              (one) => one.before!.sequence?.id == group.sequence,
              orElse: () => _existing.first,
            )
            .before!
            .zone;
  late final ZoneClock clock = edit.context.clockOf(zone);

  /// Минаване на местния час (BR6.5).
  late final bool isMoving = !isFresh && _isOtherClock;

  /// Дали новото е по телефона, а часът там е друг.
  late final bool _isOtherClock =
      _picksTime &&
      _existing.any(
        (one) =>
            edit.context.clockOf(one.before!.zone).offsetAt(edit._now) !=
            edit.context.phone.offsetAt(edit._now),
      );

  late final bool isBig =
      group.isStructural ||
      _existing.any((one) => one.difference!.isBig) ||
      _slotChanges.any(_isCrossed);

  /// Дали място с „преди лягане“ след полунощ става точен час или обратно:
  /// тогава приемът минава към друг ден (BR6.4, решение на архитекта,
  /// 30.12.2026).
  static bool _isCrossed(_SlotChange change) {
    final (:old, :fresh, :order, isRunning: _) = change;
    bool isBetween(SlotTime part, SlotTime exact) =>
        order.isLateBedtime(part) && exact is ExactTime;
    return pairsOf(old: old, fresh: fresh, order: order).indexed.any((pair) {
      final (place, match) = pair;
      if (match == null) return false;
      final (was, now) = (old[match].at, fresh[place].at);
      return isBetween(was, now) || isBetween(now, was);
    });
  }

  /// Часовете на групата, а не на отделното лекарство: старите са на първото в
  /// поредицата, от която всяко идва, а новите на новото първо. Така размяна,
  /// влизане и излизане са като смяна на часа (К6).
  late final List<_SlotChange> _slotChanges = [
    for (final sources in sources)
      if (_draftOf(sources.first) case PlanDraft(phases: final old))
        for (final (index, phase) in group.members.first.draft.phases.indexed)
          if (index < old.length)
            if ((old[index], phase) case (
              DraftIntakes(rule: final DraftClock before),
              DraftIntakes(rule: final DraftClock after),
            ))
              (
                old: _slotsOf(before),
                fresh: _slotsOf(after),
                order: edit.orderFor(group.members.first.person),
                isRunning: sources.any(edit._isRunning),
              ),
  ];

  /// Поредиците и отделните планове, от които идват лекарствата, по ред.
  late final List<List<PlanId>> sources = () {
    final found = <PlanId, List<PlanId>>{};
    for (final one in _existing) {
      final source = edit.context.groupOf(one.id);
      found[source.first] = source;
    }
    return found.values.toList();
  }();

  PlanDraft _draftOf(PlanId plan) =>
      draftOf(edit.context.planOf(plan).head, edit.context.currentOf(plan));

  static List<FreshSlot> _slotsOf(DraftClock rule) => [
    for (final one in rule.slots)
      if (one.at case final at?) (at: at, weekdays: one.weekdays),
  ];

  /// Сменените часове след полунощ, старите и новите, когато сред тях са и
  /// „преди лягане“, и точен час преди „сутрин“. Денят им по план е различен,
  /// макар че са в една нощ, затова тя се довършва цяла по стария план. Гледат
  /// се часовете, а не двойките: при няколко часа 0:30 може да се сдвои с друг.
  late final Set<LocalTime> nightTimes = {
    if (isBig && !isFresh && !isMoving)
      for (final (:old, :fresh, :order, :isRunning) in _slotChanges)
        if (isRunning) ..._nightTimes(old, fresh, order),
  };

  static Iterable<LocalTime> _nightTimes(
    List<FreshSlot> old,
    List<FreshSlot> fresh,
    DayOrder order,
  ) {
    final before = {for (final one in old) one.at};
    final after = {for (final one in fresh) one.at};
    final changed = {...before.difference(after), ...after.difference(before)};
    final DayOrder(:hours) = order;
    final exact = [
      for (final one in changed)
        if (one case ExactTime(:final time)
            when minutesOf(time) < minutesOf(hours.workday.morning))
          time,
    ];
    if (exact.isEmpty || !changed.any(order.isLateBedtime)) return const [];
    return [
      ...exact,
      for (final four in [hours.workday, hours.restDay])
        if (isBedtimeLate(four)) four.bedtime,
    ];
  }

  /// Дали нощният прием, който се мести, още предстои тази нощ. Тогава той идва
  /// по стария план.
  bool get isTonightAhead {
    final phone = edit.context.phone;
    final today = phone.dateAt(edit._now);
    return nightTimes.any(
      (time) => edit._now.ms <= phone.momentAt(today, time).ms,
    );
  }

  late final DraftRule? _lead = _firstDraftRule(group.members.first.draft);

  /// „През няколко часа“ с ново броене (BR3.5).
  late final bool isCounted = () {
    final lead = _lead;
    if (isNew || group.sequence != null || lead is! DraftEveryHours) {
      return false;
    }
    final member = group.members.single;
    if (isFresh) return !keepsCourse(member);
    final difference = member.difference!;
    final isSameLong =
        !difference.kind &&
        !difference.interval &&
        lead.everyMinutes! % _minutesInDay == 0;
    return !isSameLong &&
        (difference.kind ||
            difference.interval ||
            difference.times ||
            isMoving);
  }();

  late final bool isFreshDaily =
      isCounted &&
      isFresh &&
      switch (_lead) {
        DraftEveryHours(:final everyMinutes!) =>
          everyMinutes < _minutesInDay && fixedIntervalOf(everyMinutes) != null,
        _ => false,
      };

  /// Дали новото не може да започне в зает ден (BR3.5, BR6.2, BR6.4).
  late final bool needsFreeDay =
      !isNew &&
      !isFreshDaily &&
      (isCounted ||
          isMoving ||
          (isFresh ? _lead is DraftClock || _lead is DraftDates : isBig));

  /// Местата са нови (BR6.13). При спрян или приключил план само другият час в
  /// двете зони ги прави нови (BR6.2).
  late final bool hasNewSlots = isBig || isCounted || _isOtherClock;

  /// Състоянието след промяната (BR6.2).
  late final PlanStatus status = () {
    if (isNew) return PlanStatus.active;
    final base = [
      for (final one in _existing)
        if (one.before!.sequence?.id == group.sequence) one,
    ];
    final statuses = {
      for (final one in base.isEmpty ? _existing : base) _statusOf(one),
    };
    if (group.isRest) return statuses.first;
    final isPaused = statuses.every((one) => one == PlanStatus.paused);
    final hasFinished = _existing.every(
      (one) =>
          one.before!.status != PlanStatus.stopped &&
          one.before!.timetable != null &&
          _fresh[one.id]!,
    );
    return isPaused && !hasFinished ? PlanStatus.paused : PlanStatus.active;
  }();

  /// Спрян план, чиято предстояща версия е на пауза, остава на пауза (решение
  /// на архитекта, 30.12.2026).
  PlanStatus _statusOf(EditMember member) {
    final status = member.before!.status;
    if (group.isRest || status != PlanStatus.stopped) return status;
    final upcoming = edit.context.upcomingOf(member.id);
    return upcoming.isNotEmpty &&
            upcoming.every((one) => one.status == PlanStatus.paused)
        ? PlanStatus.paused
        : PlanStatus.active;
  }
}

/// Версията на едно лекарство при избрано начало.
final class _Part {
  _Part({
    required this.edit,
    required this.frame,
    required this.member,
    required this.position,
    required this.start,
  });

  final ScheduleEdit edit;
  final _Frame frame;
  final EditMember member;
  final int position;
  final Moment start;

  PlanDraft get _draft => member.draft;
  Difference? get _difference => member.difference;

  late final PlanVersionId _id = edit.context.newVersionId();
  late final LocalDate _startDay = frame.clock.dateAt(start);
  late final bool isRestarted = frame.restarts(member);
  late final bool _keepsCourse = frame.keepsCourse(member);
  late final Timetable? _oldTimetable = member.course?.timetable;
  late final ZoneClock _oldClock = edit.context.clockOf(member.course!.zone);
  bool get _isSingle => _draft.phases.length == 1 && !_draft.repeats;

  /// Ден 1, преди да се гледа първият прием (BR4.2).
  late final LocalDate usualStartDate = () {
    final old = _oldTimetable?.startDate;
    if (isRestarted || old == null) return _startDay;
    if (frame.staysFinished(member)) return old;
    final difference = _difference!;
    // Друго място в поредицата не е друг вид: ако часовете после минат след
    // полунощ, приемът през нощта на смяната не бива да е преди ден 1 (BR6.5).
    final isSame =
        frame.group.isRest ||
        difference.isOnlyRole && !difference.shape && !difference.alternation;
    return isSame ? old : _startDay;
  }();

  /// Дали ден 1 трябва да се търси: при нов график винаги, а иначе когато
  /// новото, и часът и дните на поредицата, може да даде прием преди него. Така
  /// е и при друг вид, фази или редуване: ден 1 е денят на смяната (BR4.2), но
  /// прием след полунощ е към вечерта преди него и не се губи (К6).
  bool get asksFirstDay {
    if (isRestarted) return true;
    if (frame.staysFinished(member) ||
        !usualStartDate.isAfter(_startDay.addDays(-1))) {
      return false;
    }
    final difference = _difference!;
    return difference.kind ||
        difference.shape ||
        difference.alternation ||
        difference.times ||
        difference.days ||
        frame.movesLead ||
        frame.isJoining(member) ||
        needsFirstAt;
  }

  /// Дали се иска първи час при „според последния прием“ (BR5.6). Свършил курс е
  /// като нов план, и когато е сменен само краят му (К6).
  late final bool needsFirstAt = () {
    if (_firstDraftRule(_draft) is! DraftSinceLast) return false;
    if (frame.isMemberFresh(member)) return true;
    final difference = _difference!;
    if (difference.kind || difference.interval || frame.isMoving) return true;
    return edit.firstAt != null &&
        switch (_firstRule(_oldTimetable)) {
          SinceLastRule(:final countFrom) => countFrom == null,
          _ => true,
        };
  }();

  ScheduleProblem? get problem {
    if (!needsFirstAt) return null;
    return edit.context.firstAtProblem(
      edit.firstAt,
      zone: frame.zone,
      notBefore: start,
      draft: member.index,
    );
  }

  late final List<TimeRule?> _rules = [
    for (final (index, phase) in _draft.phases.indexed)
      switch (phase) {
        DraftIntakes(:final rule) => _ruleAt(index, rule),
        DraftRest() => null,
      },
  ];

  TimeRule _ruleAt(int index, DraftRule rule) {
    final phases = _oldTimetable?.phases ?? const <Phase>[];
    final old = index < phases.length
        ? switch (phases[index]) {
            IntakePhase(:final rule) => rule,
            RestPhase() => null,
          }
        : null;
    return ruleOf(
      rule,
      old: frame.hasNewSlots ? null : old,
      counting: switch (rule) {
        DraftEveryHours() => _countingOf(index, rule, old),
        DraftSinceLast() => (
          from: needsFirstAt
              ? edit.firstAt
              : switch (old) {
                  SinceLastRule(:final countFrom) => countFrom,
                  _ => null,
                },
          ordinal: 1,
        ),
        _ => (from: null, ordinal: 1),
      },
      order: edit.orderFor(member.person),
      ids: edit.context.ids,
    );
  }

  /// Старото броене остава, докато часът, интервалът и зоната са същите
  /// (BR3.4). При 24, 48 и 72 часа датата му остава и с нов час (BR3.2).
  Counting _countingOf(int index, DraftEveryHours rule, TimeRule? old) {
    final firstTime = rule.firstTime!;
    final before = switch (old) {
      FixedHoursRule(:final interval, :final firstTime, :final countFrom) => (
        everyMinutes: interval.hours * 60,
        firstTime: firstTime,
        from: countFrom,
        ordinal: 1,
      ),
      ElapsedHoursRule(
        :final everyMinutes,
        :final firstTime,
        :final countFrom,
        :final startOrdinal,
      ) =>
        (
          everyMinutes: everyMinutes,
          firstTime: firstTime,
          from: countFrom,
          ordinal: startOrdinal,
        ),
      _ => null,
    };
    if (before != null &&
        !frame.isCounted &&
        (!isRestarted || _keepsCourse) &&
        before.everyMinutes == rule.everyMinutes) {
      final isLong = before.everyMinutes % _minutesInDay == 0;
      if (isLong &&
          (before.firstTime != firstTime ||
              member.course!.zone != frame.zone)) {
        // Липсващ час през полунощ идва на следващата дата (BR2.2).
        final day = _oldClock.nearDayOf(before.from, before.firstTime);
        return (
          from: frame.clock.momentAt(dateOfDay(day), firstTime),
          ordinal: 1,
        );
      }
      if (before.firstTime == firstTime) {
        return (from: before.from, ordinal: before.ordinal);
      }
    }
    final from = frame.clock.nextTime(firstTime, from: start);
    final isElapsed = fixedIntervalOf(rule.everyMinutes!) == null;
    final ordinal = isElapsed && member.before != null
        ? edit._old.startOrdinal(member.id, countFrom: from, now: edit._now)
        : 1;
    return (from: from, ordinal: ordinal + index * _ordinalsPerPhase);
  }

  PlanVersion versionFrom(LocalDate startDate) => PlanVersion(
    id: _id,
    plan: member.id,
    changeNumber: member.before == null
        ? 1
        : edit.context.nextNumberOf(member.id),
    effectiveFrom: start,
    cancels: member.before == null
        ? const []
        : [
            for (final one in edit.context.droppedFrom(member.id, start))
              one.id,
          ],
    zone: frame.zone,
    status: frame.status,
    mealNote: _draft.mealNote,
    sequence: switch (frame.group.sequence) {
      final id? => SequencePlace(id: id, position: position),
      null => null,
    },
    // Без първи час версия няма: проблемът спира записа.
    timetable: _draft.phases.isEmpty
        ? null
        : Timetable(
            startDate: startDate,
            phases: [
              for (final (index, phase) in _draft.phases.indexed)
                switch (phase) {
                  DraftIntakes(:final end) => IntakePhase(
                    end: _endOf(end, index, startDate),
                    rule: _rules[index]!,
                  ),
                  DraftRest(:final end) => RestPhase(
                    end: _dayEndOf(end, index, startDate),
                  ),
                },
            ],
            repeats: _draft.repeats,
          ),
    constraints: _draft.constraints,
    recordedAt: edit._now,
  );

  /// Записаният край на същата фаза; празен, когато се брои отначало.
  PhaseEnd? _oldEndAt(int index) {
    final phases = _oldTimetable?.phases ?? const <Phase>[];
    if (isRestarted || index >= phases.length) return null;
    return switch (phases[index]) {
      IntakePhase(:final end) => end,
      RestPhase(:final end) => end,
    };
  }

  bool get _isEndChosen =>
      member.index != null && _draft.chosen.contains(Chosen.end);

  PhaseEnd _endOf(DraftEnd end, int index, LocalDate startDate) {
    switch (end) {
      case DraftNoEnd():
        return const NoEnd();
      case DraftPackageEmpty():
        return const PackageEmptyEnd();
      case DraftDayEnd():
        return _dayEndOf(end, index, startDate);
      case DraftCount(:final count):
        // При повече фази и при цикъл се брои от началото на фазата: старото
        // начало на броенето би спряло всяко следващо повторение.
        if (!_isSingle || isRestarted) return CountEnd(count: count!);
        final old = _oldEndAt(index);
        if (old is! CountEnd || old.count != count || _isEndChosen) {
          return CountEnd(count: count!, countFrom: start);
        }
        final oldStart = _oldTimetable!.startDate;
        return old.countFrom == null && startDate.isAfter(oldStart)
            ? CountEnd(count: old.count, countFrom: _oldClock.startOf(oldStart))
            : old;
    }
  }

  DayEnd _dayEndOf(DraftDayEnd end, int index, LocalDate startDate) {
    switch (end) {
      case DraftDate(:final lastDate):
        return DateEnd(lastDate: lastDate!);
      case DraftDays(:final days):
        if (!_isSingle) return DaysEnd(days: days!);
        final old = _oldEndAt(index);
        if (old is DaysEnd &&
            old.days == days &&
            old.lastDate != null &&
            !_isEndChosen) {
          return old;
        }
        final first = isRestarted ? startDate : _startDay;
        return DaysEnd(days: days!, lastDate: first.addDays(days - 1));
    }
  }
}
