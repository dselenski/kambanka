import 'dart:math';

import 'package:schedule/schedule.dart' show DayPart, LocalTime, ZoneId;

import '../support/wall_clock.dart';

/// Модел на поредиците и на отделния план по часовник, написан само по
/// правилата (BR…) и К6. План извън поредица е поредица с едно лекарство.
///
/// Нищо от вътрешностите на пакета не се ползва и нищо не се нагажда към
/// отговора му: при разлика решава правилото. Моментите са в милисекунди, а
/// дните са номера от 1.1.1970.

/// Няма край.
const never = 1 << 60;

/// Места, на които правилата мълчат. Там моделът има отговор, но друг отговор
/// не е грешка на пакета.
enum SequenceGap {
  pausedAfterEarly(
    'пауза и „Продължи“ преди часа, след лекарство, отбелязано преди реда си',
    'BR5.3 и BR6.8 не казват дали повторението вече е започнало',
  ),
  leftThenStopped(
    'лекарство е излязло от започнало повторение, а останалите са спрени',
    'BR5.3 и BR6.11 не казват дали старият му прием остава',
  ),
  undoneEarly(
    'отменено отбелязване преди реда',
    'BR5.2 не казва по коя версия е повторението след отмяната',
  ),
  changedFinished(
    'нова доза или изчакване на свършило лекарство, докато друго върви',
    'BR6.2 го започва отново, а BR5.9 иска нов край',
  ),
  partOfFinished(
    'в изцяло свършила поредица е сменено само едно лекарство',
    'К6 казва, че започват всички, само за смяна на часа или дните',
  ),
  beforeMorning(
    '„от днес“ преди сутринта, между „преди лягане“ и точен час',
    'К6 не казва дали тази нощ е към днес, или към вчера',
  ),
  returnedAfterHour(
    'свършило лекарство е върнато, когато новият час за днес е минал',
    'BR6.3 не казва дали то влиза в днешното повторение в стария час',
  ),
  previewAfterEarly(
    'последният стар в прегледа е отбелязан преди реда си',
    'BR7.5 не казва дали той е последният стар',
  );

  const SequenceGap(this.label, this.silence);

  final String label;

  /// Кое правило мълчи и за какво.
  final String silence;
}

/// Часовникът на една зона с номера на дни.
final class DayClock {
  DayClock(this._wall);

  final WallClock _wall;

  int offsetAt(int moment) => _wall.offsetAt(moment);

  int dayOf(int moment) => (_wall.wallAt(moment) / dayMs).floor();

  int momentOf(int day, int minute) => _wall.momentOf(
    dateOfWall(day * dayMs),
    LocalTime(minute ~/ 60, minute % 60),
  );

  int midnight(int day) => momentOf(day, 0);
}

/// 0 е понеделник.
int weekdayOfDay(int day) => (day + 3) % 7;

/// Часът на поредицата: точен или част от деня.
final class StartTime {
  const StartTime.exact(this.minute) : part = null;
  const StartTime.part(DayPart this.part) : minute = 0;

  final int minute;
  final DayPart? part;

  bool isSame(StartTime other) => minute == other.minute && part == other.part;

  @override
  String toString() =>
      part?.name ?? '${minute ~/ 60}:${'${minute % 60}'.padLeft(2, '0')}';
}

enum DaysKind { everyDay, weekdays, everyNDays }

final class DayRule {
  const DayRule.everyDay()
    : kind = DaysKind.everyDay,
      weekdays = const {},
      every = 1,
      anchor = 0;
  const DayRule.weekdays(this.weekdays)
    : kind = DaysKind.weekdays,
      every = 1,
      anchor = 0;
  const DayRule.everyNDays(this.every, this.anchor)
    : kind = DaysKind.everyNDays,
      weekdays = const {};

  final DaysKind kind;
  final Set<int> weekdays;
  final int every;
  final int anchor;

  bool has(int day) => switch (kind) {
    DaysKind.everyDay => true,
    DaysKind.weekdays => weekdays.contains(weekdayOfDay(day)),
    DaysKind.everyNDays => day >= anchor && (day - anchor) % every == 0,
  };

  bool isSame(DayRule other) => '$this' == '$other';

