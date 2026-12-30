// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/schedule_rules.dart';

import '../acceptance/schedule/support/drafts.dart';
import '../acceptance/schedule/support/zones.dart';

/// Записани данни за малките тестове на правилата, направени направо, без
/// `change`: така се вижда само смятането.
const plan1 = PlanId('план-1');
const plan2 = PlanId('план-2');
const plan3 = PlanId('план-3');

ClockSlot slot(
  String at, {
  String id = 'място-1',
  int dose = 1,
  List<int>? byDay,
  Set<Weekday>? weekdays,
}) => ClockSlot(
  id: SlotId(id),
  at: slotTime(at),
  dose: byDay == null
      ? SameDose(dose: storedPills(dose))
      : DoseByDay(doses: [for (final one in byDay) storedPills(one)]),
  weekdays: weekdays,
);

/// Места в тези часове, с номера `място-1` нататък.
ClockRule atTimes(
  List<String> times, {
  Days days = const EveryDay(),
  int dose = 1,
  String prefix = 'място',
}) => ClockRule(
  days: days,
  slots: [
    for (final (index, time) in times.indexed)
      slot(time, id: '$prefix-${index + 1}', dose: dose),
  ],
);

DoseSlot doseSlot({String id = 'място-1', int dose = 1}) =>
    DoseSlot(id: SlotId(id), dose: storedPills(dose));

FixedHoursRule fixed(
  FixedInterval interval,
  List<String> times, {
  required String from,
  String prefix = 'място',
  int dose = 1,
}) => FixedHoursRule(
  interval: interval,
  firstTime: hour(times.first),
  countFrom: at(from),
  slots: [
    for (final (index, time) in times.indexed)
      TimedSlot(
        id: SlotId('$prefix-${index + 1}'),
        time: hour(time),
        dose: storedPills(dose),
      ),
  ],
);

ElapsedHoursRule elapsed(
  int hours, {
  required String from,
  int ordinal = 1,
  int dose = 1,
}) => ElapsedHoursRule(
  everyMinutes: hours * 60,
  firstTime: hour(from.split(' ').last),
  countFrom: at(from),
  startOrdinal: ordinal,
  slot: doseSlot(dose: dose),
);

SinceLastRule since(int hours, {String? from, int dose = 1}) => SinceLastRule(
  everyMinutes: hours * 60,
  countFrom: from == null ? null : at(from),
  slot: doseSlot(dose: dose),
);

AfterPreviousRule after(int minutes, {int dose = 1}) => AfterPreviousRule(
  waitMinutes: minutes,
  slot: doseSlot(dose: dose),
);

/// График с една фаза от [start].
Timetable single(
  TimeRule rule, {
  String start = '1.01',
  PhaseEnd end = const NoEnd(),
}) => Timetable(
  startDate: day(start),
  phases: [IntakePhase(end: end, rule: rule)],
);

PlanVersion version(
  Timetable? timetable, {
  int number = 1,
  PlanId plan = plan1,
  String from = '1.01 0:00',
  String? recorded,
  PlanStatus status = PlanStatus.active,
  String zone = sofia,
  (String, int)? sequence,
  List<PlanVersion> cancels = const [],
}) => PlanVersion(
  id: versionId(number, plan),
  plan: plan,
  changeNumber: number,
  effectiveFrom: at(from),
  cancels: [for (final one in cancels) one.id],
  zone: ZoneId(zone),
  status: status,
  sequence: switch (sequence) {
    null => null,
    (final id, final position) => SequencePlace(
      id: SequenceId(id),
      position: position,
    ),
  },
  timetable: timetable,
  recordedAt: at(recorded ?? from),
);

PlanVersionId versionId(int number, [PlanId plan = plan1]) =>
    PlanVersionId('${plan.value}, версия-$number');

/// Правилата върху тези версии на един човек.
ScheduleRules rulesOf(
  List<PlanVersion> versions, {
  List<LastIntake> last = const [],
  List<DayPartHours> hours = const [],
  List<PersonStop> stops = const [],
  ZoneSource zones = const TestZones(),
}) => createRules(
  plans: PlanSet(
    plans: [
      for (final id in {for (final one in versions) one.plan})
        Plan(
          head: PlanHead(
            id: id,
            person: person,
            subject: MedicineSubject(id: MedicineId('лекарство ${id.value}')),
            recordedAt: versions.first.recordedAt,
          ),
          versions: [
            for (final one in versions)
              if (one.plan == id) one,
          ],
        ),
    ],
    activities: const [],
    hours: hours,
    stops: stops,
  ),
  last: LastIntakes(intakes: last),
  zones: zones,
);

/// Правилата за един план с една версия.
ScheduleRules rulesFor(TimeRule rule, {String start = '1.01', PhaseEnd? end}) =>
    rulesOf([version(single(rule, start: start, end: end ?? const NoEnd()))]);

DayPartHours hoursFrom(String from, HoursSet hours, {int number = 1}) =>
    DayPartHours(
      id: DayPartHoursId('часове-$number'),
      person: person,
      changeNumber: number,
      effectiveFrom: at(from),
      hours: hours,
      recordedAt: at(from),
    );

PersonStop hidden(String from, [String? until]) => PersonStop(
  id: const PersonStopId('спиране-1'),
  person: person,
  stoppedFrom: at(from),
  resumedFrom: until == null ? null : at(until),
  recordedAt: at(from),
);

DatedKey dated(String date, {PlanId plan = plan1, String id = 'място-1'}) =>
    DatedKey(plan: plan, date: day(date), slot: SlotId(id));

NumberedKey numbered(int ordinal, [PlanId plan = plan1]) =>
    NumberedKey(plan: plan, ordinal: ordinal);

LastIntake entry(
  DueKey key,
  String planned,
  LastIntakeState state, {
  String? recorded,
  int number = 1,
}) => LastIntake(
  plan: key.plan,
  key: key,
  version: versionId(number, key.plan),
  plannedAt: at(planned),
  state: state,
  recordedAt: at(recorded ?? planned),
);

Taken taken(String when) => Taken(takenAt: at(when));

/// Приемите за период като „5.01 9:00“, а с [doses] и дозата.
List<String> times(
  ScheduleRules rules,
  String from,
  String to, {
  bool doses = false,
}) => shown(rules.intakes(at(from), at(to)), doses: doses);

List<String> shown(IntakeForecast forecast, {bool doses = false}) => [
  for (final one in forecast.intakes)
    [
      local(one.plannedAt),
      if (doses) (one.dose! as AmountDose).amount.numerator,
    ].join(' x'),
];

/// Един и същ час на всяка от датите.
List<String> each(Iterable<String> dates, String time) => [
  for (final one in dates) '$one $time',
];
