import 'package:schedule/schedule.dart';

import 'walk.dart';
import 'wall_clock.dart';

/// Лекарствата на всяка поредица, по ред. Отменена поредица не е започвала и не
/// се обхожда (BR6.7).
List<List<Plan>> sequencesOf(PlanSet set) {
  final found = <SequenceId, List<Plan>>{};
  for (final plan in set.plans) {
    final ids = {for (final one in liveVersions(plan)) ?one.sequence?.id};
    for (final id in ids) {
      (found[id] ??= []).add(plan);
    }
  }
  int position(Plan plan, SequenceId id) =>
      liveVersions(plan)
          .firstWhere((one) => one.sequence?.id == id)
          .sequence!
          .position;
  return [
    for (final MapEntry(key: id, value: plans) in found.entries)
      plans..sort((a, b) => position(a, id).compareTo(position(b, id))),
  ];
}

/// Обхожда поредица повторение по повторение (BR5.1, BR5.3, BR5.4, BR5.9).
///
/// Обхватът е поредица, в която дните, часът на първото, редът, съставът и
/// краят не са сменяни: само доза, изчакване, пауза и скриване. Другото е
/// съмнение и не се сравнява.
Walk walkSequence(
  List<Plan> plans, {
  required PlanSet set,
  required List<LastIntake> history,
  required KnownZones zones,
  required LocalDate lastDate,
}) => _SequenceWalk(plans, set, Answers(history), zones, lastDate).run();

/// Едно лекарство в едно повторение.
typedef _Member = ({
  Plan plan,
  PlanVersion version,
  SlotId slot,
  Dose? dose,
  int wait,
});

final class _SequenceWalk {
  _SequenceWalk(this.plans, this.set, this.answers, this.zones, this.lastDate)
    : live = {for (final one in plans) one.head.id: liveVersions(one)};

  final List<Plan> plans;
  final PlanSet set;
  final Answers answers;
  final KnownZones zones;
  final LocalDate lastDate;
  final Map<PlanId, List<PlanVersion>> live;