  @override
  String toString() => switch (kind) {
    DaysKind.everyDay => 'всеки ден',
    DaysKind.weekdays => 'дни ${[...weekdays]..sort()}',
    DaysKind.everyNDays => 'през $every дни от ${dateOfWall(anchor * dayMs)}',
  };
}

/// Краят на курса: без край, с последен ден, или в брой дни.
final class CourseEnd {
  const CourseEnd.none() : days = null, lastDay = never;
  const CourseEnd.date(this.lastDay) : days = null;
  const CourseEnd.days(int this.days, this.lastDay);

  final int? days;
  final int lastDay;

  @override
  String toString() => switch ((days, lastDay)) {
    (final days?, _) => ' за $days дни',
    (null, never) => '',
    (null, _) => ' до ${dateOfWall(lastDay * dayMs)}',
  };
}

final class SequenceMed {
  const SequenceMed(this.name, this.wait, this.dose, this.end);

  final String name;

  /// Минути след предишното; при първото не се ползва.
  final int wait;
  final int dose;
  final CourseEnd end;

  SequenceMed copyWith({int? wait, int? dose, CourseEnd? end}) =>
      SequenceMed(name, wait ?? this.wait, dose ?? this.dose, end ?? this.end);

  @override
  String toString() => '$name +$wait мин. x$dose$end';
}

/// Как новият график сменя стария.
enum Switching {
  /// Нов план: миналите часове не се дават (BR4.7).
  created,

  /// Час, доза, дни или изчакване: решава се за всеки прием (BR6.3).
  perIntake,

  /// Вид, ред, състав или нощен час: старо и ново се делят по меродавния
  /// момент (BR6.4).
  whole,

  /// Местен час: делят се по самия момент (BR6.5).
  zone,
}

/// Какво важи за поредицата от [from] нататък.
final class SequencePlan {
  const SequencePlan({
    required this.from,
    required this.change,
    required this.switching,
    required this.zone,
    required this.time,
    required this.days,
    required this.meds,
    this.isNew = false,
    this.isAfterBusyNight = false,
  });

  final int from;

  /// Номерът на промяната.
  final int change;
  final Switching switching;
  final String zone;
  final StartTime time;
  final DayRule days;

  /// По ред; празно, когато всички са излезли.
  final List<SequenceMed> meds;

  /// След „Спри“ или свършил курс графикът е като нов (BR6.2).
  final bool isNew;

  /// Денят преди началото вече има прием: „преди лягане“ след полунощ към него
  /// не идва и при нов график (Q18 в BR6.2).
  final bool isAfterBusyNight;

  /// Кой прием е нов, се решава по меродавния момент (BR6.4), а не по часа.
  bool get splitsByDay =>
      switching == Switching.whole && (!isNew || isAfterBusyNight);

  bool get isAlone => meds.length == 1;
  bool has(String med) => meds.any((one) => one.name == med);

  SequencePlan withMeds(List<SequenceMed> meds) => SequencePlan(
    from: from,
    change: change,
    switching: switching,
    zone: zone,
    time: time,
    days: days,
    meds: meds,
    isNew: isNew,
    isAfterBusyNight: isAfterBusyNight,
  );
}

final class SequenceGroup {
  SequenceGroup(this.id);

  final int id;
  final plans = <SequencePlan>[];

  /// Последният започнал график; празно преди първия.
  SequencePlan? at(int moment) {
    SequencePlan? found;
    for (final one in plans) {
      if (one.from > moment) continue;
      final isLater =
          found == null ||
          one.from > found.from ||
          one.from == found.from && one.change > found.change;
      if (isLater) found = one;
    }
    return found;
  }
}

enum MedState { waiting, snoozed, taken, skipped, noAnswer }

/// Записът за едно лекарство в едно повторение.
final class MedIntake {
  MedIntake({
    required this.med,
    required this.round,
    required this.plannedAt,
    required this.dose,
    required this.state,
    required this.recordedAt,
    required this.firstRecordedAt,
    this.takenAt,
    this.isLate = false,
  });

  final String med;
  final RoundId round;
  final int plannedAt;
  final int dose;
  final MedState state;
  final int recordedAt;

  /// Кога е звъннал или е отбелязан за пръв път.
  final int firstRecordedAt;
  final int? takenAt;

  /// Записан чак на по-късен ден (BR5.4).
  final bool isLate;

