import 'dart:math';

import '../local_time.dart';
import '../model/dose.dart';
import '../model/keys.dart';
import '../model/last_intakes.dart';
import '../model/plan_set.dart';
import '../model/records.dart';
import '../model/slots.dart';
import '../model/timetable.dart';
import '../model/zones.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';
import '../time/zone_clock.dart';
import '../time/zone_gap.dart';
import 'course.dart';
import 'days.dart';
import 'every_hours.dart';
import 'planned.dart';
import 'remembered.dart';

/// Докъде се търси прием напред: 10 години.
const searchMonths = 120;

/// Колко дни около един ден може да го засегне нова версия: старите приеми
/// спират най-много 72 часа преди началото ѝ (BR3.5).
const _daysBefore = 2;
const _daysAfter = 5;

/// Каквото един план пита за останалите.
abstract interface class PlanSurroundings {
  ZoneSource get zones;

  /// Общо за всички планове: в поредица броенето на един пита другите.
  RunningCounts get counts;

  /// Дали в повторението на [first] участва и друг план.
  bool hasOthers(Planned first);

  /// Дали прием от повторението на [first] вече има запис отпреди [stage].
  bool hasEntryBefore(Planned first, Stage stage);

  /// Другите лекарства в [sequence] точно преди [start] или от [start]
  /// нататък, с версията на всяко преди него.
  Iterable<(PlanTimeline, VersionInfo)> othersAround(
    PlanTimeline line,
    SequenceId sequence,
    Moment start,
  );

  /// Приемите на [timeline] като зависимо лекарство за този ден: веднъж за
  /// всяко повторение, в което е до [last].
  Iterable<CountedIntake> repeatedOn(
    PlanTimeline timeline,
    int day,
    VersionInfo last,
  );
}

/// Старите приеми, спрени от версията [by] по BR3.5: след [from] до преди
/// [until], на по-малко от интервала преди началото ѝ.
typedef Blocked = ({
  VersionInfo by,
  int everyMinutes,
  Moment from,
  Moment until,
  bool isCancelled,
});

/// Следващият прием или защо го няма.
typedef Search = ({Planned? found, Moment? at, bool isLimit, ZoneGap? gap});

const Search _nothing = (found: null, at: null, isLimit: false, gap: null);

/// Един план: версиите му една след друга и приемите по тях, ден по ден.
///
/// Денят на търсене („кофа“) е денят на плана, а при изминало време денят по
/// UTC, за да се смята направо от началото на броенето.
final class PlanTimeline {
  PlanTimeline({
    required this.plan,
    required this.order,
    required Map<PlanVersionId, Moment> cancelled,
    required List<DayPartHours> hours,
    required List<PersonStop> stops,
    required this.entries,
    required this.around,
  }) : stops = [
         for (final one in stops)
           if (one.resumedFrom case final until?
               when until.ms <= one.stoppedFrom.ms)
             ...const <PersonStop>[]
           else
             one,
       ] {
    for (final one in entries) {
      if (one.key case final key?) byKey[key] = one;
    }
    _arrange(cancelled);
    _addStages(hours);
  }

  final Plan plan;

  /// Мястото на плана в подаденото: по него се подреждат равните часове.
  final int order;
  final List<PersonStop> stops;
  final List<LastIntake> entries;
  final PlanSurroundings around;

  final byKey = <DueKey, LastIntake>{};

  /// Дали приемът има отговор; чакащият и отложеният нямат.
  bool isClosed(DueKey key) => switch (byKey[key]?.state) {
    null || Waiting() || Snoozed() => false,
    Taken() || Skipped() || NoAnswer() => true,
  };

  /// Неотменените версии по начало, после по номер.
  final versions = <VersionInfo>[];
  final _all = <PlanVersionId, VersionInfo>{};
  final _stages = <Stage>[];
  final _blocked = <Blocked>[];
  final _days = <int, Remembered<List<Planned>>>{};

  PlanId get id => plan.head.id;

  // Подреждане

  VersionInfo _infoOf(PlanVersion version, VersionInfo? previous) =>
      VersionInfo(
        version: version,
        previous: previous,
        clock: () => ZoneClock.of(around.zones, version.zone),
        counts: around.counts,
        counted: _counted,
      );

  static int _byStart(PlanVersion a, PlanVersion b) {
    final start = a.effectiveFrom.ms.compareTo(b.effectiveFrom.ms);
    return start == 0 ? a.changeNumber.compareTo(b.changeNumber) : start;
  }

  void _arrange(Map<PlanVersionId, Moment> cancelled) {
    final live = [
      for (final one in plan.versions)
        if (!cancelled.containsKey(one.id)) one,
    ]..sort(_byStart);
    for (final version in live) {
      final info = _infoOf(version, versions.lastOrNull);
      versions.lastOrNull?.next = info;
      versions.add(info);
      _all[version.id] = info;
    }
    for (final version in plan.versions) {
      final until = cancelled[version.id];
      if (until == null) continue;
      final before = versions
          .where((one) => one.start.ms <= version.recordedAt.ms)
          .lastOrNull;
      final info = _infoOf(version, before);
      _all[version.id] = info;
      _block(info, until, isCancelled: true);
    }
    for (final one in versions) {
      _block(one, one.start, isCancelled: false);
    }
  }

  /// Старите приеми, които [info] спира, защото са близо до началото ѝ
  /// (BR3.5, BR6.7).
  void _block(VersionInfo info, Moment until, {required bool isCancelled}) {
    final everyMinutes = _newInterval(info);
    if (everyMinutes == null) return;
    _blocked.add((
      by: info,
      everyMinutes: everyMinutes,
      from: info.version.recordedAt,
      until: until.ms < info.start.ms ? until : info.start,
      isCancelled: isCancelled,
    ));
  }

  /// Интервалът, когато броенето във версията започва отначало.
  static int? _newInterval(VersionInfo info) {
    final previous = info.previous;
    if (previous == null) return null;
    for (final rule in info.rules) {
      switch (rule) {
        case FixedHoursRule(:final interval):
          final isSame = isDaily(interval)
              ? info.sharesSlotsWith(previous)
              : previous.rules.any(
                  (one) => one is FixedHoursRule && one.interval == interval,
                );
          return isSame ? null : interval.hours * 60;
        case ElapsedHoursRule(:final everyMinutes, :final countFrom):
          final isSame = previous.rules.any(
            (one) =>
                one is ElapsedHoursRule &&
                one.everyMinutes == everyMinutes &&
                one.countFrom == countFrom,
          );
          return isSame ? null : everyMinutes;
        default:
      }
    }
    return null;
  }

