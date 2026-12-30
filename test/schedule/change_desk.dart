import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/check/schedule_changes.dart';
import 'package:schedule/src/rules/schedule_rules.dart';

import '../acceptance/schedule/support/world.dart';

export '../acceptance/schedule/support/world.dart';

/// Промените без общия вход на пакета: записаното, отговорите и моментът.
final class Desk {
  Desk(String now, {this.phone = sofia, this.zones = const TestZones()})
    : now = at(now, zone: phone);

  String phone;
  Moment now;
  final ZoneSource zones;
  final store = MemoryPlanStore();
  final ids = CountingIds();
  List<LastIntake> history = [];

  ZoneId get phoneZone => ZoneId(phone);
  LastIntakes get last => LastIntakes(intakes: history);
  ScheduleChanges get changes => ScheduleChanges(zones: zones, ids: ids);

  void moveTo(String text) => now = at(text, zone: phone);

  Future<ChangeOutcome> ask(PlanChange change) async =>
      changes.change(await store.load(null), change, now, last);

  /// Промяна без проблеми, записана наведнъж.
  Future<ChangeOutcome> apply(PlanChange change) async {
    final outcome = await ask(change);
    expect(outcome.problems, isEmpty);
    await store.append(outcome.records);
    return outcome;
  }

  /// Отказана промяна: без записи, а `check` казва същото.
  Future<List<ScheduleProblem>> refuse(PlanChange change) async {
    final outcome = await ask(change);
    expect(outcome.problems, isNotEmpty);
    expect(outcome.records, isEmpty);
    expect(
      changes.check(await store.load(null), change, now, last),
      outcome.problems,
    );
    return outcome.problems;
  }

  PlanDraft _with(PlanDraft draft, {PlanId? plan, PlanSubject? subject}) =>
      PlanDraft(
        plan: plan,
        person: draft.person,
        subject: subject,
        zone: phoneZone,
        mealNote: draft.mealNote,
        phases: draft.phases,
        repeats: draft.repeats,
        constraints: draft.constraints,
        chosen: draft.chosen,
      );

  CreatePlans creating(List<PlanDraft> drafts, {Moment? firstAt}) =>
      CreatePlans(
        drafts: [
          for (final (index, one) in drafts.indexed)
            _with(
              one,
              subject: MedicineSubject(id: MedicineId('medicine-$index')),
            ),
        ],
        firstAt: firstAt,
        phoneZone: phoneZone,
      );

  Future<List<PlanId>> create(List<PlanDraft> drafts, {Moment? firstAt}) async {
    final outcome = await apply(creating(drafts, firstAt: firstAt));
    return [for (final one in outcome.records.whereType<PlanHead>()) one.id];
  }

  EditPlan editing(
    PlanId plan,
    PlanDraft draft, {
    StartFrom from = const FromToday(),
    Moment? firstAt,
  }) => EditPlan(
    plan: plan,
    draft: _with(draft, plan: plan),
    from: from,
    firstAt: firstAt,
    phoneZone: phoneZone,
  );

  EditSequence arranging(
    PlanId plan,
    List<(PlanId, PlanDraft)> drafts, {
    StartFrom from = const FromToday(),
  }) => EditSequence(
    plan: plan,
    drafts: [for (final (id, one) in drafts) _with(one, plan: id)],
    from: from,
    phoneZone: phoneZone,
  );

  /// Поредица, в която влизат и нови лекарства: онези без план в [drafts].
  /// Връща новите планове.
  Future<List<PlanId>> join(
    PlanId plan,
    List<(PlanId?, PlanDraft)> drafts, {
    required String from,
  }) async {
    final outcome = await apply(
      EditSequence(
        plan: plan,
        drafts: [
          for (final (index, (id, one)) in drafts.indexed)
            _with(
              one,
              plan: id,
              subject: id == null
                  ? MedicineSubject(id: MedicineId('joined-$index'))
                  : null,
            ),
        ],
        from: FromDate(date: day(from)),
        phoneZone: phoneZone,
      ),
    );
    return [for (final one in outcome.records.whereType<PlanHead>()) one.id];
  }

