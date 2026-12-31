import 'dart:math';

import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/drafts.dart';
import '../support/records.dart' show Ids;
import '../support/wall_clock.dart';
import 'model_lives.dart';
import 'needed_intakes.dart';
import 'sequence_life.dart';
import 'sequence_model.dart';

/// Сборът от изчакванията остава под най-краткото време между две начала
/// (BR7.4).
const _longestRound = 1300;
const _mostMeds = 8;

/// Какво е въвел човекът на екрана за поредицата.
final class _Form {
  _Form(this.old) : time = old.time, days = old.days, meds = [...old.meds];

  final SequencePlan old;
  StartTime time;
  DayRule days;
  List<SequenceMed> meds;

  /// Другите поредици, от които влиза лекарство.
  final sources = <SequenceGroup>[];
  final added = <String>{};
  final chosenEnd = <String>{};
  final what = <String>[];

  bool get hasNewTime => !time.isSame(old.time);
  bool get hasNewDays => !days.isSame(old.days);
  bool get hasNewKind => days.kind != old.days.kind;
  bool get hasNewOrder =>
      '${meds.map((one) => one.name)}' != '${old.meds.map((one) => one.name)}';

  Set<String> get names => {
    for (final one in [...old.meds, ...meds]) one.name,
  };

  /// Друг час, дни, изчакване или лекарство от друга поредица. Дозата, краят и
  /// редът не са правило (К6).
  bool get hasOtherRule =>
      hasNewTime ||
      hasNewDays ||
      sources.isNotEmpty ||
      meds
          .skip(1)
          .any(
            (one) => old.meds
                .skip(1)
                .any((was) => was.name == one.name && was.wait != one.wait),
          );

  /// Нова доза или изчакване на лекарство, което вече е в поредицата.
  bool isTouched(SequenceMed med) {
    final before = old.meds.where((one) => one.name == med.name).firstOrNull;
    if (before == null) return false;
    final isFirst = meds.first.name == med.name;
    return before.dose != med.dose ||
        !isFirst && before.wait > 0 && before.wait != med.wait;
  }
}

/// Дали смяната оставя лекарство без прием (К6) и кои от непроменените и
/// променените губят приемите си: номерата им в черновите.
typedef _Silence = ({bool isRefused, Set<int> losing});

/// Откога важи смяната и минала ли е за друг ден (BR6.2, BR6.4).
typedef _Start = ({int from, bool moved});

/// Промените: какво подава екранът и какво чака моделът.
final class SequenceChanges {
  SequenceChanges(this.life);

  final SequenceLife life;

  SequenceModel get _model => life.model;
  ModelReport get _report => life.report;
  int _change = 0;
  int _meds = 0;
  late ChangeOutcome _outcome;

  /// Прегледът на последната смяна, отпреди записа ѝ.
  late IntakeForecast _preview;

  List<SequenceGroup> get running => [
    for (final one in _model.groups)
      if (one.at(life.now)?.meds.isNotEmpty ?? false) one,
  ];

  bool _isPaused(String med) =>
      (_model.pauses[med] ?? const []).any((one) => one.until == never);

  bool _isStoppedForGood(String med) =>
      (_model.stops[med] ?? const <int>[]).isNotEmpty &&
      !_isPaused(med) &&
      !_model.isHidden(life.now) &&
      _model.isStopped(med, life.now);

  bool _isFinished(SequenceMed med, String zone) =>
      med.end.lastDay < _model.clock(zone).dayOf(life.now);

  // Случайното въвеждане

  StartTime _anyTime() {
    if (life.chance(22)) {
      return StartTime.part(
        life.pick(const [
          DayPart.morning,
          DayPart.noon,
          DayPart.evening,
          DayPart.bedtime,
          DayPart.bedtime,
        ]),
      );
    }
    // Често е около сегашния час, за да се случи и току-що минал.
    if (life.chance(40)) {
      final wall = life.now + life.phoneClock.offsetAt(life.now);
      final minute = wall ~/ minuteMs + life.between(-90, 90);
      return StartTime.exact(minute % Duration.minutesPerDay);
    }
    // Преди сутринта часът спори с „преди лягане“ след полунощ (К6).
    if (life.chance(20)) return StartTime.exact(life.between(0, 20) * 15);
    return StartTime.exact(life.between(0, 95) * 15);
  }

  DayRule _anyDays() {
    if (life.chance(65)) return const DayRule.everyDay();
    if (life.chance(60)) {
      return DayRule.weekdays({
        life.between(0, 6),
        for (var day = 0; day < 7; day++)
          if (life.chance(55)) day,
      });
    }
    return DayRule.everyNDays(
      life.between(2, 3),
      life.today + life.between(1, 3),
    );
  }

  /// Последният ден при край в брой дни се смята, когато е ясен ден 1.
  CourseEnd _anyEnd() {
    if (life.chance(55)) return const CourseEnd.none();
    return life.chance(50)
        ? CourseEnd.days(life.between(2, 9), never)
        : CourseEnd.date(life.today + life.between(1, 9));
  }

  int _anyWait() => life.pick([1, 5, 10, 10, 15, 30, 60, 240, 600]);
  int _anyDose() => life.between(1, 9);
  String _newName() => String.fromCharCode('A'.codeUnitAt(0) + _meds++);

  static List<SequenceMed> _shortEnough(List<SequenceMed> meds) {
    var sum = 0;
    return [
      for (final (index, one) in meds.indexed)
        if (index == 0)
          one
        else if (one.wait > 0 && sum + one.wait < _longestRound)
          () {
            sum += one.wait;
            return one;
          }()
        else
          one.copyWith(wait: 5),
    ];
  }

  // Черновите

  DraftEnd _draftEnd(CourseEnd end) => switch (end) {
    CourseEnd(:final days?) => DraftDays(days: days),
    CourseEnd(lastDay: never) => const DraftNoEnd(),
    CourseEnd(:final lastDay) => DraftDate(lastDate: _dateOf(lastDay)),
  };

  static LocalDate _dateOf(int day) => dateOfWall(day * dayMs);

  DraftDaysOf _draftDays(DayRule days) => switch (days.kind) {
    DaysKind.everyDay => const DraftEveryDay(),
    DaysKind.weekdays => DraftOnWeekdays(
      weekdays: {for (final one in days.weekdays) Weekday.values[one]},
    ),
    DaysKind.everyNDays => DraftEveryNDays(
      every: days.every,
      anchorDate: _dateOf(days.anchor),
    ),
  };

