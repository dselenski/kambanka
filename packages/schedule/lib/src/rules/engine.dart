import 'dart:math';

import '../local_time.dart';
import '../model/forecast.dart';
import '../model/keys.dart';
import '../model/last_intakes.dart';
import '../model/plan_set.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import '../model/zones.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';
import '../time/zone_clock.dart';
import '../time/zone_gap.dart';
import 'course.dart';
import 'planned.dart';
import 'preview.dart';
import 'remembered.dart';
import 'schedule_rules.dart';
import 'sequences.dart';
import 'since_last.dart';
import 'timeline.dart';

/// Плановете, часовете и спиранията в собствени списъци: дейността на нов план
/// може още да я няма, а `PlanSet` не би се създал без нея.
final class RulesData {
  const RulesData({
    required this.plans,
    required this.hours,
    required this.stops,
    required this.last,
    required this.zones,
    this.withdrawn = const {},
  });

  final List<Plan> plans;
  final List<DayPartHours> hours;
  final List<PersonStop> stops;
  final List<LastIntake> last;
  final ZoneSource zones;

  /// Версиите, отменени само за това смятане, и откога.
  final Map<PlanVersionId, Moment> withdrawn;

  RulesData copyWith({
    List<Plan>? plans,
    List<DayPartHours>? hours,
    List<PersonStop>? stops,
    List<LastIntake>? last,
    Map<PlanVersionId, Moment>? withdrawn,
  }) => RulesData(
    plans: plans ?? this.plans,
    hours: hours ?? this.hours,
    stops: stops ?? this.stops,
    last: last ?? this.last,
    zones: zones,
    withdrawn: withdrawn ?? this.withdrawn,
  );
}

/// След всеки възможен прием.
const _always = 1 << 52;

/// Събира отговора за период: приемите, свършилите и причините.
final class _Collector {
  final intakes = <(int, DueIntake)>[];
  final expired = <(int, DueIntake)>[];
  final _reasons = <(int, NotComputedReason), NotComputed>{};

  void explain(PlanTimeline line, NotComputedReason reason) =>
      _reasons[(line.order, reason)] = NotComputed(
        plan: line.id,
        reason: reason,
      );

  /// Намерените причини, казани за [line].
  void explainTo(
    PlanTimeline line,
    void Function(PlanTimeline, NotComputedReason) explain,
  ) {
    for (final one in _reasons.values) {
      explain(line, one.reason);
    }
  }

  static List<DueIntake> _sorted(List<(int, DueIntake)> items) {
    items.sort((a, b) {
      final moment = a.$2.plannedAt.ms.compareTo(b.$2.plannedAt.ms);
      if (moment != 0) return moment;
      final plan = a.$1.compareTo(b.$1);
      return plan == 0 ? _byKey(a.$2.key, b.$2.key) : plan;
    });
    return [for (final (_, one) in items) one];
  }

  /// При един план и час редът е по ключа, за да не зависи от реда на записите
  /// (BR1.3).
  static int _byKey(DueKey a, DueKey b) => switch ((a, b)) {
    (final DatedKey a, final DatedKey b) when a.date == b.date =>
      a.slot.value.compareTo(b.slot.value),
    (DatedKey(date: final a), DatedKey(date: final b)) => dayNumber(
      a,
    ).compareTo(dayNumber(b)),
    (NumberedKey(ordinal: final a), NumberedKey(ordinal: final b)) =>
      a.compareTo(b),
    (DatedKey(), NumberedKey()) => -1,
    (NumberedKey(), DatedKey()) => 1,
  };

  IntakeForecast get forecast => IntakeForecast(
    intakes: _sorted(intakes),
    expired: _sorted(expired),
    notComputed: [
      for (final key
          in _reasons.keys.toList()..sort((a, b) {
            final order = a.$1.compareTo(b.$1);
            return order == 0 ? a.$2.index.compareTo(b.$2.index) : order;
          }))
        _reasons[key]!,
    ],
  );
}

/// Правилата върху едни данни. Плановете се подреждат, когато потрябват.
final class RulesEngine implements ScheduleRules, PlanSurroundings {
  RulesEngine(this.data);

  final RulesData data;

  @override
  ZoneSource get zones => data.zones;

  @override
  final counts = RunningCounts();

  late final Map<PlanVersionId, Moment> _cancelled = {
    for (final plan in data.plans)
      for (final version in plan.versions)
        for (final id in version.cancels) id: version.recordedAt,
    ...data.withdrawn,
  };

  late final Map<PersonId, List<DayPartHours>> _hours = () {
    final found = <PersonId, List<DayPartHours>>{};
    for (final one in data.hours) {
      (found[one.person] ??= []).add(one);
    }
    for (final sets in found.values) {
      sets.sort((a, b) {
        final start = a.effectiveFrom.ms.compareTo(b.effectiveFrom.ms);
        return start == 0 ? a.changeNumber.compareTo(b.changeNumber) : start;
      });
    }
    return found;
  }();

  late final Map<PlanId, List<LastIntake>> _entries = () {
    final found = <PlanId, List<LastIntake>>{};
    for (final one in data.last) {
      (found[one.plan] ??= []).add(one);
    }
    return found;
  }();

