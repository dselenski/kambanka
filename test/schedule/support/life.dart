import 'dart:math';

import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/drafts.dart' show everyHours;
import '../../acceptance/schedule/support/zones.dart';
import 'random_drafts.dart';
import 'records.dart';
import 'walk.dart';
import 'walk_sequence.dart';
import 'wall_clock.dart';

/// Прави пакета за подадените зони и номера.
typedef ScheduleMaker = Schedule Function({
  required ZoneSource zones,
  required IdSource ids,
});

/// Какво е намерено в случайните редици.
final class Report {
  /// Проблемите по вид проверка. Всеки започва с началото на редицата.
  final failures = <Check, List<String>>{};

  /// Колко пъти е проверен всеки вид.
  final counts = <String, int>{};

  /// Колко пъти смяна или нов график са отказани, и защо нещо не е сравнено.
  final skipped = <String, int>{};

  void seen(String what) =>
      counts.update(what, (count) => count + 1, ifAbsent: () => 1);

  void skip(String why) =>
      skipped.update(why, (count) => count + 1, ifAbsent: () => 1);

  void fail(Check check, String text) => (failures[check] ??= []).add(text);

  void add(Report other) {
    other.failures.forEach(
      (check, all) => (failures[check] ??= []).addAll(all),
    );
    for (final (own, more) in [
      (counts, other.counts),
      (skipped, other.skipped),
    ]) {
      more.forEach(
        (what, count) =>
            own.update(what, (known) => known + count, ifAbsent: () => count),
      );
    }
  }

  int get lost => failures[Check.noError]?.length ?? 0;
}

enum Check {
  noError('създаването, промените и смятането не стигат до изключение'),
  general('общите правила важат'),
  walk('отговорът е като на обхождането'),
  counting('30 дни са сбор от дните, а доза и пауза не местят броенето');

  const Check(this.label);

  final String label;
}

/// Странните, но възможни неща, които някои редици правят нарочно.
enum Oddity {
  // Приеми, по „Странно, но възможно при приемите“.
  takenLater('взет в бъдещето, след записа си'),
  takenBeforeStart('взет преди началото на плана'),
  plannedLater('час по план след записа'),
  foreignCountFrom('countFrom при всеки вид'),
  missingPlan('прием за план, версия и място, които ги няма'),
  bigOrdinal('номер, по-голям от всеки сметнат'),
  closedInPause('отговор за прием в пауза'),
  closedAfterStop('отговор за прием след „Спри“'),
  otherIntake('„Друг прием“'),
  // Графици, по „Възможни данни, които изглеждат странно“.
  twoUpcoming('две предстоящи версии'),
  resumedBeforeStopped('върнат, преди да е скрит'),
  clockBack('часовникът е върнат'),
  beforeFirstHours('момент преди първия набор часове'),
  endBeforeStart('последен ден преди първия'),
  firstOfSequenceGone('първото в поредица е изтрито'),
  goneReference('граница сочи изтрит план');

  const Oddity(this.label);

  final String label;
}

const _person = PersonId('person-1');
const _month = 30 * dayMs;

const _phones = [
  sofia,
  sofia,
  sofia,
  newYork,
  tokyo,
  athens,
  'Europe/London',
  'Australia/Adelaide',
  'Australia/Lord_Howe',
  'Pacific/Chatham',
  'America/St_Johns',
  'Asia/Kathmandu',
];

/// Един измислен човек с един или два графика: времето тече, приемите се
/// отговарят, графиците се сменят. След всяка стъпка се проверява всичко.
///
/// Всичко идва от началото [seed]: същото начало прави същата редица.
final class Life {
  Life(
    this.seed, {
    required this.create,
    required this.zones,
    required this.report,
  }) : random = Random(seed),
       kind = Kind.values[seed % Kind.values.length],
       // Всяка трета редица има нещо странно, всяко по ред.
       oddity = seed % 3 == 2
           ? Oddity.values[seed ~/ 3 % Oddity.values.length]
           : null;

  final int seed;
  final ScheduleMaker create;
  final KnownZones zones;
  final Report report;
  final Random random;
  final Kind kind;
  final Oddity? oddity;

  late final drafts = RandomDrafts(random);
  final records = Records();
  final ids = Ids();
  final _log = <String>[];

  /// Действащото състояние на всеки прием и приемите без ключ.
  final _answers = <DueKey, LastIntake>{};
  final _others = <LastIntake>[];

  late String phone = drafts.pick(_phones);
  late int now = _firstMoment();

  /// Часовникът е местен: сравняват се само графиците по часовник.
  var _isClockMoved = false;

  Schedule get _schedule => create(zones: zones, ids: ids);
  ZoneId get _phoneZone => ZoneId(phone);
  LocalDate get _today => zones.clockOf(_phoneZone).dateAt(now);
  bool _chance(int percent) => drafts.chance(percent);

  /// Секундите никога не са 0, за да не съвпада „сега“ с час на прием.
  int _firstMoment() {
    final days = drafts.pick([
      drafts.between(0, 364),
      // Около двете смени на часа.
      drafts.between(62, 88),
      drafts.between(280, 305),
    ]);
    return at('1.01').ms +
        days * dayMs +
        drafts.between(0, 24 * 60 - 1) * minuteMs +
        30000;
  }

  // Приемите, които приложението подава

  /// „Няма отговор“ при върнат часовник: докато часът е напред, редът не се
  /// подава, а после чака (BR1.2 в уточненията към плана). След границата за звънене записът важи.
  LastIntake? _passed(LastIntake one) {
    final planned = one.plannedAt?.ms;
    if (one.state is! NoAnswer || planned == null || one.recordedAt.ms <= now) {
      return one;
    }
    if (planned > now) return null;
    if (planned + hourMs <= now) return one;
    return LastIntake(
      plan: one.plan,
      key: one.key,
      version: one.version,
      plannedAt: one.plannedAt,
      state: const Waiting(),
      recordedAt: one.plannedAt!,
    );
  }

  List<LastIntake> get _history => [
    for (final one in [..._answers.values, ..._others]) ?_passed(one),
  ];

  LastIntakes _needed(int from, {bool isChange = false}) => LastIntakes(
    intakes: neededIntakes(
      records.set,
      _history,
      from,
      zones,
      isChange: isChange,
    ),
  );

  IntakeForecast _forecast(int from, int to) =>
      _schedule.intakes(records.set, Moment(from), Moment(to), _needed(from));

  String _text(int moment) => local(Moment(moment), zone: phone);

  void _note(String what) => _log.add('${_text(now)} $what');

  void _fail(Check check, String text) => report.fail(
    check,
    'Начало $seed (${kind.label}, $phone): $text\n    ${_log.join('\n    ')}',
  );

  void _expect(bool isRight, String Function() text) {
    if (!isRight) _fail(Check.general, text());
  }

  // Редицата

  void run() {
    try {
      _run();
    } on Object catch (error, stack) {
      final where = '$stack'.split('\n').take(6).join('\n    ');
      _fail(Check.noError, '$error\n    $where');
    }
  }

  void _run() {
    if (oddity == Oddity.beforeFirstHours) {
      _hours();
      _moveBack(drafts.between(1, 4));
      report.seen(oddity!.label);
    } else if (kind == Kind.dayParts || _chance(30)) {
      _apply(NewPerson(person: _person, phoneZone: _phoneZone), 'нов човек');
      if (_chance(50)) _hours();
    }
    if (!_create(kind)) return;
    if (_chance(15)) _create(drafts.pick([Kind.everyDay, Kind.fixedHours]));
    final steps = drafts.between(3, 7);
    final oddStep = random.nextInt(steps);
    for (var step = 0; step < steps; step++) {
      _advance();
      if (step == oddStep && oddity != null) {
        _doOdd(oddity!);
        // Отговор и промяна никога не са в една и съща милисекунда.
        now += minuteMs;
      }
      _act();
      _verify();
    }
    _verifyDays();
    _verifyEnds();
    _toHours();
    _hideOvernight();
  }

