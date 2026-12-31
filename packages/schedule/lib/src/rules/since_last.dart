import 'dart:math';

import '../model/forecast.dart';
import '../model/keys.dart';
import '../model/last_intakes.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';
import 'course.dart';
import 'planned.dart';
import 'timeline.dart';

/// Поредни версии с едно и също броене (BR5.5).
final class CountingBase {
  CountingBase(this.versions, {this.isCut = false});

  final List<VersionInfo> versions;

  /// Записана е след края на стария курс, но със стария първи час: броенето е
  /// прекъснало и се чака нов (BR5.6, BR6.2).
  final bool isCut;

  VersionInfo get first => versions.first;
  Moment get start => first.start;

  /// Началото на следващата версия, която не е със същото броене.
  Moment? get end => versions.last.end;

  SinceLastRule get rule => first.sinceLast!;

  /// Версиите след [info], и когато началото им е същото.
  Iterable<VersionInfo> after(VersionInfo info) =>
      versions.skip(versions.indexOf(info) + 1);

  VersionInfo at(Moment moment) => versions.lastWhere(
    (one) => one.start.ms <= moment.ms,
    orElse: () => first,
  );
}

/// Намереният следващ прием.
final class SinceLastTime {
  const SinceLastTime({
    required this.base,
    required this.info,
    required this.moment,
    this.startedBy,
  });

  final CountingBase base;
  final VersionInfo info;
  final Moment moment;
  final DueKey? startedBy;
}

/// Прием „според последния прием“, готов за отговора.
final class SinceLastDue {
  const SinceLastDue({
    required this.key,
    required this.time,
    required this.day,
    required this.isOpen,
    this.next,
    this.followRule,
  });

  final NumberedKey key;
  final SinceLastTime time;
  final int day;
  final bool isOpen;

  /// Следващият, когато този се вземе в часа си.
  final Moment? next;
  final IntervalFollow? followRule;
}

/// Защо няма прием: важи от [from] до преди [until].
typedef SinceLastGap = ({NotComputedReason reason, Moment from, Moment? until});

/// Какво е намерено и защо няма прием преди него.
typedef SinceLastSearch = ({
  SinceLastTime? found,
  List<SinceLastGap> gaps,
  bool isEnded,
});

/// Толкова номера след стария график, че и продължен години, да не стигне до
/// прием, отговорен предварително по новия (BR3.7).
const aheadOrdinals = 1000000000;

/// Смятането „според последния прием“ за един план (BR5.5 до BR5.7).
final class SinceLastPlan {
  SinceLastPlan(this.line) {
    for (final info in line.versions) {
      if (info.sinceLast == null) continue;
      final before = info.previous;
      final isSame =
          before?.sinceLast != null &&
          !_isRestarted(info) &&
          _isSameBase(before!, info);
      final isCut = isSame && line.isFinished(before, line.recordedAtOf(info));
      if (isSame && !isCut) {
        bases.last.versions.add(info);
      } else {
        bases.add(CountingBase([info], isCut: isCut));
      }
    }
  }

  final PlanTimeline line;
  final bases = <CountingBase>[];

  /// Дали планът тръгва пак след „Пауза“ или „Спри“. Дотогава първият час е
  /// празен, затова часът в такава версия е въведен за нея и основата е нова, и
  /// когато е същият момент (BR5.5, BR5.6).
  static bool _isRestarted(VersionInfo info) =>
      info.version.status == PlanStatus.active &&
      info.previous != null &&
      info.previous!.version.status != PlanStatus.active;

  /// Кога е решена основата. Въведеният при „Продължи“ час е от самото
  /// действие, и когато то само записва предстоящата версия пак (BR5.5).
  Moment _recordedAt(CountingBase base) => _isRestarted(base.first)
      ? base.first.version.recordedAt
      : line.recordedAtOf(base.first);

  /// Мястото остава, докато местният час е същият: друго име на зоната не
  /// сменя основата (BR6.6).
  static bool _isSameBase(VersionInfo a, VersionInfo b) =>
      a.sinceLast!.countFrom == b.sinceLast!.countFrom &&
      a.sinceLast!.everyMinutes == b.sinceLast!.everyMinutes &&
      (a.version.zone == b.version.zone ||
          a.sinceLast!.slot.id == b.sinceLast!.slot.id);