  late final Map<PlanId, PlanTimeline> _lines = {
    for (final (index, plan) in data.plans.indexed)
      plan.head.id: PlanTimeline(
        plan: plan,
        order: index,
        cancelled: _cancelled,
        hours: _hours[plan.head.person] ?? const [],
        stops: [
          for (final one in data.stops)
            if (one.person == plan.head.person) one,
        ],
        entries: _entries[plan.head.id] ?? const [],
        around: this,
      ),
  };

  Iterable<PlanTimeline> get lines => _lines.values;

  PlanTimeline line(PlanId plan) =>
      _lines[plan] ?? (throw StateError('Планът го няма в подаденото.'));

  // Поредици

  /// Плановете, свързани през обща поредица сега или в друга версия.
  late final Map<PlanId, SequenceGroup> _groups = () {
    final byId = <SequenceId, Set<PlanTimeline>>{};
    for (final line in lines) {
      for (final info in line.versions) {
        if (info.version.sequence?.id case final id?) {
          (byId[id] ??= {}).add(line);
        }
      }
    }
    final sets = <Set<PlanTimeline>>[];
    for (final one in byId.values) {
      final joined = {...one};
      sets.removeWhere((other) {
        if (!other.any(joined.contains)) return false;
        joined.addAll(other);
        return true;
      });
      sets.add(joined);
    }
    return {
      for (final set in sets)
        if (SequenceGroup(
              set.toList()..sort((a, b) => a.order.compareTo(b.order)),
              counts,
            )
            case final group)
          for (final line in set) line.id: group,
    };
  }();

  SequenceGroup? groupOf(PlanId plan) => _groups[plan];

  @override
  bool hasOthers(Planned first) =>
      _groups[first.key.plan]?.hasOthers(first) ?? false;

  @override
  bool hasEntryBefore(Planned first, Stage stage) =>
      _groups[first.key.plan]?.hasEntryBefore(first, stage) ?? false;

  @override
  Iterable<(PlanTimeline, VersionInfo)> othersAround(
    PlanTimeline line,
    SequenceId sequence,
    Moment start,
  ) => _groups[line.id]?.othersAround(line, sequence, start) ?? const [];

  @override
  Iterable<CountedIntake> repeatedOn(
    PlanTimeline timeline,
    int day,
    VersionInfo last,
  ) => _groups[timeline.id]?.repeatedOn(timeline, day, last) ?? const [];

  final _sinceLast = <PlanId, SinceLastPlan>{};

  SinceLastPlan sinceLastOf(PlanTimeline line) =>
      _sinceLast[line.id] ??= SinceLastPlan(line);

  // Друг вариант на данните

  @override
  ScheduleRules withRecords(List<PlanRecord> records) {
    final versions = <PlanId, List<PlanVersion>>{};
    for (final one in records.whereType<PlanVersion>()) {
      (versions[one.plan] ??= []).add(one);
    }
    final known = {for (final one in data.plans) one.head.id};
    final heads = [
      for (final one in records.whereType<PlanHead>())
        if (!known.contains(one.id)) one,
    ];
    final stops = {
      for (final one in records.whereType<PersonStop>()) one.id: one,
    };
    return RulesEngine(
      data.copyWith(
        plans: [
          for (final one in data.plans)
            if (versions[one.head.id] case final added?)
              Plan(head: one.head, versions: [...one.versions, ...added])
            else
              one,
          for (final one in heads)
            Plan(head: one, versions: versions[one.id] ?? const []),
        ],
        hours: [...data.hours, ...records.whereType<DayPartHours>()],
        stops: [
          for (final one in data.stops) stops.remove(one.id) ?? one,
          ...stops.values,
        ],
      ),
    );
  }

  @override
  ScheduleRules withoutVersions(List<PlanVersionId> versions, Moment now) =>
      RulesEngine(
        data.copyWith(
          withdrawn: {
            ...data.withdrawn,
            for (final one in versions) one: _cancelled[one] ?? now,
          },
        ),
      );

  /// Същите данни, сякаш и тези приеми имат запис.
  RulesEngine withEntries(List<LastIntake> entries) {
    final keys = {for (final one in entries) one.key};
    return RulesEngine(
      data.copyWith(
        last: [
          for (final one in data.last)
            if (one.key == null || !keys.contains(one.key)) one,
          ...entries,
        ],
      ),
    );
  }

  // Версии и часове

  @override
  ({PlanVersion current, List<PlanVersion> upcoming}) versionsAt(
    PlanId plan,
    Moment now,
  ) {
    final it = line(plan);
    return (
      current: (it.versionAt(now) ?? it.versions.first).version,
      upcoming: [
        for (final one in it.versions)
          if (one.start.ms > now.ms) one.version,
      ],
    );
  }

  @override
  List<PlanVersion> inSequence(SequenceId sequence, Moment now) =>
      [
        for (final it in lines)
          if (it.versions.isNotEmpty)
            if (versionsAt(it.id, now) case (:final current, :final upcoming))
              for (final one in {current, ...upcoming})
                if (one.sequence?.id == sequence) one,
      ]..sort((a, b) {
        final start = a.effectiveFrom.ms.compareTo(b.effectiveFrom.ms);
        return start == 0
            ? a.sequence!.position.compareTo(b.sequence!.position)
            : start;
      });