  Walk run() {
    if (_doubts() case final doubts when doubts.isNotEmpty) {
      return Walk(given: const [], planned: const [], doubts: doubts);
    }
    final first = live[plans.first.head.id]!.first;
    final timetable = first.timetable!;
    final clock = zones.clockOf(first.zone);
    final rule = _ruleOf(first)! as ClockRule;
    final time = (rule.slots.single.at as ExactTime).time;

    final rounds = <({LocalDate date, int start, List<_Member> members})>[];
    final counted = <PlanId, int>{};
    final after = lastDate.addDays(366);
    for (
      var date = timetable.startDate;
      !date.isAfter(after);
      date = date.addDays(1)
    ) {
      if (!_isIntakeDay(timetable, date) || !isDayOf(rule.days, date)) continue;
      final start = clock.momentOf(date, time);
      if (start < first.effectiveFrom.ms) continue;
      final begun = _begunAt(date, start);
      // Отговор се дава най-рано от предишния ден (FR10.3), затова правилата не
      // казват нищо за смяна между отговор отпреди 3 дни и повторението му.
      if (daysBetween(clock.dateAt(begun), date) >= 3 &&
          _isChangedBetween(begun, start)) {
        return Walk(
          given: const [],
          planned: const [],
          doubts: const {
            'поредица със смяна след отговор за 3 дни напред (FR10.3)',
          },
        );
      }
      final members = [
        for (final plan in plans)
          if (!_isOver(plan, date, counted[plan.head.id] ?? 0))
            _memberAt(plan, begun),
      ];
      for (final one in members) {
        counted.update(
          one.plan.head.id,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
      if (members.isEmpty) continue;
      rounds.add((date: date, start: start, members: members));
      // Едно повторение след последния ден стига, за да се знае кога е новото
      // начало.
      if (date.isAfter(lastDate)) break;
    }

    final given = <Walked>[];
    final planned = <Walked>[];
    for (final (index, round) in rounds.indexed) {
      if (round.date.isAfter(lastDate)) break;
      final next = index + 1 < rounds.length ? rounds[index + 1].start : null;
      planned.add(_walked(round.members.first, round.date, round.start, time));
      if (_dueIn(round.date, round.start, round.members, next, time)
          case final due?) {
        given.add(due);
      }
    }
    return Walk(given: given, planned: planned, doubts: const {});
  }

  Set<String> _doubts() {
    final doubts = <String>{};
    for (final plan in plans) {
      final versions = live[plan.head.id]!;
      final shapes = {for (final one in versions) _shapeOf(one)};
      if (versions.any((one) => one.sequence == null || _ruleOf(one) == null) ||
          shapes.length > 1) {
        doubts.add('поредица със сменени дни, час, ред, състав или край');
      } else if (_ruleOf(versions.first) case ClockRule(:final slots)
          when slots.single.at is PartOfDay || slots.single.dose is DoseByDay) {
        doubts.add('част от деня или редуване на доза в поредица');
      }
      if (versions.any((one) => !_isSimple(one.timetable))) {
        doubts.add('няколко фази в поредица');
      }
      if (versions.any((one) => one.status == PlanStatus.stopped)) {
        doubts.add('спряна поредица');
      }
    }
    if (plans.map((one) => live[one.head.id]!.first.sequence!.position).first !=
        1) {
      doubts.add('поредица без първото си лекарство');
    }
    return doubts;
  }

  /// Една фаза или цикъл само от дни.
  static bool _isSimple(Timetable? timetable) =>
      timetable != null &&
      (timetable.repeats
          ? timetable.phases.every(
              (one) => switch (one) {
                IntakePhase(end: DaysEnd()) ||
                RestPhase(end: DaysEnd()) => true,
                _ => false,
              },
            )
          : timetable.phases.length == 1);

  static TimeRule? _ruleOf(PlanVersion version) =>
      version.timetable?.phases.whereType<IntakePhase>().firstOrNull?.rule;

  /// Всичко, което решава кога започва повторение и кой участва.
  static Object _shapeOf(PlanVersion version) {
    final timetable = version.timetable;
    return (
      version.zone,
      version.sequence,
      timetable?.startDate,
      timetable?.repeats,
      [
        for (final phase in timetable?.phases ?? const <Phase>[])
          switch (phase) {
            RestPhase(:final end) => 'почивка ${_endText(end)}',
            IntakePhase(:final end, :final rule) =>
              '${_endText(end)} ${switch (rule) {
                ClockRule(:final days, :final slots) => '${days.hashCode} ${slots.map((one) => (one.id, one.at.hashCode, one.weekdays))}',
                AfterPreviousRule(:final slot) => slot.id.value,
                _ => 'друг вид',
              }}',
          },
      ].join('; '),
    );
  }

  static String _endText(PhaseEnd end) => switch (end) {
    NoEnd() || PackageEmptyEnd() => 'без край',
    CountEnd(:final count, :final countFrom) => '$count от ${countFrom?.ms}',
    DaysEnd(:final days, :final lastDate) => '$days до $lastDate',
    DateEnd(:final lastDate) => 'до $lastDate',
  };

  /// Почивката на първото лекарство: в тези дни повторение няма. Свършил курс
  /// не спира дните (BR5.9).
  static bool _isIntakeDay(Timetable timetable, LocalDate date) {
    if (!timetable.repeats) return true;
    final lengths = [
      for (final phase in timetable.phases)
        switch (phase) {
          IntakePhase(end: DaysEnd(:final days)) => days,
          RestPhase(end: DaysEnd(:final days)) => days,
          _ => throw StateError('Цикълът на първото не е само от дни.'),
        },
    ];
    var left =
        daysBetween(timetable.startDate, date) %
        lengths.reduce((a, b) => a + b);
    for (final (index, length) in lengths.indexed) {
      if (left < length) return timetable.phases[index] is IntakePhase;
      left -= length;
    }
    return false;
  }

  bool _isOver(Plan plan, LocalDate date, int taken) {
    final timetable = live[plan.head.id]!.first.timetable!;
    if (timetable.repeats) return false;
    return switch ((timetable.phases.single as IntakePhase).end) {
      NoEnd() || PackageEmptyEnd() => false,
      CountEnd(:final count) => taken >= count,
      DaysEnd(:final days, :final lastDate) => date.isAfter(
        lastDate ?? timetable.startDate.addDays(days - 1),
      ),
      DateEnd(:final lastDate) => date.isAfter(lastDate),
    };
  }