  PlanDraft _draft(
    SequenceMed med,
    StartTime time,
    DayRule days, {
    required bool isFirst,
    Set<Chosen> chosen = const {},
  }) => PlanDraft(
    plan: life.planIds[med.name],
    person: person,
    subject: MedicineSubject(id: MedicineId(med.name)),
    zone: life.phoneZone,
    chosen: chosen,
    phases: [
      DraftIntakes(
        end: _draftEnd(med.end),
        rule: isFirst
            ? DraftClock(
                days: _draftDays(days),
                slots: [
                  DraftSlot(
                    at: switch (time.part) {
                      final part? => PartOfDay(part: part),
                      null => ExactTime(
                        time: LocalTime(time.minute ~/ 60, time.minute % 60),
                      ),
                    },
                    dose: DraftSameDose(dose: pills(med.dose)),
                  ),
                ],
              )
            : DraftAfterPrevious(waitMinutes: med.wait, dose: pills(med.dose)),
      ),
    ],
  );

  // Записване

  /// Пробва промяната; невярно, когато е отказана с някой от [mayRefuse].
  bool _call(
    PlanChange change,
    String what, {
    Set<ProblemCode> mayRefuse = const {},
    ProblemCode? mustRefuse,
    _Silence? silence,
  }) {
    final plans = life.records.set;
    final now = Moment(life.now);
    final all = life.last;
    final outcome = life.schedule.change(plans, change, now, all);
    final codes = {for (final one in outcome.problems) one.code};
    life.note(
      codes.isEmpty
          ? '$what, от ${life.text(outcome.effectiveFrom?.ms)}'
          : '$what: отказ ${codes.map((one) => one.name).join(', ')}',
    );
    final checked = life.schedule.check(plans, change, now, all);
    if ('${checked.map((one) => one.code)}' !=
        '${outcome.problems.map((one) => one.code)}') {
      life.differ('check: ${checked.map((one) => one.code.name)}');
    }
    _sameWithNeeded(change, all);
    if (mustRefuse != null && !codes.contains(mustRefuse)) {
      life.differ('записва се въпреки ${mustRefuse.name}');
    }
    if (silence != null) _sameSilence(silence, outcome.problems);
    if (codes.isNotEmpty) {
      if (!codes.every((one) => one == mustRefuse || mayRefuse.contains(one))) {
        life.differ('отказът няма причина');
      }
      for (final one in codes) {
        _report.seen('отказ: ${one.name}');
      }
      return false;
    }
    if (change is EditPlan || change is EditSequence) {
      _preview = life.schedule.preview(plans, change, now, all);
    }
    _outcome = outcome;
    life.records.append(outcome.records);
    life.remember(outcome.records.whereType<PlanHead>());
    return true;
  }

  /// Отказът с `noIntakes` е само когато и моделът го чака, и сочи същите
  /// лекарства. Друг проблем може да го изпревари.
  void _sameSilence(_Silence expected, List<ScheduleProblem> problems) {
    final silent = problems.where((one) => one.code == ProblemCode.noIntakes);
    final (:isRefused, :losing) = expected;
    if (isRefused ? problems.isEmpty : silent.isNotEmpty) {
      life.differ('без нито един прием: модел $isRefused, губят $losing');
    }
    if (silent.isEmpty) return;
    _report.seen('сравнено: отказ без нито един прием');
    if (losing.isEmpty) return;
    _report.seen('сравнено: кое лекарство губи приемите си');
    final marked = {for (final one in silent) one.draft};
    if (marked.length != losing.length || !marked.containsAll(losing)) {
      life.differ('губят приемите си: модел $losing, пакет $marked');
    }
  }

  /// К6: повече приеми от нужните не променят отговора и при промяна.
  void _sameWithNeeded(PlanChange change, LastIntakes all) {
    final plans = life.records.set;
    final now = Moment(life.now);
    final needed = neededIntakes(
      plans,
      all.intakes,
      life.zones,
      from: life.now,
      forChange: true,
    );
    if (needed.intakes.length == all.intakes.length) return;
    _report.seen('сравнено: промяна само с приемите по К6');
    Schedule fresh() =>
        life.create(zones: life.zones, ids: Ids(life.ids.count));
    final outcome = fresh().change(plans, change, now, all);
    final other = fresh().change(plans, change, now, needed);
    if (outcome != other) {
      life.remark(
        'промяната е друга само с приемите по К6',
        '${_textOf(outcome)}, а с тях ${_textOf(other)}',
      );
    }
    if (outcome.problems.isEmpty &&
        fresh().preview(plans, change, now, all) !=
            fresh().preview(plans, change, now, needed)) {
      life.remark('прегледът е друг само с приемите по К6', '');
    }
  }

  String _textOf(ChangeOutcome one) =>
      'начало ${life.text(one.effectiveFrom?.ms)}, '
      'друг ден ${one.movedToNextDay}, довършва се ${one.sequenceFinishesOld}, '
      'засегнати ${one.affectedPlans.length}, записи ${one.records.length}';

  // Човекът

  void newPerson() {
    _call(NewPerson(person: person, phoneZone: life.phoneZone), 'нов човек');
    const start = [8 * 60, 13 * 60, 20 * 60, 22 * 60];
    _model.hours.add((
      from: -never,
      change: 0,
      hours: const PartHours(start, start),
    ));
  }

  void setHours() {
    int quarter(int first, int last) => life.between(first * 4, last * 4) * 15;
    List<int> four() => [
      quarter(6, 10),
      quarter(12, 15),
      quarter(18, 21),
      life.chance(50) ? life.pick([0, 30, 60]) : quarter(22, 23),
    ];
    final workday = four();
    final restDay = life.chance(60) ? workday : four();
    FourHours hoursOf(List<int> all) {
      final [morning, noon, evening, bedtime] = [
        for (final one in all) LocalTime(one ~/ 60, one % 60),
      ];
      return FourHours(
        morning: morning,
        noon: noon,
        evening: evening,
        bedtime: bedtime,
      );
    }

    final isSaved = _call(
      ChangeHours(
        person: person,
        hours: HoursSet(
          workday: hoursOf(workday),
          restDay: hoursOf(restDay),
          restDays: weekend,
        ),
        phoneZone: life.phoneZone,
      ),
      'части от деня $workday, в почивен ден $restDay',
      mayRefuse: {ProblemCode.sequenceTooLong},
    );
    if (!isSaved) return;
    _model.hours.add((
      from: life.now,
      change: ++_change,
      hours: PartHours(workday, restDay),
    ));
    _report.seen('нови часове за частите от деня');
  }

