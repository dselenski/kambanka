import 'dart:math';

import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/drafts.dart';
import '../../acceptance/schedule/support/zones.dart';
import 'life.dart';
import 'random_drafts.dart';
import 'records.dart';
import 'wall_clock.dart';

/// Обемът за измерване от `tech-stack-decisions.md`: 10 измислени души, 100
/// лекарства, 5 години история. Прави се винаги от едно и също начало.
///
/// Всичко минава през `change` и `intakes` на пакета, както в приложението.
final class Volume {
  Volume(this.create, this.zones) {
    _people.forEach(_build);
    set = _joined([for (final one in _people) one.records.set]);
    if (set.plans.any((one) => one.versions.length < 20)) {
      throw StateError('План в обема има под 20 версии.');
    }
    needed = neededIntakes(set, history, now.ms, zones);
    neededForChange = neededIntakes(
      set,
      history,
      now.ms,
      zones,
      isChange: true,
    );
    withBusyDay = _withBusyDay();
  }

  static final _start = at('10.10.2026 6:00');

  /// Годините са напред, защото таблиците на пробните зони започват от 2026.
  /// Периодът от 30 дни минава през есенната смяна на часа.
  static final Moment now = Moment(at('10.10.2031 6:00').ms + 30000);
  static final Moment until = Moment(now.ms + 30 * dayMs);

  final ScheduleMaker create;
  final KnownZones zones;
  final _drafts = RandomDrafts(Random(20311010));
  final _people = [for (var i = 0; i < 10; i++) _Person(i)];

  /// Всички приеми за 5 години.
  final history = <LastIntake>[];

  /// По един план от всеки вид, по името му.
  final samples = <String, PlanId>{};

  late final PlanSet set;

  /// Точно приемите, които иска К6: за период и за промяна.
  late final List<LastIntake> needed;
  late final List<LastIntake> neededForChange;

  /// Същото и един план със 100 часа на ден.
  late final PlanSet withBusyDay;

  static PlanSet _joined(List<PlanSet> sets) => PlanSet(
    plans: [for (final one in sets) ...one.plans],
    activities: const [],
    hours: [for (final one in sets) ...one.hours],
    stops: [for (final one in sets) ...one.stops],
  );

  void _build(_Person person) {
    final i = person.number;
    _apply(
      person,
      _start,
      NewPerson(person: person.id, phoneZone: person.zone),
    );
    // Всеки десети план е за същия човек; петте поредици са за първите пет.
    for (var n = 0; n < 5; n++) {
      _addPlan(
        person,
        'по часовник',
        n == 0 ? _partsOfDay() : _sevenTimes(),
        edits: n == 0 ? const [Edit.dose] : const [Edit.dose, Edit.times],
      );
    }
    for (var n = 0; n < (i < 5 ? 2 : 1); n++) {
      _addPlan(person, 'през 4 часа', _hours(4), edits: _moves);
    }
    _addPlan(
      person,
      'според последния прием',
      draft(sinceLast(24)),
      edits: const [Edit.dose],
    );
    if (i < 6) _addRare(person, i);
    if (i >= 6) {
      final isCounted = i.isEven;
      _addPlan(
        person,
        isCounted ? 'през 5 часа с край по брой' : 'през 5 часа',
        _hours(5),
        edits: _moves,
        // Курсът е започнал скоро, за да не е свършил.
        lastEnd: isCounted ? const DraftCount(count: 1000) : null,
      );
    }
    if (i < 5) _addSequence(person);
    _changeHours(person);
    if (i == 9) _hideAndShow(person);
    _addUpcoming(person);
    _remember(person);
  }

  static const _moves = [Edit.dose, Edit.times];

  // Графиците

  PlanDraft _sevenTimes() => draft(
    DraftClock(
      days: const DraftEveryDay(),
      slots: [for (final time in _drafts.times(7)) _drafts.slot(time)],
    ),
  );

  PlanDraft _partsOfDay() => draft(
    clock([
      'сутрин',
      'обед',
      'вечер',
      'преди лягане',
      '10:10',
      '15:10',
      '18:10',
    ]),
  );

  PlanDraft _hours(int hours) => draft(_drafts.everyHoursOf(hours));