  @override
  HoursSet hoursAt(PersonId person, Moment moment) {
    final sets = _hours[person];
    if (sets == null) return startHours;
    return sets
        .lastWhere(
          (one) => one.effectiveFrom.ms <= moment.ms,
          orElse: () => sets.first,
        )
        .hours;
  }

  // Приеми

  @override
  IntakeForecast intakes(Moment from, Moment to, {Set<PlanId>? plans}) {
    final result = _Collector();
    bool isWanted(PlanTimeline line) => plans?.contains(line.id) ?? true;
    final groups = <SequenceGroup>{};
    for (final it in lines) {
      if (!isWanted(it) || it.versions.isEmpty) continue;
      if (groupOf(it.id) case final group?) groups.add(group);
      _guard(result, it, () => _ownIntakes(result, it, from, to));
      _guard(result, it, () => _explain(result, it, from, to));
    }
    for (final group in groups) {
      _groupIntakes(result, group, from, to, isWanted);
    }
    return result.forecast;
  }

  /// Каквото е намерено преди липсата, остава; планът получава причина.
  static void _guard(
    _Collector result,
    PlanTimeline line,
    void Function() compute,
  ) {
    try {
      compute();
    } on ZoneGap catch (gap) {
      result.explain(line, reasonOf(gap));
    }
  }

  static NotComputedReason reasonOf(ZoneGap gap) => switch (gap) {
    ZoneGap.unknownZone => NotComputedReason.unknownZone,
    ZoneGap.zoneRangeMissing => NotComputedReason.zoneRangeMissing,
  };

  /// Приемите на плана извън поредиците му.
  void _ownIntakes(
    _Collector result,
    PlanTimeline line,
    Moment from,
    Moment to,
  ) {
    // Всяко се смята отделно: каквото не зависи от липсата, остава (NFR7.11).
    for (final one in line.openEntries) {
      _guard(result, line, () {
        if (_openOwn(line, one) case final open? when open.moment.ms < to.ms) {
          _add(result, line, open);
        }
      });
    }
    _guard(result, line, () => _sinceLastIntake(result, line, from, to));
    if (!line.isActiveWithin(from, to) || !line.hasOwnTimes) return;
    if (line.unknownWithin(from, to, isLeading: false).isNotEmpty) {
      result.explain(line, NotComputedReason.unknownZone);
    }
    final last = (to.ms / dayMs).floor() + 1;
    for (var bucket = (from.ms / dayMs).floor() - 2; bucket <= last; bucket++) {
      for (final one in line.on(bucket)) {
        if (one.info.isLeading ||
            one.moment.ms < from.ms ||
            one.moment.ms >= to.ms ||
            !line.isGiven(one)) {
          continue;
        }
        if (one.isCovered) {
          _add(result, line, one);
        } else {
          result.explain(line, NotComputedReason.zoneRangeMissing);
        }
      }
    }
  }

  /// Отвореният прием, ако не е от повторение или от „според последния прием“.
  Planned? _openOwn(PlanTimeline line, LastIntake entry) {
    if (line.infoOf(entry.version)?.sinceLast != null) return null;
    if (_repetitionOf(line, entry) != null) return null;
    return line.openPlanned(entry);
  }

  Repetition? _repetitionOf(PlanTimeline line, LastIntake entry) {
    final key = entry.key;
    if (key is! DatedKey) return null;
    return groupOf(line.id)
        ?.on(dayNumber(key.date))
        .where((one) => one.members.any((member) => member.key == key))
        .firstOrNull;
  }

  void _add(_Collector result, PlanTimeline line, Planned one) {
    result.intakes.add((
      line.order,
      _dueOf(line, one, nextMoment: _nextAfter(result, line, one.moment)),
    ));
  }

  static DueIntake _dueOf(
    PlanTimeline line,
    Planned one, {
    Moment? nextMoment,
  }) => DueIntake(
    key: one.key,
    version: one.info.version.id,
    slot: one.slot,
    plannedAt: one.moment,
    planDate: dateOfDay(one.day),
    setTime: one.setTime,
    zone: one.info.version.zone,
    dose: one.dose,
    nextIntakeAt: nextMoment,
  );

  /// Най-ранният следващ прием по плана от всякакъв вид (BR5.8).
  Moment? _nextAfter(_Collector result, PlanTimeline line, Moment after) {
    Moment? found;
    void offer(Moment? moment) {
      if (moment != null &&
          moment.ms > after.ms &&
          (found == null || moment.ms < found!.ms)) {
        found = moment;
      }
    }

    _guard(result, line, () {
      final own = line.nextPlanned(after);
      offer(own.at);
      if (own.gap case final gap?) throw gap;
    });
    _guard(result, line, () {
      final next = groupOf(line.id)?.nextFor(line.id, after);
      offer(next?.found?.earliestOf(line.id));
      if (next?.gap case final gap?) throw gap;
    });
    _guard(result, line, () {
      final since = sinceLastOf(line);
      if (since.open.isEmpty) {
        offer(since.due(notBefore: after).due?.time.moment);
      }
    });
    return found;
  }