  late final List<LastIntake> _answers = [
    for (final one in line.entries)
      if (one.state is! Waiting && one.state is! Snoozed) one,
  ];

  /// Чакащите и отложените, без отпадналите ([dropped]).
  late final List<LastIntake> open = () {
    // Докато прием чака, следващ няма: отговорен по-голям номер значи, че този
    // вече е отпаднал, и по-късният отговор не го връща.
    final answered = _answers
        .where(
          (one) =>
              one.key is NumberedKey &&
              line.infoOf(one.version)?.sinceLast != null,
        )
        .fold(0, (largest, one) => max(largest, _ordinalOf(one)));
    final all = [
      for (final one in _unanswered)
        if (_ordinalOf(one) > answered) one,
    ];
    // Мести се само последният номер; отпадне ли, последен е онзи преди него.
    while (all.isNotEmpty && _isDropped(all.last)) {
      all.removeLast();
    }
    return all;
  }();

  /// Отпадналите: новият им час е след последния ден (BR4.3, К6).
  late final Set<DueKey> dropped = {
    for (final one in _unanswered)
      if (!open.contains(one)) one.key!,
  };

  /// Дали преместеният час е след последния ден на версията, по която би дошъл.
  /// Чакащ, който не се мести, остава до границата си, а при край по брой той
  /// вече е преброен.
  bool _isDropped(LastIntake entry) {
    if (bases.isEmpty) return false;
    final SinceLastTime(:info, :moment) = _movedTime(
      entry,
      line.infoOf(entry.version)!,
    );
    if (moment == entry.plannedAt || !info.isZoneKnown) return false;
    final last = _lastMomentOf(info);
    return last != null && moment.ms > last;
  }

  /// Чакащите и отложените с номер, без онези от изминало време.
  late final List<LastIntake> _unanswered = [
    for (final one in line.byKey.values)
      if (one.key is NumberedKey &&
          (one.state is Waiting || one.state is Snoozed) &&
          one.plannedAt != null &&
          line.infoOf(one.version)?.sinceLast != null)
        one,
  ]..sort((a, b) => _ordinalOf(a).compareTo(_ordinalOf(b)));

  static int _ordinalOf(LastIntake one) => (one.key! as NumberedKey).ordinal;

  /// Часът, от който отговорът брои.
  static Moment _countedFrom(LastIntake one) => switch (one.state) {
    Taken(:final takenAt) => takenAt,
    _ => one.countFrom ?? one.plannedAt ?? one.recordedAt,
  };

  /// Дали [a] е след [b]. При равен час приемът с ключ е пред „Друг прием“, а
  /// по-големият номер е по-късен: редът на записите не решава (BR1.3).
  static bool _isAfter(LastIntake a, LastIntake b) {
    final counted = _countedFrom(a).ms.compareTo(_countedFrom(b).ms);
    if (counted != 0) return counted > 0;
    int rank(LastIntake one) => switch (one.key) {
      NumberedKey(:final ordinal) => ordinal,
      DatedKey() => 0,
      null => -1,
    };
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank > 0;
    return switch ((a.key, b.key)) {
      (final DatedKey a, final DatedKey b) =>
        a.date == b.date
            ? a.slot.value.compareTo(b.slot.value) > 0
            : a.date.isAfter(b.date),
      _ => false,
    };
  }

  /// Дали от началото на [info] нататък има прием: следващият по броенето, или
  /// някой след него, докато старата версия още върви (BR7.2).
  bool givesIntakes(VersionInfo info) {
    final base = bases.firstWhere(
      (one) => one.versions.contains(info),
      orElse: () => CountingBase([info]),
    );
    final moment = _timeBy(base, _answers)?.moment;
    // Първият час още не е въведен.
    if (moment == null) return true;
    if (moment.ms >= info.start.ms) {
      info.clock.dayAt(moment);
      return !_isEnded(info, moment, null);
    }
    final before = base.at(moment);
    return before.start.ms < info.start.ms &&
        before.version.status == PlanStatus.active &&
        !_isEnded(before, moment, null) &&
        _spanAt(info, info.start)?.phase is IntakePhase;
  }

