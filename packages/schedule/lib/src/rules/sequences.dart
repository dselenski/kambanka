import 'dart:math';

import '../model/dose.dart';
import '../model/keys.dart';
import '../model/last_intakes.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import '../time/dates.dart';
import '../time/zone_gap.dart';
import 'course.dart';
import 'planned.dart';
import 'remembered.dart';
import 'timeline.dart';

/// Едно лекарство в едно повторение.
final class Member {
  const Member({
    required this.line,
    required this.info,
    required this.key,
    required this.dose,
    required this.waitMinutes,
  });

  final PlanTimeline line;
  final VersionInfo info;
  final DatedKey key;
  final Dose? dose;
  final int waitMinutes;

  LastIntake? get entry => line.byKey[key];

  bool get isAnswered => switch (entry?.state) {
    null || Waiting() || Snoozed() => false,
    _ => true,
  };
}

/// Едно минаване на поредица: лекарствата, които участват, по ред (BR5.9).
final class Repetition {
  const Repetition({
    required this.first,
    required this.leader,
    required this.members,
  });

  /// Приемът на лекарството с позиция 1: дава деня и началото.
  final Planned first;
  final PlanTimeline leader;
  final List<Member> members;

  Moment get start => first.moment;
  SequenceId get sequence => first.info.version.sequence!.id;

  /// Кога е започнало: с часа на първото или с по-ранен запис (BR5.3).
  Moment get began => Moment(
    [for (final one in members) ?one.entry?.recordedAt.ms].fold(start.ms, min),
  );

  /// Най-ранният възможен час на лекарството: началото и изчакванията.
  Moment earliestOf(PlanId plan) {
    var moment = start.ms;
    for (final (index, one) in members.indexed) {
      if (index > 0) moment += one.waitMinutes * minuteMs;
      if (one.line.id == plan) return Moment(moment);
    }
    throw StateError('Лекарството не е в повторението.');
  }

  bool has(PlanId plan) => members.any((one) => one.line.id == plan);

  /// Дали някой прием в него вече е звънял и чака.
  bool get isWaiting =>
      members.any((one) => one.entry != null && !one.isAnswered);

  /// Неотговорените до лекарството, включително то: преди тях то няма час.
  /// Празно, когато е отговорено или не участва.
  List<Member> waitedFor(PlanId plan) {
    final index = members.indexWhere((one) => one.line.id == plan);
    if (index < 0 || members[index].isAnswered) return const [];
    return [
      for (final one in members.take(index + 1))
        if (!one.isAnswered) one,
    ];
  }
}

/// Прием от повторение, готов за отговора: лекарството, часът и кой го пуска.
final class RepetitionDue {
  const RepetitionDue({
    required this.repetition,
    required this.member,
    required this.moment,
    required this.isOpen,
    this.startedBy,
    this.steps = const [],
    this.nextStart = _none,
  });

  final Repetition repetition;
  final Member member;
  final Moment moment;

  /// Чака или е отложен.
  final bool isOpen;
  final DueKey? startedBy;

  /// Неотговорените след него; празно, когато отговорът му не пуска нищо.
  final List<Member> steps;
  final NextStart nextStart;

  bool get isFirst => identical(repetition.members.first, member);
}

/// Следващото повторение или защо го няма.
typedef NextStart = ({Repetition? found, bool isLimit, ZoneGap? gap});

const NextStart _none = (found: null, isLimit: false, gap: null);

/// Какво дава едно повторение: най-много един прием и онези, които вече няма да
/// звънят, с момента, от който това важи (BR5.4).
typedef RepetitionState = ({
  RepetitionDue? due,
  List<Member> expired,
  Moment? expiredAt,
});

/// Плановете, които са били в една поредица, и повторенията им.
final class SequenceGroup {
  SequenceGroup(this.lines, this._counts);

  final List<PlanTimeline> lines;
  final RunningCounts _counts;
  final _byDay = <int, Remembered<List<Repetition>>>{};

  late final _leaders = [
    for (final one in lines)
      if (one.versions.any((info) => info.isLeading)) one,
  ];