  void _sinceLastIntake(
    _Collector result,
    PlanTimeline line,
    Moment from,
    Moment to,
  ) {
    final since = sinceLastOf(line);
    if (since.bases.isEmpty) {
      // Чакащ по отменена версия, а друга такава няма (BR6.7).
      for (final one in since.open) {
        if (line.openPlanned(one) case final old? when old.moment.ms < to.ms) {
          _add(result, line, old);
        }
      }
      return;
    }
    for (final one in since.open.take(
      since.open.isEmpty ? 0 : since.open.length - 1,
    )) {
      if (line.openPlanned(one) case final old? when old.moment.ms < to.ms) {
        result.intakes.add((line.order, _dueOf(line, old)));
      }
    }
    final (:due, :gaps) = since.due(notBefore: from);
    _explainGaps(result, line, gaps, from.ms, to.ms);
    if (due == null) return;
    final moment = due.time.moment;
    if (moment.ms >= to.ms || !due.isOpen && moment.ms < from.ms) return;
    if (!due.isOpen && !due.time.info.clock.isCovered(moment)) {
      result.explain(line, NotComputedReason.zoneRangeMissing);
      return;
    }
    result.intakes.add((line.order, _sinceLastDue(result, line, due)));
  }

  /// Причините, които важат някъде от [from] до преди [to].
  static void _explainGaps(
    _Collector result,
    PlanTimeline line,
    List<SinceLastGap> gaps,
    int from,
    int to,
  ) {
    for (final one in gaps) {
      final until = min(to, one.until?.ms ?? to);
      if (_isShownWithin(line, max(from, one.from.ms), until)) {
        result.explain(line, one.reason);
      }
    }
  }

  DueIntake _sinceLastDue(
    _Collector result,
    PlanTimeline line,
    SinceLastDue due,
  ) {
    final info = due.time.info;
    var next = due.next;
    if (line.hasOwnTimes) {
      final own = line.nextPlanned(due.time.moment).at;
      if (own != null && (next == null || own.ms < next.ms)) next = own;
    }
    if (next != null && !info.clock.isCovered(next)) {
      result.explain(line, NotComputedReason.zoneRangeMissing);
      next = null;
    }
    return DueIntake(
      key: due.key,
      version: info.version.id,
      plannedAt: due.time.moment,
      planDate: dateOfDay(due.day),
      zone: info.version.zone,
      dose: info.sinceLast!.slot.dose,
      nextIntakeAt: next,
      startedBy: due.time.startedBy,
      followRule: due.followRule,
    );
  }

  void _groupIntakes(
    _Collector result,
    SequenceGroup group,
    Moment from,
    Moment to,
    bool Function(PlanTimeline) isWanted,
  ) {
    void explain(NotComputedReason reason) {
      for (final one in group.lines) {
        if (isWanted(one) && one.isActiveWithin(from, to)) {
          result.explain(one, reason);
        }
      }
    }

    for (final (line, _) in group.unknownWithin(from, to)) {
      if (isWanted(line)) result.explain(line, NotComputedReason.unknownZone);
    }
    try {
      final last = (to.ms / dayMs).floor() + 1;
      final days = {
        for (var day = (from.ms / dayMs).floor() - 2; day <= last; day++) day,
        // Повторение отпреди периода може още да върви (W1).
        ?group.lastBefore(from, (_) => true)?.first.day,
        ...group.openDays,
      }.toList()..sort();
      for (final day in days) {
        for (final one in group.on(day)) {
          if (one.first.isCovered || one.isWaiting) {
            _repetitionIntakes(result, group, one, from, to, isWanted);
          }
          if (!one.first.isCovered &&
              one.start.ms >= from.ms &&
              one.start.ms < to.ms) {
            explain(NotComputedReason.zoneRangeMissing);
          }
        }
      }
    } on ZoneGap catch (gap) {
      explain(reasonOf(gap));
    }
  }

  void _repetitionIntakes(
    _Collector result,
    SequenceGroup group,
    Repetition repetition,
    Moment from,
    Moment to,
    bool Function(PlanTimeline) isWanted,
  ) {
    if (repetition.start.ms >= to.ms) {
      // Лекарство може да е отбелязано и преди началото, но приемът не звъни.
      if (repetition.members.every((one) => one.entry == null)) return;
    }
    final (:due, :expired, :expiredAt) = group.stateOf(repetition);
    if (expiredAt != null && expiredAt.ms < to.ms) {
      for (final one in expired) {
        if (isWanted(one.line)) {
          result.expired.add((
            one.line.order,
            _memberDue(repetition, one, expiredAt),
          ));
        }
      }
    }
    if (due == null || due.moment.ms >= to.ms) return;
    if (!due.isOpen && due.moment.ms < from.ms) return;
    // Чакащият е в записания си час, а нов извън таблицата не се дава (BR2.7).
    if (!due.isOpen && !repetition.first.isCovered) return;
    if (!isWanted(due.member.line)) return;
    result.intakes.add((
      due.member.line.order,
      repetitionIntake(result.explain, group, due),
    ));
  }