  /// Денят на приема в курса. Прием, отбелязан преди ден 1, мести следващия
  /// пред него, но курсът не е свършил: той започва с този прием (BR5.5).
  static int _dayOf(VersionInfo info, Moment moment) =>
      max(info.clock.nearDayAt(moment), info.course!.start);

  static PhaseSpan? _spanAt(VersionInfo info, Moment moment) =>
      info.course!.spanAt(_dayOf(info, moment));

  /// Часът по основата, без да се гледа докога важи тя.
  ({Moment moment, DueKey? startedBy})? _timeBy(
    CountingBase base,
    List<LastIntake> answers,
  ) {
    final countFrom = base.rule.countFrom;
    if (countFrom == null || base.isCut) return null;
    final every = base.rule.everyMinutes * minuteMs;
    LastIntake? last;
    LastIntake? earlier;
    for (final one in answers) {
      if (_countedFrom(one).ms >= base.start.ms) {
        if (last == null || _isAfter(one, last)) last = one;
      } else if (one.state is Taken) {
        if (earlier == null || _isAfter(one, earlier)) earlier = one;
      }
    }
    if (last != null) {
      return (
        moment: Moment(_countedFrom(last).ms + every),
        startedBy: last.key,
      );
    }
    // Само последният взет, и то вписан след основата (FR9.4).
    if (earlier != null &&
        _countedFrom(earlier).ms + every > countFrom.ms &&
        earlier.recordedAt.ms > _recordedAt(base).ms) {
      return (
        moment: Moment(_countedFrom(earlier).ms + every),
        startedBy: earlier.key,
      );
    }
    return (moment: countFrom, startedBy: null);
  }

  /// Часът, когато нова версия с часове е спряла приема, а после е отменена:
  /// спреният не се връща, а броенето продължава, сякаш е бил в часа си
  /// (BR6.7). Приемите преди отказа са прескочени по същия начин.
  Moment _pastCancelled(CountingBase base, Moment moment) {
    var next = moment;
    while (line.blockOf(base.at(next), next)?.isCancelled ?? false) {
      next = Moment(next.ms + base.rule.everyMinutes * minuteMs);
    }
    return next;
  }

  /// Кога от [from] нататък планът е активен, но чака първи час. Не чакат:
  /// свършил курс, пауза, спрян план и скрит човек (BR1.4).
  Iterable<SinceLastGap> _waitsFor(
    CountingBase base,
    Moment from,
    CountedIntake? also,
  ) sync* {
    for (final one in base.versions) {
      final start = line.shownFrom(one.start.ms > from.ms ? one.start : from);
      if (start == null ||
          one.version.status != PlanStatus.active ||
          one.end != null && one.end!.ms <= start.ms ||
          one.isZoneKnown && _isEnded(one, start, also)) {
        continue;
      }
      yield (
        reason: NotComputedReason.needsFirstTime,
        from: start,
        until: _waitsUntil(one, start),
      );
    }
  }

  /// До следващата версия или до края на курса, което е по-рано (BR1.4).
  static Moment? _waitsUntil(VersionInfo info, Moment from) {
    final last = info.isZoneKnown ? _spanAt(info, from)?.end : null;
    if (last == null) return info.end;
    final over = info.clock.startOf(dateOfDay(last + 1));
    return info.end == null || over.ms < info.end!.ms ? over : info.end;
  }

