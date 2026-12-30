import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'drafts.dart';
import 'zones.dart';

export 'drafts.dart';
export 'zones.dart';

/// Предвидими номера: `id-1`, `id-2` и нататък.
final class CountingIds implements IdSource {
  var _count = 0;

  @override
  String newId() => 'id-${++_count}';
}

/// `PlanStore` в паметта: записва всичко или нищо.
final class MemoryPlanStore implements PlanStore {
  var _records = const <PlanRecord>[];

  PlanSet _setOf(List<PlanRecord> records, PersonId? person) {
    bool isWanted(PersonId owner) => person == null || owner == person;
    return PlanSet(
      plans: [
        for (final head in records.whereType<PlanHead>())
          if (isWanted(head.person))
            Plan(
              head: head,
              versions: [
                for (final version in records.whereType<PlanVersion>())
                  if (version.plan == head.id) version,
              ],
            ),
      ],
      activities: [
        for (final one in records.whereType<Activity>())
          if (isWanted(one.person)) one,
      ],
      hours: [
        for (final one in records.whereType<DayPartHours>())
          if (isWanted(one.person)) one,
      ],
      stops: [
        for (final one in records.whereType<PersonStop>())
          if (isWanted(one.person)) one,
      ],
    );
  }

  @override
  Future<PlanSet> load(PersonId? person) async => _setOf(_records, person);

  @override
  Future<void> append(List<PlanRecord> records) async {
    // Връщането на човек попълва същото спиране; всичко друго само се добавя.
    final resumed = {for (final one in records.whereType<PersonStop>()) one.id};
    final next = [
      for (final one in _records)
        if (one is! PersonStop || !resumed.contains(one.id)) one,
      ...records,
    ];
    // Невъзможен запис се проваля тук, преди да е сменил нещо.
    _setOf(next, null);
    _records = next;
  }

  /// „Изтрий завинаги“: планът и версиите му ги няма.
  void delete(PlanId plan) => _records = [
    for (final one in _records)
      if (!(one is PlanHead && one.id == plan) &&
          !(one is PlanVersion && one.plan == plan))
        one,
  ];
}

PlanId planOf(DueKey key) => switch (key) {
  DatedKey(:final plan) => plan,
  NumberedKey(:final plan) => plan,
};

SlotId? slotOf(DueKey key) => switch (key) {
  DatedKey(:final slot) => slot,
  NumberedKey() => null,
};

String doseText(Dose? dose) => switch (dose) {
  null => 'без доза',
  DoseAtIntake() => 'доза при приема',
  AmountDose(:final amount) =>
    amount.denominator == 1
        ? 'доза ${amount.numerator}'
        : 'доза ${amount.numerator}/${amount.denominator}',
};

/// „5.01 9:00, доза 1“ за всеки прием, а с [names] и името на лекарството.
List<String> rows(
  Iterable<DueIntake> intakes, {
  Map<PlanId, String>? names,
  String zone = sofia,
}) => [
  for (final one in intakes)
    [
      if (names != null) '${names[planOf(one.key)]} ',
      local(one.plannedAt, zone: zone),
      ', ${doseText(one.dose)}',
    ].join(),
];

/// Един и същ ред за няколко дни: „1.01 9:00, доза 1“.
List<String> daily(
  Iterable<String> days,
  List<String> times, {
  String dose = 'доза 1',
}) => [
  for (final date in days)
    for (final time in times) '$date $time, $dose',
];

/// Телефонът в теста: моментът, зоната, записаното и отговорите.
///
/// Смята само пакетът, през общия си вход. Моментът се подава и никой не чете
/// часовника.
final class World {
  World(String now, {this.phone = sofia, this.zones = const TestZones()})
    : now = at(now, zone: phone);

  /// Зоната на телефона.
  String phone;
  Moment now;
  TestZones zones;
  final store = MemoryPlanStore();
  final ids = CountingIds();

  /// Действащото състояние на всеки прием, по едно за ключ.
  List<LastIntake> history = [];

  /// Нов при всяко извикване, както след рестарт: нищо не се пази вътре.
  Schedule get schedule => createSchedule(zones: zones, ids: ids);

  LastIntakes get last => LastIntakes(intakes: history);
  ZoneId get phoneZone => ZoneId(phone);

  /// Премества часовника. С [phone] телефонът вече е в друга зона.
  void moveTo(String text, {String? phone}) {
    this.phone = phone ?? this.phone;
    now = at(text, zone: this.phone);
  }

  // Промени

  Future<ChangeOutcome> tryChange(PlanChange change) async =>
      schedule.change(await store.load(null), change, now, last);

  Future<List<ScheduleProblem>> check(PlanChange change) async =>
      schedule.check(await store.load(null), change, now, last);

  Future<IntakeForecast> preview(PlanChange change) async =>
      schedule.preview(await store.load(null), change, now, last);

  /// Промяна без проблеми, записана наведнъж.
  Future<ChangeOutcome> apply(PlanChange change) async {
    expect(await check(change), isEmpty, reason: 'проверката е чиста');
    final outcome = await tryChange(change);
    expect(outcome.problems, isEmpty, reason: 'промяната е без проблеми');
    expect(outcome.records, isNotEmpty, reason: 'има какво да се запише');
    await store.append(outcome.records);
    return outcome;
  }