  static DueIntake _memberDue(
    Repetition repetition,
    Member member,
    Moment moment, {
    Moment? nextIntakeAt,
    DueKey? startedBy,
    FollowRule? followRule,
  }) => DueIntake(
    key: member.key,
    version: member.info.version.id,
    slot: member.key.slot,
    plannedAt: moment,
    planDate: member.key.date,
    setTime: identical(repetition.members.first, member)
        ? repetition.first.setTime
        : null,
    zone: member.info.version.zone,
    dose: member.dose,
    nextIntakeAt: nextIntakeAt,
    startedBy: startedBy,
    followRule: followRule,
  );

  DueIntake repetitionIntake(
    void Function(PlanTimeline line, NotComputedReason reason) explain,
    SequenceGroup group,
    RepetitionDue due,
  ) {
    final RepetitionDue(:repetition, :member, :nextStart) = due;
    if (nextStart.gap case final gap?) explain(member.line, reasonOf(gap));
    Moment? nextOf(Member one) {
      final gaps = _Collector();
      final moment = _nextAfter(gaps, one.line, repetition.start);
      for (final gap in gaps._reasons.values) {
        explain(member.line, gap.reason);
      }
      return moment;
    }

    return _memberDue(
      repetition,
      member,
      due.moment,
      nextIntakeAt: nextOf(member),
      startedBy: due.startedBy,
      followRule: due.steps.isEmpty
          ? null
          : SequenceFollow(
              startsAfter: member.key,
              endsBefore: nextStart.found?.start,
              steps: [
                for (final one in due.steps)
                  FollowStep(
                    key: one.key,
                    slot: one.key.slot,
                    plan: one.line.id,
                    version: one.info.version.id,
                    dose: one.dose,
                    afterTakenMinutes: one.waitMinutes,
                    afterMissedMinutes: one.waitMinutes,
                    nextIntakeAt: nextOf(one),
                  ),
              ],
            ),
    );
  }

  /// Защо по план, който действа в периода, няма приеми или край (BR1.4).
  void _explain(_Collector result, PlanTimeline line, Moment from, Moment to) {
    for (final info in line.versions) {
      final phases = info.version.timetable?.phases ?? const <Phase>[];
      if (info.version.status != PlanStatus.active ||
          !phases.any((one) => _reasonFor(one) != null)) {
        continue;
      }
      final start = info.start.ms > from.ms ? info.start.ms : from.ms;
      final end = info.end == null || info.end!.ms > to.ms
          ? to.ms
          : info.end!.ms;
      if (start >= end) continue;
      // Фаза и връщане на човека може да започнат в непълен ден от периода.
      final last = info.clock.nearDayAt(Moment(end - 1));
      var ms = start;
      for (var day = info.clock.nearDayAt(Moment(start)); day <= last; day++) {
        final until = min(
          end,
          info.clock.nearMomentOn(day + 1, midnight).moment.ms,
        );
        final reason = _reasonFor(info.course!.spanAt(day)?.phase);
        if (reason != null && _isShownWithin(line, ms, until)) {
          result.explain(line, reason);
        }
        ms = max(ms, until);
      }
    }
  }

  /// Дали от [from] до преди [until] има момент, в който човекът не е скрит.
  static bool _isShownWithin(PlanTimeline line, int from, int until) => [
    from,
    for (final one in line.stops) ?one.resumedFrom?.ms,
  ].any((ms) => ms >= from && ms < until && line.stopAt(Moment(ms)) == null);

  static NotComputedReason? _reasonFor(Phase? phase) => switch (phase) {
    IntakePhase(rule: EventRule()) => NotComputedReason.eventRule,
    IntakePhase(end: PackageEmptyEnd()) => NotComputedReason.packageEmpty,
    _ => null,
  };

  @override
  IntakeForecast next(PlanId plan, Moment after) {
    final it = line(plan);
    final result = _Collector();
    if (it.versions.isEmpty) return result.forecast;
    final open = openOf(it, explain: result.explain);
    if (open.isNotEmpty) {
      result.intakes.add((it.order, open.first));
    } else {
      firstAfter(
        it,
        after,
        explain: result.explain,
      ).forEach((one) => result.intakes.add((it.order, one)));
    }
    final until = switch (result.intakes) {
      [(_, final found), ...] when found.plannedAt.ms > after.ms =>
        found.plannedAt.ms + 1,
      [] => after.ms + 366 * dayMs,
      _ => after.ms + 1,
    };
    _guard(result, it, () => _explain(result, it, after, Moment(until)));
    return result.forecast;
  }