  /// Запис с проверка. Връща дали е приет.
  bool _apply(PlanChange change, String what) {
    final (:set, last: history) = (
      set: records.set,
      last: _needed(now, isChange: true),
    );
    final moment = Moment(now);
    final problems = _schedule.check(set, change, moment, history);
    final preview = _schedule.preview(set, change, moment, history);
    if (_zonesUsed.isNotEmpty) {
      // Без изключение, каквото и да липсва (NFR7.11).
      _without(_missingZone).preview(set, change, moment, history);
    }
    final before = ids.count;
    final outcome = _schedule.change(set, change, moment, history);
    final again = create(
      zones: zones,
      ids: Ids(before),
    ).change(set, change, moment, history);
    _expect(outcome == again, () => '„$what“ дава два различни отговора.');
    _expect(
      problems.length == outcome.problems.length &&
          problems.every(outcome.problems.contains),
      () => '„$what“: check и change дават различни проблеми.',
    );
    _expect(
      problems.isEmpty == outcome.records.isNotEmpty,
      () =>
          '„$what“: ${problems.length} проблема и '
          '${outcome.records.length} записа.',
    );
    if (change is EditPlan) _verifyEmptyCourse(change, outcome, history, what);
    if (problems.isNotEmpty) {
      report.skip('отказ: ${problems.first.code.name}');
      _note('$what: отказ ${problems.map((one) => one.code.name).join(', ')}');
      return false;
    }
    records.append(outcome.records);
    _note(what);
    if (change is EditPlan) {
      _verifyPreview(preview, {
        for (final one in outcome.records.whereType<PlanVersion>()) one.id,
      }, change.plan);
    }
    return true;
  }

  // Смяна без нито един прием до края (К6, BR7.2)

  /// Друго правило, по което до края няма прием, се отказва, а друго не.
  ///
  /// Отказаната смяна няма версия. Затова пакетът прави същата без край, краят
  /// се слага тук, а дали има прием, казва обхождането.
  void _verifyEmptyCourse(
    EditPlan change,
    ChangeOutcome outcome,
    LastIntakes history,
    String what,
  ) {
    final codes = {for (final one in outcome.problems) one.code};
    final isRefused = codes.contains(ProblemCode.noIntakes);
    if (_isClockMoved || codes.isNotEmpty && !isRefused) return;
    final plan = records.set.plans.firstWhere(
      (one) => one.head.id == change.plan,
    );
    final current = effectiveVersion(plan, now);
    final before = draftOfVersion(plan, current, _phoneZone);
    final PlanDraft(:phases, :repeats) = change.draft;
    if (plan.versions.any((one) => one.sequence != null)) return;
    if (phases.length != 1 || repeats) {
      return report.skip('не е сравнено: празен курс с няколко фази');
    }
    final phase = phases.single;
    if (phase is! DraftIntakes) return;
    // Изброените дати свършват и без край.
    final isEndless = phase.end is DraftNoEnd || phase.end is DraftPackageEmpty;
    if (isEndless && phase.rule is! DraftDates) {
      return _expect(!isRefused, () => '„$what“: отказ без край на курса.');
    }

    final endless = create(zones: zones, ids: Ids(ids.count)).change(
      records.set,
      EditPlan(
        plan: change.plan,
        draft: PlanDraft(
          plan: change.plan,
          person: _person,
          zone: _phoneZone,
          mealNote: change.draft.mealNote,
          phases: [DraftIntakes(end: const DraftNoEnd(), rule: phase.rule)],
          constraints: change.draft.constraints,
          chosen: change.draft.chosen,
        ),
        from: change.from,
        firstAt: change.firstAt,
        phoneZone: change.phoneZone,
      ),
      Moment(now),
      history,
    );
    final version = (isRefused ? endless : outcome).records
        .whereType<PlanVersion>()
        .where((one) => one.plan == change.plan)
        .firstOrNull;
    if (version == null) {
      return report.skip('не е сравнено: празен курс без версия');
    }
    final timetable = version.timetable!;
    final hasIntake = _givesIntake(plan, version, switch (phase.end) {
      _ when !isRefused => (timetable.phases.single as IntakePhase).end,
      final end => _endFrom(end, before, current, version, change.draft.chosen),
    });
    if (hasIntake == null) return;
    final isOver =
        current.status == PlanStatus.stopped ||
        (current.timetable?.phases.isEmpty ?? true) ||
        !_isRunning(plan, current);
    if (isRefused) {
      _expect(!hasIntake, () => '„$what“: отказ, а прием има.');
      _expect(
        isOver || _isOtherRule(before, change.draft),
        () => '„$what“: отказ без друго правило.',
      );
      report.seen('празен курс: отказ');
    } else if (_isOtherRule(before, change.draft)) {
      _expect(hasIntake, () => '„$what“: записва се, а прием няма.');
      report.seen('празен курс: записано с прием');
    }
  }

  /// Краят на отказаната смяна: избраният се брои от началото ѝ, а непипнатият
  /// остава (BR4.2).
  PhaseEnd _endFrom(
    DraftEnd end,
    PlanDraft before,
    PlanVersion current,
    PlanVersion version,
    Set<Chosen> chosen,
  ) {
    final from = zones.clockOf(version.zone).dateAt(version.effectiveFrom.ms);
    final old = current.timetable?.phases.singleOrNull;
    if (old is IntakePhase && !chosen.contains(Chosen.end)) {
      final isSame = switch ((old.end, end)) {
        (CountEnd(count: final was), DraftCount(:final count)) => was == count,
        (DaysEnd(days: final was), DraftDays(:final days)) => was == days,
        _ => false,
      };
      // Преместен първи ден не започва броенето отначало (BR4.2).
      if (old.end case CountEnd(:final count, countFrom: null)
          when isSame &&
              version.timetable!.startDate.isAfter(
                current.timetable!.startDate,
              )) {
        final counted = zones
            .clockOf(current.zone)
            .momentOf(current.timetable!.startDate, const LocalTime(0, 0));
        return CountEnd(count: count, countFrom: Moment(counted));
      }
      if (isSame) return old.end;
    }
    return switch (end) {
      DraftDate(:final lastDate) => DateEnd(lastDate: lastDate!),
      DraftDays(:final days) => DaysEnd(
        days: days!,
        lastDate: from.addDays(days - 1),
      ),
      DraftCount(:final count) => CountEnd(
        count: count!,
        countFrom: version.effectiveFrom,
      ),
      DraftNoEnd() || DraftPackageEmpty() => const NoEnd(),
    };
  }

  /// Дали по [version] с край [end] има прием от началото ѝ нататък; празно,
  /// когато обхождането не може да каже. Състоянието и отбелязаното
  /// предварително не се гледат.
  bool? _givesIntake(Plan plan, PlanVersion version, PhaseEnd end) {
    final timetable = version.timetable!;
    final rule = (timetable.phases.single as IntakePhase).rule;
    final start = version.effectiveFrom;
    final fresh = PlanVersion(
      id: version.id,
      plan: version.plan,
      changeNumber: version.changeNumber,
      effectiveFrom: start,
      cancels: version.cancels,
      zone: version.zone,
      status: PlanStatus.active,
      timetable: Timetable(
        startDate: timetable.startDate,
        phases: [IntakePhase(end: end, rule: rule)],
      ),
      recordedAt: version.recordedAt,
    );
    final last = switch ((end, rule)) {
      (DaysEnd(:final lastDate?) || DateEnd(:final lastDate), _) => lastDate,
      (_, DatesRule(:final slots)) =>
        slots.expand((one) => one.dates).reduce((a, b) => a.isAfter(b) ? a : b),
      _ => null,
    };
    final walk = walkPlan(
      Plan(head: plan.head, versions: [...plan.versions, fresh]),
      set: PlanSet(
        plans: records.set.plans,
        activities: records.set.activities,
        hours: records.set.hours,
        stops: const [],
      ),
      history: [
        for (final one in _history)
          if ((one.plannedAt ?? one.recordedAt).ms < start.ms) one,
      ],
      zones: zones,
      lastDate: last ?? _dateAfter(start.ms).addDays(60),
    );
    if (!_isSure(walk)) return null;
    if (walk.planned.any((one) => one.version == fresh.id)) return true;
    if (last != null) return false;
    report.skip('не е сравнено: празен курс с рядък прием');
    return null;
  }

  /// Дали по досегашния график още има прием след сега.
  bool _isRunning(Plan plan, PlanVersion current) {
    final walk = walkPlan(
      Plan(
        head: plan.head,
        versions: [
          for (final one in plan.versions)
            if (one.effectiveFrom.ms <= now) one,
        ],
      ),
      set: records.set,
      history: _history,
      zones: zones,
      lastDate: _dateAfter(now).addDays(60),
    );
    return walk.planned.any((one) => one.at > now);
  }

  /// Други часове, дни, интервал или вид. Дозата, указанията и краят не са
  /// правило (К6).
  static bool _isOtherRule(PlanDraft before, PlanDraft after) {
    if (before.repeats != after.repeats ||
        before.phases.length != after.phases.length) {
      return true;
    }
    return before.phases.indexed.any((one) {
      final (index, was) = one;
      return switch ((was, after.phases[index])) {
        (DraftIntakes(rule: final a), DraftIntakes(rule: final b)) =>
          _withoutDose(a) != _withoutDose(b),
        (DraftRest(), DraftRest()) => false,
        _ => true,
      };
    });
  }