  /// Всички лекарства в поредицата към приема, и свършилите, по ред.
  List<(PlanTimeline, VersionInfo)> _placesOf(Planned first) {
    final info = first.info;
    var asOf = max(first.authority.ms, info.start.ms);
    if (info.end case final end? when asOf >= end.ms) asOf = end.ms - 1;
    final sequence = info.version.sequence!.id;
    return [
      for (final line in lines)
        if (line.versionAt(Moment(asOf)) case final one?
            when one.version.sequence?.id == sequence)
          (line, one),
    ]..sort(
      (a, b) => a.$2.version.sequence!.position.compareTo(
        b.$2.version.sequence!.position,
      ),
    );
  }

  bool hasOthers(Planned first) => _placesOf(first).length > 1;

  bool hasEntryBefore(Planned first, Stage stage) => _placesOf(first).any((it) {
    final (line, info) = it;
    final entry = _keysOf(line, info, first).map((key) => line.byKey[key]);
    return entry.any((one) => one != null && _isBefore(line, one, stage));
  });

  /// Дали приемът е отпреди [stage]. Решава версията му, защото поправка мести
  /// записа му напред. Докато планът не звъни, прием не се дава и отбелязаният
  /// носи версия отпреди това: тогава решава кога е отбелязан (BR5.3).
  static bool _isBefore(PlanTimeline line, LastIntake entry, Stage stage) {
    final version = line.infoOf(entry.version);
    if (!stage.isNewVersion || version == null) {
      return entry.recordedAt.ms < stage.start.ms;
    }
    if (version.start.ms >= stage.start.ms) return false;
    final since = Moment(
      min(entry.recordedAt.ms, entry.plannedAt?.ms ?? entry.recordedAt.ms),
    );
    return since.ms < stage.start.ms || line.isActiveAt(since);
  }

  /// Другите лекарства в [sequence] точно преди [start] или от [start] нататък,
  /// с версията на всяко преди него.
  Iterable<(PlanTimeline, VersionInfo)> othersAround(
    PlanTimeline line,
    SequenceId sequence,
    Moment start,
  ) => [
    for (final other in lines)
      if (other != line)
        if (other.versionAt(Moment(start.ms - 1)) case final before?
            when before.version.sequence?.id == sequence ||
                other.versionAt(start)!.version.sequence?.id == sequence)
          (other, before),
  ];

  static Iterable<DatedKey> _keysOf(
    PlanTimeline line,
    VersionInfo info,
    Planned first,
  ) => [
    for (final slot in info.slots)
      DatedKey(plan: line.id, date: dateOfDay(first.day), slot: slot),
  ];

  /// Лекарството, ако курсът му не е свършил и не е в почивка в този ден.
  static Member? _memberOf(PlanTimeline line, VersionInfo info, Planned first) {
    if (info.isLeading) {
      if (!first.isInCourse || first.key.plan != line.id) return null;
      return Member(
        line: line,
        info: info,
        key: first.key as DatedKey,
        dose: first.dose,
        waitMinutes: 0,
      );
    }
    final course = info.course;
    final span = course?.spanAt(first.day);
    final phase = span?.phase;
    if (phase is! IntakePhase) return null;
    final rule = phase.rule;
    if (rule is! AfterPreviousRule) return null;
    final key = DatedKey(
      plan: line.id,
      date: dateOfDay(first.day),
      slot: rule.slot.id,
    );
    if (span!.countEnd != null &&
        !course!.countedIn(span).includes(key, first.moment, first.day)) {
      return null;
    }
    return Member(
      line: line,
      info: info,
      key: key,
      dose: rule.slot.dose,
      waitMinutes: rule.waitMinutes,
    );
  }

  /// Повторенията за един ден на плана, по начало.
  List<Repetition> on(int day) =>
      (_byDay[day] ??= Remembered()).of(_counts, () => _repetitionsOn(day));

  List<Repetition> _repetitionsOn(int day) => [
    for (final leader in _leaders)
      for (final first in leader.on(day))
        if (first.info.isLeading && leader.isActiveAt(first.moment))
          if ([
                for (final (line, info) in _placesOf(first))
                  ?_memberOf(line, info, first),
              ]
              case final members when members.isNotEmpty)
            Repetition(first: first, leader: leader, members: members),
  ]..sort((a, b) => a.start.ms.compareTo(b.start.ms));