  /// Първият възможен прием от основа номер [from] нататък. [also] се брои
  /// освен записаните.
  SinceLastSearch _find(
    List<LastIntake> answers, {
    int from = 0,
    CountedIntake? also,
    Moment? notBefore,
  }) {
    // Причината остава и когато по-късна основа даде прием (BR1.4).
    final gaps = <SinceLastGap>[];
    var isEnded = false;

    for (final (index, base) in bases.indexed.skip(from)) {
      final time = _timeBy(base, answers);
      if (time == null) {
        gaps.addAll(_waitsFor(base, base.start, also));
        continue;
      }
      final moment = _pastCancelled(base, time.moment);
      if (base.end case final end? when moment.ms >= end.ms) continue;
      final info = base.at(moment);
      if (info.version.status != PlanStatus.active) continue;
      // Минала основа в непозната зона не пречи на сегашните (BR2.7).
      if (!info.isZoneKnown &&
          notBefore != null &&
          base.end != null &&
          base.end!.ms <= notBefore.ms) {
        continue;
      }
      if (line.stopAt(moment) != null) {
        isEnded = isEnded || _isEnded(info, moment, also);
        gaps.addAll(_waitsFor(base, moment, also));
        continue;
      }
      // Твърде близо е до първия нов: старото броене свършва (BR3.5).
      if (line.blockOf(info, moment) != null) {
        isEnded = true;
        continue;
      }
      // Стар прием без запис не пречи на новото броене, което вече важи.
      if (notBefore != null &&
          moment.ms < notBefore.ms &&
          bases.skip(index + 1).any((one) => one.start.ms <= notBefore.ms)) {
        continue;
      }
      if (_isEnded(info, moment, also)) {
        isEnded = true;
        // Удължен курс, чието начало е след приключването: броенето е
        // прекъснало и той иска първи час (BR6.2).
        gaps.addAll(_waitsFor(base, moment, also));
        continue;
      }
      return (
        found: SinceLastTime(
          base: base,
          info: info,
          moment: moment,
          startedBy: time.startedBy,
        ),
        gaps: gaps,
        isEnded: false,
      );
    }
    return (found: null, gaps: gaps, isEnded: isEnded);
  }

  /// Дали приемът е след края на курса (BR4.3).
  bool _isEnded(VersionInfo info, Moment moment, CountedIntake? also) {
    final span = _spanAt(info, moment);
    final phase = span?.phase;
    if (phase is! IntakePhase || phase.rule is! SinceLastRule) return true;
    return span!.countEnd != null && (_remaining(info, moment, also) ?? 1) <= 0;
  }

  /// Колко приема остават, когато и [also] е преброен; null без край по брой.
  int? _remaining(VersionInfo info, Moment moment, CountedIntake? also) {
    final span = _spanAt(info, moment);
    final end = span?.countEnd;
    if (end == null) return span == null ? 0 : null;
    final counted = info.course!.countedIn(span!);
    final isCounted = also != null && counted.isFrom(also.moment, also.day);
    return end.count -
        counted.countWithout(also?.key, _dayOf(info, moment)) -
        (isCounted ? 1 : 0);
  }

  /// Номерът на нов прием по [base] (BR3.7). Прием, отговорен предварително, не
  /// маха друг: с отговор по предстояща версия с изминало време номерата тук
  /// минават далеч след нейните, а след по-ранна такава винаги има разстояние,
  /// защото тя може да продължи. Стига и само най-големият номер (К6).
  int _nextOrdinal(CountingBase base) {
    int? later;
    var largest = 0;
    for (final info in line.versions) {
      if (info.start.ms > base.start.ms) {
        for (final one in info.rules.whereType<ElapsedHoursRule>()) {
          later = min(later ?? one.startOrdinal, one.startOrdinal);
        }
      } else if (lastElapsed(info, info.end ?? base.start) case final last?) {
        largest = max(largest, last + aheadOrdinals);
      }
    }
    for (final one in line.byKey.keys.whereType<NumberedKey>()) {
      final isAhead =
          later != null &&
          one.ordinal >= later &&
          one.ordinal < later + aheadOrdinals;
      largest = max(largest, isAhead ? later + aheadOrdinals - 1 : one.ordinal);
    }
    return 1 + largest;
  }

  late final int largestKnown = line.byKey.keys.whereType<NumberedKey>().fold(
    0,
    (largest, one) => max(largest, one.ordinal),
  );