  /// Отказана промяна: `check` и `change` казват едно и също и записи няма.
  Future<List<ScheduleProblem>> refuse(PlanChange change) async {
    final checked = await check(change);
    final outcome = await tryChange(change);
    expect(checked, isNotEmpty, reason: 'проверката намира проблем');
    expect(outcome.problems, unorderedEquals(checked));
    expect(outcome.records, isEmpty, reason: 'няма какво да се запише');
    return checked;
  }

  PlanDraft _prepared(PlanDraft draft, {PlanId? plan, PlanSubject? subject}) =>
      PlanDraft(
        plan: plan,
        person: draft.person,
        subject: draft.subject ?? subject,
        zone: phoneZone,
        mealNote: draft.mealNote,
        phases: draft.phases,
        repeats: draft.repeats,
        constraints: draft.constraints,
        chosen: draft.chosen,
      );

  var _medicines = 0;

  /// Действието „нов план“ или „нова поредица“, без да го записва.
  CreatePlans creating(List<PlanDraft> drafts, {Moment? firstAt}) =>
      CreatePlans(
        drafts: [
          for (final one in drafts)
            _prepared(
              one,
              subject: MedicineSubject(
                id: MedicineId('medicine-${++_medicines}'),
              ),
            ),
        ],
        firstAt: firstAt,
        phoneZone: phoneZone,
      );

  /// Нова поредица; номерата са по реда на черновите.
  Future<List<PlanId>> createAll(
    List<PlanDraft> drafts, {
    Moment? firstAt,
  }) async {
    final change = creating(drafts, firstAt: firstAt);
    final outcome = await apply(change);
    final heads = outcome.records.whereType<PlanHead>();
    return [
      for (final one in change.drafts)
        heads.singleWhere((head) => head.subject == one.subject).id,
    ];
  }

  Future<PlanId> create(PlanDraft draft, {Moment? firstAt}) async =>
      (await createAll([draft], firstAt: firstAt)).single;

  /// Действието „смяна на графика“, без да го записва.
  EditPlan editing(
    PlanId plan,
    PlanDraft draft, {
    StartFrom from = const FromToday(),
    Moment? firstAt,
  }) => EditPlan(
    plan: plan,
    draft: _prepared(draft, plan: plan),
    from: from,
    firstAt: firstAt,
    phoneZone: phoneZone,
  );

  Future<ChangeOutcome> edit(
    PlanId plan,
    PlanDraft draft, {
    StartFrom from = const FromToday(),
    Moment? firstAt,
  }) => apply(editing(plan, draft, from: from, firstAt: firstAt));

  LeaveSequence leaving(
    PlanId plan,
    PlanDraft? draft, {
    StartFrom from = const FromTomorrow(),
    Moment? firstAt,
  }) => LeaveSequence(
    plan: plan,
    draft: draft == null ? null : _prepared(draft, plan: plan),
    from: from,
    firstAt: firstAt,
    phoneZone: phoneZone,
  );

  EditSequence editingSequence(
    PlanId plan,
    List<(PlanId, PlanDraft)> drafts, {
    StartFrom from = const FromToday(),
  }) => EditSequence(
    plan: plan,
    drafts: [for (final (id, one) in drafts) _prepared(one, plan: id)],
    from: from,
    phoneZone: phoneZone,
  );

  Future<ChangeOutcome> pause(PlanId plan) =>
      apply(PausePlan(plan: plan, phoneZone: phoneZone));

  Future<ChangeOutcome> resume(PlanId plan, {Moment? firstAt}) =>
      apply(ResumePlan(plan: plan, firstAt: firstAt, phoneZone: phoneZone));

  Future<ChangeOutcome> stop(PlanId plan) =>
      apply(StopPlan(plan: plan, phoneZone: phoneZone));

  Future<ChangeOutcome> newPerson([PersonId id = person]) =>
      apply(NewPerson(person: id, phoneZone: phoneZone));

  Future<ChangeOutcome> hours(HoursSet hours) =>
      apply(ChangeHours(person: person, hours: hours, phoneZone: phoneZone));

  Future<ChangeOutcome> hide() =>
      apply(HidePerson(person: person, phoneZone: phoneZone));

  Future<ChangeOutcome> show() =>
      apply(ShowPerson(person: person, phoneZone: phoneZone));

  // Смятане

  Future<IntakeForecast> between(
    Moment from,
    Moment to, {
    List<LastIntake>? history,
  }) async => schedule.intakes(
    await store.load(null),
    from,
    to,
    history == null ? last : LastIntakes(intakes: history),
  );

  Future<IntakeForecast> forecast(
    String from,
    String to, {
    List<LastIntake>? history,
    String zone = sofia,
  }) => between(
    at(from, zone: zone),
    at(to, zone: zone),
    history: history,
  );

  Future<IntakeForecast> next(PlanId plan, String after) async =>
      schedule.next(await store.load(null), plan, at(after), last);