  void _addStages(List<DayPartHours> hours) {
    final usesParts = versions.any(
      (info) => info.rules.any(
        (rule) =>
            rule is ClockRule && rule.slots.any((one) => one.at is PartOfDay),
      ),
    );
    final sets = usesParts ? hours : const <DayPartHours>[];
    HoursSet? current = switch (sets) {
      [] => startHours,
      [final first, ...] => first.hours,
    };
    var next = 0;
    for (final info in versions) {
      while (next < sets.length &&
          sets[next].effectiveFrom.ms <= info.start.ms) {
        current = sets[next++].hours;
      }
      _stages.add(
        Stage(
          start: info.start,
          info: info,
          hours: current,
          isNewVersion: true,
        ),
      );
      while (next < sets.length &&
          (info.end == null || sets[next].effectiveFrom.ms < info.end!.ms)) {
        final one = sets[next++];
        current = one.hours;
        _stages.add(
          Stage(
            start: one.effectiveFrom,
            info: info,
            hours: current,
            isNewVersion: false,
          ),
        );
      }
    }
  }

  // Версии и състояние

  /// Последната с начало в [moment] или преди него.
  VersionInfo? versionAt(Moment moment) {
    for (final one in versions.reversed) {
      if (one.start.ms <= moment.ms) return one;
    }
    return null;
  }

  VersionInfo? infoOf(PlanVersionId? id) => _all[id];

  /// Спирането, което важи в този момент; от застъпващи се онова, което свършва
  /// последно, за да не решава редът им (BR1.3).
  PersonStop? stopAt(Moment moment) {
    PersonStop? longest;
    for (final one in stops) {
      final until = one.resumedFrom;
      if (one.stoppedFrom.ms > moment.ms) continue;
      if (until == null) return one;
      if (until.ms > moment.ms &&
          (longest == null || until.ms > longest.resumedFrom!.ms)) {
        longest = one;
      }
    }
    return longest;
  }

  /// Първият момент от [moment] нататък, в който човекът не е скрит.
  Moment? shownFrom(Moment moment) {
    var from = moment;
    for (var stop = stopAt(from); stop != null; stop = stopAt(from)) {
      final until = stop.resumedFrom;
      if (until == null) return null;
      from = until;
    }
    return from;
  }

  /// Дали тогава планът звъни: не е преди първата версия, на пауза, след
  /// „Спри“ или докато човекът е скрит.
  bool isActiveAt(Moment moment) =>
      versionAt(moment)?.version.status == PlanStatus.active &&
      stopAt(moment) == null;

  static bool _isWithin(Moment moment, Moment from, Moment? until) =>
      moment.ms > from.ms && (until == null || moment.ms <= until.ms);

  /// Дали след [from] до [until] включително човекът е скрит.
  bool isHiddenWithin(Moment from, Moment? until) =>
      stops.any((one) => _isWithin(one.stoppedFrom, from, until));

  /// Дали след [from] до [until] включително има „Пауза“ или „Спри“ по версия,
  /// чиято поредица отговаря на [where].
  bool isPausedWithin(
    Moment from,
    Moment? until,
    bool Function(SequenceId?) where,
  ) => versions.any(
    (one) =>
        _isHalt(one) &&
        where(one.version.sequence?.id) &&
        _isWithin(one.start, from, until),
  );

  /// Дали версията спира плана. Смяна по време на пауза също е на пауза, но
  /// нищо не спира (BR5.3).
  static bool _isHalt(VersionInfo info) {
    final before = info.previous?.version.status ?? PlanStatus.active;
    return switch (info.version.status) {
      PlanStatus.active => false,
      PlanStatus.paused => before == PlanStatus.active,
      PlanStatus.stopped => before != PlanStatus.stopped,
    };
  }

  /// Дали в периода има момент, в който планът е активен.
  bool isActiveWithin(Moment from, Moment to) => [
    from,
    for (final one in versions) one.start,
    for (final one in stops) ?one.resumedFrom,
  ].any((one) => one.ms >= from.ms && one.ms < to.ms && isActiveAt(one));

  /// Версиите в непозната зона, по които от [from] до преди [to] може да има
  /// прием, и откога. Чии часове се гледат, казва [isLeading].
  Iterable<(VersionInfo, Moment)> unknownWithin(
    Moment from,
    Moment? to, {
    required bool isLeading,
  }) sync* {
    for (final info in versions) {
      if (info.isZoneKnown ||
          info.isLeading != isLeading ||
          info.version.status != PlanStatus.active ||
          !info.hasDates && !info.hasElapsed) {
        continue;
      }
      final start = shownFrom(info.start.ms > from.ms ? info.start : from);
      if (start == null ||
          info.end != null && start.ms >= info.end!.ms ||
          to != null && start.ms >= to.ms ||
          !isLeading && isSurelyFinished(info, start)) {
        continue;
      }
      yield (info, start);
    }
  }

  /// Дали графикът е приключил, доколкото личи и без зоната му.
  bool isSurelyFinished(VersionInfo info, Moment moment) {
    try {
      return isFinished(info, moment);
    } on ZoneGap {
      return false;
    }
  }

  // Приеми по една версия

  /// Приемите по версията за една кофа, без да се гледа началото ѝ.
  List<Planned> rawOn(VersionInfo info, HoursSet? hours, int bucket) => [
    if (info.hasDates) ..._dated(info, hours, bucket),
    if (info.hasElapsed) ..._elapsed(info, bucket),
  ];

  Iterable<Planned> _dated(VersionInfo info, HoursSet? hours, int day) sync* {
    final course = info.course!;
    if (day < course.start) return;
    var span = course.spanAt(day);
    final isOver = span == null;
    if (isOver) {
      if (!info.isLeading || (course.endBy(day) ?? day) >= day) return;
      // Дните и часът на поредицата остават и след курса на първото (BR5.9).
      final index = info.version.timetable!.phases.lastIndexWhere(
        (one) => one is IntakePhase,
      );
      span = PhaseSpan(
        phaseIndex: index,
        phase: info.version.timetable!.phases[index],
        start: course.start,
      );
    }
    final counted = isOver || span.countEnd == null
        ? null
        : course.countedIn(span);
    for (final one in _datedBy(info, hours, day, span)) {
      final moment = _countedAt(one.key, one.moment);
      final isInCourse =
          !isOver && (counted?.includes(one.key, moment, day) ?? true);
      if (isInCourse) {
        yield one;
      } else if (info.isLeading) {
        yield one.afterCourse();
      }
    }
  }