  void hide() {
    _call(HidePerson(person: person, phoneZone: life.phoneZone), 'скрит човек');
    _model.hidden.add((from: life.now, until: never));
    _report.seen('скрит човек');
  }

  void show() {
    _call(
      ShowPerson(person: person, phoneZone: life.phoneZone),
      'върнат човек',
    );
    final last = _model.hidden.removeLast();
    _model.hidden.add((from: last.from, until: life.now));
    _report.seen('върнат човек');
  }

  // Нов план

  void create() {
    if (_meds >= _mostMeds - 2) return;
    final before = _meds;
    final count = life.chance(75) ? life.between(2, 4) : 1;
    final time = _anyTime();
    final days = _anyDays();
    final meds = _shortEnough([
      for (var index = 0; index < count; index++)
        SequenceMed(_newName(), _anyWait(), _anyDose(), _anyEnd()),
    ]);
    final isSaved = _call(
      CreatePlans(
        drafts: [
          for (final (index, one) in meds.indexed)
            _draft(one, time, days, isFirst: index == 0),
        ],
        phoneZone: life.phoneZone,
      ),
      'нови $meds, $time, $days',
      mayRefuse: _possibleProblems(time, days, meds),
    );
    if (!isSaved) {
      _meds = before;
      return;
    }
    final group = SequenceGroup(_model.groups.length);
    _model.groups.add(group);
    group.plans.add(
      _withFirstDay(
        SequencePlan(
          from: life.now,
          change: ++_change,
          switching: Switching.created,
          zone: life.phone,
          time: time,
          days: days,
          meds: meds,
        ),
        {for (final one in meds) one.name},
      ),
    );
    _report.seen(count == 1 ? 'нов отделен план' : 'нова поредица');
  }

  /// Проблемите, за които въведеното дава повод (BR4.7, BR7.2, BR7.4).
  static Set<ProblemCode> _possibleProblems(
    StartTime time,
    DayRule days,
    List<SequenceMed> meds,
  ) => {
    if (days.kind == DaysKind.everyNDays) ProblemCode.firstDayPassed,
    if (meds.any((one) => one.end.days != null || one.end.lastDay < never)) ...[
      ProblemCode.endBeforeStart,
      ProblemCode.noIntakes,
    ],
    // Делникът и почивният ден са с различен час.
    if (time.part != null && meds.length > 1) ProblemCode.sequenceTooLong,
  };

  /// Последният ден на [names] при край в брой дни: ден 1 е денят на първия
  /// прием от началото нататък (BR4.1).
  SequencePlan _withFirstDay(SequencePlan plan, Set<String> names) {
    final hours = _model.hoursAt(plan.from);
    var day = _model.clock(plan.zone).dayOf(plan.from) - 2;
    bool isGiven(int day) {
      if (!plan.days.has(day)) return false;
      final (:start, :decisive) = _model.startOn(plan, day, hours);
      final splits = switch (plan.switching) {
        Switching.created || Switching.zone => start,
        Switching.whole => plan.splitsByDay ? decisive : start,
        Switching.perIntake => decisive,
      };
      return splits >= plan.from;
    }

    while (!isGiven(day)) {
      day++;
    }
    return plan.withMeds([
      for (final one in plan.meds)
        if (one.end.days case final days? when names.contains(one.name))
          one.copyWith(end: CourseEnd.days(days, day + days - 1))
        else
          one,
    ]);
  }

  // Предстоящите промени

  /// Номерата на предстоящите промени, които отпадат заедно с тези на [meds]:
  /// промяната на поредица отпада за всички лекарства в нея (BR6.7, BR6.11,
  /// К6).
  Set<int> _upcomingOf(Set<String> meds) {
    final dropped = <int>{};
    final names = {...meds};
    for (var isGrowing = true; isGrowing;) {
      isGrowing = false;
      for (final group in _model.groups) {
        final now = group.at(life.now);
        for (final plan in group.plans) {
          if (plan.from <= life.now || dropped.contains(plan.change)) continue;
          if (!names.any((one) => plan.has(one) || (now?.has(one) ?? false))) {
            continue;
          }
          dropped.add(plan.change);
          names.addAll(_medsIn({plan.change}));
          isGrowing = true;
        }
      }
    }
    return dropped;
  }

  Set<String> _medsIn(Set<int> changes) => {
    for (final group in _model.groups)
      for (final plan in group.plans)
        if (changes.contains(plan.change))
          for (final one in plan.meds) one.name,
  };

  void _drop(Set<int> changes) {
    if (changes.isNotEmpty) _report.seen('отпаднала предстояща промяна');
    for (final group in _model.groups) {
      group.plans.removeWhere((one) => changes.contains(one.change));
    }
  }

  // Смяна без нито един прием (К6)

  /// Какво казва [read], след като [save] е записала смяната в модела. После
  /// моделът е какъвто е бил.
  T _tryOut<T>(void Function() save, T Function() read) {
    final (change, count) = (_change, _model.groups.length);
    final kept = {
      for (final group in _model.groups) group: [...group.plans],
    };
    save();
    final result = read();
    _change = change;
    for (final one in _model.groups.skip(count)) {
      one.plans.clear();
    }
    _model.groups.removeRange(count, _model.groups.length);
    kept.forEach(
      (group, plans) => group.plans
        ..clear()
        ..addAll(plans),
    );
    return result;
  }

  /// Дали има такова повторение около [from] и след него. Отбелязаното
  /// предварително не се гледа.
  bool _hasRound(int from, bool Function(Round round) isWanted) {
    final early = {
      for (final MapEntry(:key, :value) in _model.intakes.entries)
        if (value.plannedAt >= from) key: value,
    };
    early.keys.forEach(_model.intakes.remove);
    final first = from ~/ dayMs - 2;
    final result = _model.rounds(first, first + 24).any(isWanted);
    _model.intakes.addAll(early);
    return result;
  }

