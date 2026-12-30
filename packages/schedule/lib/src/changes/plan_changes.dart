import '../model/change.dart';
import '../model/draft.dart';
import '../model/keys.dart';
import '../model/outcome.dart';
import '../model/records.dart';
import 'change_context.dart';
import 'schedule_edit.dart';
import 'stored_draft.dart';

/// Нов план или нова поредица.
Proposal createPlans(ChangeContext context, CreatePlans change) {
  final members = [
    for (final (index, draft) in change.drafts.indexed)
      _newMember(context, draft, index),
  ];
  if (members.isEmpty) throw ArgumentError('Няма нито една чернова.');
  return ScheduleEdit(
    context: context,
    target: members.first.id,
    groups: [
      EditGroup(
        members: members,
        sequence: members.length > 1 ? _newSequence(context) : null,
      ),
    ],
    firstAt: change.firstAt,
  ).run();
}

/// Смяна на графика; в поредица версия получават всичките ѝ лекарства
/// (BR6.11).
Proposal editPlan(ChangeContext context, EditPlan change) =>
    _planEdit(context, change).run();

/// Дали за смяната трябва първи час, без да е проверено останалото в нея
/// (BR5.6).
bool needsFirstAt(ChangeContext context, PlanChange change) => switch (change) {
  CreatePlans() => true,
  EditPlan() => _planEdit(context, change).needsFirstAt,
  LeaveSequence() => _leaveEdit(context, change)?.needsFirstAt ?? false,
  _ => false,
};

ScheduleEdit _planEdit(ChangeContext context, EditPlan change) => ScheduleEdit(
  context: context,
  target: change.plan,
  groups: [
    EditGroup(
      members: [
        for (final plan in context.groupOf(change.plan))
          plan == change.plan
              ? _member(context, plan, draft: change.draft, index: 0)
              : _member(context, plan),
      ],
      sequence: context.currentOf(change.plan).sequence?.id,
    ),
  ],
  from: change.from,
  firstAt: change.firstAt,
);

/// Нов ред, изчакване или състав. Лекарство се вади само с `LeaveSequence`,
/// затова липсваща чернова е грешка на извикващия.
Proposal editSequence(ChangeContext context, EditSequence change) {
  final listed = [for (final one in change.drafts) ?one.plan];
  if (listed.toSet().length < listed.length) {
    throw ArgumentError('Един план е в поредицата два пъти.');
  }
  final base = _baseSequence(context, change.plan, listed);
  final before = changedSequence(context, change);
  if (!listed.contains(change.plan) || !before.every(listed.contains)) {
    throw ArgumentError('Липсва чернова за лекарство от поредицата.');
  }

  final rests = <EditGroup>[];
  final others = {
    for (final one in listed)
      if (context.currentOf(one).sequence?.id case final id? when id != base)
        id: one,
  };
  for (final one in others.values) {
    final rest = _restOf(context, context.groupOf(one), listed.toSet());
    if (rest == null) return _refusedRest();
    if (rest.members.isNotEmpty) rests.add(rest);
  }
  return ScheduleEdit(
    context: context,
    target: change.plan,
    groups: [
      EditGroup(
        members: [
          for (final (index, draft) in change.drafts.indexed)
            draft.plan == null
                ? _newMember(context, draft, index)
                : _member(context, draft.plan!, draft: draft, index: index),
        ],
        sequence: base ?? _newSequence(context),
        isStructural: !_isSameOrder(before, [
          for (final one in change.drafts) one.plan,
        ]),
      ),
      ...rests,
    ],
    from: change.from,
  ).run();
}

/// Действащата поредица, която се променя, по ред; празна при нова поредица.
List<PlanId> changedSequence(ChangeContext context, EditSequence change) {
  final listed = [for (final one in change.drafts) ?one.plan];
  final base = _baseSequence(context, change.plan, listed);
  return base == null
      ? const []
      : context.groupOf(
          [
            change.plan,
            ...listed,
          ].firstWhere((one) => context.currentOf(one).sequence?.id == base),
        );
}

/// Лекарството става отделно, а останалите пазят реда си (BR6.11).
Proposal leaveSequence(ChangeContext context, LeaveSequence change) =>
    _leaveEdit(context, change)?.run() ?? _refusedRest();

/// Празно, когато графикът на останалите не може да се запише.
ScheduleEdit? _leaveEdit(ChangeContext context, LeaveSequence change) {
  final isInside = context.currentOf(change.plan).sequence != null;
  if (!isInside &&
      context.upcomingOf(change.plan).every((one) => one.sequence == null)) {
    throw ArgumentError('Планът не е в поредица.');
  }
  // Извън действаща поредица отпада само предстоящата, за всички в нея.
  final rest = isInside
      ? _restOf(context, context.groupOf(change.plan), {change.plan})
      : const EditGroup(members: []);
  if (rest == null) return null;
  final draft = change.draft;
  return ScheduleEdit(
    context: context,
    target: change.plan,
    groups: [
      if (draft != null)
        EditGroup(
          members: [_member(context, change.plan, draft: draft, index: 0)],
          isStructural: isInside,
        ),
      if (rest.members.isNotEmpty) rest,
    ],
    from: change.from,
    firstAt: change.firstAt,
    removed: draft == null ? change.plan : null,
  );
}

/// Почивката е само на първото лекарство (BR5.9). Когато то излиза, а второто
/// има свой край, графикът му не може да се запише верно.
Proposal _refusedRest() =>
    Proposal.refused(ProblemCode.restInSequence, 'phases');