  /// Най-ранните часове на лекарството в [day], докато няма отговор. Паузата не
  /// се гледа.
  List<Moment> earliestOn(PlanId plan, int day) => [
    for (final leader in _leaders)
      for (final first in leader.on(day))
        if (first.info.isLeading)
          if ([
                for (final (line, info) in _placesOf(first))
                  ?_memberOf(line, info, first),
              ]
              case final members
              when members.any((one) => one.line.id == plan && !one.isAnswered))
            Repetition(
              first: first,
              leader: leader,
              members: members,
            ).earliestOf(plan),
  ];

  /// Участията на [line] като зависимо лекарство, за края му по брой. Паузата
  /// не мести края, затова тя не се гледа (BR4.3).
  Iterable<CountedIntake> repeatedOn(
    PlanTimeline line,
    int day,
    VersionInfo last,
  ) sync* {
    final until = line.versions.indexOf(last);
    final sequences = {
      for (final one in line.versions)
        if (!one.isLeading) ?one.version.sequence?.id,
    };
    if (sequences.isEmpty) return;
    final isUnknown = unknownWithin(
      Moment((day - 1) * dayMs),
      Moment((day + 2) * dayMs),
    ).any((one) => one.$1 == line);
    if (isUnknown) throw ZoneGap.unknownZone;
    for (final leader in _leaders) {
      if (leader == line) continue;
      for (final first in leader.on(day)) {
        if (!first.info.isLeading ||
            !sequences.contains(first.info.version.sequence!.id)) {
          continue;
        }
        for (final (other, info) in _placesOf(first)) {
          if (other != line || line.versions.indexOf(info) > until) continue;
          if (_memberOf(line, info, first) case final member?) {
            yield (key: member.key, moment: first.moment, day: day);
          }
        }
      }
    }
  }

  // Търсене

  static int _bucketOf(Moment moment) => (moment.ms / dayMs).floor();

  /// Плановете, чиито повторения се менят от поредица в непозната зона: от [from]
  /// до преди [to], и откога.
  Iterable<(PlanTimeline, Moment)> unknownWithin(
    Moment from,
    Moment? to,
  ) sync* {
    for (final leader in _leaders) {
      for (final (info, start) in leader.unknownWithin(
        from,
        to,
        isLeading: true,
      )) {
        for (final line in lines) {
          final isIn = line.versions.any(
            (one) =>
                one.version.sequence?.id == info.version.sequence!.id &&
                one.version.status == PlanStatus.active &&
                (one.end == null || one.end!.ms > start.ms) &&
                !line.isSurelyFinished(one, start),
          );
          if (isIn) yield (line, start);
        }
      }
    }
  }

  /// Първото повторение с начало след [after], което отговаря на [where].
  /// Търси се, докато някой от [plans] още може да участва.
  NextStart nextAfter(
    Moment after,
    bool Function(Repetition) where, {
    required Set<PlanId> plans,
    int? days,
  }) {
    final from = _bucketOf(after) - 2;
    final sought = [
      for (final one in lines)
        if (plans.contains(one.id)) one,
    ];
    final unknown = unknownWithin(after, null)
        .where((one) => plans.contains(one.$1.id))
        .map((one) => one.$2.ms)
        .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
    const NextStart gap = (
      found: null,
      isLimit: false,
      gap: ZoneGap.unknownZone,
    );
    var limit = days == null
        ? lines.map((one) => one.searchEnd(after)).fold(from, max)
        : from + 2 + days;
    if (unknown != null) limit = min(limit, _bucketOf(Moment(unknown)) + 1);
    Repetition? found;
    var until = limit;
    for (var bucket = from; bucket <= until; bucket++) {
      if (found == null && sought.every((one) => one.isOutAfter(bucket))) {
        return unknown == null ? _none : gap;
      }
      for (final one in on(bucket)) {
        if (one.start.ms > after.ms &&
            (found == null || one.start.ms < found.start.ms) &&
            where(one)) {
          found = one;
          until = bucket + 2;
        }
      }
    }
    if (unknown != null && (found == null || found.start.ms > unknown)) {
      return gap;
    }
    if (found == null) return (found: null, isLimit: true, gap: null);
    return found.first.isCovered
        ? (found: found, isLimit: false, gap: null)
        : (found: null, isLimit: false, gap: ZoneGap.zoneRangeMissing);
  }