  /// Чакащият и отложените приеми на плана, по час. Каквото не може да се
  /// сметне, липсва, а причината се дава на [explain].
  List<DueIntake> openOf(
    PlanTimeline line, {
    void Function(PlanTimeline, NotComputedReason)? explain,
  }) {
    if (line.openEntries.isEmpty) return const [];
    final keys = {for (final one in line.openEntries) one.key};
    final result = _Collector();
    // Само за сравнение: дни дотам не се обхождат.
    const always = Moment(_always);
    for (final one in line.openEntries) {
      _guard(result, line, () {
        if (_openOwn(line, one) case final open?) _add(result, line, open);
      });
    }
    // И самото подреждане на версиите може да пита за зоната.
    _guard(result, line, () {
      if (sinceLastOf(line).open.isNotEmpty) {
        _sinceLastIntake(result, line, always, always);
      }
    });
    if (groupOf(line.id) case final group?) {
      _guard(result, line, () {
        for (final day in group.openDays) {
          for (final one in group.on(day)) {
            if (!one.first.isCovered && !one.isWaiting) continue;
            _repetitionIntakes(
              result,
              group,
              one,
              always,
              always,
              (other) => other == line,
            );
          }
        }
      });
    }
    if (explain != null) result.explainTo(line, explain);
    return [
      for (final one in result.forecast.intakes)
        if (keys.contains(one.key)) one,
    ];
  }

  /// Първият неотговорен прием на плана след [after]: празно или един. С
  /// [only] се гледат само приемите по тези версии.
  List<DueIntake> firstAfter(
    PlanTimeline line,
    Moment after, {
    void Function(PlanTimeline, NotComputedReason)? explain,
    Set<PlanVersionId>? only,
  }) {
    final result = _Collector();
    bool isWanted(VersionInfo info) => only?.contains(info.version.id) ?? true;
    final found = <DueIntake>[];
    var isLimit = false;
    _guard(result, line, () {
      final own = line.nextAfter(after, isWanted: isWanted);
      if (own.found case final one?) {
        found.add(
          _dueOf(line, one, nextMoment: _nextAfter(result, line, one.moment)),
        );
      }
      if (own.gap case final gap?) throw gap;
      isLimit = own.isLimit;
    });
    _guard(result, line, () {
      final (:due, :gaps) = sinceLastOf(line).due(notBefore: after);
      _explainGaps(result, line, gaps, after.ms + 1, _always);
      if (due == null ||
          due.time.moment.ms <= after.ms ||
          !isWanted(due.time.info)) {
        return;
      }
      if (!due.time.info.clock.isCovered(due.time.moment)) {
        throw ZoneGap.zoneRangeMissing;
      }
      found.add(_sinceLastDue(result, line, due));
    });
    if (groupOf(line.id) case final group?) {
      _guard(result, line, () {
        final running = group.lastBefore(
          Moment(after.ms + 1),
          (one) => one.has(line.id),
        );
        final next = group.nextOwn(line.id, after, isWanted: isWanted);
        for (final one in [?running, ?next.found]) {
          final due = group.stateOf(one).due;
          if (due != null &&
              due.member.line == line &&
              due.moment.ms > after.ms &&
              isWanted(due.member.info)) {
            found.add(repetitionIntake(result.explain, group, due));
            break;
          }
        }
        if (next.gap case final gap?) throw gap;
        isLimit = isLimit || next.isLimit;
      });
    }
    if (found.isEmpty && isLimit) {
      result.explain(line, NotComputedReason.searchLimit);
    }
    if (explain != null) result.explainTo(line, explain);
    found.sort((a, b) => a.plannedAt.ms.compareTo(b.plannedAt.ms));
    return found.take(1).toList();
  }

  @override
  IntakeForecast preview(Set<PlanVersionId> fresh, Moment now) =>
      PreviewFinder(this, fresh, now).find();

  // Нова версия

  /// Планът с тази версия, и когато тя още не е добавена.
  (RulesEngine, PlanTimeline, VersionInfo) _withVersion(PlanVersion version) {
    if (_lines[version.plan] case final known?) {
      final info = known.infoOf(version.id);
      if (info != null) return (this, known, info);
    }
    final RulesEngine added;
    if (_lines.containsKey(version.plan)) {
      added = withRecords([version]) as RulesEngine;
    } else {
      // Човекът още не е известен; часовете за частите от деня са началните.
      final head = PlanHead(
        id: version.plan,
        person: const PersonId(''),
        subject: const MedicineSubject(id: MedicineId('')),
        recordedAt: version.recordedAt,
      );
      added = withRecords([head, version]) as RulesEngine;
    }
    final line = added.line(version.plan);
    return (added, line, line.infoOf(version.id)!);
  }

  HoursSet _hoursFor(PlanTimeline line, Moment moment) =>
      hoursAt(line.plan.head.person, moment);

  static Moment _covered(ZoneClock clock, Moment moment) =>
      clock.isCovered(moment) ? moment : throw ZoneGap.zoneRangeMissing;

  /// Дните от началото на версията до 10 години след първия ден на графика ѝ.
  static Iterable<int> _daysFrom(VersionInfo info) sync* {
    final first = info.clock.dayAt(info.start);
    final last = dayNumber(
      addMonths(dateOfDay(max(first, info.firstDay ?? first)), searchMonths),
    );
    for (var day = first - 1; day <= last; day++) {
      yield day;
    }
  }