  void _addRare(_Person person, int i) {
    final first = dateOfWall(_start.ms).addDays(1);
    final (name, entered, edits) = switch (i) {
      0 => (
        'през ден',
        draft(
          clock(['9:00'], days: DraftEveryNDays(every: 2, anchorDate: first)),
        ),
        _moves,
      ),
      1 => (
        'определени дни',
        draft(
          clock(['9:00'], days: onDays({Weekday.monday, Weekday.thursday})),
        ),
        const [Edit.dose, Edit.days, Edit.times],
      ),
      2 => ('21/7', cycle(21, 7, clock(['9:00'])), const [Edit.dose]),
      3 => (
        'всеки месец',
        draft(
          clock(['9:00'], days: DraftEveryNMonths(every: 1, anchorDate: first)),
        ),
        _moves,
      ),
      4 => (
        'редуване на доза',
        draft(
          DraftClock(
            days: const DraftEveryDay(),
            slots: [
              DraftSlot(
                at: slotTime('9:00'),
                dose: DraftDoseByDay(doses: [pills(1), pills(2), pills(3)]),
              ),
            ],
          ),
        ),
        // Смяна само на дозата би махнала редуването.
        const [Edit.times],
      ),
      _ => (
        'с край по дата',
        draft(clock(['9:00']), end: DraftDate(lastDate: day('1.06.2036'))),
        _moves,
      ),
    };
    _addPlan(person, name, entered, edits: edits);
  }

  /// План с 20 версии за 5 години: 16 смени и една пауза с „Продължи“, после
  /// последна смяна.
  void _addPlan(
    _Person person,
    String name,
    PlanDraft entered, {
    required List<Edit> edits,
    DraftEnd? lastEnd,
  }) {
    final isSinceLast =
        (entered.phases.first as DraftIntakes).rule is DraftSinceLast;
    final [id] = _create(person, _start, [entered], isSinceLast: isSinceLast);
    samples.putIfAbsent(name, () => id);
    for (var step = 1; step < 20; step++) {
      final moment = Moment(_start.ms + step * 90 * dayMs + 30000);
      final change = switch (step) {
        9 => PausePlan(plan: id, phoneZone: person.zone),
        10 => ResumePlan(
          plan: id,
          phoneZone: person.zone,
          firstAt: isSinceLast ? Moment(moment.ms + hourMs) : null,
        ),
        19 when lastEnd != null => _edit(
          person,
          id,
          moment,
          Edit.sameEnd,
          end: lastEnd,
        ),
        _ => _edit(person, id, moment, edits[step % edits.length]),
      };
      _apply(person, moment, change);
    }
  }

  List<PlanId> _create(
    _Person person,
    Moment moment,
    List<PlanDraft> entered, {
    bool isSinceLast = false,
  }) {
    final known = {for (final one in person.records.set.plans) one.head.id};
    _apply(
      person,
      moment,
      CreatePlans(
        phoneZone: person.zone,
        firstAt: isSinceLast ? Moment(moment.ms + hourMs) : null,
        drafts: [
          for (final one in entered)
            PlanDraft(
              person: person.id,
              subject: MedicineSubject(id: MedicineId(person.nextId())),
              zone: person.zone,
              phases: one.phases,
              repeats: one.repeats,
            ),
        ],
      ),
    );
    return [
      for (final one in person.records.set.plans)
        if (!known.contains(one.head.id)) one.head.id,
    ];
  }

  EditPlan _edit(
    _Person person,
    PlanId id,
    Moment moment,
    Edit edit, {
    StartFrom from = const FromTomorrow(),
    DraftEnd? end,
  }) {
    final plan = _planOf(person.records.set, id);
    final entered = _drafts.change(
      edit,
      draftOfVersion(plan, effectiveVersion(plan, moment.ms), person.zone),
      zones.clockOf(person.zone).dateAt(moment.ms),
    );
    return EditPlan(
      plan: id,
      draft: end == null
          ? entered
          : PlanDraft(
              plan: id,
              person: person.id,
              zone: person.zone,
              chosen: {Chosen.end},
              phases: [
                DraftIntakes(
                  end: end,
                  rule: (entered.phases.single as DraftIntakes).rule,
                ),
              ],
            ),
      from: from,
      phoneZone: person.zone,
    );
  }

