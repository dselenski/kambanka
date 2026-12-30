import 'package:schedule/schedule.dart';

import 'zones.dart';

const person = PersonId('person-1');
const otherPerson = PersonId('person-2');
const pieces = DoseMeasure(kind: MeasureKind.piece);

/// Доза в бройни, както се въвежда: 1 или ½.
DraftDose pills(int numerator, [int denominator = 1]) => DraftAmountDose(
  numerator: numerator,
  denominator: denominator,
  measure: pieces,
);

/// Същата доза, както се записва.
Dose storedPills(int numerator, [int denominator = 1]) => AmountDose(
  amount: Fraction(numerator: numerator, denominator: denominator),
  measure: pieces,
);

const _parts = {
  'сутрин': DayPart.morning,
  'обед': DayPart.noon,
  'вечер': DayPart.evening,
  'преди лягане': DayPart.bedtime,
};

/// „9:00“ или „сутрин“.
SlotTime slotTime(String text) => switch (_parts[text]) {
  final part? => PartOfDay(part: part),
  null => ExactTime(time: hour(text)),
};

/// График по часовник. [doses] са по една за всеки час, иначе всички са [dose].
DraftClock clock(
  List<String> times, {
  DraftDose? dose,
  List<DraftDose>? doses,
  DraftDaysOf days = const DraftEveryDay(),
}) => DraftClock(
  days: days,
  slots: [
    for (final (index, time) in times.indexed)
      DraftSlot(
        at: slotTime(time),
        dose: DraftSameDose(dose: doses?[index] ?? dose ?? pills(1)),
      ),
  ],
);

/// През толкова часа от първия час.
DraftEveryHours everyHours(int hours, String first, {DraftDose? dose}) =>
    DraftEveryHours(
      everyMinutes: hours * 60,
      firstTime: hour(first),
      dose: dose ?? pills(1),
    );

DraftSinceLast sinceLast(int hours, {DraftDose? dose}) =>
    DraftSinceLast(everyMinutes: hours * 60, dose: dose ?? pills(1));

DraftAfterPrevious afterPrevious(int minutes, {DraftDose? dose}) =>
    DraftAfterPrevious(waitMinutes: minutes, dose: dose ?? pills(1));

DraftOnWeekdays onDays(Set<Weekday> weekdays) =>
    DraftOnWeekdays(weekdays: weekdays);

/// Чернова с една фаза. Планът, зоната и лекарството ги слага `World`.
PlanDraft draft(
  DraftRule rule, {
  DraftEnd end = const DraftNoEnd(),
  MealNote meal = MealNote.none,
  List<PlanConstraint> constraints = const [],
  Set<Chosen> chosen = const {},
  PersonId owner = person,
  PlanSubject? subject,
}) => draftOf(
  [DraftIntakes(end: end, rule: rule)],
  meal: meal,
  constraints: constraints,
  chosen: chosen,
  owner: owner,
  subject: subject,
);

/// Чернова с дадените фази.
PlanDraft draftOf(
  List<DraftPhase> phases, {
  bool repeats = false,
  MealNote meal = MealNote.none,
  List<PlanConstraint> constraints = const [],
  Set<Chosen> chosen = const {},
  PersonId owner = person,
  PlanSubject? subject,
}) => PlanDraft(
  person: owner,
  subject: subject,
  zone: const ZoneId(sofia),
  mealNote: meal,
  phases: phases,
  repeats: repeats,
  constraints: constraints,
  chosen: chosen,
);

/// Толкова дни прием и толкова почивка, отначало.
PlanDraft cycle(
  int intakeDays,
  int restDays,
  DraftRule rule, {
  Set<Chosen> chosen = const {},
}) => draftOf(
  [
    DraftIntakes(
      end: DraftDays(days: intakeDays),
      rule: rule,
    ),
    DraftRest(end: DraftDays(days: restDays)),
  ],
  repeats: true,
  chosen: chosen,
);

FourHours fourHours(
  String morning,
  String noon,
  String evening,
  String bedtime,
) => FourHours(
  morning: hour(morning),
  noon: hour(noon),
  evening: hour(evening),
  bedtime: hour(bedtime),
);

const weekend = {Weekday.saturday, Weekday.sunday};

/// Часове за частите от деня; без [restDay] почивният ден е като делничния.
HoursSet hoursSet(FourHours workday, {FourHours? restDay}) =>
    HoursSet(workday: workday, restDay: restDay ?? workday, restDays: weekend);

/// Началните часове на нов човек (AC1.4.1).
final startHours = hoursSet(fourHours('8:00', '13:00', '20:00', '22:00'));