  /// Дали по новия график [plan] лекарството има прием до последния си ден.
  /// Моделът вече е със смяната.
  bool _isRinging(SequenceGroup group, SequencePlan plan, String med) =>
      _hasRound(
        plan.from,
        (one) =>
            one.id.group == group.id &&
            one.plan.change == plan.change &&
            one.has(med),
      );

  /// Дали от началото на [plan] лекарството щеше да има прием по досегашния си
  /// график, но с новия край. Моделът още е без смяната.
  bool _wasRinging(SequencePlan plan, SequenceMed med) {
    final group = _model.groups.firstWhere(
      (one) => one.at(life.now)?.has(med.name) ?? false,
    );
    final old = group.at(life.now)!;
    return _tryOut(
      () {
        _drop(_upcomingOf({med.name}));
        group.plans[group.plans.indexOf(old)] = old.withMeds([
          for (final one in old.meds)
            one.name == med.name ? one.copyWith(end: med.end) : one,
        ]);
      },
      () => _hasRound(
        plan.from,
        (one) =>
            one.id.group == group.id &&
            one.has(med.name) &&
            one.decisive >= plan.from &&
            !_model.isSettledBefore(one, plan.from),
      ),
    );
  }

  /// Кога смяната към [plan] се отказва. Лекарствата [fresh] започват нов
  /// график: всяко трябва да има прием (BR7.2). За останалите правилото важи
  /// само при [hasOtherRule].
  _Silence _silenceOf(
    SequenceGroup group,
    SequencePlan plan,
    void Function() save, {
    required Set<String> fresh,
    required bool hasOtherRule,
  }) {
    final ringing = _tryOut(
      save,
      () => {
        for (final one in plan.meds)
          if (_isRinging(group, plan, one.name)) one.name,
      },
    );
    if (!ringing.containsAll(fresh)) {
      return (isRefused: true, losing: const {});
    }
    if (!hasOtherRule) return (isRefused: false, losing: const {});
    final losing = {
      for (final (index, one) in plan.meds.indexed)
        if (!plan.isAlone &&
            !fresh.contains(one.name) &&
            !ringing.contains(one.name) &&
            _wasRinging(plan, one))
          index,
    };
    return (isRefused: losing.isNotEmpty || ringing.isEmpty, losing: losing);
  }

  // Откога важи смяната

  bool _isNight(SequencePlan plan) {
    final hours = _model.hoursAt(life.now);
    return SequenceModel.isAfterMidnight(plan.time, hours.workday) ||
        SequenceModel.isAfterMidnight(plan.time, hours.restDay);
  }

  /// „Преди лягане“ след полунощ става точен час или обратно: важи BR6.4, и за
  /// цялата поредица (К6).
  bool _switchesNight(List<SequencePlan> old, List<SequencePlan> fresh) =>
      _nightSwitches(old, fresh).isNotEmpty;

  /// Старият и новият график на едно и също лекарство: часовете на друга
  /// поредица не се мерят с неговите.
  Iterable<List<SequencePlan>> _nightSwitches(
    List<SequencePlan> old,
    List<SequencePlan> fresh,
  ) sync* {
    bool isExact(SequencePlan one) => one.time.part == null;
    for (final was in old) {
      for (final now in fresh) {
        if (!was.meds.any((one) => now.has(one.name))) continue;
        if (_isNight(was) && isExact(now) || isExact(was) && _isNight(now)) {
          yield [was, now];
        }
      }
    }
  }

  /// Смените, при които и точният час е преди сутринта.
  List<SequencePlan> _exactNightSwitches(
    List<SequencePlan> old,
    List<SequencePlan> fresh,
  ) => [
    for (final pair in _nightSwitches(old, fresh))
      if (_hasExactNight(pair)) ...pair,
  ];

  /// Часовете след полунощ и преди сутринта по стария и новия график: новото
  /// започва минута след последния от тях (К6).
  Set<int> _nightMinutes(List<SequencePlan> all) {
    final hours = _model.hoursAt(life.now);
    final morning = hours.workday.first;
    return {
      for (final plan in all)
        if (_isNight(plan)) ...[
          for (final four in [hours.workday, hours.restDay])
            if (four.last < four.first) four.last,
        ] else if (plan.time.part == null && plan.time.minute < morning)
          plan.time.minute,
    };
  }

  /// Зает ден (BR6.4): гледа се цялата поредица и онези, които влизат в нея.
  /// Денят е по плана, а при минаване на местния час по телефона.
  bool _isBusy(Set<String> meds, int day, {required bool isMoving}) =>
      _model.intakes.values.any(
        (one) =>
            meds.contains(one.med) &&
            (isMoving ? life.phoneClock.dayOf(one.plannedAt) : one.round.day) ==
                day,
      );

  bool _isAfterBusyNight(Set<String> meds, int from, String zone) =>
      _isBusy(meds, _model.clock(zone).dayOf(from) - 1, isMoving: false);