  static DraftRule _withoutDose(DraftRule rule) => switch (rule) {
    DraftClock(:final days, :final slots) => DraftClock(
      days: days,
      slots: [
        for (final one in slots) DraftSlot(at: one.at, weekdays: one.weekdays),
      ],
    ),
    DraftEveryHours(:final everyMinutes, :final firstTime) => DraftEveryHours(
      everyMinutes: everyMinutes,
      firstTime: firstTime,
    ),
    DraftSinceLast(:final everyMinutes) => DraftSinceLast(
      everyMinutes: everyMinutes,
    ),
    DraftDates(:final slots) => DraftDates(
      slots: [
        for (final one in slots)
          DraftDatedSlot(time: one.time, dates: one.dates),
      ],
    ),
    _ => rule,
  };

  // Каквото вижда човекът преди „Запази“, се и случва (BR7.5)

  /// Приемите на плана един след друг, всеки взет в часа си, докато [isEnough]
  /// приеме намереното; празно, когато са твърде много за сравнение.
  List<DueIntake>? _following(
    PlanId plan,
    bool Function(List<DueIntake> found) isEnough,
  ) {
    final history = {for (final one in _history) ?one.key: one};
    final others = _history.where((one) => one.key == null).toList();
    final found = <DueIntake>[];
    var after = now;
    while (found.length < 40) {
      final next = _schedule
          .next(
            records.set,
            plan,
            Moment(after),
            LastIntakes(intakes: [...history.values, ...others]),
          )
          .intakes
          .firstOrNull;
      if (next == null) return found;
      found.add(next);
      if (isEnough(found)) return found;
      after = max(after, next.plannedAt.ms);
      history[next.key] = LastIntake(
        plan: plan,
        key: next.key,
        version: next.version,
        plannedAt: next.plannedAt,
        state: Taken(takenAt: next.plannedAt),
        recordedAt: Moment(after),
      );
    }
    return null;
  }

  void _verifyPreview(
    IntakeForecast preview,
    Set<PlanVersionId> fresh,
    PlanId plan,
  ) {
    final own = records.set.plans.firstWhere((one) => one.head.id == plan);
    if (_isClockMoved || own.versions.any((one) => one.sequence != null)) {
      return;
    }
    // Номерата в прегледа са други: новите там са онези, които ги няма.
    final known = {
      for (final one in own.versions)
        if (!fresh.contains(one.id)) one.id,
    };
    bool isFresh(DueIntake one) => !known.contains(one.version);
    final all = _following(plan, (found) => found.where(isFresh).length == 2);
    if (all == null) return report.skip('не е сравнено: далечен преглед');
    List<String> rows(Iterable<DueIntake> intakes) => [
      for (final one in intakes.where(isFresh))
        '${_text(one.plannedAt.ms)} ${_doseText(one.dose)}',
    ];
    final (shown, given) = (rows(preview.intakes), rows(all));
    _expect(
      '$shown' == '$given',
      () => 'Прегледът показва $shown, а идват $given.',
    );
    report.seen('преглед като приемите');
    if (_isOpen(plan)) report.seen('преглед при чакащ прием');
  }

  // Липсваща зона и ред на плановете

  /// Отделно от редицата, за да не я мени.
  late final _order = Random(seed);

  List<ZoneId> get _zonesUsed => {
    for (final plan in records.set.plans)
      for (final one in plan.versions) one.zone,
  }.toList();

  ZoneId get _missingZone => _zonesUsed[_order.nextInt(_zonesUsed.length)];

  Schedule _without(ZoneId zone) =>
      create(zones: TestZones.without({zone.value}), ids: Ids());

  /// Липсата засяга само плановете, които зависят от зоната.
  void _verifyMissingZone(IntakeForecast answer, int from, int to) {
    if (_zonesUsed.isEmpty) return;
    final gone = _missingZone;
    final schedule = _without(gone);
    final needed = _needed(from);
    final found = schedule.intakes(
      records.set,
      Moment(from),
      Moment(to),
      needed,
    );
    final chained = {
      for (final plans in sequencesOf(records.set))
        for (final one in plans) one.head.id,
    };
    for (final plan in records.set.plans) {
      final id = plan.head.id;
      final next = schedule.next(records.set, id, Moment(from), needed);
      if (chained.contains(id) ||
          plan.versions.any((one) => one.zone == gone)) {
        continue;
      }
      List<String> own(IntakeForecast all) => [
        for (final one in _rows(all))
          if (one.contains('${id.value}|') || one.startsWith('${id.value} '))
            one,
      ];
      _expect(
        '${own(found)}' == '${own(answer)}',
        () => 'Без зоната $gone план ${id.value} дава друг отговор.',
      );
      _expect(
        next == _schedule.next(records.set, id, Moment(from), needed),
        () => 'Без зоната $gone next за ${id.value} е друг.',
      );
      report.seen('план до друг в непозната зона');
    }
    report.seen('непозната зона');
  }

  /// Редът на плановете решава само кой е пръв в една и съща минута (BR1.3).
  void _verifyPlanOrder(IntakeForecast answer, int from, int to) {
    final set = records.set;
    if (set.plans.length < 2) return;
    final other = _schedule.intakes(
      PlanSet(
        plans: [...set.plans]..shuffle(_order),
        activities: set.activities,
        hours: set.hours,
        stops: [...set.stops]..shuffle(_order),
      ),
      Moment(from),
      Moment(to),
      _needed(from),
    );
    final (first, second) = ({..._rows(answer)}, {..._rows(other)});
    _expect(
      first.length == second.length && first.containsAll(second),
      () =>
          'Друг ред на плановете сменя отговора: '
          '${_difference(answer, other)}.',
    );
    report.seen('друг ред на плановете');
  }

  // Две смени, които случайният избор рядко уцелва

  /// „Според последния прием“ става „през няколко часа“ (BR3.5).
  void _toHours() {
    for (final plan in records.set.plans) {
      final before = effectiveVersion(plan, now);
      final phase = before.timetable?.phases.singleOrNull;
      if (before.status != PlanStatus.active ||
          !_isSinceLast(before) ||
          (phase as IntakePhase).end is! NoEnd ||
          before.effectiveFrom.ms > now ||
          hasUpcoming(plan, now) ||
          isHiddenAt(records.set, _person, now)) {
        continue;
      }
      final id = plan.head.id;
      _catchUp(id);
      final first = _following(id, (_) => true)!.firstOrNull;
      final draft = PlanDraft(
        plan: id,
        person: _person,
        zone: _phoneZone,
        phases: [
          DraftIntakes(
            end: const DraftNoEnd(),
            rule: everyHours(
              drafts.pick([5, 6, 8, 10, 12, 24, 48]),
              '${random.nextInt(24)}:00',
            ),
          ),
        ],
        chosen: const {Chosen.kind},
      );
      final isAccepted = _apply(
        EditPlan(
          plan: id,
          draft: draft,
          from: drafts.pick([
            const FromTomorrow(),
            FromDate(date: _today.addDays(drafts.between(2, 5))),
          ]),
          phoneZone: _phoneZone,
        ),
        'от „според последния прием“ към „през няколко часа“',
      );
      if (!isAccepted || first == null || _isClockMoved) continue;
      final version = liveVersions(
        records.set.plans.firstWhere((one) => one.head.id == id),
      ).last;
      final start = version.effectiveFrom.ms;
      final rule = phase.rule as SinceLastRule;
      final every = rule.everyMinutes * minuteMs;
      // След „Продължи“ без час, а и когато следващият е, докато човекът е
      // скрит, се чака първи час: след вече звънелия няма друг (BR5.6).
      bool isAwaited(int moment) =>
          moment > first.plannedAt.ms &&
          (rule.countFrom == null || isHiddenAt(records.set, _person, moment));
      final expected = [
        for (
          var moment = first.plannedAt.ms;
          moment < start &&
              !isAwaited(moment) &&
              (moment <= now || !isTooClose(zones, moment, before, version));
          moment += every
        )
          moment,
        start,
      ];
      final found = _following(id, (found) => found.last.plannedAt.ms >= start);
      if (found == null) {
        report.skip('не е сравнено: далечно ново начало');
        continue;
      }
      List<String> texts(Iterable<int> moments) => [
        for (final one in moments) _text(one),
      ];
      final given = texts([for (final one in found) one.plannedAt.ms]);
      _expect(
        '$given' == '${texts(expected)}',
        () => 'До новите часове идват $given, а трябва ${texts(expected)}.',
      );
      report.seen('от „според последния прием“ към „през няколко часа“');
    }
  }