  @override
  LocalDate? firstDay(PlanVersion version) {
    final (engine, line, info) = _withVersion(version);
    final start = info.start;
    final phase = version.timetable?.phases.firstOrNull;
    final rule = phase is IntakePhase ? phase.rule : null;
    switch (rule) {
      case ElapsedHoursRule(:final everyMinutes, :final countFrom):
        final every = everyMinutes * minuteMs;
        final since = start.ms - countFrom.ms;
        final number = since <= 0 ? 0 : (since + every - 1) ~/ every;
        return info.clock.dateAt(Moment(countFrom.ms + number * every));
      case SinceLastRule(:final countFrom):
        return info.clock.dateAt(countFrom ?? start);
      case ClockRule() || FixedHoursRule() || DatesRule():
        final hours = engine._hoursFor(line, start);
        for (final day in _daysFrom(info)) {
          for (final one in line.freeOn(info, hours, day)) {
            if (!line.isSince(info, one)) continue;
            _covered(info.clock, one.moment);
            return dateOfDay(day);
          }
        }
        return null;
      case AfterPreviousRule():
        final first = engine._leaderOf(info);
        return first == null ? null : engine.firstDay(first.version);
      case null || EventRule() || AsNeededRule():
        return info.clock.dateAt(start);
    }
  }

  /// Лекарството с позиция 1 в поредицата на [info] от същото начало.
  VersionInfo? _leaderOf(VersionInfo info) {
    final sequence = info.version.sequence?.id;
    if (sequence == null) return null;
    return lines
        .expand((one) => one.versions)
        .where((one) => one.isLeading && one.version.sequence!.id == sequence)
        .where((one) => one.start.ms <= info.start.ms)
        .fold(null, (last, one) {
          return last == null || one.start.ms >= last.start.ms ? one : last;
        });
  }

  @override
  List<Moment> momentsOn(PlanVersion version, LocalDate day) {
    final (engine, line, info) = _withVersion(version);
    final number = dayNumber(day);
    final hours = engine._hoursFor(line, info.start);
    final moments = [
      // При изминало време денят по зоната е в до три кофи по UTC.
      for (final bucket
          in info.hasElapsed ? [number - 1, number, number + 1] : [number])
        for (final one in line.rawOn(info, hours, bucket))
          if (one.day == number && one.isInCourse)
            _covered(info.clock, one.moment),
      if (info.sinceLast?.countFrom case final first?)
        if (info.clock.dateAt(first) == day) first,
    ];
    return moments..sort((a, b) => a.ms.compareTo(b.ms));
  }

  @override
  bool givesIntakes(PlanVersion version) => _hasIntakes(
    version,
    (engine, line, info, day) => [
      for (final one in line.rawOn(
        info,
        engine._hoursFor(line, info.start),
        day,
      ))
        if (one.moment.ms >= info.start.ms) one,
    ],
  );

  @override
  bool bringsIntakes(PlanVersion version) {
    final passed = [
      for (final one in data.last)
        if ((one.plannedAt ?? one.recordedAt).ms < version.effectiveFrom.ms)
          one,
    ];
    return RulesEngine(data.copyWith(last: passed))._hasIntakes(
      version,
      (engine, line, info, day) => [
        for (final one in line.on(day))
          if (one.info == info && !line.isClosed(one.key)) one,
      ],
    );
  }

  /// Дали [on] намира прием в някой ден от началото на версията до края ѝ.
  /// Зависимо лекарство участва в повторенията на първото в поредицата си.
  bool _hasIntakes(
    PlanVersion version,
    List<Planned> Function(RulesEngine, PlanTimeline, VersionInfo, int day) on,
  ) {
    final (engine, line, info) = _withVersion(version);
    if (info.rules.any((one) => one is AsNeededRule || one is EventRule)) {
      return true;
    }
    if (info.sinceLast != null) {
      return engine.sinceLastOf(line).givesIntakes(info);
    }
    final leader = info.hasDates || info.hasElapsed
        ? null
        : engine._leaderOf(info);
    if (leader == null && !info.hasDates && !info.hasElapsed) return false;
    for (final day in _daysFrom(info)) {
      if (line.isOverBy(info, day - 1) && day > info.course!.start) {
        return false;
      }
      final found = leader == null
          ? on(engine, line, info, day).any((one) => one.isInCourse)
          : info.course!.spanAt(day)?.phase is IntakePhase &&
                on(
                  engine,
                  engine.line(leader.version.plan),
                  leader,
                  day,
                ).isNotEmpty;
      if (found) return true;
    }
    return false;
  }

  @override
  Phase? phaseOn(PlanVersion version, LocalDate day) =>
      _withVersion(version).$3.course?.spanAt(dayNumber(day))?.phase;

  @override
  List<Moment> plannedOn(PlanId plan, LocalDate day) {
    final number = dayNumber(day);
    return [
      for (final one in line(plan).on(number))
        if (one.info.version.sequence == null && one.isInCourse)
          if (line(plan).byKey[one.key]?.state
              case null || Waiting() || Snoozed())
            one.moment,
      ...?groupOf(plan)?.earliestOn(plan, number),
    ];
  }

  @override
  LocalDate? lastDay(PlanVersion version, LocalDate by) =>
      switch (_withVersion(version).$3.course?.endBy(dayNumber(by))) {
        final day? => dateOfDay(day),
        null => null,
      };

  // Към записа на промяната

  @override
  bool isFinished(PlanVersion version, Moment now) {
    final (_, line, info) = _withVersion(version);
    info.clock.dayAt(now);
    return line.isFinished(info, now);
  }