  /// Началото на смяната (BR6.2, BR6.4, BR6.5).
  ///
  /// [old] и [fresh] са графиците на всички засегнати поредици преди и след
  /// нея, а [isWhole] е смяна по BR6.4. [rests] са поредиците, от които влизат
  /// лекарства, с онези, които остават в тях (BR6.11). [newZone] е зоната на
  /// новия график на свършило лекарство, което излиза.
  _Start _startOf(
    StartFrom from, {
    required Set<String> meds,
    required List<SequencePlan> old,
    required List<SequencePlan> fresh,
    required bool isWhole,
    required bool isMoving,
    required bool isNew,
    List<({Set<String> meds, SequencePlan rest})> rests = const [],
    String? newZone,
  }) {
    final today = life.today;
    final isToday = from is FromToday;
    var day = switch (from) {
      FromToday() => today,
      FromTomorrow() => today + 1,
      FromDate(:final date) => wallOf(date, const LocalTime(0, 0)) ~/ dayMs,
    };
    int startOf(int day) =>
        isToday && day == today ? life.now : life.phoneClock.midnight(day);
    if (!isWhole && !isMoving && !isNew) {
      return (from: startOf(day), moved: false);
    }
    // Избраният ден е по телефона, а зает е денят по плана (К6), а
    // графикът на свършило лекарство е нов и по телефона (BR6.2). Началото е
    // общо, затова денят е свободен и по двата часовника (BR6.11).
    final clocks = [
      for (final zone in {fresh.first.zone, ?newZone}) _model.clock(zone),
    ];
    bool isBusy(int day) => isMoving
        ? _isBusy(meds, day, isMoving: true)
        : clocks.any(
            (one) => _isBusy(meds, one.dayOf(startOf(day)), isMoving: false),
          );
    // Свършил график няма нощен прием, който да се довърши (К6).
    final running = [
      for (final plan in old)
        if (plan.meds.any((one) => !_isFinished(one, plan.zone))) plan,
    ];
    var moved = false;
    if (isToday && !isMoving && !isNew) {
      if (_isOverToday(meds, fresh) ||
          rests.any((one) => _isOverToday(one.meds, [one.rest]))) {
        moved = true;
        day++;
      } else if (!isBusy(day) &&
          _nightMinutes(_exactNightSwitches(running, fresh))
              .any((one) => life.now <= life.phoneClock.momentOf(today, one))) {
        life.unclear(SequenceGap.beforeMorning);
        moved = true;
        day++;
      }
    }
    while (isBusy(day)) {
      moved = true;
      day++;
    }
    var start = startOf(day);
    if (!isMoving && !isNew && (!isToday || moved)) {
      final all = _exactNightSwitches(running, fresh);
      if (all.isNotEmpty) {
        _report.seen('смяна между „преди лягане“ и час преди сутринта');
        for (final minute in _nightMinutes(all)) {
          final after = life.phoneClock.momentOf(day, minute) + minuteMs;
          start = max(start, after);
        }
      }
    }
    return (from: start, moved: moved);
  }

  bool _hasExactNight(List<SequencePlan> all) {
    final morning = _model.hoursAt(life.now).workday.first;
    return all.any((one) => one.time.part == null && one.time.minute < morning);
  }

  /// Q14 в BR6.4: новите часове за днес са минали, а по стария график днес още
  /// има прием. Предстоящите промени, които отпадат, не участват.
  bool _isOverToday(Set<String> meds, List<SequencePlan> fresh) {
    final hours = _model.hoursAt(life.now);
    final hasPassed = fresh.any((one) {
      final today = _model.clock(one.zone).dayOf(life.now);
      return one.meds.any((med) => !_isFinished(med, one.zone)) &&
          one.days.has(today) &&
          _model.startOn(one, today, hours).start <= life.now;
    });
    if (!hasPassed) return false;
    final today = life.today;
    bool isOldAhead(Round one) =>
        _model.clock(one.plan.zone).dayOf(life.now) == one.id.day &&
        one.start > life.now &&
        one.meds.any(
          (med) =>
              meds.contains(med.name) && !_model.isStopped(med.name, one.start),
        );
    return _withoutUpcoming(
      meds,
      () => _model.rounds(today - 1, today + 1).any(isOldAhead),
    );
  }

  /// Смята, все едно предстоящите промени на [meds] са отпаднали: „старото“ е
  /// графикът, който важи сега (К6).
  T _withoutUpcoming<T>(Set<String> meds, T Function() compute) {
    final dropped = _upcomingOf(meds);
    final kept = {
      for (final group in _model.groups) group: [...group.plans],
    };
    for (final group in _model.groups) {
      group.plans.removeWhere((one) => dropped.contains(one.change));
    }
    final result = compute();
    kept.forEach(
      (group, plans) => group.plans
        ..clear()
        ..addAll(plans),
    );
    return result;
  }

  void _sameStart(_Start expected) {
    final from = _outcome.effectiveFrom!.ms;
    if (from == expected.from && _outcome.movedToNextDay == expected.moved) {
      return;
    }
    life.differ(
      'начало: модел ${life.text(expected.from)} (друг ден: '
      '${expected.moved}), пакет ${life.text(from)} '
      '(${_outcome.movedToNextDay})',
    );
  }

  // Смяна на графика

  void edit() {
    final group = life.pick(running);
    final old = group.at(life.now)!;
    final isStopped = _isStoppedForGood(old.meds.first.name);
    final isAway =
        _model.clock(old.zone).offsetAt(life.now) !=
        life.phoneClock.offsetAt(life.now);
    final from = switch (life.random.nextInt(4)) {
      0 || 1 => const FromToday(),
      2 => const FromTomorrow(),
      _ => FromDate(date: _dateOf(life.today + life.between(1, 4))),
    };
    if (life.chance(12)) {
      if (old.isAlone || isStopped) return;
      return _leave(group, old, from, isAway: isAway);
    }
    if (isStopped && isAway) return;
    final form = _Form(old);
    if (life.chance(14)) {
      if (isStopped || isAway || !_enter(group, form)) return;
    }
    _fill(form, canReorder: !isStopped, isAway: isAway);
    if (form.what.isEmpty) return;
    form.meds = _shortEnough(form.meds);
    _saveEdit(group, form, from, isStopped: isStopped, isAway: isAway);
  }

  static String _when(StartFrom from) => switch (from) {
    FromToday() => 'от днес',
    FromTomorrow() => 'от утре',
    FromDate(:final date) => 'от $date',
  };

  /// Влиза ново лекарство или такова от друга поредица (BR6.11).
  bool _enter(SequenceGroup group, _Form form) {
    if (_isPaused(form.old.meds.first.name) || form.old.zone != life.phone) {
      return false;
    }
    final others = [
      for (final other in running)
        if (other.at(life.now)! case final plan
            when other != group &&
                plan.zone == life.phone &&
                !plan.meds.any(
                  (one) => _isPaused(one.name) || _isStoppedForGood(one.name),
                ))
          other,
    ];
    final place = life.between(0, form.meds.length);
    if (others.isNotEmpty && life.chance(65)) {
      final source = life.pick(others);
      final plan = source.at(life.now)!;
      // Екранът на отделен план не взима лекарство от чужда поредица.
      if (form.meds.length == 1 && !plan.isAlone) return false;
      final med = life.pick(plan.meds);
      form
        ..sources.add(source)
        ..meds.insert(place, med.copyWith(wait: _anyWait()))
        ..what.add('влиза ${med.name}');
      return true;
    }
    if (_meds >= _mostMeds) return false;
    final med = SequenceMed(_newName(), _anyWait(), _anyDose(), _anyEnd());
    form
      ..added.add(med.name)
      ..meds.insert(place, med)
      ..what.add('ново $med');
    return true;
  }