  /// При „Пауза“ и „Продължи“ на другото лекарство времето скача, а приемите на
  /// [plan] са звънели и тогава: чакащият свършва след час (FR1.11), а
  /// следващите са взети в часа си. Иначе прием би чакал с дни.
  void _catchUp(PlanId plan) {
    final open = [
      for (final one in _forecast(now, now + 1).intakes)
        if (one.key.plan == plan &&
            _answers.containsKey(one.key) &&
            one.plannedAt.ms + hourMs <= now)
          one,
    ];
    for (final one in open) {
      _put(one, const NoAnswer(), one.plannedAt.ms + hourMs);
    }
    for (var round = 0; round < 3000; round++) {
      final due = _forecast(now - 5 * dayMs, now).intakes
          .where(
            (one) => one.key.plan == plan && !_answers.containsKey(one.key),
          )
          .firstOrNull;
      if (due == null || due.plannedAt.ms >= now) return;
      _put(due, Taken(takenAt: due.plannedAt), due.plannedAt.ms);
    }
    throw StateError('Взетите приеми се дават отново и отново.');
  }

  /// Смяна от утре, а през нощта човекът е скрит: прием, който после звънне по
  /// нея, остава в часа и с дозата си, докато чака (BR6.3).
  void _hideOvernight() {
    final plan = records.set.plans.where(_isPlain).firstOrNull;
    if (plan == null || isHiddenAt(records.set, _person, now)) return;
    final edit = drafts.pick([Edit.dose, Edit.times]);
    if (!_edit(plan, only: edit, from: const FromTomorrow())) return;
    final midnight = zones
        .clockOf(_phoneZone)
        .momentOf(_today.addDays(1), const LocalTime(0, 0));
    final before = now;
    now = max(now + minuteMs, midnight - drafts.between(1, 180) * minuteMs);
    _hideOrShow();
    now = midnight + drafts.between(1, 12) * hourMs + 30000;
    _hideOrShow();
    final due = _nextOf(plan.head.id, days: 10);
    if (due == null) return;
    // Половин минута встрани: „сега“ не съвпада с час на друг прием.
    now = due.plannedAt.ms + minuteMs + 30000;
    _closeOpen();
    _answer(before - dayMs);
    _put(due, const Waiting(), due.plannedAt.ms);
    _note('чака ${_text(due.plannedAt.ms)}');
    // При върнат часовник може да чака и по-ранен: `next` дава първия (W2).
    final waiting = [
      for (final one in _history)
        if (one.plan == plan.head.id &&
            (one.state is Waiting || one.state is Snoozed))
          one,
    ]..sort((a, b) => a.plannedAt!.ms.compareTo(b.plannedAt!.ms));
    final next = _schedule.next(
      records.set,
      plan.head.id,
      Moment(now),
      _needed(now),
    );
    _expect(
      next.intakes.firstOrNull?.key == waiting.first.key,
      () => 'next не дава първия чакащ ${waiting.first.key}, а ${_rows(next)}.',
    );
    for (final answer in [
      _forecast(now, now + 1),
      if (waiting.first.key == due.key) next,
    ]) {
      final same = answer.intakes
          .where((one) => one.key == due.key)
          .firstOrNull;
      _expect(
        same?.plannedAt == due.plannedAt &&
            same?.dose == due.dose &&
            same?.version == due.version,
        () => 'Чакащият ${due.key} се дава в ${_rows(answer)}.',
      );
    }
    _verify();
    report.seen('чакащ прием след нощ при скрит човек');
  }

  var _medicines = 0;

  /// Нов график от вида [kind]; опитва, докато някой бъде приет.
  bool _create(Kind kind) {
    for (var attempt = 0; attempt < 12; attempt++) {
      final entered = drafts.of(kind, _today);
      final used = {...drafts.used};
      final gone = oddity == Oddity.goneReference;
      final firstAt = kind == Kind.sinceLast
          ? Moment(now + drafts.between(1, 30) * hourMs - 30000)
          : null;
      final change = CreatePlans(
        phoneZone: _phoneZone,
        firstAt: firstAt,
        drafts: [
          for (final one in entered)
            PlanDraft(
              person: _person,
              subject: _subject(),
              zone: _phoneZone,
              mealNote: one.mealNote,
              phases: one.phases,
              repeats: one.repeats,
              constraints: [
                ...one.constraints,
                if (gone)
                  DistanceFromPlan(
                    other: const PlanId('missing-plan'),
                    minutes: 120,
                  ),
              ],
            ),
        ],
      );
      if (_apply(change, 'нов график „${kind.label}“')) {
        report.seen('вид: ${kind.label}');
        used.forEach(report.seen);
        if (gone) report.seen(oddity!.label);
        return true;
      }
    }
    _expect(false, () => 'Дванадесет отказа за „${kind.label}“.');
    return false;
  }

  PlanSubject _subject() {
    final number = ++_medicines;
    if (!_chance(10)) {
      return MedicineSubject(id: MedicineId('medicine-$number'));
    }
    final id = ActivityId('activity-$number');
    records.append([
      Activity(
        id: id,
        person: _person,
        kind: ActivityKind.exercise,
        name: 'Упражнение $number',
        recordedAt: Moment(now),
      ),
    ]);
    return ActivitySubject(id: id);
  }

  // Времето и отговорите

  void _advance() {
    final before = now;
    final isBusy = records.set.plans.any(
      (plan) => _rulesOf(effectiveVersion(plan, now)).any(
        (rule) => switch (rule) {
          ClockRule(:final slots) => slots.length > 20,
          FixedHoursRule(:final interval) => interval.hours < 3,
          _ => false,
        },
      ),
    );
    now += switch (random.nextInt(10)) {
      0 || 1 => drafts.between(1, 50) * minuteMs,
      2 || 3 || 4 => drafts.between(60, 1000) * minuteMs,
      9 when !isBusy => drafts.between(10, 40) * dayMs + 7 * minuteMs,
      _ => drafts.between(1, isBusy ? 2 : 6) * dayMs + 43 * minuteMs,
    };
    _closeOpen();
    _answer(before - dayMs);
  }

  /// Чакащите и отложените, чието време изтече, получават отговор.
  void _closeOpen() {
    final open = [
      for (final one in _answers.values)
        if (one.state is Waiting || one.state is Snoozed) one,
    ];
    if (open.isEmpty) return;
    final due = {
      for (final one in _forecast(now, now + dayMs).intakes) one.key: one,
    };
    for (final one in open) {
      final found = due[one.key];
      if (found == null) {
        _expect(
          _isClockMoved || !_hasPlan(one.plan),
          () => 'Чакащ прием ${one.key} не се дава.',
        );
        _answers.remove(one.key);
        continue;
      }
      if (found.plannedAt.ms > now) {
        // Минал е на по-късен час и още не е звънял (BR6.3, BR5.7).
        _answers.remove(one.key);
      } else if (now >= found.plannedAt.ms + hourMs) {
        _close(found);
      }
    }
  }

  /// Има прием, който чака или е отложен, както го вижда пакетът.
  bool _isOpen(PlanId plan) => _history.any(
    (one) => one.plan == plan && (one.state is Waiting || one.state is Snoozed),
  );

  bool _hasPlan(PlanId plan) =>
      records.set.plans.any((one) => one.head.id == plan);

  /// Отговаря на всичко, което е звъняло от [from] досега, по ред: в поредица
  /// следващият идва едва след отговора.
  void _answer(int from) {
    for (var round = 0; round < 3000; round++) {
      final rung = [
        for (final one in _forecast(from, now).intakes)
          if (one.plannedAt.ms < now && !_answers.containsKey(one.key)) one,
      ];
      if (rung.isEmpty) return;
      final chained = <Object>{};
      for (final one in rung) {
        final version = _versionOf(one);
        final chain =
            version?.sequence?.id.value ??
            (_isSinceLast(version) ? one.key.plan.value : null);
        if (chain != null && !chained.add(chain)) continue;
        if (now < one.plannedAt.ms + hourMs && _chance(45)) {
          _put(one, _chance(70) ? const Waiting() : const Snoozed(), now);
        } else {
          _close(one);
        }
      }
    }
    throw StateError('Отговорените приеми се дават отново и отново.');
  }

  PlanVersion? _versionOf(DueIntake due) => records.set.plans
      .expand((one) => one.versions)
      .where((one) => one.id == due.version)
      .firstOrNull;

  bool _isSinceLast(PlanVersion? version) =>
      version != null && _rulesOf(version).any((one) => one is SinceLastRule);

