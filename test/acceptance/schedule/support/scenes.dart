import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'world.dart';

export 'world.dart';

/// Поредица: А по часовник, а Б и В през 10 минути след предишното.
final class Sequence {
  Sequence._(this.world, this.plans);

  static Future<Sequence> create(
    String now, {
    String first = '9:00',
    DraftEnd endA = const DraftNoEnd(),
    DraftEnd endB = const DraftNoEnd(),
    DraftEnd endC = const DraftNoEnd(),
  }) async {
    final world = World(now);
    final plans = await world.createAll([
      draft(clock([first]), end: endA),
      draft(afterPrevious(10), end: endB),
      draft(afterPrevious(10), end: endC),
    ]);
    return Sequence._(world, plans);
  }

  final World world;
  final List<PlanId> plans;

  PlanId get a => plans[0];
  PlanId get b => plans[1];
  PlanId get c => plans[2];
  Map<PlanId, String> get names => {a: 'А', b: 'Б', c: 'В'};

  /// Приемите за деня като „Б 5.01 9:10, доза 1“.
  Future<List<String>> on(String date) => world.ringsOn(date, names: names);

  /// Всеки прием за деня се взима веднага щом звънне; връща взетите.
  Future<List<DueIntake>> takeDay(String date) {
    world.moveTo('$date 23:00');
    return world.takeAllFrom('$date 0:00');
  }
}

/// Стъпките на правилото за поредица, което приемът носи.
List<FollowStep> stepsOf(DueIntake intake) =>
    (intake.followRule! as SequenceFollow).steps;

/// Лекарствата, които идват след приема, по ред.
List<PlanId> plansAfter(DueIntake intake) => [
  for (final one in stepsOf(intake)) one.plan,
];

/// Всеки ден в 9:00 с доза 1, а предстоят и доза 2 от 10.01, и доза 3 от 15.01:
/// датата на телефона е скочила на 12.01 и после се е върнала на 2.01, 10:00.
Future<(World, PlanId)> twoUpcoming() async {
  final world = World('2.01 0:30');
  final plan = await world.create(draft(clock(['9:00'])));
  world.moveTo('2.01 9:30');
  await world.take(plan, '2.01 9:00');
  await world.edit(
    plan,
    draft(clock(['9:00'], dose: pills(2))),
    from: FromDate(date: day('10.01')),
  );
  world.moveTo('12.01 12:00');
  final outcome = await world.edit(
    plan,
    draft(clock(['9:00'], dose: pills(3))),
    from: FromDate(date: day('15.01')),
  );
  expect(outcome.cancelsUpcomingFrom, isNull);
  world.moveTo('2.01 10:00');
  final versions = (await world.plan(plan)).versions;
  expect(
    [for (final one in versions.skip(1)) one.effectiveFrom],
    [at('10.01 0:00'), at('15.01 0:00')],
  );
  expect([for (final one in versions) ...one.cancels], isEmpty);
  return (world, plan);
}

/// Друга версия на същия план, записана направо, без `change`: за данни, които
/// идват от базата.
PlanVersion versionAfter(
  PlanVersion before, {
  required String id,
  required int changeNumber,
  required String from,
  String? recorded,
  Timetable? timetable,
}) => PlanVersion(
  id: PlanVersionId(id),
  plan: before.plan,
  changeNumber: changeNumber,
  effectiveFrom: at(from),
  zone: before.zone,
  status: before.status,
  mealNote: before.mealNote,
  timetable: timetable ?? before.timetable,
  recordedAt: at(recorded ?? from),
);

/// Същият график всеки ден в един час, но с друга доза; мястото е същото.
Timetable withDose(Timetable before, int count) {
  final rule = (before.phases.single as IntakePhase).rule as ClockRule;
  return Timetable(
    startDate: before.startDate,
    phases: [
      IntakePhase(
        end: (before.phases.single as IntakePhase).end,
        rule: ClockRule(
          days: rule.days,
          slots: [
            ClockSlot(
              id: rule.slots.single.id,
              at: rule.slots.single.at,
              dose: SameDose(dose: storedPills(count)),
            ),
          ],
        ),
      ),
    ],
  );
}