  static SlotId _slotOf(PlanVersion version) => switch (_ruleOf(version)!) {
    ClockRule(:final slots) => slots.single.id,
    AfterPreviousRule(:final slot) => slot.id,
    _ => throw StateError('Друг вид в поредица.'),
  };

  /// Кога е започнало повторението: в часа на първото лекарство или с първия
  /// отговор в него, когато той е по-рано (BR5.3).
  int _begunAt(LocalDate date, int start) => [
    start,
    for (final plan in plans)
      for (final slot in {for (final one in live[plan.head.id]!) _slotOf(one)})
        ?answers[DatedKey(plan: plan.head.id, date: date, slot: slot)]
            ?.recordedAt
            .ms,
  ].reduce((a, b) => a < b ? a : b);

  bool _isChangedBetween(int from, int to) => live.values
      .expand((one) => one)
      .any((one) => one.effectiveFrom.ms > from && one.effectiveFrom.ms <= to);

  /// Повторението е по версиите, които важат, когато започва.
  _Member _memberAt(Plan plan, int start) {
    final version = live[plan.head.id]!.lastWhere(
      (one) => one.effectiveFrom.ms <= start,
      orElse: () => live[plan.head.id]!.first,
    );
    return switch (_ruleOf(version)!) {
      ClockRule(:final slots) => (
        plan: plan,
        version: version,
        slot: slots.single.id,
        dose: (slots.single.dose as SameDose).dose,
        wait: 0,
      ),
      AfterPreviousRule(:final waitMinutes, :final slot) => (
        plan: plan,
        version: version,
        slot: slot.id,
        dose: slot.dose,
        wait: waitMinutes,
      ),
      _ => throw StateError('Друг вид в поредица.'),
    };
  }

  DueKey _keyOf(_Member member, LocalDate date) =>
      DatedKey(plan: member.plan.head.id, date: date, slot: member.slot);

  Walked _walked(_Member member, LocalDate date, int moment, LocalTime? time) =>
      Walked(
        key: _keyOf(member, date),
        at: moment,
        decisive: moment,
        date: date,
        time: time,
        isMoved: false,
        version: member.version.id,
        dose: member.dose,
      );

  /// Приемът, който звъни или чака в едно повторение.
  Walked? _dueIn(
    LocalDate date,
    int start,
    List<_Member> members,
    int? nextStart,
    LocalTime time,
  ) {
    final index = members.indexWhere(
      (one) => !answers.isClosed(_keyOf(one, date)),
    );
    if (index < 0) return null;
    final member = members[index];
    final isOpen = answers.isOpen(_keyOf(member, date));
    if (index == 0) {
      final plan = member.plan;
      final isSilent = isSilentAt(set, plan, live[plan.head.id]!, start);
      return isOpen || !isSilent ? _walked(member, date, start, time) : null;
    }

    final before = [
      for (final one in members.take(index)) answers[_keyOf(one, date)]!,
    ];
    final latest = before
        .map(
          (one) => switch (one.state) {
            Taken(:final takenAt) => takenAt.ms,
            _ => one.recordedAt.ms,
          },
        )
        .reduce((a, b) => a > b ? a : b);
    final moment = latest + member.wait * minuteMs;
    final isOver =
        before.any(
          (one) => switch (one.state) {
            NoAnswer(:final late) => late,
            _ => false,
          },
        ) ||
        nextStart != null &&
            (moment >= nextStart ||
                before.any((one) => one.recordedAt.ms >= nextStart)) ||
        _isInterrupted(member.plan, start, nextStart);
    return isOpen || !isOver ? _walked(member, date, moment, null) : null;
  }

  /// „Пауза“ или скриване след началото спира повторението (BR5.3, BR6.10).
  bool _isInterrupted(Plan plan, int start, int? nextStart) {
    bool isInside(int moment) =>
        moment > start && (nextStart == null || moment < nextStart);
    return isSilentAt(set, plan, live[plan.head.id]!, start) ||
        live[plan.head.id]!.any(
          (one) =>
              one.status == PlanStatus.paused && isInside(one.effectiveFrom.ms),
        ) ||
        set.stops.any(
          (one) =>
              one.person == plan.head.person &&
              isInside(one.stoppedFrom.ms) &&
              (one.resumedFrom == null ||
                  one.resumedFrom!.ms > one.stoppedFrom.ms),
        );
  }
}