  bool get isOpen => state == MedState.waiting || state == MedState.snoozed;

  /// Откога се брои изчакването (BR5.1).
  int get countedFrom => takenAt ?? recordedAt;
}

/// Група, промяната, от която повторенията ѝ са отделни, и денят.
typedef RoundId = ({int group, int series, int day});

/// Едно повторение.
final class Round {
  Round(this.id, this.plan, this.start, this.decisive);

  final RoundId id;
  final SequencePlan plan;
  final int start;

  /// Меродавният момент: при „преди лягане“ след полунощ последната минута от
  /// деня на приема (BR6.3).
  final int decisive;

  /// Само лекарствата, чийто курс не е свършил (BR5.9).
  late final meds = [
    for (final one in plan.meds)
      if (id.day <= one.end.lastDay) one,
  ];

  bool has(String med) => meds.any((one) => one.name == med);

  /// Най-ранният възможен час на лекарството: началото плюс изчакванията до
  /// него (BR5.8).
  int earliestOf(String med) {
    var at = start;
    for (final one in meds) {
      if (one != meds.first) at += one.wait * minuteMs;
      if (one.name == med) break;
    }
    return at;
  }
}

final class SequenceDue {
  const SequenceDue({
    required this.med,
    required this.at,
    required this.dose,
    required this.round,
    required this.steps,
    required this.endsBefore,
    required this.nextAt,
    required this.isOpen,
  });

  final String med;
  final int at;
  final int dose;
  final Round round;

  /// Следващите лекарства с изчакванията им.
  final List<SequenceMed> steps;

  /// Новото начало на поредицата (BR5.4).
  final int? endsBefore;

  /// Следващият прием на същото лекарство (BR5.8).
  final int? nextAt;
  final bool isOpen;
}

typedef Expired = ({String med, int at, Round round});

/// Лекарство, чийто час зависи от още неотговорен прием.
typedef Awaited = ({String med, Round round});
typedef SequenceForecast = ({
  List<SequenceDue> dues,
  List<Expired> expired,
  List<Awaited> awaited,
});

/// Четирите часа за частите от деня, в минути (BR2.4).
final class PartHours {
  const PartHours(this.workday, this.restDay);

  final List<int> workday;
  final List<int> restDay;

  List<int> on(int day) => weekdayOfDay(day) >= 5 ? restDay : workday;
}

typedef HoursChange = ({int from, int change, PartHours hours});

/// Промяна вътре в една серия: нов график или нови часове.
typedef _Step = ({int from, int change, SequencePlan? plan, PartHours? hours});

final class SequenceModel {
  SequenceModel(this.zones);

  final KnownZones zones;
  final groups = <SequenceGroup>[];
  final hours = <HoursChange>[];
  final intakes = <(String, RoundId), MedIntake>{};

  /// Паузите и спиранията по лекарство; скриването е за всички.
  final pauses = <String, List<({int from, int until})>>{};
  final stops = <String, List<int>>{};
  final hidden = <({int from, int until})>[];
  final _clocks = <String, DayClock>{};

  DayClock clock(String zone) =>
      _clocks[zone] ??= DayClock(zones.clockOf(ZoneId(zone)));

  MedIntake? intakeOf(String med, RoundId round) => intakes[(med, round)];

  PartHours hoursAt(int moment) => hours
      .lastWhere((one) => one.from <= moment, orElse: () => hours.first)
      .hours;

  /// Часовете при записването на [plan]: по тях е ден 1 на нов график, и когато
  /// се сменят, преди той да започне (BR4.1).
  PartHours _hoursWhenMade(SequencePlan plan) => hours
      .lastWhere((one) => one.change < plan.change, orElse: () => hours.first)
      .hours;

  /// „Преди лягане“ след полунощ: часът е преди „сутрин“ (BR2.3).
  static bool isAfterMidnight(StartTime time, List<int> hours) =>
      time.part == DayPart.bedtime && hours.last < hours.first;

  /// Началото в този ден и меродавният му момент (BR2.3, BR6.3).
  ({int start, int decisive}) startOn(
    SequencePlan plan,
    int day,
    PartHours hours,
  ) {
    final wall = clock(plan.zone);
    final four = hours.on(day);
    final part = plan.time.part;
    final minute = part == null ? plan.time.minute : four[part.index];
    if (isAfterMidnight(plan.time, four)) {
      return (
        start: wall.momentOf(day + 1, minute),
        decisive: wall.momentOf(day, Duration.minutesPerDay - 1),
      );
    }
    final start = wall.momentOf(day, minute);
    return (start: start, decisive: start);
  }