  static Plan _planOf(PlanSet set, PlanId id) =>
      set.plans.firstWhere((one) => one.head.id == id);

  void _addSequence(_Person person) {
    final ids = _create(person, _start, [
      draft(clock(['9:00'])),
      draft(afterPrevious(10)),
      draft(afterPrevious(15)),
    ]);
    samples.putIfAbsent('поредица', () => ids.first);
    // Паузата е само за първото, а и другите трябва да имат 20 версии.
    for (var step = 1; step < 22; step++) {
      final moment = Moment(_start.ms + step * 80 * dayMs + 30000);
      _apply(person, moment, switch (step) {
        9 => PausePlan(plan: ids.first, phoneZone: person.zone),
        10 => ResumePlan(plan: ids.first, phoneZone: person.zone),
        _ => sequenceEdit(person.records.set, ids.first, moment),
      });
    }
  }

  /// Нови дози за цялата поредица на [id], от утре.
  EditSequence sequenceEdit(PlanSet set, PlanId id, Moment moment) {
    final place = effectiveVersion(_planOf(set, id), moment.ms).sequence!;
    final zone = effectiveVersion(_planOf(set, id), moment.ms).zone;
    return EditSequence(
      plan: id,
      from: const FromTomorrow(),
      phoneZone: zone,
      drafts: [
        for (final one in set.plans)
          if (effectiveVersion(one, moment.ms) case final version
              when version.sequence?.id == place.id)
            _drafts.change(
              Edit.dose,
              draftOfVersion(one, version, zone),
              zones.clockOf(zone).dateAt(moment.ms),
            ),
      ],
    );
  }

  /// Часовете за частите от деня са сменяни 5 пъти.
  void _changeHours(_Person person) {
    for (var step = 1; step <= 5; step++) {
      _apply(
        person,
        Moment(_start.ms + step * 300 * dayMs + 30000),
        hoursChange(person.id, person.zone, step),
      );
    }
  }

  ChangeHours hoursChange(PersonId person, ZoneId zone, int step) =>
      ChangeHours(
        person: person,
        phoneZone: zone,
        hours: hoursSet(
          fourHours('7:${step}0', '12:${step}0', '19:${step}0', '22:${step}0'),
          restDay: fourHours(
            '8:${step}0',
            '13:${step}0',
            '20:${step}0',
            // „Преди лягане“ след полунощ.
            '0:${step}0',
          ),
        ),
      );

  void _hideAndShow(_Person person) {
    final moment = Moment(_start.ms + 1000 * dayMs + 30000);
    _apply(
      person,
      moment,
      HidePerson(person: person.id, phoneZone: person.zone),
    );
    _apply(
      person,
      Moment(moment.ms + 7 * dayMs),
      ShowPerson(person: person.id, phoneZone: person.zone),
    );
  }

  /// Предстояща смяна след 10 дни в първия план на човека.
  void _addUpcoming(_Person person) => _apply(
    person,
    now,
    _edit(
      person,
      person.records.set.plans.first.head.id,
      now,
      Edit.dose,
      from: FromDate(
        date: zones.clockOf(person.zone).dateAt(now.ms).addDays(10),
      ),
    ),
  );

  void _apply(_Person person, Moment moment, PlanChange change) {
    final outcome = create(zones: zones, ids: person.ids).change(
      person.records.set,
      change,
      moment,
      LastIntakes(intakes: const []),
    );
    if (outcome.problems.isNotEmpty) {
      throw StateError(
        'Обемът не се записва: ${change.runtimeType}, '
        '${outcome.problems.map((one) => one.code.name).join(', ')}.',
      );
    }
    person.records.append(outcome.records);
  }

  PlanSet _withBusyDay() {
    final person = _people.first;
    final [id] = _create(
      person,
      now,
      _drafts.of(Kind.busyDay, day('10.10.2031')),
    );
    samples['100 часа на ден'] = id;
    return _joined([for (final one in _people) one.records.set]);
  }

  // Историята: всичко е взето 5 минути след часа си