  void _close(DueIntake due) {
    final planned = due.plannedAt.ms;
    // Преди „сега“, за да не съвпадне отговорът с началото на нова версия.
    int later(int minutes) =>
        min(now - 1000, planned + drafts.between(0, minutes) * minuteMs + 1000);
    final limit = min(now, planned + hourMs);
    switch (random.nextInt(10)) {
      case < 6:
        final taken = later(55);
        _put(due, Taken(takenAt: Moment(taken)), taken);
      case < 8:
        _put(due, const Skipped(), later(55));
      case 8 when now - planned > dayMs:
        // Телефонът е бил изключен: записано е чак сега (BR5.4).
        _put(due, const NoAnswer(late: true), now);
      default:
        _put(due, const NoAnswer(), limit);
    }
  }

  void _put(DueIntake due, LastIntakeState state, int recorded) {
    _answers[due.key] = LastIntake(
      plan: due.key.plan,
      key: due.key,
      version: due.version,
      plannedAt: due.plannedAt,
      state: state,
      recordedAt: Moment(recorded),
    );
  }

  /// Връща часовника с [days] дни.
  void _moveBack(int days) {
    now -= days * dayMs + drafts.between(0, 600) * minuteMs;
    _isClockMoved = true;
    _note('часовникът е върнат');
  }

  // Действията

  Plan? get _anyPlan =>
      records.set.plans.isEmpty ? null : drafts.pick(records.set.plans);

  /// Лекарствата в сегашната поредица на плана, по ред. След излизане
  /// останалите са в нова поредица, а старата се вижда само в историята.
  List<Plan>? _sequenceOf(Plan plan) {
    final id = effectiveVersion(plan, now).sequence?.id;
    if (id == null) return null;
    int placeOf(Plan one) => effectiveVersion(one, now).sequence!.position;
    return [
      for (final one in records.set.plans)
        if (effectiveVersion(one, now).sequence?.id == id) one,
    ]..sort((a, b) => placeOf(a).compareTo(placeOf(b)));
  }

  void _act() {
    final plan = _anyPlan;
    if (plan == null) return;
    if (_chance(12)) _tryBroken();
    if (_chance(10)) {
      phone = drafts.pick(_phones);
      _note('телефонът е в $phone');
    }
    final version = effectiveVersion(plan, now);
    if (version.status == PlanStatus.stopped && _chance(50)) return;
    if (_isSinceLast(version) && _chance(40)) return _pauseOrResume(plan);
    final sequence = _sequenceOf(plan);
    switch (random.nextInt(20)) {
      case < 8:
        sequence == null ? _edit(plan) : _editSequence(sequence);
      case < 10:
        _checkDoseOnly(plan);
      case < 13:
        _pauseOrResume(plan);
      case 13:
        _pauseAndResume(plan);
      case 14:
        _hideOrShow();
      case 15:
        _hours();
      case 16 when version.status != PlanStatus.stopped:
        _apply(StopPlan(plan: plan.head.id, phoneZone: _phoneZone), '„Спри“');
      case 17 when sequence != null:
        _leave(sequence, drafts.pick(sequence));
      case 18:
        _takeEarly(plan);
      default:
        // Само времето тече.
        break;
    }
  }

  void _tryBroken() {
    final (what, entered) = drafts.broken(_today);
    final change = CreatePlans(
      phoneZone: _phoneZone,
      drafts: [
        for (final one in entered)
          PlanDraft(
            person: _person,
            subject: const MedicineSubject(id: MedicineId('medicine-broken')),
            zone: _phoneZone,
            phases: one.phases,
            repeats: one.repeats,
          ),
      ],
    );
    final isAccepted = _apply(change, 'сгрешено: $what');
    _expect(!isAccepted, () => 'Сгрешеното „$what“ е записано.');
    report.seen('сгрешено въвеждане');
  }

  StartFrom _from() => switch (random.nextInt(4)) {
    0 || 1 => const FromToday(),
    2 => const FromTomorrow(),
    _ => FromDate(date: _today.addDays(drafts.between(1, 12))),
  };