  /// Приемите за деня по фазата, без края ѝ.
  Iterable<Planned> _datedBy(
    VersionInfo info,
    HoursSet? hours,
    int day,
    PhaseSpan span,
  ) sync* {
    final phase = span.phase;
    if (phase is! IntakePhase) return;
    final date = dateOfDay(day);
    for (final (slot, time, dose, wallDay) in _slotsOn(
      phase.rule,
      info,
      hours,
      span.start,
      day,
    )) {
      final (:moment, :isShifted) = info.clock.nearMomentOn(wallDay, time);
      yield Planned(
        key: DatedKey(plan: id, date: date, slot: slot),
        moment: moment,
        authority: wallDay == day
            ? moment
            // „Преди лягане“ след полунощ е към вечерта, която свършва.
            : Moment(
                info.clock.nearMomentOn(day + 1, midnight).moment.ms - minuteMs,
              ),
        day: day,
        setTime: time,
        slot: slot,
        dose: dose,
        info: info,
        isShifted: isShifted,
        isCovered: info.clock.isCovered(moment),
      );
    }
  }

  Iterable<(SlotId, LocalTime, Dose?, int)> _slotsOn(
    TimeRule rule,
    VersionInfo info,
    HoursSet? hours,
    int spanStart,
    int day,
  ) sync* {
    switch (rule) {
      case ClockRule(:final days, :final slots):
        if (!givesDay(days, day)) return;
        final weekday = weekdayOf(day);
        for (final one in slots) {
          if (!(one.weekdays?.contains(weekday) ?? true)) continue;
          final wall = wallTimeOf(one.at, hours!, day);
          yield (
            one.id,
            wall.time,
            _doseOn(one.dose, days, spanStart, day),
            wall.day,
          );
        }
      case FixedHoursRule(
        :final interval,
        :final firstTime,
        :final countFrom,
        :final slots,
      ):
        if (!isDaily(interval)) {
          final since = day - info.clock.nearDayOf(countFrom, firstTime);
          if (since < 0 || since % (interval.hours ~/ 24) != 0) return;
        }
        for (final one in slots) {
          yield (one.id, one.time, one.dose, day);
        }
      case DatesRule(:final slots):
        final date = dateOfDay(day);
        for (final DatedSlot(:slot, :dates) in slots) {
          if (dates.contains(date)) yield (slot.id, slot.time, slot.dose, day);
        }
      default:
    }
  }

  static Dose? _doseOn(SlotDose dose, Days days, int from, int day) =>
      switch (dose) {
        SameDose(:final dose) => dose,
        DoseByDay(doses: []) => null,
        DoseByDay(:final doses) =>
          doses[givenBefore(days, from, day) % doses.length],
      };

  Iterable<Planned> _elapsed(VersionInfo info, int bucket) sync* {
    final phases = info.version.timetable!.phases;
    for (final (index, phase) in phases.indexed) {
      if (phase case IntakePhase(:final ElapsedHoursRule rule)) {
        final every = rule.everyMinutes * minuteMs;
        final since = bucket * dayMs - rule.countFrom.ms;
        var number = since <= 0 ? 0 : (since + every - 1) ~/ every;
        while (true) {
          final moment = Moment(rule.countFrom.ms + number * every);
          if (moment.ms >= (bucket + 1) * dayMs) break;
          final planned = _elapsedAt(info, index, rule, moment, number++);
          if (planned != null) yield planned;
        }
      }
    }
  }

  Planned? _elapsedAt(
    VersionInfo info,
    int phaseIndex,
    ElapsedHoursRule rule,
    Moment moment,
    int number,
  ) {
    final day = info.clock.nearDayAt(moment);
    final span = info.course!.spanAt(day);
    if (span?.phaseIndex != phaseIndex) return null;
    final key = NumberedKey(plan: id, ordinal: rule.startOrdinal + number);
    if (span!.countEnd != null &&
        !info.course!
            .countedIn(span)
            .includes(key, _countedAt(key, moment), day)) {
      return null;
    }
    return Planned(
      key: key,
      moment: moment,
      authority: moment,
      day: day,
      dose: rule.slot.dose,
      info: info,
      isCovered: info.clock.isCovered(moment),
    );
  }

  // Промените една след друга

  /// Приемите за една кофа след всички промени, без да се гледат отговорите и
  /// паузите. Версия в непозната зона не дава нищо и не пречи на останалите:
  /// къде липсва прием, казва [unknownWithin].
  List<Planned> on(int bucket) => (_days[bucket] ??= Remembered()).of(
    around.counts,
    () => _merged(bucket, _stages.length - 1),
  );

  /// С [openSince] се прилагат само промените, които важат за прием, чакащ
  /// оттогава.
  List<Planned> _merged(int bucket, int last, {Moment? openSince}) {
    final found = _folded(bucket, last, openSince);
    return found.any((one) => one.isShifted)
        ? _withoutShifted(found, [
            ..._folded(bucket - 1, last, openSince),
            ...found,
            ..._folded(bucket + 1, last, openSince),
          ])
        : found;
  }

  /// Дали промяната може да премести чакащ прием: планът е активен и човекът не
  /// е скрит в началото ѝ (BR6.3).
  bool _movesOpen(Stage stage) =>
      stage.info.version.status == PlanStatus.active &&
      stopAt(stage.start) == null;

  List<Planned> _folded(int bucket, int last, Moment? openSince) {
    if (_stages.isEmpty) return const [];
    final from = (bucket - _daysBefore) * dayMs;
    final to = (bucket + _daysAfter) * dayMs;
    var index = last;
    while (index > 0 && _stages[index].start.ms > from) {
      index--;
    }
    final base = _stages[index];
    var found =
        base.info.version.status == PlanStatus.stopped || !base.info.isZoneKnown
        ? const <Planned>[]
        : rawOn(base.info, base.hours, bucket);
    if (index == 0) {
      found = [
        for (final one in found)
          if (_deciding(one, base) >= base.start.ms) one,
      ];
    }
    if (found.isNotEmpty) {
      if (_exclusionOf(base.info) case final limit?) {
        found = [
          for (final one in found)
            if (!limit(one)) one,
        ];
      }
    }
    for (index++; index <= last && _stages[index].start.ms <= to; index++) {
      final stage = _stages[index];
      // Промяна отпреди да зачака вече е решила часа и дозата му.
      if (openSince != null &&
          openSince.ms < stage.start.ms &&
          !_movesOpen(stage)) {
        continue;
      }
      found = _applied(stage, found, bucket);
    }
    if (_blocked.isEmpty) return found;
    return [
      for (final one in found)
        if (!_isBlocked(one)) one,
    ];
  }

