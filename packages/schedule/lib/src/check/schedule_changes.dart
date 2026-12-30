import '../changes/change_context.dart';
import '../changes/person_changes.dart';
import '../changes/plan_changes.dart';
import '../changes/schedule_edit.dart';
import '../changes/status_changes.dart';
import '../changes/stored_draft.dart';
import '../model/change.dart';
import '../model/draft.dart';
import '../model/forecast.dart';
import '../model/keys.dart';
import '../model/last_intakes.dart';
import '../model/outcome.dart';
import '../model/plan_set.dart';
import '../model/records.dart';
import '../model/zones.dart';
import '../rules/schedule_rules.dart';
import '../time/zone_gap.dart';
import 'draft_check.dart';
import 'possible_check.dart';
import 'record_check.dart';

/// Отговорът и кои от версиите в него не сменят нищо в графика си.
typedef _Result = ({ChangeOutcome outcome, Set<PlanVersionId> unchanged});

/// Промяна, проверка и преглед. Трите минават през едно и също смятане, затова
/// проверката не може да каже друго от записа (BR7.1, BR7.5).
final class ScheduleChanges {
  const ScheduleChanges({required this.zones, required this.ids});

  final ZoneSource zones;
  final IdSource ids;

  /// Празен списък значи, че може да се запише.
  List<ScheduleProblem> check(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => this.change(plans, change, now, last).problems;

  /// Новите записи и какво да се каже преди тях. При проблем записи няма.
  ChangeOutcome change(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => _run(
    change,
    createRules(plans: plans, last: last, zones: zones),
    plans,
    now,
  ).outcome;

  /// Приемите след промяната. При проблем и при действие без нова версия са
  /// празни. Лекарство, на което само е отпаднала предстоящата поредица, не се
  /// мести и не се показва.
  IntakeForecast preview(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) {
    final rules = createRules(plans: plans, last: last, zones: zones);
    final (:outcome, :unchanged) = _run(change, rules, plans, now);
    final records = outcome.records;
    final fresh = {
      for (final one in records.whereType<PlanVersion>())
        if (!unchanged.contains(one.id)) one.id,
    };
    return fresh.isEmpty
        ? IntakeForecast(intakes: const [], notComputed: const [])
        : rules.withRecords(records).preview(fresh, now);
  }

  _Result _run(
    PlanChange change,
    ScheduleRules rules,
    PlanSet plans,
    Moment now,
  ) {
    final context = ChangeContext(
      plans: plans,
      rules: rules,
      zones: zones,
      ids: ids,
      now: now,
      phoneZone: change.phoneZone,
    );
    // Единственото място, на което липсваща данна за зоната става проблем:
    // приложението взима нова таблица и опитва пак (BR2.7).
    try {
      return _outcomeOf(context, change);
    } on ZoneGap catch (gap) {
      return _refused([
        ScheduleProblem(
          code: switch (gap) {
            ZoneGap.unknownZone => ProblemCode.unknownZone,
            ZoneGap.zoneRangeMissing => ProblemCode.zoneRangeMissing,
          },
          field: 'zone',
        ),
      ]);
    }
  }

  static _Result _refused(List<ScheduleProblem> problems) => (
    outcome: ChangeOutcome(records: const [], problems: problems),
    unchanged: const {},
  );

  _Result _outcomeOf(ChangeContext context, PlanChange change) {
    final entered = _problemsIn(context, change);
    if (entered.isNotEmpty) return _refused(entered);
    final proposal = switch (change) {
      CreatePlans() => createPlans(context, change),
      EditPlan() => editPlan(context, change),
      EditSequence() => editSequence(context, change),
      LeaveSequence() => leaveSequence(context, change),
      PausePlan(:final plan) => pausePlan(context, plan),
      ResumePlan(:final plan, :final firstAt) => resumePlan(
        context,
        plan,
        firstAt,
      ),
      StopPlan(:final plan) => stopPlan(context, plan),
      SetFirstTime(:final plan, :final firstAt) => setFirstTime(
        context,
        plan,
        firstAt,
      ),
      NewPerson(:final person) => newPerson(context, person),
      ChangeHours(:final person, :final hours) => changeHours(
        context,
        person,
        hours,
      ),
      HidePerson(:final person) => hidePerson(context, person),
      ShowPerson(:final person) => showPerson(context, person),
    };
    final found = [
      ...proposal.problems,
      if (proposal.problems.isEmpty && proposal.schedules.isNotEmpty)
        ...checkPossible(context, proposal),
      if (change case ChangeHours(:final person, :final hours))
        ...checkHours(context, person, hours),
    ];
    final problems = found.isEmpty
        ? checkRecords(context.plans, context.rules, proposal.records)
        : found;
    final outcome = ChangeOutcome(
      records: problems.isEmpty ? proposal.records : const [],
      problems: problems,
      effectiveFrom: proposal.effectiveFrom,
      suggestedFirstAt: proposal.suggestedFirstAt,
      affectedPlans: proposal.affectedPlans,
      movedToNextDay: proposal.movedToNextDay,
      cancelsUpcomingFrom: proposal.cancelsUpcomingFrom,
      sequenceFinishesOld: proposal.sequenceFinishesOld,
    );
    return (outcome: outcome, unchanged: proposal.unchanged);
  }

  /// Липсите и границите във въведеното, преди да се смята каквото и да е.
  ///
  /// Когато липсва само първият час, отказът идва по-късно, заедно с
  /// предложения (BR5.6). Липсва ли и друго, казва се всичко наведнъж (BR7.1).
  List<ScheduleProblem> _problemsIn(ChangeContext context, PlanChange change) {
    switch (change) {
      case CreatePlans(:final drafts, :final firstAt):
        return _checkAll(
          context,
          drafts,
          isSequence: drafts.length > 1,
          isWithoutFirstAt: firstAt == null,
        );
      case EditSequence(:final drafts):
        return _checkAll(
          context,
          drafts,
          isSequence: true,
          knownFirst: {
            if (changedSequence(context, change) case [final first, ...])
              for (final one in anchorsOf(context.currentOf(first).timetable))
                ('anchorDate', one),
          },
        );
      case EditPlan(:final plan, :final draft, :final firstAt):
        List<ScheduleProblem> found({bool isWithoutFirstAt = false}) =>
            _checkAll(
              context,
              [draft],
              position: context.currentOf(plan).sequence?.position,
              plan: plan,
              isWithoutFirstAt: isWithoutFirstAt,
            );
        final entered = found();
        return entered.isNotEmpty &&
                firstAt == null &&
                needsFirstAt(context, change)
            ? found(isWithoutFirstAt: true)
            : entered;
      case LeaveSequence(:final plan, :final draft?, :final firstAt):
        final entered = _checkAll(context, [draft], plan: plan);
        return entered.isNotEmpty &&
                firstAt == null &&
                needsFirstAt(context, change)
            ? _checkAll(context, [draft], plan: plan, isWithoutFirstAt: true)
            : entered;
      default:
        return const [];
    }
  }

  List<ScheduleProblem> _checkAll(
    ChangeContext context,
    List<PlanDraft> drafts, {
    bool isSequence = false,
    bool isWithoutFirstAt = false,
    int? position,
    PlanId? plan,
    Set<(String, Object?)> knownFirst = const {},
  }) {
    final today = context.phone.dateAt(context.now);
    return checkDrafts(
      [
        for (final (index, one) in drafts.indexed)
          (
            draft: one,
            index: index,
            position: isSequence ? index + 1 : position,
            known: switch (one.plan ?? plan) {
              final id? => {
                if (index == 0) ...knownFirst,
                for (final version in [
                  context.currentOf(id),
                  ...context.upcomingOf(id),
                ])
                  ...knownValues(
                    draftOf(context.planOf(id).head, version),
                    today,
                  ),
              },
              null => index == 0 ? knownFirst : const {},
            },
          ),
      ],
      today: today,
      needsFirstAt: isWithoutFirstAt,
      isWholeSequence: isSequence,
    );
  }
}