  void _remember(_Person person) {
    final set = person.records.set;
    final schedule = create(zones: zones, ids: person.ids);
    for (var year = 0; year < 5; year++) {
      final from = _start.ms + year * 365 * dayMs;
      final forecast = schedule.intakes(
        set,
        Moment(from),
        Moment(year == 4 ? now.ms - hourMs : from + 365 * dayMs),
        LastIntakes(intakes: const []),
      );
      for (final one in forecast.intakes) {
        if (one.followRule is IntervalFollow) continue;
        var moment = one.plannedAt.ms;
        _take(one.key, one.version, moment);
        if (one.followRule case SequenceFollow(:final steps)) {
          for (final step in steps) {
            moment += 5 * minuteMs + step.afterTakenMinutes * minuteMs;
            _take(step.key, step.version, moment);
          }
        }
      }
    }
    for (final plan in set.plans) {
      _rememberSinceLast(plan);
    }
  }

  /// „Според последния прием“: всеки следващ идва от отговора на предишния.
  void _rememberSinceLast(Plan plan) {
    final version = plan.versions.last;
    final rule = (version.timetable!.phases.first as IntakePhase).rule;
    if (rule is! SinceLastRule) return;
    var moment = _start.ms + hourMs;
    for (var ordinal = 1; moment < now.ms - hourMs; ordinal++) {
      _take(
        NumberedKey(plan: plan.head.id, ordinal: ordinal),
        effectiveVersion(plan, moment).id,
        moment,
      );
      moment += (5 + rule.everyMinutes) * minuteMs;
    }
  }

  void _take(DueKey key, PlanVersionId version, int moment) {
    final takenAt = Moment(moment + 5 * minuteMs);
    history.add(
      LastIntake(
        plan: planOf(key),
        key: key,
        version: version,
        plannedAt: Moment(moment),
        state: Taken(takenAt: takenAt),
        recordedAt: takenAt,
      ),
    );
  }

  /// Смяна само на дозата в плана [id], както от екрана.
  EditPlan doseEdit(PlanSet set, PlanId id) {
    final plan = _planOf(set, id);
    final version = effectiveVersion(plan, now.ms);
    return EditPlan(
      plan: id,
      from: const FromTomorrow(),
      phoneZone: version.zone,
      draft: _drafts.change(
        Edit.dose,
        draftOfVersion(plan, version, version.zone),
        zones.clockOf(version.zone).dateAt(now.ms),
      ),
    );
  }
}

/// Прочетеното от базата, създадено наново: времето за проверките при
/// създаване влиза в измерването.
PlanSet readAgain(PlanSet set) => PlanSet(
  plans: [
    for (final plan in set.plans)
      Plan(
        head: plan.head,
        versions: [
          for (final one in plan.versions)
            PlanVersion(
              id: one.id,
              plan: one.plan,
              changeNumber: one.changeNumber,
              effectiveFrom: one.effectiveFrom,
              cancels: one.cancels,
              zone: one.zone,
              status: one.status,
              mealNote: one.mealNote,
              sequence: one.sequence,
              timetable: switch (one.timetable) {
                null => null,
                final timetable => Timetable(
                  startDate: timetable.startDate,
                  phases: timetable.phases,
                  repeats: timetable.repeats,
                ),
              },
              constraints: one.constraints,
              recordedAt: one.recordedAt,
            ),
        ],
      ),
  ],
  activities: set.activities,
  hours: set.hours,
  stops: set.stops,
);

/// Един измислен човек с плановете си.
final class _Person {
  _Person(this.number);

  static const _zones = [sofia, newYork, 'Australia/Adelaide', tokyo];

  final int number;
  final records = Records();
  late final ids = _PersonIds(number);
  var _medicines = 0;

  PersonId get id => PersonId('person-$number');

  /// Три зони със смяна на часа и една без.
  ZoneId get zone => ZoneId(_zones[number % _zones.length]);

  String nextId() => 'medicine-$number-${++_medicines}';
}

/// Номерата на двама души не съвпадат.
final class _PersonIds implements IdSource {
  _PersonIds(this.person);

  final int person;
  var _count = 0;

  @override
  String newId() => 'id-$person-${++_count}';
}