  @override
  LocalDate firstFreeDay(
    Iterable<PlanId> plans,
    LocalDate from, {
    ZoneId? movedTo,
  }) {
    final clock = movedTo == null ? null : ZoneClock.of(zones, movedTo);
    final busy = <int>{};
    for (final id in plans) {
      final it = _lines[id];
      if (it == null) continue;
      for (final one in it.byKey.values) {
        final planned = one.plannedAt;
        final day = clock == null || planned == null
            ? it.dayOfEntry(one)
            : clock.dayAt(planned);
        if (day != null) busy.add(day);
      }
    }
    var day = dayNumber(from);
    while (busy.contains(day)) {
      day++;
    }
    return dateOfDay(day);
  }

  @override
  Moment? lastOldIntake(
    PlanId plan, {
    required Moment now,
    required int everyMinutes,
    Moment? leavesAt,
  }) {
    final it = line(plan);
    Moment? last;
    void offer(Moment? moment) {
      if (moment != null && (last == null || moment.ms > last!.ms)) {
        last = moment;
      }
    }

    for (final one in it.byKey.values) {
      offer(one.plannedAt);
    }
    // По часовника интервалът може да е с някой час по-дълъг.
    final from = Moment(now.ms - everyMinutes * minuteMs - dayMs);
    _oldByPlan(it, from, now).forEach(offer);
    final group = groupOf(plan);
    if (leavesAt != null) {
      final repetition = group?.lastBefore(leavesAt, (one) => one.has(plan));
      if (repetition != null) {
        offer(_covered(it.versions.last.clock, repetition.earliestOf(plan)));
      }
    }
    // Непозната зона пречи само ако може да крие по-късен прием (BR2.7).
    final after = Moment(max(from.ms, (last?.ms ?? from.ms) + 1));
    if (it.unknownWithin(after, now, isLeading: false).isNotEmpty ||
        group != null &&
            group
                .unknownWithin(after, leavesAt ?? now)
                .any((one) => one.$1 == it)) {
      throw ZoneGap.unknownZone;
    }
    return last;
  }

  /// Часовете по графика без запис между [from] и [now]: може да са на по-малко
  /// от интервала преди нов прием.
  Iterable<Moment> _oldByPlan(
    PlanTimeline line,
    Moment from,
    Moment now,
  ) sync* {
    if (line.hasOwnTimes) {
      final last = (now.ms / dayMs).floor() + 1;
      for (var bucket = (from.ms / dayMs).floor(); bucket <= last; bucket++) {
        for (final one in line.on(bucket)) {
          if (!one.info.isLeading &&
              one.moment.ms <= now.ms &&
              line.isGiven(one)) {
            yield _covered(one.info.clock, one.moment);
          }
        }
      }
    }
    final since = sinceLastOf(line);
    if (since.open.isEmpty) {
      if (since.due(notBefore: from).due?.time.moment case final moment?
          when moment.ms <= now.ms) {
        yield moment;
      }
    }
    final repetition = groupOf(line.id)?.lastBefore(
      Moment(now.ms + 1),
      (one) => one.waitedFor(line.id).isNotEmpty,
    );
    final moment = repetition?.earliestOf(line.id);
    if (moment != null && moment.ms <= now.ms && line.isActiveAt(moment)) {
      yield _covered(line.versions.last.clock, moment);
    }
  }

  @override
  int startOrdinal(
    PlanId plan, {
    required Moment countFrom,
    required Moment now,
  }) {
    final it = _lines[plan];
    if (it == null || it.versions.isEmpty) return 1;
    final known = sinceLastOf(it).largestKnown;
    final old = (it.versionAt(now) ?? it.versions.first);
    if (old.sinceLast != null) {
      final hours = (countFrom.ms - now.ms) ~/ (60 * minuteMs);
      return known + 1000 + (hours > 0 ? hours : 0);
    }
    final elapsed = old.rules.whereType<ElapsedHoursRule>().firstOrNull;
    if (elapsed == null) return known + 1;
    // Старият график може да продължи, ако новият бъде отменен.
    final last =
        SinceLastPlan.lastElapsed(old, countFrom) ?? elapsed.startOrdinal - 1;
    return max(known, last + aheadOrdinals) + 1;
  }

  @override
  bool isRepetitionOpen(PlanId plan, Moment now) {
    final it = line(plan);
    final group = groupOf(plan);
    if (group == null || !it.isActiveAt(now)) return false;
    final running = group.lastBefore(
      Moment(now.ms + 1),
      (one) => one.has(plan),
    );
    // Лекарство, отбелязано преди реда си, също започва повторението.
    final early = group.nextAfter(
      now,
      (one) =>
          one.has(plan) && one.members.any((member) => member.entry != null),
      plans: {plan},
      days: 2,
    );
    return [?early.found, ?running].any((one) {
      final due = group.stateOf(one).due;
      if (due == null || SequenceGroup.isStopped(one, now)) return false;
      // Започне ли следващото, старото се довършва само докато чака. Приемите
      // му може и да не са подадени (К6).
      final next = due.nextStart.found?.start;
      return due.isOpen || next == null || next.ms > now.ms;
    });
  }
}