  void _fill(_Form form, {required bool canReorder, required bool isAway}) {
    void set(int index, SequenceMed med) => form.meds[index] = med;
    if (life.chance(35)) {
      final index = life.random.nextInt(form.meds.length);
      set(index, form.meds[index].copyWith(dose: _anyDose()));
      form.what.add('доза');
    }
    if (life.chance(35) && form.meds.length > 1) {
      for (var index = 1; index < form.meds.length; index++) {
        if (life.chance(60)) {
          set(index, form.meds[index].copyWith(wait: _anyWait()));
        }
      }
      form.what.add('изчаквания');
    }
    if (life.chance(35)) {
      form.time = _anyTime();
      if (form.hasNewTime) form.what.add('час');
    }
    if (life.chance(20)) {
      form.days = _anyDays();
      if (form.hasNewDays) form.what.add('дни');
    }
    // Редът може да се смени и когато телефонът е в друга зона.
    if (life.chance(isAway ? 45 : 18) && form.meds.length > 1 && canReorder) {
      form.meds.shuffle(life.random);
      if (form.hasNewOrder) form.what.add('ред');
    }
    if (life.chance(15)) {
      final index = life.random.nextInt(form.meds.length);
      final med = form.meds[index];
      if (form.added.contains(med.name)) return;
      form.chosenEnd.add(med.name);
      set(index, med.copyWith(end: _anyEnd()));
      form.what.add('край на ${med.name}');
    }
  }

  void _saveEdit(
    SequenceGroup group,
    _Form form,
    StartFrom from, {
    required bool isStopped,
    required bool isAway,
  }) {
    final old = form.old;
    final meds = form.meds;
    final finished = {
      for (final one in old.meds)
        if (_isFinished(one, old.zone)) one.name,
    };
    // Когато са свършили всички, графикът е нов (BR6.2, К6).
    final isFinished = finished.length == old.meds.length;
    if (isFinished && meds.length != old.meds.length) return;
    final isNew = isStopped || isFinished;
    final isMoving = isAway && (form.hasNewTime || form.hasNewKind);
    final zone = isAway && !isMoving ? old.zone : life.phone;
    if (isFinished && !isStopped && !form.hasNewTime && !form.hasNewDays) {
      final touched = meds.where(
        (one) => form.isTouched(one) || form.chosenEnd.contains(one.name),
      );
      if (touched.length < meds.length) {
        life.unclear(SequenceGap.partOfFinished, days: 30);
      }
    }
    final restarted = {
      for (final one in meds)
        if (finished.contains(one.name) && !isNew)
          if (form.chosenEnd.contains(one.name) || form.isTouched(one))
            one.name,
      for (final source in form.sources)
        for (final one in source.at(life.now)!.meds)
          if (_isFinished(one, life.phone)) one.name,
    };
    if (!isNew && meds.any((one) => finished.contains(one.name))) {
      _report.seen('смяна при свършило лекарство в поредицата');
      if (meds.any(
        (one) => finished.contains(one.name) && form.isTouched(one),
      )) {
        life.unclear(SequenceGap.changedFinished, days: 30);
      }
    }
    SequencePlan planFrom(int from, Switching switching) => SequencePlan(
      from: from,
      change: _change + 1,
      switching: switching,
      zone: zone,
      time: form.time,
      days: form.days,
      meds: meds,
      isNew: isNew,
      isAfterBusyNight: _isAfterBusyNight(form.names, from, zone),
    );
    final draftPlan = planFrom(life.now, Switching.whole);
    final sourcePlans = [for (final one in form.sources) one.at(life.now)!];
    final olds = [old, ...sourcePlans];
    final isWhole =
        form.hasNewKind ||
        form.hasNewOrder ||
        _switchesNight(olds, [draftPlan]);
    final affected = {
      ...form.names,
      for (final plan in sourcePlans)
        for (final one in plan.meds) one.name,
    };
    final start = _startOf(
      from,
      meds: affected,
      old: olds,
      fresh: [draftPlan],
      rests: [
        for (final plan in sourcePlans)
          (
            meds: {for (final one in plan.meds) one.name},
            rest: plan.withMeds([
              for (final one in plan.meds)
                if (!form.names.contains(one.name)) one,
            ]),
          ),
      ],
      isWhole: isWhole,
      isMoving: isMoving && !isNew,
      isNew: isNew,
    );
    final chosen = {
      if (form.hasNewTime) Chosen.times,
      if (form.hasNewKind) Chosen.kind,
    };
    final drafts = [
      for (final (index, one) in meds.indexed)
        _draft(
          one,
          form.time,
          form.days,
          isFirst: index == 0,
          chosen: {
            ...chosen,
            if (form.chosenEnd.contains(one.name)) Chosen.end,
          },
        ),
    ];
    final PlanChange change = meds.length == 1
        ? EditPlan(
            plan: life.planIds[meds.single.name]!,
            draft: drafts.single,
            from: from,
            phoneZone: life.phoneZone,
          )
        : EditSequence(
            plan: life.planIds[old.meds.first.name]!,
            drafts: drafts,
            from: from,
            phoneZone: life.phoneZone,
          );
    final before = _withoutUpcoming(affected, () => _timesOf(affected));
    final switching = isMoving && !isNew
        ? Switching.zone
        : isWhole || isNew
        ? Switching.whole
        : Switching.perIntake;
    final startDay = _model.clock(zone).dayOf(start.from);
    var plan = planFrom(start.from, switching);
    // Избран брой дни се брои от деня на смяната (BR4.2).
    if (!isNew) {
      plan = plan.withMeds([
        for (final one in plan.meds)
          if (one.end.days case final days?
              when form.chosenEnd.contains(one.name))
            one.copyWith(end: CourseEnd.days(days, startDay + days - 1))
          else
            one,
      ]);
    }
    final names = {for (final one in meds) one.name};
    final fresh = isNew
        ? names
        : {...form.added, ...restarted.intersection(names)};
    plan = _withFirstDay(plan, fresh);
    void save() {
      _drop(_upcomingOf(affected));
      _change++;
      group.plans.add(plan);
      for (final (index, source) in form.sources.indexed) {
        _addRest(source, sourcePlans[index], names, start.from);
      }
    }

    final isSaved = _call(
      change,
      'смяна ${_when(from)} (${form.what.join(', ')}): '
      '$meds, ${form.time}, ${form.days}',
      mayRefuse: _possibleProblems(form.time, form.days, meds),
      mustRefuse: isMoving && !isNew && from is FromToday
          ? ProblemCode.zoneFromToday
          : null,
      silence: _silenceOf(
        group,
        plan,
        save,
        fresh: fresh,
        hasOtherRule: form.hasOtherRule,
      ),
    );
    if (!isSaved) {
      _meds -= form.added.length;
      return;
    }
    _sameStart(start);
    save();
    if (switching == Switching.perIntake && restarted.isNotEmpty) {
      final today = _model.clock(zone).dayOf(life.now);
      final hours = _model.hoursAt(life.now);
      if (_model.startOn(draftPlan, today, hours).start <= life.now) {
        life.unclear(SequenceGap.returnedAfterHour);
      }
    }
    if (isFinished) _endPauses(names, start.from);
    _seenEdit(form, switching, isNew: isNew, isStopped: isStopped);
    if (!isNew) {
      _sameAffected(before, {
        for (final one in affected)
          if (!form.added.contains(one) && !restarted.contains(one)) one,
      }, start.from);
    }
    if (form.sources.isEmpty) _samePreview(names, form.added);
  }