  // Пауза, спиране и скриване (BR6.8 до BR6.10)

  Iterable<({int from, int until})> _ownStops(String med) sync* {
    yield* pauses[med] ?? const [];
    for (final from in stops[med] ?? const <int>[]) {
      // „Спри“ е до следващия нов график (BR6.2, BR6.9).
      final restarts = [
        for (final group in groups)
          for (final plan in group.plans)
            if (plan.isNew && plan.from > from && plan.has(med)) plan.from,
      ];
      yield (from: from, until: restarts.fold(never, min));
    }
  }

  static bool _covers(({int from, int until}) stop, int moment) =>
      stop.from <= moment && moment < stop.until;

  bool isHidden(int moment) => hidden.any((one) => _covers(one, moment));

  bool isStopped(String med, int moment) =>
      isHidden(moment) || _ownStops(med).any((one) => _covers(one, moment));

  // Повторенията

  /// Откога започналото се спира: по часа на първото или по най-ранния запис
  /// (BR5.3). Поправен отговор се гледа с момента на поправката, затова пауза
  /// или скриване, които вече са свършили тогава, не го спират (К6, решение на
  /// архитекта от 31.12.2026). Към коя версия е, поправката не сменя: виж
  /// [_hasBegunBefore].
  int _beganAt(Round round) => [
    round.start,
    for (final one in round.plan.meds)
      ?intakeOf(one.name, round.id)?.recordedAt,
  ].reduce(min);

  /// Началото е било прием по план, а не в пауза (BR5.3).
  bool _isGiven(Round round) =>
      !round.plan.meds.any((one) => isStopped(one.name, round.start));

  bool _hasBegunBefore(Round round, int moment) =>
      round.start < moment && _isGiven(round) ||
      round.plan.meds.any(
        (one) =>
            (intakeOf(one.name, round.id)?.firstRecordedAt ?? never) < moment,
      );

  /// Дали нов график от [moment] вече не пипа повторението: започналата
  /// поредица се довършва (BR5.3), а отделен прием остава, когато е затворен,
  /// отложен или спрян (BR6.3).
  bool isSettledBefore(Round round, int moment) {
    if (!round.plan.isAlone) return _hasBegunBefore(round, moment);
    final med = round.plan.meds.single.name;
    final intake = intakeOf(med, round.id);
    if (intake == null || intake.firstRecordedAt >= moment) return false;
    return intake.state != MedState.waiting || isStopped(med, moment);
  }

  bool _hasIntakes(Round round) =>
      round.plan.meds.any((one) => intakeOf(one.name, round.id) != null);

  /// Всички повторения с дни от [first] до [last], по начало.
  List<Round> rounds(int first, int last) =>
      [for (final group in groups) ..._roundsOf(group, first, last)]
        ..sort((a, b) => a.start.compareTo(b.start));

  Iterable<Round> _roundsOf(SequenceGroup group, int first, int last) sync* {
    final plans = [...group.plans]
      ..sort(
        (a, b) => a.from == b.from
            ? a.change.compareTo(b.change)
            : a.from.compareTo(b.from),
      );
    for (var index = 0; index < plans.length;) {
      final base = plans[index++];
      final steps = <_Step>[];
      while (index < plans.length &&
          plans[index].switching == Switching.perIntake) {
        final one = plans[index++];
        steps.add((from: one.from, change: one.change, plan: one, hours: null));
      }
      final next = plans.elementAtOrNull(index);
      if (base.meds.isEmpty) continue;
      for (final one in hours) {
        if (one.from > base.from && one.from < (next?.from ?? never)) {
          steps.add((
            from: one.from,
            change: one.change,
            plan: null,
            hours: one.hours,
          ));
        }
      }
      steps.sort(
        (a, b) => a.from == b.from
            ? a.change.compareTo(b.change)
            : a.from.compareTo(b.from),
      );
      for (var day = first; day <= last; day++) {
        final round = _roundOn(day, group, base, steps, next);
        if (round != null && round.meds.isNotEmpty) yield round;
      }
    }
  }