  LeaveSequence leaving(
    PlanId plan,
    PlanDraft? draft, {
    StartFrom from = const FromTomorrow(),
    Moment? firstAt,
  }) => LeaveSequence(
    plan: plan,
    draft: draft == null ? null : _with(draft, plan: plan),
    from: from,
    firstAt: firstAt,
    phoneZone: phoneZone,
  );

  PausePlan pausing(PlanId plan) => PausePlan(plan: plan, phoneZone: phoneZone);
  ResumePlan resuming(PlanId plan, {Moment? firstAt}) =>
      ResumePlan(plan: plan, firstAt: firstAt, phoneZone: phoneZone);
  StopPlan stopping(PlanId plan) => StopPlan(plan: plan, phoneZone: phoneZone);

  ChangeHours hoursOf(HoursSet hours) =>
      ChangeHours(person: person, hours: hours, phoneZone: phoneZone);

  Future<PlanVersion> newest(PlanId id) async =>
      (await store.load(null)).plans
          .singleWhere((one) => one.head.id == id)
          .versions
          .last;

  /// Приемът в [when] е взет в часа си.
  Future<void> take(PlanId plan, String when) async {
    final moment = at(when);
    final due = createRules(
      plans: await store.load(null),
      last: last,
      zones: zones,
    ).intakes(moment, Moment(moment.ms + 1), plans: {plan}).intakes.single;
    history = [
      ...history,
      LastIntake(
        plan: plan,
        key: due.key,
        version: due.version,
        plannedAt: moment,
        state: Taken(takenAt: moment),
        recordedAt: moment,
      ),
    ];
  }

  Future<ScheduleRules> get rules async =>
      createRules(plans: await store.load(null), last: last, zones: zones);

  LastIntake _answered(DueIntake due, LastIntakeState state, Moment when) =>
      LastIntake(
        plan: due.key.plan,
        key: due.key,
        version: due.version,
        plannedAt: due.plannedAt,
        state: state,
        recordedAt: when,
      );

  /// Взима всеки прием на всички лекарства в часа му, до [until].
  Future<List<String>> takeUntil(String until) async {
    final found = <String>[];
    while (true) {
      final due = (await rules)
          .intakes(now, at(until, zone: phone))
          .intakes
          .where((one) => !history.any((entry) => entry.key == one.key))
          .firstOrNull;
      if (due == null) break;
      found.add(local(due.plannedAt));
      now = Moment(due.plannedAt.ms + 1000);
      history = [
        ...history,
        _answered(due, Taken(takenAt: due.plannedAt), due.plannedAt),
      ];
    }
    moveTo(until);
    return found;
  }

  /// Приемът е звънял в часа си и чака, или е в [state].
  void hold(DueIntake due, [LastIntakeState state = const Waiting()]) =>
      history = [...history, _answered(due, state, due.plannedAt)];

  /// Следващият прием на плана звъни и чака.
  Future<DueIntake> ring(PlanId plan) async {
    final due = (await rules).next(plan, now).intakes.single;
    now = Moment(due.plannedAt.ms + 1000);
    hold(due);
    return due;
  }

  /// Чакащият, както го дават `intakes` и `next`.
  Future<List<String>> waitingOf(PlanId plan) async {
    final all = await rules;
    final keys = {
      for (final one in history)
        if (one.state is Waiting) one.key,
    };
    return [
      for (final answer in [
        all.intakes(now, Moment(now.ms + 1), plans: {plan}),
        all.next(plan, now),
      ])
        ...rows([
          for (final one in answer.intakes)
            if (keys.contains(one.key)) one,
        ]),
    ];
  }

  /// Прегледът на промяна, преди да е записана.
  Future<List<String>> preview(PlanChange change) async =>
      rows(changes.preview(await store.load(null), change, now, last).intakes);

  /// Приемите за период като „5.01 9:00, доза 1“.
  Future<List<String>> rings(String from, String to, {PlanId? plan}) async =>
      rows(
        createRules(plans: await store.load(null), last: last, zones: zones)
            .intakes(at(from), at(to), plans: plan == null ? null : {plan})
            .intakes,
      );
}

/// Единствената фаза на версията.
IntakePhase phaseOf(PlanVersion version) =>
    version.timetable!.phases.single as IntakePhase;