  List<Planned> _applied(Stage stage, List<Planned> old, int bucket) {
    final start = stage.start.ms;
    final info = stage.info;
    if (info.version.status == PlanStatus.stopped) {
      return [
        for (final one in old)
          if (one.moment.ms < start) one,
      ];
    }
    if (!info.isZoneKnown) {
      return [
        for (final one in old)
          if (one.authority.ms < start || _isStarted(one, stage)) one,
      ];
    }
    final limit = _exclusionOf(info);
    final fresh = {
      for (final one in rawOn(info, stage.hours, bucket))
        if (limit == null || !limit(one)) one.key: one,
    };
    int deciding(Planned one) => _deciding(one, stage);
    final result = <Planned>[];
    for (final one in old) {
      final now = fresh.remove(one.key);
      if (_isStarted(one, stage)) {
        result.add(one);
      } else if (now != null && deciding(now) >= start) {
        result.add(now);
      } else if (deciding(one) < start) {
        result.add(one);
      } else if (now != null) {
        result.add(one.withNew(now));
      }
    }
    return [
      ...result,
      for (final one in fresh.values)
        if (deciding(one) >= start) one,
    ];
  }

  /// По кой час се решава дали приемът е преди промяната, или след нея. Старото
  /// и новото може да са от различни поредици, затова се пита за неговата.
  int _deciding(Planned one, Stage stage) =>
      one.moment != one.authority &&
          stage.isNewVersion &&
          _isByMoment(stage.info, one.info.version.sequence?.id)
      ? one.moment.ms
      : one.authority.ms;

  /// Започнато повторение на поредица се довършва по старата версия (BR5.3).
  bool _isStarted(Planned one, Stage stage) =>
      one.info.isLeading &&
      (one.moment.ms < stage.start.ms && isActiveAt(one.moment) ||
          around.hasEntryBefore(one, stage));

  /// Дали графикът на самото лекарство се смята като нов: предишната версия е
  /// спряна, без график или приключила (BR6.2). За цялата поредица пита
  /// [_goesOnIn].
  bool _isAsNew(VersionInfo info) => (_asNew[info] ??= Remembered()).of(
    around.counts,
    () => switch (info.previous) {
      null => true,
      // Само при „според последния прием“ курс, който свършва преди началото,
      // не оставя от какво да се брои (К6).
      final previous => !_isRunningAt(
        previous,
        previous.sinceLast != null && info.sinceLast != null
            ? info.start
            : recordedAtOf(info),
      ),
    },
  );
  final _asNew = <VersionInfo, Remembered<bool>>{};

  /// Дали към [moment] по версията още има какво да звъни.
  bool _isRunningAt(VersionInfo info, Moment moment) =>
      info.version.status != PlanStatus.stopped &&
      info.course != null &&
      !isFinished(info, moment);

  /// Кога е решена промяната. Курс, който свършва между записа и началото ѝ, не
  /// е приключил: тя го продължава. „Пауза“ и „Продължи“ записват предстоящото
  /// пак, затова се гледа първата от така отменените (BR6.8). Отменените може да
  /// са при друга версия от същия запис.
  ///
  /// Нова смяна на графика от човека важи от своя запис (BR5.5). Тя прави само
  /// една версия, а действието върху състоянието записва и действащата; остане
  /// ли само предстоящата, друго в нея е единствено състоянието.
  Moment recordedAtOf(VersionInfo info) {
    var version = info.version;
    while (true) {
      final together = [
        for (final one in plan.versions)
          if (one.changeNumber == version.changeNumber) one,
      ];
      final before = together
          .expand((one) => one.cancels)
          .map((id) => infoOf(id)?.version)
          .whereType<PlanVersion>()
          .where(
            (one) =>
                // Отменя се само по-стара версия, затова веригата има край.
                one.changeNumber < version.changeNumber &&
                one.effectiveFrom == version.effectiveFrom &&
                one.zone == version.zone &&
                (together.length > 1
                    ? one.timetable == version.timetable ||
                          _haveSameInterval(one, version)
                    : one.timetable == version.timetable &&
                          one.status != version.status),
          )
          .firstOrNull;
      if (before == null) return version.recordedAt;
      version = before;
    }
  }

  /// „Според последния прием“ е същото и с нов първи час: новият интервал дава и
  /// ново място.
  static bool _haveSameInterval(PlanVersion a, PlanVersion b) {
    SinceLastRule? ruleOf(PlanVersion version) => [
      for (final phase in version.timetable?.phases ?? const <Phase>[])
        if (phase case IntakePhase(:final SinceLastRule rule)) rule,
    ].firstOrNull;
    final (one, other) = (ruleOf(a), ruleOf(b));
    return one != null &&
        other != null &&
        one.everyMinutes == other.everyMinutes &&
        one.slot.id == other.slot.id;
  }

  /// Дали и друго лекарство в [sequence] върви преди началото на [info]. Тогава
  /// поредицата продължава, и когато първото в нея е ново или свършило (BR5.9,
  /// К6).
  bool _goesOnIn(SequenceId? sequence, VersionInfo info) =>
      sequence != null &&
      (_goingOn[(info, sequence)] ??= Remembered()).of(
        around.counts,
        () => around
            .othersAround(this, sequence, info.start)
            .any((one) => one.$1._isRunningAt(one.$2, recordedAtOf(info))),
      );
  final _goingOn = <(VersionInfo, SequenceId), Remembered<bool>>{};

  /// Дали промяната минава на друг местен час с нови места. Друго име на
  /// зоната със същия час не е друг местен час (BR6.6).
  bool _isMoved(VersionInfo info) => switch (info.previous) {
    null => false,
    final previous =>
      previous.version.zone != info.version.zone &&
          !info.sharesSlotsWith(previous) &&
          !_hasSameHour(previous, info, recordedAtOf(info)),
  };

  static bool _hasSameHour(VersionInfo a, VersionInfo b, Moment moment) =>
      a.isZoneKnown &&
      b.isZoneKnown &&
      a.clock.nearWallAt(moment) == b.clock.nearWallAt(moment);

  /// Дали лекарството поема часа на поредицата, защото първото в нея е изтрито
  /// или спряно: старото повторение през нощта вече няма кой да започне.
  bool _isLeaderGone(VersionInfo info) {
    final before = info.previous;
    final sequence = before?.version.sequence;
    if (!info.hasDates || sequence == null || before!.isLeading) return false;
    return !around
        .othersAround(this, sequence.id, info.start)
        .any(
          (one) =>
              one.$2.isLeading &&
              one.$2.version.sequence!.id == sequence.id &&
              one.$1.versionAt(info.start)!.version.status !=
                  PlanStatus.stopped,
        );
  }