SequenceId _newSequence(ChangeContext context) =>
    SequenceId(context.ids.newId());

/// Поредицата, която се променя: на избрания план, а когато той тепърва влиза,
/// на първото лекарство, което вече е в поредица.
SequenceId? _baseSequence(
  ChangeContext context,
  PlanId target,
  List<PlanId> listed,
) =>
    context.currentOf(target).sequence?.id ??
    [for (final one in listed) ?context.currentOf(one).sequence?.id]
        .firstOrNull;

bool _isSameOrder(List<PlanId> before, List<PlanId?> after) =>
    before.length == after.length &&
    before.indexed.every((one) => after[one.$1] == one.$2);

EditMember _newMember(ChangeContext context, PlanDraft draft, int index) {
  if (draft.plan != null) {
    throw ArgumentError('Чернова за нов план има номер на план.');
  }
  final id = PlanId(context.ids.newId());
  return EditMember(
    id: id,
    person: draft.person,
    draft: asStored(draft),
    head: PlanHead(
      id: id,
      person: draft.person,
      subject:
          draft.subject ??
          (throw ArgumentError('Нов план без лекарство или дейност.')),
      recordedAt: context.now,
    ),
    index: index,
  );
}

EditMember _member(
  ChangeContext context,
  PlanId plan, {
  PlanDraft? draft,
  int? index,
  PlanVersion? course,
}) {
  final head = context.planOf(plan).head;
  final before = context.currentOf(plan);
  final was = draftOf(head, before);
  return EditMember(
    id: plan,
    person: head.person,
    draft: draft == null ? was : asStored(draft),
    before: before,
    was: was,
    index: index,
    course: course,
  );
}

/// Останалите от поредица без [leaving], или null, когато графикът им не може
/// да се запише. Номерът на поредицата е нов; само едно остава без поредица.
EditGroup? _restOf(
  ChangeContext context,
  List<PlanId> group,
  Set<PlanId> leaving,
) {
  final left = [
    for (final one in group)
      if (!leaving.contains(one)) one,
  ];
  final members = [for (final one in left) _member(context, one)];
  if (left.isNotEmpty && left.first != group.first) {
    final promoted = _promoted(context, group.first, left.first);
    if (promoted == null) return null;
    members[0] = promoted;
  }
  return EditGroup(
    members: members,
    sequence: left.length > 1 ? _newSequence(context) : null,
    isStructural: true,
    isRest: true,
  );
}

/// [next] поема часа и дните на излязлото първо [first], със своята доза.
EditMember? _promoted(ChangeContext context, PlanId first, PlanId next) {
  final lead = context.currentOf(first);
  final before = context.currentOf(next);
  final leading = draftOf(context.planOf(first).head, lead);
  final own = draftOf(context.planOf(next).head, before);

  DraftPhase withRule(DraftPhase phase, DraftRule from, DraftRule dose) =>
      switch (phase) {
        DraftIntakes(:final end) => DraftIntakes(
          end: end,
          rule: _clockWith(from, dose),
        ),
        DraftRest() => phase,
      };
  PlanDraft with_(List<DraftPhase> phases, {required bool repeats}) =>
      PlanDraft(
        plan: next,
        person: own.person,
        zone: own.zone,
        mealNote: own.mealNote,
        phases: phases,
        repeats: repeats,
        constraints: own.constraints,
      );

  final clocks = [
    for (final one in leading.phases.whereType<DraftIntakes>()) one.rule,
  ];
  // Един и същ час във всяка фаза и без почивка: своите фази и край остават.
  final isPlain =
      !leading.phases.any((one) => one is DraftRest) &&
      clocks.every((one) => _isSameClock(clocks.first, one));
  if (isPlain) {
    return _member(
      context,
      next,
      draft: with_([
        for (final one in own.phases)
          one is DraftIntakes ? withRule(one, clocks.first, one.rule) : one,
      ], repeats: own.repeats),
    );
  }
  final last = leading.phases.last;
  if (own.phases case [DraftIntakes(end: DraftNoEnd(), :final rule)]
      when leading.repeats || last is DraftIntakes) {
    final phases = [
      for (final one in leading.phases)
        one is DraftIntakes ? withRule(one, one.rule, rule) : one,
    ];
    if (!leading.repeats) {
      // Краят на излязлото не е край на останалото.
      phases.last = DraftIntakes(
        end: const DraftNoEnd(),
        rule: (phases.last as DraftIntakes).rule,
      );
    }
    return _member(
      context,
      next,
      draft: with_(phases, repeats: leading.repeats),
      course: lead,
    );
  }
  return null;
}

bool _isSameClock(DraftRule a, DraftRule b) =>
    a is DraftClock &&
    b is DraftClock &&
    a.days == b.days &&
    a.slots.single.at == b.slots.single.at &&
    '${a.slots.single.weekdays}' == '${b.slots.single.weekdays}';

/// Часът и дните от [clock] с дозата и подробностите от [own].
DraftRule _clockWith(DraftRule clock, DraftRule own) {
  final DraftClock(:days, :slots) = clock as DraftClock;
  final (dose, details) = switch (own) {
    DraftAfterPrevious(:final dose, :final details) => (dose, details),
    _ => throw ArgumentError('Второто не е „след предишното“.'),
  };
  return DraftClock(
    days: days,
    slots: [
      DraftSlot(
        at: slots.single.at,
        dose: DraftSameDose(dose: dose),
        weekdays: slots.single.weekdays,
        details: details,
      ),
    ],
  );
}