  /// Приемите за период, в който всичко може да се сметне: подредени, без два
  /// еднакви ключа.
  Future<List<DueIntake>> intakes(
    String from,
    String to, {
    PlanId? plan,
    List<LastIntake>? history,
    String zone = sofia,
  }) async {
    final result = await forecast(from, to, history: history, zone: zone);
    expect(result.notComputed, isEmpty, reason: 'всичко се смята');
    final moments = [for (final one in result.intakes) one.plannedAt.ms];
    expect(moments, [...moments]..sort(), reason: 'подредени са по момент');
    final keys = {for (final one in result.intakes) one.key};
    expect(keys, hasLength(moments.length), reason: 'един прием за ключ');
    return [
      for (final one in result.intakes)
        if (plan == null || planOf(one.key) == plan) one,
    ];
  }

  /// Същото като редове „5.01 9:00, доза 1“.
  Future<List<String>> rings(
    String from,
    String to, {
    PlanId? plan,
    List<LastIntake>? history,
    Map<PlanId, String>? names,
    String zone = sofia,
  }) async => rows(
    await intakes(from, to, plan: plan, history: history, zone: zone),
    names: names,
    zone: zone,
  );

  /// Приемите за един ден по часовника на зоната.
  Future<List<String>> ringsOn(
    String date, {
    PlanId? plan,
    Map<PlanId, String>? names,
    String zone = sofia,
  }) => rings(
    '$date 0:00',
    '${later(date, 1)} 0:00',
    plan: plan,
    names: names,
    zone: zone,
  );

  Future<Plan> plan(PlanId id) async =>
      (await store.load(null)).plans.singleWhere((one) => one.head.id == id);

  /// Последната записана версия на плана.
  Future<PlanVersion> newest(PlanId id) async => (await plan(id)).versions.last;

  // Отговори

  /// Единственият прием на плана за този момент.
  Future<DueIntake> due(PlanId plan, String when, {String zone = sofia}) async {
    final moment = at(when, zone: zone);
    final result = await between(
      Moment(moment.ms - 60000),
      Moment(moment.ms + 60000),
    );
    return result.intakes.singleWhere(
      (one) => planOf(one.key) == plan && one.plannedAt == moment,
      orElse: () => fail('Няма прием в $when.'),
    );
  }

  /// Записва действащото състояние на приема; предишното за същия ключ отпада.
  void answer(DueIntake due, LastIntakeState state, Moment recordedAt) {
    history = [
      for (final one in history)
        if (one.key != due.key) one,
      LastIntake(
        plan: planOf(due.key),
        key: due.key,
        version: due.version,
        plannedAt: due.plannedAt,
        state: state,
        recordedAt: recordedAt,
      ),
    ];
  }

  Future<DueIntake> _answered(
    PlanId plan,
    String when,
    LastIntakeState state,
    String recorded,
  ) async {
    final intake = await due(plan, when);
    answer(intake, state, at(recorded));
    return intake;
  }

  /// „Взех“ за приема в [when]: взет е в [takenAt] и е записан в [recorded].
  Future<DueIntake> take(
    PlanId plan,
    String when, {
    String? takenAt,
    String? recorded,
  }) => _answered(
    plan,
    when,
    Taken(takenAt: at(takenAt ?? when)),
    recorded ?? takenAt ?? when,
  );

  Future<DueIntake> skip(PlanId plan, String when, {String? recorded}) =>
      _answered(plan, when, const Skipped(), recorded ?? when);

  Future<DueIntake> noAnswer(
    PlanId plan,
    String when, {
    required String recorded,
    bool late = false,
  }) => _answered(plan, when, NoAnswer(late: late), recorded);

  /// Приемът е звънял и чака.
  Future<DueIntake> wait(PlanId plan, String when) =>
      _answered(plan, when, const Waiting(), when);

  /// „Друг прием“: взет е, но не е по план.
  void other(PlanId plan, {required String takenAt, String? recorded}) {
    history = [
      ...history,
      LastIntake(
        plan: plan,
        state: Taken(takenAt: at(takenAt)),
        recordedAt: at(recorded ?? takenAt),
      ),
    ];
  }

  /// Всеки прием от [from] досега е взет в часа си, един след друг.
  Future<List<DueIntake>> takeAllFrom(String from) async {
    final taken = <DueIntake>[];
    while (true) {
      final open = [
        for (final one in (await between(at(from), now)).intakes)
          if (one.plannedAt.ms < now.ms &&
              !history.any((entry) => entry.key == one.key))
            one,
      ];
      if (open.isEmpty) return taken;
      final first = open.first;
      if (taken.any((one) => one.key == first.key)) {
        fail('Взетият прием ${rows([first])} се дава отново.');
      }
      answer(first, Taken(takenAt: first.plannedAt), first.plannedAt);
      taken.add(first);
    }
  }
}

/// Код, поле и граници на всеки проблем, за да се сравняват наведнъж.
List<(ProblemCode, String)> codes(Iterable<ScheduleProblem> problems) => [
  for (final one in problems) (one.code, one.field),
];