  void _seenEdit(
    _Form form,
    Switching switching, {
    required bool isNew,
    required bool isStopped,
  }) {
    for (final one in form.what) {
      final kind = one.split(' ').first;
      _report.seen('смяна: $kind');
    }
    if (form.old.meds.first.name != form.meds.first.name) {
      _report.seen('смяна: друго първо лекарство');
    }
    if (switching == Switching.zone) _report.seen('смяна: местен час');
    if (isStopped) {
      _report.seen('нов график след „Спри“');
    } else if (isNew) {
      _report.seen('нов график след края на курса');
    }
  }

  void _endPauses(Set<String> meds, int at) {
    for (final med in meds) {
      final own = _model.pauses[med];
      if (own == null || own.isEmpty || own.last.until <= at) continue;
      own.add((from: own.removeLast().from, until: at));
    }
  }

  /// Останалите пазят реда, часа и дните си; второто става първо (BR6.11).
  void _addRest(
    SequenceGroup group,
    SequencePlan plan,
    Set<String> gone,
    int from, {
    Switching switching = Switching.whole,
  }) => group.plans.add(
    SequencePlan(
      from: from,
      change: _change,
      switching: switching,
      zone: plan.zone,
      time: plan.time,
      days: plan.days,
      meds: [
        for (final one in plan.meds)
          if (!gone.contains(one.name)) one,
      ],
    ),
  );

  /// Лекарство излиза със свой график по часовник (BR6.11).
  void _leave(
    SequenceGroup group,
    SequencePlan old,
    StartFrom from, {
    required bool isAway,
  }) {
    final med = life.pick(old.meds);
    final isFinished = _isFinished(med, old.zone);
    // Свършилото започва нов график: BR6.5 не важи за него (BR6.2).
    final isMoving = isAway && !isFinished;
    final time = _anyTime();
    final days = life.chance(70) ? const DayRule.everyDay() : _anyDays();
    final own = med.copyWith(dose: _anyDose());
    SequencePlan ownFrom(int from) => SequencePlan(
      from: from,
      change: _change + 1,
      switching: isMoving ? Switching.zone : Switching.whole,
      zone: life.phone,
      time: time,
      days: days,
      meds: [own],
      isNew: isFinished,
      isAfterBusyNight: _isAfterBusyNight({med.name}, from, life.phone),
    );
    final rest = old.withMeds([
      for (final one in old.meds)
        if (one.name != med.name) one,
    ]);
    final names = {for (final one in old.meds) one.name};
    final start = _startOf(
      from,
      meds: names,
      // Свършило лекарство няма какво да довърши: новото му е отделно.
      old: [if (isFinished) rest else old],
      fresh: [if (!isFinished) ownFrom(life.now), rest],
      newZone: isFinished ? life.phone : null,
      isWhole: true,
      isMoving: isMoving,
      isNew: false,
    );
    var plan = ownFrom(start.from);
    if (isFinished) plan = _withFirstDay(plan, {med.name});
    final group2 = SequenceGroup(_model.groups.length);
    void save() {
      _drop(_upcomingOf(names));
      _change++;
      _model.groups.add(group2);
      group2.plans.add(plan);
      _addRest(
        group,
        old,
        {med.name},
        start.from,
        switching: isMoving ? Switching.zone : Switching.whole,
      );
    }

    final isSaved = _call(
      LeaveSequence(
        plan: life.planIds[med.name]!,
        draft: _draft(
          own,
          time,
          days,
          isFirst: true,
          chosen: {Chosen.kind, Chosen.times},
        ),
        from: from,
        phoneZone: life.phoneZone,
      ),
      'излиза ${_when(from)} $own, $time, $days',
      mayRefuse: _possibleProblems(time, days, [own]),
      mustRefuse: isMoving && from is FromToday
          ? ProblemCode.zoneFromToday
          : null,
      silence: _silenceOf(
        group2,
        plan,
        save,
        fresh: {if (isFinished) med.name},
        hasOtherRule:
            med != old.meds.first ||
            !time.isSame(old.time) ||
            !days.isSame(old.days),
      ),
    );
    if (!isSaved) return;
    _sameStart(start);
    save();
    if (isFinished) _endPauses({med.name}, start.from);
    _report.seen('смяна: излизане');
    life.unclear(SequenceGap.leftThenStopped);
  }

  // Състояние

  /// „Пауза“, „Продължи“ и „Спри“ са за цялата поредица (BR6.8, BR6.9,
  /// BR6.11).
  void setStatus() {
    final group = life.pick(running);
    final plan = group.at(life.now)!;
    final first = plan.meds.first.name;
    if (_isStoppedForGood(first)) return;
    final names = {for (final one in plan.meds) one.name};
    final id = life.planIds[life.pick(plan.meds).name]!;
    final upcoming = _upcomingOf(names);
    // Предстоящата промяна засяга и други лекарства: отпада за всички (К6).
    final others = _medsIn(upcoming).difference(names);
    if (_isPaused(first)) {
      if (life.chance(20)) return _stop(id, names, upcoming);
      _call(ResumePlan(plan: id, phoneZone: life.phoneZone), '„Продължи“');
      _endPauses({...names, ...others}, life.now);
      _report.seen('„Продължи“');
      return;
    }
    if (life.chance(25)) return _stop(id, names, upcoming);
    _call(PausePlan(plan: id, phoneZone: life.phoneZone), '„Пауза“ на $names');
    for (final one in names) {
      (_model.pauses[one] ??= []).add((from: life.now, until: never));
    }
    if (others.isNotEmpty) _drop(upcoming);
    _report.seen('„Пауза“');
  }