  bool _edit(Plan plan, {StartFrom? from, Edit? only}) {
    final current = draftOfVersion(
      plan,
      effectiveVersion(plan, now),
      _phoneZone,
    );
    final (edit, entered) = only == null
        ? drafts.edited(current, _today)
        : (only, drafts.change(only, current, _today));
    // Екранът дава плана, човека и зоната, а не генераторът.
    final draft = PlanDraft(
      plan: plan.head.id,
      person: _person,
      zone: _phoneZone,
      mealNote: entered.mealNote,
      phases: entered.phases,
      repeats: entered.repeats,
      constraints: entered.constraints,
      chosen: entered.chosen,
    );
    if (draft == current) return false;
    final isSinceLast = entered.phases.whereType<DraftIntakes>().any(
      (one) => one.rule is DraftSinceLast,
    );
    final start = from ?? _from();
    final isAccepted = _apply(
      EditPlan(
        plan: plan.head.id,
        draft: draft,
        from: start,
        firstAt: isSinceLast && (edit == Edit.kind || _chance(50))
            ? Moment(now + drafts.between(24, 400) * hourMs - 30000)
            : null,
        phoneZone: _phoneZone,
      ),
      'смяна „${edit.label}“ ${switch (start) {
        FromToday() => 'от днес',
        FromTomorrow() => 'от утре',
        FromDate(:final date) => 'от $date',
      }}',
    );
    if (isAccepted) report.seen('смяна: ${edit.label}');
    return isAccepted;
  }

  /// Нова доза и ново изчакване за цялата поредица, понякога и ново лекарство.
  void _editSequence(List<Plan> members) {
    final isStopped = members.any(
      (one) => effectiveVersion(one, now).status == PlanStatus.stopped,
    );
    if (isStopped) return;
    final isNew = _chance(25);
    final change = EditSequence(
      plan: members.first.head.id,
      from: _from(),
      phoneZone: _phoneZone,
      drafts: [
        for (final one in members)
          drafts.change(
            Edit.dose,
            draftOfVersion(one, effectiveVersion(one, now), _phoneZone),
            _today,
          ),
        if (isNew)
          PlanDraft(
            person: _person,
            subject: _subject(),
            zone: _phoneZone,
            phases: [
              DraftIntakes(
                end: const DraftNoEnd(),
                rule: DraftAfterPrevious(waitMinutes: drafts.between(1, 60)),
              ),
            ],
          ),
      ],
    );
    if (_apply(change, isNew ? 'ново лекарство в поредицата' : 'нови дози')) {
      report.seen(isNew ? 'поредица: ново лекарство' : 'поредица: нови дози');
    }
  }

  bool _leave(List<Plan> sequence, Plan leaving, {bool isForGood = false}) {
    final entered = isForGood || _chance(40)
        ? null
        : drafts
              .of(drafts.pick([Kind.everyDay, Kind.fixedHours]), _today)
              .single;
    final isAccepted = _apply(
      LeaveSequence(
        plan: leaving.head.id,
        draft: entered == null
            ? null
            : PlanDraft(
                plan: leaving.head.id,
                person: _person,
                zone: _phoneZone,
                phases: entered.phases,
                repeats: entered.repeats,
              ),
        from: const FromTomorrow(),
        phoneZone: _phoneZone,
      ),
      'лекарство ${sequence.indexOf(leaving) + 1} излиза от поредицата',
    );
    if (isAccepted) report.seen('поредица: излизане');
    return isAccepted;
  }

  void _pauseOrResume(Plan plan) {
    final id = plan.head.id;
    final status = effectiveVersion(plan, now).status;
    // Спрян план няма какво да паузира; екранът не го предлага.
    if (status == PlanStatus.stopped) return;
    if (status != PlanStatus.paused) {
      if (_apply(PausePlan(plan: id, phoneZone: _phoneZone), '„Пауза“')) {
        report.seen('„Пауза“');
      }
      return;
    }
    if (!_apply(ResumePlan(plan: id, phoneZone: _phoneZone), '„Продължи“')) {
      return;
    }
    report.seen('„Продължи“');
    _checkNeedsFirstTime(id);
  }

  /// Без въведен час „според последния прием“ чака (BR5.6).
  void _checkNeedsFirstTime(PlanId id) {
    final plan = records.set.plans.firstWhere((one) => one.head.id == id);
    final version = effectiveVersion(plan, now);
    if (!_isSinceLast(version) ||
        isHiddenAt(records.set, _person, now) ||
        version.status != PlanStatus.active ||
        hasUpcoming(plan, now) ||
        _isOpen(id) ||
        (version.timetable!.phases.single as IntakePhase).end is! NoEnd) {
      return;
    }
    final answer = _forecast(now, now + _month);
    final reasons = [
      for (final one in answer.notComputed)
        if (one.plan == id) one.reason,
    ];
    if (answer.intakes.any((one) => one.key.plan == id) ||
        !reasons.contains(NotComputedReason.needsFirstTime)) {
      _fail(
        Check.counting,
        'след „Продължи“ без час няма needsFirstTime, а $reasons',
      );
    }
    report.seen('„Продължи“ без първи час');
    if (_chance(70)) {
      final firstAt = Moment(now + drafts.between(1, 40) * hourMs - 30000);
      _apply(
        SetFirstTime(plan: id, firstAt: firstAt, phoneZone: _phoneZone),
        'първи час',
      );
    }
  }

  void _hideOrShow() {
    final isHidden = records.set.stops.any((one) => one.resumedFrom == null);
    if (isHidden) {
      _apply(ShowPerson(person: _person, phoneZone: _phoneZone), '„Върни“');
    } else {
      _apply(HidePerson(person: _person, phoneZone: _phoneZone), 'скриване');
      report.seen('скриване');
    }
  }

  void _hours() {
    LocalTime time(int first, int last) =>
        LocalTime(drafts.between(first, last), random.nextInt(12) * 5);
    FourHours four() => FourHours(
      morning: time(5, 10),
      noon: time(11, 14),
      evening: time(17, 20),
      bedtime: _chance(35) ? time(0, 3) : time(21, 23),
    );
    final hours = HoursSet(
      workday: four(),
      restDay: four(),
      restDays: {Weekday.saturday, Weekday.sunday},
    );
    if (_apply(
      ChangeHours(person: _person, hours: hours, phoneZone: _phoneZone),
      'нови часове за частите от деня',
    )) {
      report.seen('нови часове за частите от деня');
    }
  }

  /// Днешен прием, взет преди часа си.
  void _takeEarly(Plan plan) {
    final due = _nextOf(plan.head.id);
    if (due == null) return;
    _put(due, Taken(takenAt: Moment(now)), now);
    _note('взет преди часа си ${_text(due.plannedAt.ms)}');
    report.seen('взет преди часа си');
  }

  /// Най-близкият незвънял прием на плана през следващото денонощие.
  DueIntake? _nextOf(PlanId plan, {int days = 1}) =>
      _forecast(now, now + days * dayMs).intakes
          .where(
            (one) =>
                one.key.plan == plan &&
                one.plannedAt.ms > now &&
                !_answers.containsKey(one.key),
          )
          .firstOrNull;

  // Доза и пауза не местят броенето (BR3.4, BR4.4)

  bool _isPlain(Plan plan) {
    final version = effectiveVersion(plan, now);
    return version.effectiveFrom.ms <= now &&
        version.status == PlanStatus.active &&
        !hasUpcoming(plan, now) &&
        version.sequence == null &&
        _rulesOf(version).every(_isByTime);
  }

  /// Последният ден е минал и напред няма нищо. Гледа обхождането, а не
  /// отговора на пакета: загубени приеми не са приключил план.
  bool _isFinished(Plan plan) {
    final walk = walkPlan(
      plan,
      set: records.set,
      history: _history,
      zones: zones,
      lastDate: _dateAfter(now + 400 * dayMs),
    );
    final last = walk.planned.lastOrNull;
    final version = effectiveVersion(plan, now);
    final timetable = version.timetable;
    if (last == null || timetable == null) return true;
    if (last.at > now) return false;
    final lastDay = switch (timetable.phases) {
      [IntakePhase(end: DaysEnd(:final lastDate?))] => lastDate,
      [IntakePhase(end: DateEnd(:final lastDate))] => lastDate,
      _ => last.date,
    };
    return zones.clockOf(version.zone).dateAt(now).isAfter(lastDay);
  }

  /// По часовник или през няколко часа.
  static bool _isByTime(TimeRule rule) => switch (rule) {
    ClockRule() || FixedHoursRule() || ElapsedHoursRule() => true,
    _ => false,
  };

  /// Ключовете и моментите от [from] за месец, без чакащите.
  List<(DueKey, int)> _momentsOf(PlanId plan, int from) => [
    for (final one in _forecast(from, from + _month).intakes)
      if (one.key.plan == plan && !_answers.containsKey(one.key))
        (one.key, one.plannedAt.ms),
  ];

  void _expectSame(
    String what,
    List<(DueKey, int)> before,
    List<(DueKey, int)> after,
  ) {
    report.seen(what);
    if ('$before' == '$after') return;
    String text(Iterable<(DueKey, int)> some) =>
        some.take(4).map((one) => '${one.$1} ${_text(one.$2)}').join(', ');
    _fail(
      Check.counting,
      '$what мести приеми.\n'
      '    от ${before.length} приема стават ${after.length}\n'
      '    липсват: ${text(before.where((one) => !after.contains(one)))}\n'
      '    в повече: ${text(after.where((one) => !before.contains(one)))}',
    );
  }

  void _checkDoseOnly(Plan plan) {
    // В приключил план и смяна само на доза започва наново (BR6.2).
    if (!_isPlain(plan) || _isFinished(plan)) return;
    final before = _momentsOf(plan.head.id, now);
    if (_edit(plan, only: Edit.dose)) {
      _expectSame('смяна само на доза', before, _momentsOf(plan.head.id, now));
    }
  }

  void _pauseAndResume(Plan plan) {
    if (!_isPlain(plan)) return;
    final id = plan.head.id;
    final end = now + drafts.between(1, 4000) * minuteMs;
    final before = _momentsOf(id, end);
    if (!_apply(PausePlan(plan: id, phoneZone: _phoneZone), '„Пауза“')) return;
    now = end;
    if (!_apply(ResumePlan(plan: id, phoneZone: _phoneZone), '„Продължи“')) {
      return;
    }
    _expectSame('пауза', before, _momentsOf(id, now));
  }

  // Странното

  void _doOdd(Oddity oddity) {
    final plan = _anyPlan;
    if (plan == null) return;
    final id = plan.head.id;
    final isDone = switch (oddity) {
      Oddity.takenLater => _oddTaken(now + 3 * hourMs),
      Oddity.takenBeforeStart => _oddTaken(now - 400 * dayMs),
      Oddity.plannedLater => _oddSkipped(id, days: 10),
      Oddity.foreignCountFrom => _oddCountFrom(),
      Oddity.missingPlan => _oddMissing(plan),
      Oddity.bigOrdinal => _oddOrdinal(plan),
      Oddity.closedInPause => _oddClosedAfter(
        plan,
        PausePlan(plan: id, phoneZone: _phoneZone),
      ),
      Oddity.closedAfterStop => _oddClosedAfter(
        plan,
        StopPlan(plan: id, phoneZone: _phoneZone),
      ),
      Oddity.otherIntake => _oddOther(),
      Oddity.twoUpcoming => _oddTwoUpcoming(plan),
      Oddity.resumedBeforeStopped => _oddResumed(),
      Oddity.clockBack => _oddClockBack(),
      Oddity.endBeforeStart => _oddEnd(plan),
      Oddity.firstOfSequenceGone => _oddFirstGone(plan),
      // Направени са още при създаването.
      Oddity.beforeFirstHours || Oddity.goneReference => false,
    };
    if (isDone) {
      _note('странно: ${oddity.label}');
      report.seen(oddity.label);
    }
  }

  LastIntake? get _lastClosed =>
      _answers.values.where((one) => one.state is Taken).lastOrNull;

  bool _oddTaken(int moment) {
    final one = _lastClosed;
    if (one == null) return false;
    _answers[one.key!] = LastIntake(
      plan: one.plan,
      key: one.key,
      version: one.version,
      plannedAt: one.plannedAt,
      state: Taken(takenAt: Moment(moment)),
      recordedAt: Moment(now),
    );
    return true;
  }

  bool _oddSkipped(PlanId plan, {required int days}) {
    final due = _nextOf(plan, days: days);
    if (due == null) return false;
    _put(due, const Skipped(), now);
    return true;
  }

  bool _oddCountFrom() {
    if (_answers.isEmpty) return false;
    for (final MapEntry(:key, value: one) in _answers.entries.toList()) {
      if (_isSinceLast(
        records.set.plans
            .expand((plan) => plan.versions)
            .where((version) => version.id == one.version)
            .firstOrNull,
      )) {
        continue;
      }
      _answers[key] = LastIntake(
        plan: one.plan,
        key: key,
        version: one.version,
        plannedAt: one.plannedAt,
        state: one.state,
        recordedAt: one.recordedAt,
        countFrom: Moment(now - 5 * minuteMs),
      );
    }
    return true;
  }

  void _putUnknown(PlanId plan, DueKey key) => _answers[key] = LastIntake(
    plan: plan,
    key: key,
    version: const PlanVersionId('missing-version'),
    plannedAt: Moment(now - hourMs),
    state: Taken(takenAt: Moment(now - hourMs)),
    recordedAt: Moment(now),
  );

  bool _oddMissing(Plan plan) {
    const gone = PlanId('missing-plan');
    const slot = SlotId('missing-slot');
    for (final id in [gone, plan.head.id]) {
      _putUnknown(id, DatedKey(plan: id, date: _today, slot: slot));
    }
    return true;
  }

  bool _oddOrdinal(Plan plan) {
    final id = plan.head.id;
    _putUnknown(id, NumberedKey(plan: id, ordinal: 5000));
    return true;
  }

  bool _oddClosedAfter(Plan plan, PlanChange change) {
    final due = _nextOf(plan.head.id, days: 10);
    if (due == null || !_apply(change, 'преди отговор')) return false;
    now += minuteMs;
    _put(due, const Skipped(), now);
    return true;
  }

  bool _oddOther() {
    for (final plan in records.set.plans) {
      _others.add(
        LastIntake(
          plan: plan.head.id,
          state: Taken(takenAt: Moment(now - 90 * minuteMs)),
          recordedAt: Moment(now),
        ),
      );
    }
    return true;
  }

  /// Датата скача напред, записва се промяна и датата се връща.
  bool _oddTwoUpcoming(Plan plan) {
    if (_sequenceOf(plan) != null) return false;
    final start = now;
    final first = FromDate(date: _today.addDays(5));
    if (!_edit(plan, only: Edit.meal, from: first)) return false;
    now += 7 * dayMs;
    final second = FromDate(date: _today.addDays(4));
    Plan again() =>
        records.set.plans.firstWhere((one) => one.head.id == plan.head.id);
    final isDone = _edit(again(), only: Edit.meal, from: second);
    now = start + 5 * minuteMs;
    _isClockMoved = true;
    final live = liveVersions(again());
    return isDone && live.where((one) => one.effectiveFrom.ms > now).length > 1;
  }

  bool _oddResumed() {
    if (records.set.stops.any((one) => one.resumedFrom == null)) return false;
    _apply(HidePerson(person: _person, phoneZone: _phoneZone), 'скриване');
    _moveBack(1);
    return _apply(
      ShowPerson(person: _person, phoneZone: _phoneZone),
      '„Върни“',
    );
  }

  bool _oddClockBack() {
    _moveBack(drafts.between(1, 8));
    return true;
  }

  /// Записано направо: `change` не дава такава версия.
  bool _oddEnd(Plan plan) {
    final version = effectiveVersion(plan, now);
    final timetable = version.timetable;
    if (timetable == null ||
        timetable.phases.length != 1 ||
        version.sequence != null ||
        hasUpcoming(plan, now)) {
      return false;
    }
    final phase = timetable.phases.single as IntakePhase;
    records.append([
      PlanVersion(
        id: PlanVersionId(ids.newId()),
        plan: version.plan,
        changeNumber: version.changeNumber + 1,
        effectiveFrom: Moment(now),
        zone: version.zone,
        status: PlanStatus.active,
        timetable: Timetable(
          startDate: _today.addDays(2),
          phases: [
            IntakePhase(
              end: DateEnd(lastDate: _today.addDays(-1)),
              rule: phase.rule,
            ),
          ],
        ),
        recordedAt: Moment(now),
      ),
    ]);
    return true;
  }

  bool _oddFirstGone(Plan plan) {
    final sequence = _sequenceOf(plan);
    if (sequence == null || sequence.length < 3) {
      // Извън поредица: планът се изтрива, а приемите му остават.
      records.delete(plan.head.id);
      report.seen('изтрито лекарство');
      return false;
    }
    if (!_leave(sequence, sequence.first, isForGood: true)) return false;
    records.delete(sequence.first.head.id);
    return true;
  }

  // Проверките след всяка стъпка

  void _verify() {
    final (from, to) = (now, now + _month);
    final answer = _forecast(from, to);
    _expect(
      answer == _forecast(from, to),
      () => 'Същите данни дават друг отговор.',
    );
    final shuffled = [..._history, ..._history]..shuffle(random);
    final withAll = _schedule.intakes(
      records.set,
      Moment(from),
      Moment(to),
      LastIntakes(intakes: shuffled),
    );
    _expect(
      answer == withAll,
      () =>
          'Всички приеми, подадени два пъти и разбъркани, сменят отговора: '
          '${_difference(answer, withAll)}.',
    );
    if (_history.isNotEmpty) report.seen('цялата история, два пъти');
    _verifyPlanOrder(answer, from, to);
    _verifyMissingZone(answer, from, to);

    final keys = {for (final one in answer.intakes) one.key};
    _expect(
      keys.length == answer.intakes.length,
      () => 'Два приема с един ключ.',
    );
    _expect(
      _isRising([for (final one in answer.intakes) one.plannedAt.ms]),
      () => 'Приемите не са подредени по момент.',
    );
    for (final plan in records.set.plans) {
      final own = [
        for (final one in answer.intakes)
          if (one.key.plan == plan.head.id) one,
      ];
      _verifySilence(plan, own);
      _verifyNext(plan, own);
    }
    _compare(answer, from, to);
  }

  static bool _isRising(List<int> moments) => moments.indexed.every(
    (one) => one.$1 == 0 || moments[one.$1 - 1] <= one.$2,
  );

  String _difference(IntakeForecast a, IntakeForecast b) {
    final (first, second) = ({..._rows(a)}, {..._rows(b)});
    return 'само в първия ${first.difference(second).take(4).join(', ')}; '
        'само във втория ${second.difference(first).take(4).join(', ')}';
  }

  Iterable<String> _rows(IntakeForecast answer) sync* {
    for (final one in answer.intakes) {
      yield '${one.key} ${_text(one.plannedAt.ms)} '
          '${one.version.value} ${_doseText(one.dose)} '
          'следващ ${one.nextIntakeAt?.ms} от ${one.startedBy}';
    }
    for (final one in answer.expired) {
      yield 'изтекъл ${one.key} ${_text(one.plannedAt.ms)}';
    }
    for (final one in answer.notComputed) {
      yield '${one.plan.value} ${one.reason.name}';
    }
  }

  /// На пауза и при скрит човек нов прием няма.
  void _verifySilence(Plan plan, List<DueIntake> own) {
    final live = liveVersions(plan);
    for (final one in own) {
      if (_answers[one.key] != null) continue;
      final version = live.lastWhere(
        (version) => version.effectiveFrom.ms <= one.plannedAt.ms,
        orElse: () => live.first,
      );
      _expect(
        version.status != PlanStatus.paused &&
            !isHiddenAt(records.set, _person, one.plannedAt.ms),
        () => 'Нов прием ${one.key} в пауза, ${_text(one.plannedAt.ms)}.',
      );
    }
    if (live.any((one) => one.status == PlanStatus.paused)) {
      report.seen('план с пауза');
    }
  }

  /// `next` дава първия от приемите за периода (W2).
  void _verifyNext(Plan plan, List<DueIntake> own) {
    final answer = _schedule.next(
      records.set,
      plan.head.id,
      Moment(now),
      _needed(now),
    );
    if (_isClockMoved || own.any((one) => _answers[one.key] != null)) return;
    final first = own.firstOrNull;
    if (first == null) return;
    _expect(
      answer.intakes.firstOrNull == first,
      () => 'next не дава първия прием ${first.key}, а ${_rows(answer)}.',
    );
    report.seen('следващ прием');
  }

  // Сравнението с обхождането

  void _compare(IntakeForecast answer, int from, int to) {
    final sequences = sequencesOf(records.set);
    for (final plans in sequences) {
      final walk = walkSequence(
        plans,
        set: records.set,
        history: _history,
        zones: zones,
        lastDate: _dateAfter(to),
      );
      if (_isClockMoved) {
        report.skip('не е сравнено: поредица при преместен часовник');
      } else if (_isSure(walk)) {
        _expectWalked(plans, walk, answer, from, to);
        _countCompared(plans.first, plans, from, to);
      }
    }
    final inSequence = {
      for (final plans in sequences)
        for (final one in plans) one.head.id,
    };
    for (final plan in records.set.plans) {
      if (inSequence.contains(plan.head.id)) continue;
      if (_walked(plan, to) case final walk?) {
        _expectWalked([plan], walk, answer, from, to);
        _countCompared(plan, [plan], from, to);
      }
    }
  }

  LocalDate _dateAfter(int moment) => dateOfWall(moment).addDays(2);

  Walk? _walked(Plan plan, int to) {
    final isByClock = plan.versions
        .expand(_rulesOf)
        .every((rule) => rule is ClockRule);
    if (_isClockMoved && !isByClock) {
      report.skip('не е сравнено: интервал при преместен часовник');
      return null;
    }
    final walk = walkPlan(
      plan,
      set: records.set,
      history: _history,
      zones: zones,
      lastDate: _dateAfter(to),
    );
    return _isSure(walk) ? walk : null;
  }

  bool _isSure(Walk walk) {
    for (final doubt in walk.doubts) {
      report.skip('не е сравнено: $doubt');
    }
    return walk.doubts.isEmpty;
  }

  void _expectWalked(
    List<Plan> plans,
    Walk walk,
    IntakeForecast answer,
    int from,
    int to,
  ) {
    final own = {for (final one in plans) one.head.id};
    String row(DueKey key, int moment, Dose? dose, PlanVersionId version) =>
        '$key ${_text(moment)} ${_doseText(dose)} ${version.value}';
    // При върнат часовник записът още не се подава (_passed).
    final given = {for (final one in _history) ?one.key};
    bool isInside(int moment, DueKey key) =>
        moment >= from && moment < to || given.contains(key);
    final expected = {
      for (final one in walk.given)
        if (isInside(one.at, one.key))
          // След полунощ старото и новото се делят по предишния ден, а
          // правилата не казват коя версия носи приемът: сравнява се без нея.
          one.isAfterMidnight
              ? row(one.key, one.at, one.dose, const PlanVersionId('-'))
              : row(one.key, one.at, one.dose, one.version),
    };
    final lateKeys = {
      for (final one in walk.given)
        if (one.isAfterMidnight) one.key,
    };
    final found = {
      for (final one in answer.intakes)
        if (own.contains(one.key.plan))
          row(
            one.key,
            one.plannedAt.ms,
            one.dose,
            lateKeys.contains(one.key) ? const PlanVersionId('-') : one.version,
          ),
    };
    final missing = expected.difference(found);
    final extra = found.difference(expected);
    if (missing.isEmpty && extra.isEmpty) return;
    _fail(
      Check.walk,
      'пакетът и обхождането се разминават от ${_text(from)}.\n'
      '    няма ги в пакета (${missing.length}): '
      '${missing.take(4).join('; ')}\n'
      '    само в пакета (${extra.length}): ${extra.take(4).join('; ')}',
    );
  }

  static String _doseText(Dose? dose) => switch (dose) {
    null => 'без доза',
    DoseAtIntake() => 'при приема',
    AmountDose(:final amount, :final measure) =>
      '${amount.numerator}/${amount.denominator} ${measure.kind.name}',
  };

  void _countCompared(Plan plan, List<Plan> all, int from, int to) {
    void seen(String what) => report.seen('сравнено: $what');
    final live = liveVersions(plan);
    final timetable = effectiveVersion(plan, now).timetable;
    final phases = timetable?.phases ?? const <Phase>[];
    bool endsByCount(Phase phase) =>
        phase is IntakePhase && phase.end is CountEnd;
    if (live.length > 1) seen('няколко версии');
    if (live.where((one) => one.effectiveFrom.ms > now).length > 1) {
      seen('две предстоящи версии');
    }
    if (live.any((one) => one.status == PlanStatus.paused)) seen('пауза');
    final clock = zones.clockOf(live.last.zone);
    if (clock.offsetAt(from) != clock.offsetAt(to)) seen('смяна на часа');
    if (all.length > 1) {
      seen('поредица');
      if (liveVersions(all[1]).last.timetable!.phases.any(endsByCount)) {
        seen('поредица с край по брой на второто лекарство');
      }
      return;
    }
    if (timetable == null) return;
    if (timetable.repeats) {
      seen(phases.any(endsByCount) ? 'цикъл с край по брой' : 'цикъл');
      if (phases.any((one) => one is IntakePhase && _lengthOf(one) == 21) &&
          phases.any((one) => one is RestPhase && _lengthOf(one) == 7)) {
        seen('цикъл 21/7');
      }
    } else if (phases.length == 1 && phases.any(endsByCount)) {
      seen('край по брой');
    }
    if (_rulesOf(effectiveVersion(plan, now)).any(
      (rule) =>
          rule is ClockRule && rule.slots.any((slot) => slot.dose is DoseByDay),
    )) {
      seen('редуване на доза');
    }
    if (_rulesOf(effectiveVersion(plan, now))
        .any((rule) => rule is FixedHoursRule || rule is ElapsedHoursRule)) {
      seen('през няколко часа');
    }
  }

  static int? _lengthOf(Phase phase) => switch (phase) {
    IntakePhase(end: DaysEnd(:final days)) => days,
    RestPhase(end: DaysEnd(:final days)) => days,
    _ => null,
  };

  // Веднъж в края на редицата

  /// 30 дни наведнъж са сбор от отговорите ден по ден (NFR14.7).
  void _verifyDays() {
    final clock = zones.clockOf(_phoneZone);
    final cuts = [
      now,
      for (var i = 1; i <= 30; i++)
        clock.momentOf(_today.addDays(i), const LocalTime(0, 0)),
    ];
    final whole = _forecast(cuts.first, cuts.last).intakes;
    final byDay = [
      for (var i = 0; i < 30; i++) ..._forecast(cuts[i], cuts[i + 1]).intakes,
    ];
    for (final plan in records.set.plans) {
      final id = plan.head.id;
      final isOutside =
          plan.versions.any((one) => one.sequence != null) ||
          !plan.versions.expand(_rulesOf).every(_isByTime) ||
          _isOpen(id);
      if (isOutside) continue;
      List<DueIntake> own(List<DueIntake> all) => [
        for (final one in all)
          if (one.key.plan == id) one,
      ];
      final (once, summed) = (own(whole), own(byDay));
      report.seen('30 дни като сбор');
      final isSame =
          once.length == summed.length &&
          once.indexed.every((one) => one.$2 == summed[one.$1]);
      if (!isSame) {
        final odd = once.indexed
            .where((one) => summed.elementAtOrNull(one.$1) != one.$2)
            .firstOrNull;
        _fail(
          Check.counting,
          'наведнъж са ${once.length} приема, ден по ден са '
          '${summed.length}; първият различен е ${odd?.$2.key}.',
        );
      }
    }
  }

  /// Последният прием при край по брой, и когато е далеч напред.
  void _verifyEnds() {
    for (final plan in records.set.plans) {
      final timetable = liveVersions(plan).last.timetable;
      if (timetable == null ||
          timetable.repeats ||
          timetable.phases.length != 1 ||
          liveVersions(plan).last.sequence != null) {
        continue;
      }
      final phase = timetable.phases.single;
      if (phase is! IntakePhase || phase.end is! CountEnd) continue;
      final to = now + 400 * dayMs;
      final walk = _walked(plan, to);
      final last = walk?.given.lastOrNull;
      // Чакащ прием се дава и след края (BR1.2): тук само би пречил.
      if (walk == null || last == null || _isOpen(plan.head.id)) continue;
      final from = max(now, last.at - dayMs);
      _expectWalked([plan], walk, _forecast(from, to), from, to);
      final after = _schedule.next(
        records.set,
        plan.head.id,
        Moment(last.at + 30000),
        _needed(last.at + 30000),
      );
      if (after.intakes.firstOrNull case final further?) {
        // Курс с редки дни продължава и след 400 дни.
        final more = _walked(
          plan,
          further.plannedAt.ms,
        )!.given.where((one) => one.at > last.at).firstOrNull;
        _expect(
          more?.key == further.key && further.plannedAt.ms >= to,
          () =>
              'След последния прием ${last.key} next дава още ${further.key} '
              '${_text(further.plannedAt.ms)}.',
        );
      } else {
        report.seen('сравнено: последен ден при край по брой');
      }
    }
  }
}

Iterable<TimeRule> _rulesOf(PlanVersion version) =>
    (version.timetable?.phases ?? const <Phase>[]).whereType<IntakePhase>().map(
      (one) => one.rule,
    );

/// [count] редици с начала от [first] нататък.
Report runLives(
  int first,
  int count, {
  required ScheduleMaker create,
  required KnownZones zones,
}) {
  final report = Report();
  for (var i = 0; i < count; i++) {
    Life(first + i, create: create, zones: zones, report: report).run();
    // Дефект, който спира всичко, не се търси още хиляда пъти.
    if (report.lost >= 20) break;
  }
  return report;
}