  /// Новото начало: първото повторение, в което пак е някое от лекарствата.
  NextStart nextOf(Repetition repetition) => nextAfter(
    repetition.start,
    (one) => one.members.any((member) => repetition.has(member.line.id)),
    plans: {for (final one in repetition.members) one.line.id},
  );

  /// Последното повторение с начало преди [before], което отговаря на [where].
  Repetition? lastBefore(Moment before, bool Function(Repetition) where) {
    if (_leaders.isEmpty) return null;
    final first = _bucketOf(
      _leaders
          .map((one) => one.versions.first.start)
          .reduce((a, b) => a.ms < b.ms ? a : b),
    );
    Repetition? found;
    for (
      var bucket = _bucketOf(before) + 1;
      bucket >= first - 1 && (found == null || bucket >= found.first.day - 1);
      bucket--
    ) {
      for (final one in on(bucket)) {
        if (one.start.ms < before.ms &&
            (found == null || one.start.ms > found.start.ms) &&
            where(one)) {
          found = one;
        }
      }
    }
    return found;
  }

  /// Дните, в които има запис, но някой прием още няма отговор, колкото и да са
  /// стари.
  Iterable<int> get openDays {
    final days = <int>{
      for (final line in lines)
        for (final key in line.byKey.keys)
          if (key is DatedKey) dayNumber(key.date),
    };
    return days.where(
      (day) => on(day).any(
        (one) =>
            one.members.any((member) => member.entry != null) &&
            one.members.any((member) => !member.isAnswered),
      ),
    );
  }

  // Състояние на едно повторение

  /// Кой е следващият и кога, по отговорите дотук (BR5.1 до BR5.4).
  RepetitionState stateOf(Repetition repetition) {
    if (repetition.members.every((one) => one.isAnswered)) return _over;

    // „Няма отговор“ от по-късна дата свършва повторението веднага: всичко без
    // запис след него вече няма да звъни.
    final lateAt = repetition.members.indexWhere(
      (one) => switch (one.entry?.state) {
        NoAnswer(late: true) => true,
        _ => false,
      },
    );
    if (lateAt < 0) return _stateOf(repetition, repetition.members);
    final recordedAt = repetition.members[lateAt].entry!.recordedAt;
    final left = [
      for (final one in repetition.members.skip(lateAt + 1))
        if (one.entry == null) one,
    ];
    final found = _stateOf(repetition, [
      for (final one in repetition.members)
        if (!left.contains(one)) one,
    ], lateAt: lateAt);
    final expired = [
      for (final one in left)
        if (!isGone(repetition, one, recordedAt)) one,
    ];
    if (expired.isEmpty || isStopped(repetition, recordedAt)) return found;
    return (
      due: found.due,
      expired: [...found.expired, ...expired],
      expiredAt: found.expiredAt ?? recordedAt,
    );
  }

  static const RepetitionState _over = (
    due: null,
    expired: [],
    expiredAt: null,
  );