  /// Последният номер, който версия с изминало време дава преди [end], и когато
  /// приемът му е в пауза.
  static int? lastElapsed(VersionInfo info, Moment end) {
    int? last;
    for (final (index, phase)
        in (info.version.timetable?.phases ?? const <Phase>[]).indexed) {
      if (phase case IntakePhase(:final ElapsedHoursRule rule)) {
        final own = _lastInPhase(info, index, rule, end);
        if (own != null && (last == null || own > last)) last = own;
      }
    }
    return last;
  }

  /// Последният номер по [rule] преди [end], който е във фазата [index].
  static int? _lastInPhase(
    VersionInfo info,
    int index,
    ElapsedHoursRule rule,
    Moment end,
  ) {
    final every = rule.everyMinutes * minuteMs;
    final countFrom = rule.countFrom.ms;
    // Една фаза без край съдържа всичко: зоната може и да е непозната.
    final isEndless = switch (info.version.timetable!.phases) {
      [IntakePhase(end: NoEnd() || PackageEmptyEnd())] => true,
      _ => false,
    };
    var before = end.ms;
    while (before > countFrom) {
      final number = (before - 1 - countFrom) ~/ every;
      if (isEndless) return rule.startOrdinal + number;
      final moment = Moment(countFrom + number * every);
      final course = info.course!;
      final day = info.clock.nearDayAt(moment);
      final span = course.spanAt(day);
      if (span?.phaseIndex == index) return rule.startOrdinal + number;
      // Направо преди другата фаза или в последния ден на курса.
      final first = span?.start ?? (course.endBy(day) ?? day) + 1;
      final jump = info.clock.nearMomentOn(first, midnight).moment.ms;
      before = min(moment.ms, jump);
    }
    return null;
  }

  /// Чакащият прием, преместен или в часа си (BR5.7), иначе новият. Само
  /// [notBefore] казва кой стар прием без запис вече не важи.
  ({SinceLastDue? due, List<SinceLastGap> gaps}) due({Moment? notBefore}) {
    if (bases.isEmpty) return (due: null, gaps: const []);
    if (open.isNotEmpty) return (due: _openDue(open.last), gaps: const []);
    final search = _find(_answers, notBefore: notBefore);
    final found = search.found;
    return (
      due: found == null
          ? null
          : _dueOf(
              NumberedKey(plan: line.id, ordinal: _nextOrdinal(found.base)),
              found,
              isOpen: false,
              countedFrom: found.moment,
            ),
      gaps: search.gaps,
    );
  }

  SinceLastDue _openDue(LastIntake entry) {
    final info = line.infoOf(entry.version)!;
    final planned = entry.plannedAt!;
    final time = _movedTime(entry, info);
    return _dueOf(
      entry.key! as NumberedKey,
      time,
      isOpen: true,
      countedFrom: time.moment == planned
          ? entry.countFrom ?? planned
          : time.moment,
    );
  }

  /// Часът по [base] сега, без приемите, спрени от отменена версия (BR6.7).
  ({Moment moment, DueKey? startedBy})? _movableBy(CountingBase base) {
    final time = _timeBy(base, _answers);
    return time == null
        ? null
        : (
            moment: _pastCancelled(base, time.moment),
            startedBy: time.startedBy,
          );
  }

  /// Версията, която действа при последния запис: само той може да премести
  /// чакащия. Не е по-ранна от [info], по която той е звъннал.
  VersionInfo _current(VersionInfo info) {
    final last = [
      for (final one in line.versions) one.version.recordedAt.ms,
      for (final one in line.entries) one.recordedAt.ms,
    ].reduce(max);
    final found = line.versionAt(Moment(last));
    return found == null || found.start.ms < info.start.ms ? info : found;
  }