  /// Дали старо и ново в [sequence] се делят по самия момент: нов график или
  /// друга зона с нови места (BR6.5). Отговорът е един за цялата поредица.
  bool _isByMoment(VersionInfo info, SequenceId? sequence) {
    if (_isMoved(info) || _isLeaderGone(info)) return true;
    if (!_isAsNew(info)) return false;
    if (!_goesOnIn(sequence, info)) return true;
    return around
        .othersAround(this, sequence!, info.start)
        .any(
          (one) => switch (one.$2.next) {
            final next? => next.start == info.start && one.$1._isMoved(next),
            null => false,
          },
        );
  }

  /// Кои приеми на нов график не идват: при дневен интервал близките след
  /// последния стар, а при „преди лягане“ след полунощ онези към зает ден
  /// (BR3.5, BR6.2).
  bool Function(Planned)? _exclusionOf(VersionInfo info) =>
      (_exclusions[info] ??= Remembered()).of(
        around.counts,
        () => _findExclusion(info),
      );
  final _exclusions = <VersionInfo, Remembered<bool Function(Planned)?>>{};

  bool Function(Planned)? _findExclusion(VersionInfo info) {
    if (!info.hasDates) return null;
    final previous = info.previous;
    final sequence = info.version.sequence?.id;
    final others = sequence == null
        ? const <(PlanTimeline, VersionInfo)>[]
        : around.othersAround(this, sequence, info.start);
    if (previous == null && others.isEmpty) return null;
    // Едно място пази номера си и след „Спри“, но старото вече не важи.
    if (!_isAsNew(info) || _goesOnIn(sequence, info)) {
      return previous != null && info.sharesSlotsWith(previous)
          ? _exclusionOf(previous)
          : null;
    }
    final old = [
      for (final one in byKey.values)
        if (_isOlder(one, info)) one,
    ];
    final interval = info.rules
        .whereType<FixedHoursRule>()
        .map((one) => one.interval)
        .where(isDaily)
        .firstOrNull;
    if (interval == null) {
      final firstDay = info.clock.nearDayAt(info.start);
      // Денят на стар прием с номер може да е в непозната зона: пита се само за
      // нов прием към предния ден.
      late final busy = {
        for (final one in old) ?dayOfEntry(one),
        // Заетият ден е на цялата поредица (К6).
        for (final (line, _) in others) ...line._daysOlderThan(info.start),
      };
      return (one) => one.day < firstDay && busy.contains(one.day);
    }
    Moment? last;
    for (final LastIntake(:plannedAt) in old) {
      if (plannedAt != null && (last == null || plannedAt.ms > last.ms)) {
        last = plannedAt;
      }
    }
    if (last == null) return null;
    final from = last;
    return (one) =>
        _isCloser(interval.hours * 60, info.clock, from, one.moment);
  }

  /// Дните с прием по версия с начало преди [start].
  Iterable<int> _daysOlderThan(Moment start) => [
    for (final one in byKey.values)
      if ((infoOf(one.version)?.start ?? one.recordedAt).ms < start.ms)
        ?dayOfEntry(one),
  ];

  /// Дали приемът е по версия преди [info]. Собствените ѝ приеми и онези по
  /// по-късна версия не са „стари“ за нея (BR3.5, BR6.2).
  bool _isOlder(LastIntake entry, VersionInfo info) {
    final by = infoOf(entry.version);
    if (by == null) {
      // Версията я няма: решава часът. Прием след началото не е стар.
      if ((entry.plannedAt ?? entry.recordedAt).ms >= info.start.ms) {
        return false;
      }
      return switch (entry.key) {
        DatedKey(:final slot) => !info.slots.contains(slot),
        _ => true,
      };
    }
    final (own, other) = (versions.indexOf(by), versions.indexOf(info));
    return own < 0 || other < 0
        ? by.version.changeNumber < info.version.changeNumber
        : own < other;
  }

  static bool _isCloser(
    int everyMinutes,
    ZoneClock clock,
    Moment earlier,
    Moment later,
  ) {
    final between = fixedIntervalOf(everyMinutes) == null
        ? later.ms - earlier.ms
        : clock.nearWallAt(later) - clock.nearWallAt(earlier);
    return between < everyMinutes * minuteMs;
  }

  bool _isBlocked(Planned one) =>
      blockOf(one.info, one.moment) != null &&
      !(one.info.isLeading && around.hasOthers(one));

  /// Кое спира прием по [info] в този момент, защото е близо до начало на нови
  /// часове (BR3.5). Действаща версия е пред отменена.
  Blocked? blockOf(VersionInfo info, Moment moment) {
    Blocked? cancelled;
    for (final one in _blocked) {
      if (info == one.by ||
          moment.ms <= one.from.ms ||
          moment.ms >= one.until.ms ||
          !_isCloser(one.everyMinutes, one.by.clock, moment, one.by.start)) {
        continue;
      }
      if (!one.isCancelled) return one;
      cancelled = one;
    }
    return cancelled;
  }

  /// Последният момент след [after], в който прием по [info] още не е спрян от
  /// действаща версия; празно, когато нищо не спира.
  Moment? lastBeforeBlock(VersionInfo info, Moment after) {
    int? last;
    for (final one in _blocked) {
      if (one.isCancelled || info == one.by || one.until.ms <= after.ms) {
        continue;
      }
      final end = max(_lastNotCloser(one), one.from.ms);
      if (last == null || end < last) last = end;
    }
    return last == null ? null : Moment(last);
  }

  /// Последната милисекунда, която е поне на интервала преди началото, както
  /// го мери [_isCloser]. При повторен час е първият.
  static int _lastNotCloser(Blocked block) {
    final by = block.by;
    final everyMinutes = block.everyMinutes;
    if (fixedIntervalOf(everyMinutes) == null) {
      return by.start.ms - everyMinutes * minuteMs;
    }
    final wall = by.clock.nearWallAt(by.start) - everyMinutes * minuteMs;
    final minute = wall % dayMs ~/ minuteMs;
    final (:moment, :isShifted) = by.clock.nearMomentOn(
      (wall / dayMs).floor(),
      LocalTime(minute ~/ 60, minute % 60),
    );
    return isShifted ? moment.ms - 1 : moment.ms + wall % minuteMs;
  }