  void _stop(PlanId id, Set<String> names, Set<int> upcoming) {
    _call(StopPlan(plan: id, phoneZone: life.phoneZone), '„Спри“ на $names');
    _drop(upcoming);
    _endPauses(names, life.now);
    for (final one in names) {
      (_model.stops[one] ??= []).add(life.now);
    }
    _report.seen('„Спри“');
  }

  // Прегледът и засегнатите

  /// Часовете на [meds] за три седмици, ако всеки прием е в часа си, и
  /// последният ден на всяко.
  Map<String, _Times> _timesOf(Set<String> meds) {
    final days = {for (final one in meds) one: <int, int>{}};
    final plans = [for (final group in _model.groups) ...group.plans]
      ..sort((a, b) => a.change.compareTo(b.change));
    final ends = {
      for (final plan in plans)
        for (final one in plan.meds) one.name: one.end.lastDay,
    };
    for (final round in _model.rounds(life.today - 1, life.today + 21)) {
      for (final one in round.meds) {
        days[one.name]?[round.earliestOf(one.name)] = round.id.day;
      }
    }
    return {
      for (final one in meds) one: (days: days[one]!, lastDay: ends[one] ?? -1),
    };
  }

  /// К6: `affectedPlans` изброява само плановете, чиито приеми се местят.
  /// Друг край не мести прием, затова се сравняват дните преди двата края.
  void _sameAffected(Map<String, _Times> before, Set<String> meds, int from) {
    final after = _timesOf(meds);
    _report.seen('сравнено: засегнати планове');
    for (final name in meds) {
      final (days: old, lastDay: oldEnd) = before[name]!;
      final (days: fresh, lastDay: newEnd) = after[name]!;
      String times(Map<int, int> all) =>
          '${[for (final MapEntry(key: time, value: day) in all.entries)
            if (time >= from && day <= min(oldEnd, newEnd)) time]..sort()}';
      final isListed = _outcome.affectedPlans.contains(life.planIds[name]);
      // Прием, който се появява или отпада, не се мести.
      final hasBoth = times(old) != '[]' && times(fresh) != '[]';
      if (times(old) != times(fresh) ? isListed || !hasBoth : !isListed) {
        continue;
      }
      life.remark(
        isListed ? 'излишен засегнат план' : 'липсва засегнат план',
        name,
      );
    }
  }

  /// BR7.5: последният стар прием преди първия нов и първите два нови, ако
  /// всеки се взима в часа си.
  void _samePreview(Set<String> meds, Set<String> added) {
    if (meds.any((one) => _model.isStopped(one, life.now))) return;
    final (:old, :fresh) = _onTime(meds);
    String shown(_Shown one) => '${life.text(one.at)} ${one.med} x${one.dose}';
    final wanted = [...old.reversed.take(1), ...fresh].map(shown).toList();
    final got = [
      for (final one in _preview.intakes)
        '${life.text(one.plannedAt.ms)} ${life.nameIn(one.key) ?? added.join()} '
            'x${SequenceLife.doseOf(one)}',
    ];
    _report.seen('сравнено: преглед');
    // От старите в един и същ час правилата не избират.
    if (old.any(
      (one) => one.at == old.last.at && shown(one) == got.firstOrNull,
    )) {
      wanted[0] = got.first;
    }
    if ('$wanted' == '$got') return;
    final isLastOld = '${wanted.skip(1)}' == '${got.skip(1)}';
    if (isLastOld || got.length == wanted.length - 1) {
      if (old.isNotEmpty && old.last.isEarly) {
        return _report.gap(
          SequenceGap.previewAfterEarly.label,
          life.describe('преглед: модел $wanted, пакет $got'),
        );
      }
    }
    life.remark(
      isLastOld ? 'последният стар в прегледа' : 'преглед',
      '\n     модел $wanted\n     пакет $got',
    );
  }

  /// Приемите на [meds] от сега нататък, всеки взет в часа си, до втория по
  /// новата промяна.
  ({List<_Shown> old, List<_Shown> fresh}) _onTime(Set<String> meds) {
    final kept = {..._model.intakes};
    final old = <_Shown>[
      for (final one in kept.values)
        if (meds.contains(one.med) && !one.isOpen)
          (
            at: one.plannedAt,
            med: one.med,
            dose: one.dose,
            isEarly: life.isEarly(one),
          ),
    ];
    final fresh = <_Shown>[];
    var now = life.now;
    // Когато предишното е отложено отдавна, следващите още предстоят, а часът
    // им по план е минал.
    final since = life.now - 72 * hourMs;
    for (var step = 0; step < 200 && fresh.length < 2; step++) {
      SequenceDue? due;
      for (final days in [2, 10, 45]) {
        due = _model
            .forecast(since, now + days * dayMs)
            .dues
            .where((one) => meds.contains(one.med))
            .firstOrNull;
        if (due != null) break;
      }
      if (due == null) break;
      now = max(now, due.at);
      final shown = (at: due.at, med: due.med, dose: due.dose, isEarly: false);
      if (due.round.plan.change == _change) {
        fresh.add(shown);
      } else {
        old.add(shown);
      }
      _model.intakes[(due.med, due.round.id)] = MedIntake(
        med: due.med,
        round: due.round.id,
        plannedAt: due.at,
        dose: due.dose,
        state: MedState.taken,
        recordedAt: now,
        firstRecordedAt: now,
        takenAt: due.at,
      );
    }
    _model.intakes
      ..clear()
      ..addAll(kept);
    old
      ..removeWhere((one) => fresh.isNotEmpty && one.at >= fresh.first.at)
      ..sort((a, b) => a.at.compareTo(b.at));
    return (old: old, fresh: fresh);
  }
}

typedef _Times = ({Map<int, int> days, int lastDay});

/// Прием в прегледа; [isEarly] е отбелязан преди реда си.
typedef _Shown = ({int at, String med, int dose, bool isEarly});