  SinceLastTime _movedTime(LastIntake entry, VersionInfo info) {
    final planned = entry.plannedAt!;
    final base = bases.firstWhere(
      (one) => one.versions.contains(info),
      // Отменена версия: важи основата, която действа в часа на приема.
      orElse: () => bases.lastWhere(
        (one) => one.start.ms <= planned.ms,
        orElse: () => bases.first,
      ),
    );
    final time = _movableBy(base);
    final stays = SinceLastTime(
      base: base,
      info: info,
      moment: planned,
      startedBy: time?.startedBy,
    );
    if (time == null || time.moment == planned) return stays;
    final current = _current(info);
    final isWaiting =
        current.version.status != PlanStatus.active ||
        current.sinceLast != null && current.sinceLast!.countFrom == null ||
        bases.any((one) => one.isCut && one.start.ms > info.start.ms);
    // Докато човекът е скрит, чакащият свършва в стария си час (BR6.3).
    if (isWaiting ||
        line.stops.any((one) => one.resumedFrom == null) ||
        line.stopAt(time.moment) != null ||
        line.blockOf(base.at(time.moment), time.moment) != null) {
      return stays;
    }
    final next = line.versionAt(time.moment);
    if (next == null || next.start.ms <= info.start.ms) {
      return SinceLastTime(
        base: base,
        info: info,
        moment: time.moment,
        startedBy: time.startedBy,
      );
    }
    if (next.sinceLast == null || next.version.status != PlanStatus.active) {
      return stays;
    }
    if (base.versions.contains(next)) {
      return SinceLastTime(
        base: base,
        info: next,
        moment: time.moment,
        startedBy: time.startedBy,
      );
    }
    return _movedTo(next) ?? stays;
  }

  /// Часът и версията на чакащия, който минава към [next] и е като незвънял по
  /// нея. Новият час може вече да е по още по-късна версия: тогава важат
  /// нейният час и доза (BR5.7). Празно, когато стигне до версия, която не е
  /// действаща „според последния прием“ или чака първи час.
  SinceLastTime? _movedTo(VersionInfo next) {
    VersionInfo? info = next;
    // Всяка следваща започва не по-рано от края на предишната основа, затова
    // повторенията са най-много колкото основите.
    while (info != null &&
        info.sinceLast != null &&
        info.version.status == PlanStatus.active) {
      final base = bases.firstWhere((one) => one.versions.contains(info));
      final time = _movableBy(base);
      if (time == null) return null;
      final (:moment, :startedBy) = time;
      if (base.end case final end? when moment.ms >= end.ms) {
        info = line.versionAt(moment);
        continue;
      }
      return SinceLastTime(
        base: base,
        info: base.at(moment),
        moment: moment,
        startedBy: startedBy,
      );
    }
    return null;
  }

  /// Правилото и следващият, сякаш приемът е взет в [countedFrom] (BR5.8).
  SinceLastDue _dueOf(
    NumberedKey key,
    SinceLastTime time, {
    required bool isOpen,
    required Moment countedFrom,
  }) {
    final SinceLastTime(:base, :info, :moment) = time;
    final day = info.clock.nearDayAt(moment);
    final also = (key: key, moment: moment, day: day);
    final remaining = _remaining(info, moment, also);
    final answered = [
      ..._answers,
      LastIntake(
        plan: line.id,
        key: key,
        version: info.version.id,
        plannedAt: moment,
        state: Taken(takenAt: countedFrom),
        // Записан е след всяка промяна, която вече се знае.
        recordedAt: Moment(
          line.versions.fold(
            countedFrom.ms,
            (last, one) => one.version.recordedAt.ms >= last
                ? one.version.recordedAt.ms + 1
                : last,
          ),
        ),
      ),
    ];
    final search = _find(answered, from: bases.indexOf(base), also: also);
    final next = search.found;
    return SinceLastDue(
      key: key,
      time: time,
      day: day,
      isOpen: isOpen,
      next: next?.moment,
      followRule: remaining != null && remaining <= 0 && next == null
          ? null
          : _followRule(also, time, next, search.isEnded, remaining),
    );
  }

  IntervalFollow? _followRule(
    CountedIntake taken,
    SinceLastTime time,
    SinceLastTime? next,
    bool isEnded,
    int? remaining,
  ) {
    if (next == null && !isEnded) return null;
    final isNewBase = next != null && next.base != time.base;
    final base = isNewBase ? next.base : time.base;
    final info = isNewBase ? base.first : time.info;
    final every = base.rule.everyMinutes * minuteMs;
    final (:version, :later) = _versionsFor(
      base,
      info,
      next?.moment ?? Moment(time.moment.ms + every),
    );
    return IntervalFollow(
      startsAfter: taken.key,
      version: version.version.id,
      everyMinutes: base.rule.everyMinutes,
      newBase: isNewBase
          // Първият час, но не и по-близо до по-ранен взет прием (BR5.5).
          ? (baseFrom: base.start, notBefore: _timeBy(base, _answers)!.moment)
          : null,
      later: later == null
          ? null
          : (from: later.start, version: later.version.id),
      endsAt: _earlier(
        _endOf(base, next?.info ?? time.info),
        line.lastBeforeBlock(info, time.moment),
      ),
      remaining: next == null
          ? remaining
          : _remaining(next.info, next.moment, taken),
    );
  }