  /// Когато липсващ час се падне в минутата на друг прием, остава онзи, чийто
  /// час е това, иначе първият по план (BR2.2).
  static List<Planned> _withoutShifted(
    List<Planned> found,
    List<Planned> around,
  ) {
    int wall(Planned one) =>
        one.day * 24 * 60 + minutesOf(one.setTime ?? midnight);
    return [
      for (final one in found)
        if (!one.isShifted ||
            !around.any(
              (other) =>
                  other.key != one.key &&
                  other.moment == one.moment &&
                  (!other.isShifted || wall(other) < wall(one)),
            ))
          one,
    ];
  }

  // Броене и край

  CountedIntakes _counted(VersionInfo info, PhaseSpan span) {
    final countFrom = span.countEnd!.countFrom;
    var last = _stages.lastIndexWhere((one) => one.info == info);
    if (last < 0) last = _stages.length - 1;
    final early = _earlyFrom(info, span);
    final freshFrom = Remembered<Moment?>();
    bool isFrom(Moment? moment, int day) {
      if (moment == null) return countFrom == null && day >= span.start;
      final fresh = freshFrom.of(around.counts, () => _freshFrom(info));
      if (fresh != null && moment.ms < fresh.ms) return false;
      return countFrom == null
          ? day >= span.start || early != null && moment.ms >= early.ms
          : moment.ms >= countFrom.ms;
    }

    final first = countFrom ?? early;
    final firstDay = first == null ? span.start : info.clock.nearDayAt(first);
    return CountedIntakes(
      count: span.countEnd!.count,
      isFrom: isFrom,
      firstBucket:
          (countFrom == null ? min(span.start, firstDay) : firstDay) - 1,
      counts: around.counts,
      countedOn: (bucket) {
        if (_isUnknownOn(bucket, last, isFrom)) throw ZoneGap.unknownZone;
        // Прием в повторение се брои по началото му и след отговора: часът по
        // план зависи от отговорите преди него.
        final repeated = {
          for (final one in around.repeatedOn(this, bucket, info)) one.key: one,
        };
        return [
          for (final one in repeated.values)
            if (isFrom(one.moment, one.day)) one,
          for (final one in _merged(bucket, last))
            if (one.isInCourse && !repeated.containsKey(one.key))
              if (_countedAt(one.key, one.moment) case final moment
                  when isFrom(moment, one.day))
                (key: one.key, moment: moment, day: one.day),
          for (final (day, one)
              in _entriesByDay[bucket] ?? const <(int, LastIntake)>[])
            if (!repeated.containsKey(one.key) && isFrom(one.plannedAt, day))
              (
                key: one.key!,
                moment: one.plannedAt ?? Moment(day * dayMs),
                day: day,
              ),
        ];
      },
    );
  }

  /// Дали за кофата липсват приеми, които влизат в броенето: по-ранна версия или
  /// запис по нея са в непозната зона (BR2.7).
  bool _isUnknownOn(
    int bucket,
    int last,
    bool Function(Moment? moment, int day) isFrom,
  ) {
    for (final stage in _stages.take(last + 1)) {
      final info = stage.info;
      if (!stage.isNewVersion ||
          info.isZoneKnown ||
          info.version.status == PlanStatus.stopped ||
          !info.hasDates && !info.hasElapsed ||
          info.start.ms >= (bucket + 2) * dayMs) {
        continue;
      }
      final end = info.end;
      if (end != null && end.ms <= (bucket - 1) * dayMs) continue;
      final latest = min(end?.ms ?? 1 << 52, (bucket + 2) * dayMs) - 1;
      if (isFrom(Moment(latest), bucket)) return true;
    }
    return _unplaced.any(
      (one) => isFrom(one.plannedAt, (one.plannedAt!.ms / dayMs).floor() + 1),
    );
  }

  /// Часът, по който приемът се брои: новата версия не решава за затворен и
  /// отложен (BR6.3).
  Moment _countedAt(DueKey key, Moment moment) => switch (byKey[key]) {
    LastIntake(:final state, :final plannedAt?) when state is! Waiting =>
      plannedAt,
    _ => moment,
  };

  /// Началото на версията, от която графикът е започнал като нов: старото
  /// преди нея не се брои (BR6.2). Празно, когато е първата.
  Moment? _freshFrom(VersionInfo info) {
    var first = info;
    while (first.previous != null && (!_isAsNew(first) || _continues(first))) {
      first = first.previous!;
    }
    return first.previous == null ? null : first.start;
  }

  /// Дали приключил план продължава старото броене: сменен е само краят (BR6.2)
  /// или е останал приключил след друга промяна в поредицата му (BR5.9). Личи
  /// по ден 1, който при нов график не е преди началото на версията.
  bool _continues(VersionInfo info) {
    final before = info.previous!.version;
    final (old, now) = (before.timetable, info.version.timetable);
    if (before.status == PlanStatus.stopped || old == null || now == null) {
      return false;
    }
    // Нов график няма записано начало на броенето отпреди себе си: такова се
    // пренася, когато се мести само ден 1 (BR4.2).
    final isCarried = now.phases.any(
      (one) => switch (one) {
        IntakePhase(end: CountEnd(:final countFrom?)) =>
          countFrom.ms < info.start.ms,
        _ => false,
      },
    );
    if (isCarried) return true;
    if (old.startDate != now.startDate) return false;
    // Записана е, докато старият график още е вървял: тя не е нов график, и
    // когато той е свършил преди началото ѝ.
    if (!isFinished(info.previous!, recordedAtOf(info))) return true;
    // „Преди лягане“ след полунощ е към предния ден.
    if (info.firstDay! < info.clock.nearDayAt(info.start) - 1) return true;
    final sequence = before.sequence?.id;
    if (sequence == info.version.sequence?.id && _goesOnIn(sequence, info)) {
      // Мястото, часът и дните са на поредицата, а не на свършилото в нея.
      return _areEqual(_ownPartsOf(old), _ownPartsOf(now));
    }
    return before.zone == info.version.zone &&
        old.phases.length == now.phases.length &&
        [
          for (final (index, phase) in old.phases.indexed)
            switch ((phase, now.phases[index])) {
              (IntakePhase(rule: final a), IntakePhase(rule: final b)) =>
                a == b,
              (RestPhase(), RestPhase()) => true,
              _ => false,
            },
        ].every((isSame) => isSame);
  }

  /// Каквото в графика на лекарство от поредица е само негово: краят и дозата.
  static List<Object?> _ownPartsOf(Timetable timetable) => [
    for (final phase in timetable.phases)
      ...switch (phase) {
        IntakePhase(:final end, rule: ClockRule(slots: [final slot])) => [
          end,
          slot.details,
          switch (slot.dose) {
            SameDose(:final dose) => dose,
            final byDay => byDay,
          },
        ],
        IntakePhase(:final end, rule: AfterPreviousRule(:final slot)) => [
          end,
          slot.details,
          slot.dose,
        ],
        _ => [phase],
      },
  ];