  /// Състоянието, когато се гледат само [members]; [lateAt] е мястото на
  /// закъснелия, след който никой не се пуска.
  RepetitionState _stateOf(
    Repetition repetition,
    List<Member> members, {
    int? lateAt,
  }) {
    final index = members.indexWhere((one) => !one.isAnswered);
    if (index < 0) return _over;
    final next = nextOf(repetition);
    final nextStart = next.found?.start;
    final member = members[index];
    final entry = member.entry;
    final isOpen = entry != null;
    final isAfterLate = lateAt != null && index > lateAt;

    var moment = index == 0 ? repetition.start : null;
    DueKey? startedBy;
    Moment? recorded;
    for (final one in members.take(index)) {
      final LastIntake(:state, :recordedAt) = one.entry!;
      final answered = state is Taken ? state.takenAt : recordedAt;
      final from = answered.ms + member.waitMinutes * minuteMs;
      if (moment == null || from >= moment.ms) {
        moment = Moment(from);
        startedBy = one.key;
        recorded = recordedAt;
      }
    }
    final time = moment!;

    if (!isOpen && isGone(repetition, member, time)) {
      return _stateOf(repetition, [
        for (final one in members)
          if (one != member) one,
      ], lateAt: lateAt == null || index > lateAt ? lateAt : lateAt - 1);
    }
    if (!isOpen && index > 0 && nextStart != null) {
      final isLate = time.ms >= nextStart.ms || recorded!.ms >= nextStart.ms;
      if (isLate) {
        return isStopped(repetition, nextStart)
            ? _over
            : (
                due: null,
                expired: [
                  for (final one in members.skip(index))
                    if (one.entry == null &&
                        !isGone(repetition, one, nextStart))
                      one,
                ],
                expiredAt: nextStart,
              );
      }
    }
    if (!isOpen && isStopped(repetition, time)) return _over;
    final isLast = isAfterLate || isStopped(repetition, nextStart);
    // И отложеният се смята наново, когато отговор преди него се промени:
    // тогава още не е звънял (BR5.2).
    final isMoved = isOpen && index > 0 && !isLast;
    return (
      due: RepetitionDue(
        repetition: repetition,
        member: member,
        moment: isOpen && !isMoved ? entry.plannedAt ?? time : time,
        isOpen: isOpen,
        startedBy: startedBy,
        steps: isLast
            ? const []
            : [
                for (final one in members.take(lateAt ?? members.length))
                  if (one != member &&
                      !one.isAnswered &&
                      (one.entry != null ||
                          !isGone(repetition, one, nextStart)))
                    one,
              ],
        nextStart: next,
      ),
      expired: const [],
      expiredAt: null,
    );
  }

  /// Дали „Пауза“ или „Спри“ на поредицата или скриване е спряло започнатото до
  /// [until] (BR5.3).
  static bool isStopped(Repetition repetition, Moment? until) {
    final began = repetition.began;
    return repetition.members.any(
      (one) =>
          one.line.isHiddenWithin(began, until) ||
          one.line.isPausedWithin(
            began,
            until,
            (id) => id == repetition.sequence,
          ),
    );
  }

  /// Дали лекарството вече е извън поредицата и е спряно само до [until]: не
  /// звъни, но останалите не го чакат (BR6.11).
  static bool isGone(Repetition repetition, Member member, Moment? until) =>
      member.line.isPausedWithin(
        repetition.began,
        until,
        (id) => id != repetition.sequence,
      );

  /// Първото повторение след [after], в което лекарството е на ред, без да чака
  /// друго (W2). Дотогава часът му зависи от отговор. С [isWanted] се гледат
  /// само приемите по тези версии.
  NextStart nextOwn(
    PlanId plan,
    Moment after, {
    bool Function(VersionInfo)? isWanted,
  }) {
    // Спряно или прекъснато повторение няма да дойде, макар че е без отговор.
    bool comes(Repetition one) => stateOf(one).due != null;
    List<Member> waitedIn(Repetition one) {
      final waited = one.waitedFor(plan);
      return waited.isEmpty || isWanted == null || isWanted(waited.last.info)
          ? waited
          : const [];
    }

    final next = nextAfter(
      after,
      (one) => waitedIn(one).isNotEmpty && comes(one),
      plans: {plan},
    );
    final waited = next.found?.waitedFor(plan);
    if (waited == null || waited.length == 1) return next;
    // Лекарство без край е винаги преди него: такова повторение няма да дойде.
    if (waited.any((one) => one.line.id != plan && one.info.isEndless)) {
      return _none;
    }
    final own = nextAfter(
      after,
      (one) => waitedIn(one).length == 1 && comes(one),
      plans: {plan},
    );
    // Приеми има, само часът им още не е известен.
    return own.isLimit ? _none : own;
  }

  /// Следващият прием на лекарството след това повторение: най-ранният
  /// възможен (BR5.8).
  NextStart nextFor(PlanId plan, Moment after) =>
      nextAfter(after, (one) => one.has(plan), plans: {plan});
}