  /// Повторението в [day], след като промените са приложени една след друга
  /// (BR6.3).
  Round? _roundOn(
    int day,
    SequenceGroup group,
    SequencePlan base,
    List<_Step> steps,
    SequencePlan? next,
  ) {
    final id = (group: group.id, series: base.change, day: day);
    var plan = base;
    var hours = hoursAt(base.from);
    Round? round;
    if (base.days.has(day)) {
      final (:start, :decisive) = startOn(base, day, hours);
      final splits = base.splitsByDay ? decisive : start;
      final isFromDayOne =
          !base.isNew ||
          base.splitsByDay ||
          startOn(base, day, _hoursWhenMade(base)).start >= base.from;
      if (splits >= base.from && isFromDayOne) {
        round = Round(id, base, start, decisive);
      }
    }
    for (final step in steps) {
      // Точен час не зависи от частите от деня.
      if (step.plan == null && plan.time.part == null) {
        hours = step.hours!;
        continue;
      }
      plan = step.plan ?? plan;
      hours = step.hours ?? hours;
      final old = round;
      if (old != null && isSettledBefore(old, step.from)) continue;
      final fresh = plan.days.has(day) ? startOn(plan, day, hours) : null;
      // Нови часове не местят ден 1: BR4.2 е само за нова версия.
      final isBeforeFirstDay =
          old == null && step.plan == null && identical(plan, base);
      if (fresh != null && fresh.decisive >= step.from && !isBeforeFirstDay) {
        round = Round(id, plan, fresh.start, fresh.decisive);
      } else if (old != null && old.decisive >= step.from) {
        // Старият час с новата доза, ако денят още е в графика.
        round = fresh == null ? null : Round(id, plan, old.start, old.decisive);
      }
    }
    if (round == null) return null;
    if (next != null) {
      final splits = next.switching == Switching.zone
          ? round.start
          : round.decisive;
      final isKept = round.plan.isAlone
          ? _hasIntakes(round)
          : _hasBegunBefore(round, next.from);
      if (splits >= next.from && !isKept) return null;
    }
    // След „Спри“ нищо незвъняло не идва (BR6.9).
    final isStopped = (stops[base.meds.first.name] ?? const <int>[]).any(
      (stop) =>
          stop >= base.from &&
          stop < (next?.from ?? never) &&
          round!.start >= stop,
    );
    return isStopped && !_hasIntakes(round) ? null : round;
  }

  // Какво звъни

  int get firstDay {
    final starts = [
      for (final group in groups)
        for (final plan in group.plans) (plan.from / dayMs).floor(),
    ];
    return starts.isEmpty ? 0 : starts.reduce(min) - 2;
  }

  /// Приемите от [from] до [to] и онези, които вече няма да звънят (BR5.4).
  SequenceForecast forecast(int from, int to) {
    final dues = <SequenceDue>[];
    final expired = <Expired>[];
    final awaited = <Awaited>[];
    final all = rounds(firstDay, (to / dayMs).floor() + 12);
    final oldest = (from / dayMs).floor() - 12;
    for (final round in all) {
      if (round.id.day < oldest && !_hasIntakes(round)) continue;
      _Progress(this, all, round, from, to).addTo(dues, expired, awaited);
    }
    dues.sort(
      (a, b) => a.at == b.at ? a.med.compareTo(b.med) : a.at.compareTo(b.at),
    );
    return (dues: dues, expired: expired, awaited: awaited);
  }
}

/// Докъде е стигнало едно повторение (BR5.1 до BR5.4, BR5.9).
final class _Progress {
  _Progress(this.model, this.all, this.round, this.from, this.to);

  final SequenceModel model;
  final List<Round> all;
  final Round round;
  final int from;
  final int to;

  /// Новото начало: следващото повторение с някое от същите лекарства.
  late final int? newStart = all
      .where(
        (one) =>
            one.start > round.start &&
            !one.plan.isAlone &&
            one.meds.any((med) => round.has(med.name)) &&
            model._isGiven(one),
      )
      .firstOrNull
      ?.start;

  MedIntake? _intake(SequenceMed med) => model.intakeOf(med.name, round.id);

  /// Лекарството още е в поредицата, когато я спират.
  bool _isMember(String med, int moment) =>
      model.groups
          .firstWhere((one) => one.id == round.id.group)
          .at(moment)
          ?.has(med) ??
      true;