  static bool _areEqual(List<Object?> a, List<Object?> b) =>
      a.length == b.length && a.indexed.every((one) => b[one.$1] == one.$2);

  /// „Според последния прием“ може да започне преди ден 1, когато човек отбележи
  /// прием по-рано (BR5.5). Тогава краят по брой е от началото на версията.
  static Moment? _earlyFrom(VersionInfo info, PhaseSpan span) {
    if (info.sinceLast == null || span.start != info.course!.start) return null;
    var first = info;
    while (first.previous?.sinceLast != null &&
        first.previous!.firstDay == info.firstDay) {
      first = first.previous!;
    }
    return first.start;
  }

  /// Приемите със запис, по деня им. „Друг прием“ не е по план.
  late final Map<int, List<(int, LastIntake)>> _entriesByDay = () {
    final found = <int, List<(int, LastIntake)>>{};
    for (final one in byKey.values) {
      if (_unplaced.contains(one)) continue;
      final day = dayOfEntry(one);
      if (day != null) (found[day] ??= []).add((day, one));
    }
    return found;
  }();

  /// Приемите с номер, чийто ден е в непозната зона.
  late final Set<LastIntake> _unplaced = {
    for (final one in byKey.values)
      if (one.key is NumberedKey && one.plannedAt != null)
        if (!_infoOfEntry(one).isZoneKnown) one,
  };

  VersionInfo _infoOfEntry(LastIntake one) =>
      infoOf(one.version) ?? versionAt(one.plannedAt!) ?? versions.first;

  /// Денят на записания прием: датата в ключа, а при номер датата му в зоната
  /// на версията.
  int? dayOfEntry(LastIntake one) => switch (one) {
    LastIntake(key: DatedKey(:final date)) => dayNumber(date),
    LastIntake(key: NumberedKey(), :final plannedAt?) => _infoOfEntry(
      one,
    ).clock.nearDayAt(plannedAt),
    _ => null,
  };

  /// Дали след този ден по версията няма нищо.
  bool isOverBy(VersionInfo info, int day) {
    final course = info.course;
    if (course == null) return true;
    final end = course.endBy(day);
    if (end != null && end < day) return true;
    final last = lastListedDay(info);
    return last != null && last < day;
  }

  /// Последната от изброените дати, когато друго няма.
  static int? lastListedDay(VersionInfo info) {
    if (info.rules case [DatesRule(:final slots)]) {
      return slots
          .expand((one) => one.dates)
          .map(dayNumber)
          .fold<int>(-1 << 31, (a, b) => a > b ? a : b);
    }
    return null;
  }

  /// Дали графикът на версията е приключил към [now].
  bool isFinished(VersionInfo info, Moment now) {
    if (info.course == null) return false;
    // Денят по зоната е най-много на един от този по UTC. Далеч от края няма
    // нужда от нея, а тя може да е непозната (BR2.7).
    final near = (now.ms / dayMs).floor();
    if (!isOverBy(info, near + 1)) return false;
    if (isOverBy(info, near - 2)) return true;
    final today = info.clock.nearDayAt(now);
    if (!isOverBy(info, today)) return false;
    // „Преди лягане“ от последния ден може да е след полунощ.
    final stage = _stages.lastWhere(
      (one) => one.info == info,
      orElse: () => _stages.last,
    );
    return !rawOn(
      info,
      stage.hours,
      today - 1,
    ).any((one) => one.isInCourse && one.moment.ms > now.ms);
  }

  /// Дали след кофата планът е свършил: спрян, на пауза, скрит или след края.
  bool isOverAfter(int bucket) {
    final last = versions.lastOrNull;
    if (last == null) return true;
    if (bucket * dayMs <= last.start.ms + _daysAfter * dayMs) return false;
    return last.version.status != PlanStatus.active ||
        // Скриването може да е от по-късен ден (BR6.10).
        stops.any(
          (one) =>
              one.resumedFrom == null &&
              bucket * dayMs > one.stoppedFrom.ms + dayMs,
        ) ||
        isOverBy(last, bucket - 1);
  }

  /// Дали след кофата планът не е в никоя поредица: свършил е или е излязъл.
  bool isOutAfter(int bucket) =>
      isOverAfter(bucket) ||
      versions.last.version.sequence == null &&
          bucket * dayMs > versions.last.start.ms + _daysAfter * dayMs;

  // Търсене

  /// Денят, до който се търси след [after]: 10 години след най-късното от него,
  /// началото на действаща или предстояща версия и първия ден на графика ѝ
  /// (NFR7.11).
  int searchEnd(Moment after) {
    var from = (after.ms / dayMs).floor();
    for (final one in versions) {
      if (one.end case final end? when end.ms <= after.ms) continue;
      final start = (one.start.ms / dayMs).floor();
      if (start > from) from = start;
      if (one.firstDay case final day? when day > from) from = day;
    }
    return dayNumber(addMonths(dateOfDay(from), searchMonths));
  }

  /// Първият неотговорен прием след [after], който не е от поредица. С
  /// [isWanted] се гледат само приемите по тези версии.
  Search nextAfter(Moment after, {bool Function(VersionInfo)? isWanted}) =>
      _search(
        after,
        (one) => isGiven(one) && (isWanted == null || isWanted(one.info))
            ? one.moment
            : null,
        isWanted: isWanted,
      );

  /// Първият час по план след [after], и когато приемът вече има запис: старите
  /// отговори не се подават винаги и не бива да го менят (BR5.8, К6). Със запис
  /// часът е неговият.
  Search nextPlanned(Moment after) => _search(after, (one) {
    if (!one.isInCourse) return null;
    final moment = byKey[one.key]?.plannedAt ?? one.moment;
    return isActiveAt(moment) ? moment : null;
  });