  /// Версията на следващия прием и тази след нея. Версия, заменена преди часа
  /// му [moment], не решава нищо (BR5.7).
  static ({VersionInfo version, VersionInfo? later}) _versionsFor(
    CountingBase base,
    VersionInfo info,
    Moment moment,
  ) {
    final fresh = [
      for (final one in base.after(info))
        if (one.version.status == PlanStatus.active) one,
    ];
    final started = fresh.where((one) => one.start.ms <= moment.ms).lastOrNull;
    final coming = fresh.where((one) => one.start.ms > moment.ms).firstOrNull;
    return started != null && coming != null
        ? (version: started, later: coming)
        : (version: info, later: started ?? coming);
  }

  static Moment? _earlier(Moment? a, Moment? b) =>
      a == null || b != null && b.ms < a.ms ? b : a;

  /// Колко приема по същата версия идват след [due] и преди [until], когато
  /// всеки е взет в часа си.
  int stepsBefore(SinceLastDue due, Moment until) {
    // Без правило след него няма друг: спрян е, свършил е или чака първи час.
    if (due.followRule == null) return 0;
    final SinceLastTime(:base, :info, :moment) = due.time;
    final last = [
      until.ms - 1,
      ?_lastMomentOf(info),
      ?line.lastBeforeBlock(info, moment)?.ms,
    ].reduce(min);
    final steps =
        max(0, last - moment.ms) ~/ (base.rule.everyMinutes * minuteMs);
    final left = _remaining(info, moment, (
      key: due.key,
      moment: moment,
      day: due.day,
    ));
    return left == null ? steps : min(steps, max(0, left));
  }

  /// Последната милисекунда, в която по основата още може да има прием: краят е
  /// по [info], версията на следващия, а версия след нея го сменя само докато
  /// курсът още тече. След спиране, което още трае, прием няма, и когато
  /// отговорът закъснее (BR5.8, BR6.8).
  Moment? _endOf(CountingBase base, VersionInfo info) {
    var end = _lastMomentOf(info);
    for (final one in base.after(info)) {
      if (end != null && one.start.ms > end + 1) break;
      final own = _lastMomentOf(one);
      end = own == null ? null : max(own, one.start.ms - 1);
    }
    if (base.end case final next? when end == null || next.ms <= end) {
      end = next.ms - 1;
    }
    if (_stoppedAfter(base, info) case final stop?
        when end == null || stop.ms <= end) {
      end = stop.ms - 1;
    }
    return end == null ? null : Moment(end);
  }

  /// Кога след началото на [info] планът е спрял и още не е пуснат: на пауза,
  /// със „Спри“ или защото човекът е скрит. Отминало спиране не е край.
  Moment? _stoppedAfter(CountingBase base, VersionInfo info) {
    // Пуснатият пак план е с друга основа.
    var stopped = base
        .after(info)
        .where((one) => one.version.status != PlanStatus.active)
        .firstOrNull
        ?.start;
    for (final one in line.stops) {
      if (one.resumedFrom == null) stopped = _earlier(stopped, one.stoppedFrom);
    }
    return stopped;
  }

  /// Краят по дата или дни; при край по брой решава колко приема остават.
  static int? _lastMomentOf(VersionInfo info) {
    final course = info.course!;
    if (course.timetable.phases.last case IntakePhase(end: CountEnd())) {
      return null;
    }
    final day = course.endBy(course.start);
    return day == null
        ? null
        : info.clock.nearMomentOn(day + 1, midnight).moment.ms - 1;
  }
}