  /// Спирания, засегнали повторението, след като е започнало, до [until].
  Iterable<({int from, int until})> _during(
    Iterable<({int from, int until})> stops,
    int until,
  ) {
    final began = model._beganAt(round);
    return stops.where(
      (one) => one.from <= until && one.until > began && one.from < one.until,
    );
  }

  /// Започнало повторение спират „Пауза“, „Спри“ и скриване (BR5.3, BR6.10).
  bool _isStoppedBy(int until) =>
      _during(model.hidden, until).isNotEmpty ||
      round.meds.any(
        (med) => _during(
          model._ownStops(med.name),
          until,
        ).any((one) => _isMember(med.name, one.from)),
      );

  /// Излязло лекарство, спряно в новия си график, отпада само то.
  bool _hasLeft(SequenceMed med, int until) => _during(
    model._ownStops(med.name),
    until,
  ).any((one) => !_isMember(med.name, one.from));

  void addTo(
    List<SequenceDue> dues,
    List<Expired> expired,
    List<Awaited> awaited,
  ) {
    final meds = [...round.meds];
    while (true) {
      final index = meds.indexWhere((one) => _intake(one)?.isOpen ?? true);
      if (index < 0) return;
      final med = meds[index];
      final intake = _intake(med);
      final before = [for (final one in meds.take(index)) _intake(one)!];
      final lateOne = before.where((one) => one.isLate).firstOrNull;
      // Отправният час е най-късният от предишните (BR5.1).
      MedIntake? latest;
      for (final one in before) {
        if (latest == null || one.countedFrom >= latest.countedFrom) {
          latest = one;
        }
      }
      var at = latest == null
          ? round.start
          : latest.countedFrom + med.wait * minuteMs;
      if (intake == null) {
        if (lateOne == null && _hasLeft(med, at)) {
          meds.removeAt(index);
          continue;
        }
        if (index == 0 && model.isStopped(med.name, round.start)) return;
        final isOver =
            newStart != null &&
            latest != null &&
            (at >= newStart! || latest.recordedAt >= newStart!);
        if (lateOne != null || isOver) {
          _expire(meds.skip(index), lateOne?.recordedAt ?? newStart!, expired);
          return;
        }
        if (_isStoppedBy(at)) return;
      }
      // Отговорът на такъв прием не пуска нищо (BR5.4, BR6.10).
      final isCut = lateOne != null || _isStoppedBy((newStart ?? never) - 1);
      if (intake != null && (index == 0 || isCut)) {
        at = round.plan.isAlone ? round.start : intake.plannedAt;
      }
      if (at >= to || intake == null && at < from) return;
      final steps = [
        if (!isCut)
          for (final one in meds.skip(index + 1))
            if (_isStillAhead(one)) one,
      ];
      for (final one in steps) {
        if (_intake(one) == null) awaited.add((med: one.name, round: round));
      }
      dues.add(
        SequenceDue(
          med: med.name,
          at: at,
          dose: med.dose,
          round: round,
          steps: steps,
          endsBefore: newStart,
          nextAt: _nextOf(med.name),
          isOpen: intake != null,
        ),
      );
      return;
    }
  }

  bool _isStillAhead(SequenceMed med) =>
      _intake(med)?.isOpen ?? !_hasLeft(med, (newStart ?? never) - 1);

  void _expire(Iterable<SequenceMed> meds, int at, List<Expired> expired) {
    if (at >= to || _isStoppedBy(at)) return;
    for (final one in meds) {
      if (_intake(one) == null && !_hasLeft(one, at)) {
        expired.add((med: one.name, at: at, round: round));
      }
    }
  }

  /// BR5.8: най-ранният възможен следващ прием на лекарството. В поредица е
  /// началото плюс изчакванията до него.
  int? _nextOf(String med) {
    int? next;
    var hasSequence = false;
    for (final one in all) {
      if (one.start <= round.start || !one.has(med) || !model._isGiven(one)) {
        continue;
      }
      if (!one.plan.isAlone) {
        if (hasSequence) continue;
        hasSequence = true;
      }
      final at = one.earliestOf(med);
      if (next == null || at < next) next = at;
    }
    return next;
  }
}