  Search _search(
    Moment after,
    Moment? Function(Planned) momentOf, {
    bool Function(VersionInfo)? isWanted,
  }) {
    var bucket = (after.ms / dayMs).floor() - 2;
    // Оттук нататък по-ранен прием може да има, но не се знае кога (BR2.7).
    final unknown = unknownWithin(
      after,
      null,
      isLeading: false,
    ).where((one) => isWanted == null || isWanted(one.$1)).firstOrNull?.$2;
    const gap = (
      found: null,
      at: null,
      isLimit: false,
      gap: ZoneGap.unknownZone,
    );
    final limit = unknown == null
        ? searchEnd(after)
        : (unknown.ms / dayMs).floor() + 1;
    Planned? found;
    Moment? first;
    var until = limit;
    for (; bucket <= until; bucket++) {
      if (found == null && (isOverAfter(bucket) || _hasNoTimes(bucket))) {
        return unknown == null ? _nothing : gap;
      }
      for (final one in on(bucket)) {
        if (one.info.isLeading) continue;
        final moment = momentOf(one);
        if (moment != null &&
            moment.ms > after.ms &&
            (first == null || moment.ms < first.ms)) {
          found = one;
          first = moment;
          until = bucket + 2;
        }
      }
    }
    if (unknown != null && (first == null || first.ms > unknown.ms)) return gap;
    if (found == null) {
      return (found: null, at: null, isLimit: true, gap: null);
    }
    return found.isCovered
        ? (found: found, at: first, isLimit: false, gap: null)
        : (
            found: null,
            at: null,
            isLimit: false,
            gap: ZoneGap.zoneRangeMissing,
          );
  }

  /// Дали по някоя версия се търси по дни извън поредица.
  late final bool hasOwnTimes = versions.any(
    (one) => !one.isLeading && (one.hasDates || one.hasElapsed),
  );

  /// Чакащите и отложените приеми.
  late final List<LastIntake> openEntries = [
    for (final one in byKey.values)
      if (one.state is Waiting || one.state is Snoozed) one,
  ];

  /// Приемите по версията за деня, без да се гледат първият ден, фазите и
  /// краят: само по първата фаза, за да се намери ден 1 (BR4.1).
  List<Planned> freeOn(VersionInfo info, HoursSet hours, int day) {
    final phase = info.version.timetable!.phases.first;
    final limit = _exclusionOf(info);
    return [
      for (final one in _datedBy(
        info,
        hours,
        day,
        PhaseSpan(phaseIndex: 0, phase: phase, start: day),
      ))
        if (limit == null || !limit(one)) one,
    ];
  }

  /// Дали приемът е от началото на версията нататък. „Преди лягане“ след полунощ
  /// е към предния ден, освен при нов график (BR6.2, BR6.3).
  bool isSince(VersionInfo info, Planned one) {
    final moment = _isByMoment(info, info.version.sequence?.id)
        ? one.moment
        : one.authority;
    return moment.ms >= info.start.ms;
  }

  /// Записаният прием, както е бил по версията си.
  Planned? recorded(LastIntake entry) => _fromEntry(entry);

  /// Дали и последната версия няма собствени часове, които да се търсят.
  bool _hasNoTimes(int bucket) {
    final last = versions.last;
    return bucket * dayMs > last.start.ms + _daysAfter * dayMs &&
        (last.isLeading || !last.hasDates && !last.hasElapsed);
  }

  /// Дали приемът звъни: в курса е, планът тогава е активен и няма запис.
  bool isGiven(Planned one) =>
      one.isInCourse && !byKey.containsKey(one.key) && isActiveAt(one.moment);

  /// Чакащият или отложеният прием. Чакащ минава на нов час, който не е минал;
  /// иначе всичко му е от записа (BR1.2, BR6.3).
  Planned? openPlanned(LastIntake entry) {
    final old = _fromEntry(entry);
    if (entry.state is! Waiting || old == null && entry.plannedAt == null) {
      return old;
    }
    final bucket = switch (entry.key!) {
      DatedKey(:final date) => dayNumber(date),
      NumberedKey() => (entry.plannedAt!.ms / dayMs).floor(),
    };
    // Пауза, „Спри“ и промяна при скрит човек не го местят, но и не връщат
    // часа и дозата отпреди последната промяна, която е важала за него.
    final planned = entry.plannedAt ?? entry.recordedAt;
    final now = _merged(
      bucket,
      _stages.length - 1,
      openSince: Moment(min(planned.ms, entry.recordedAt.ms)),
    ).where((one) => one.key == entry.key).firstOrNull;
    if (now == null || !now.isInCourse) return old;
    // Извън таблицата не се гадае: остава записаният час (BR2.7).
    if (!now.isCovered) return old ?? (throw ZoneGap.zoneRangeMissing);
    return now.info == old?.info && now.moment == old?.moment ? old : now;
  }

  Planned? _fromEntry(LastIntake entry) {
    final info = infoOf(entry.version);
    final planned = entry.plannedAt;
    final day = dayOfEntry(entry);
    if (info == null || planned == null || day == null) return null;
    if (entry.key case DatedKey(:final slot) when !info.slots.contains(slot)) {
      return null;
    }
    final stage = _stages.lastWhere(
      (one) => one.info == info && one.start.ms <= planned.ms,
      orElse: () => _stages.firstWhere(
        (one) => one.info == info,
        orElse: () => _stages.first,
      ),
    );
    final bucket = entry.key is DatedKey ? day : (planned.ms / dayMs).floor();
    final same = rawOn(
      info,
      stage.hours,
      bucket,
    ).where((one) => one.key == entry.key).firstOrNull;
    final (slot, dose) = switch (entry.key) {
      DatedKey(:final slot) => (slot, same?.dose ?? _doseOfSlot(info, slot)),
      _ => (null, same?.dose ?? _singleDose(info)),
    };
    return Planned(
      key: entry.key!,
      moment: planned,
      authority: planned,
      day: day,
      setTime: same?.setTime,
      slot: slot,
      dose: dose,
      info: info,
    );
  }

  static Dose? _singleDose(VersionInfo info) =>
      switch (info.rules.firstOrNull) {
        ElapsedHoursRule(:final slot) ||
        SinceLastRule(:final slot) => slot.dose,
        _ => null,
      };

  /// Дозата на мястото, когато денят му вече не е в графика.
  static Dose? _doseOfSlot(VersionInfo info, SlotId id) {
    for (final rule in info.rules) {
      switch (rule) {
        case ClockRule(:final slots):
          for (final one in slots) {
            if (one.id != id) continue;
            return switch (one.dose) {
              SameDose(:final dose) => dose,
              DoseByDay(:final doses) => doses.firstOrNull,
            };
          }
        case FixedHoursRule(:final slots):
          for (final one in slots) {
            if (one.id == id) return one.dose;
          }
        case DatesRule(:final slots):
          for (final one in slots) {
            if (one.slot.id == id) return one.slot.dose;
          }
        case AfterPreviousRule(:final slot):
          if (slot.id == id) return slot.dose;
        default:
      }
    }
    return null;
  }
}
