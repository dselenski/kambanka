import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/drafts.dart';
import '../../acceptance/schedule/support/zones.dart';

/// Записани планове, написани на ръка: за проверката на самото обхождане,
/// преди да е намесен кодът на пакета.

/// Място с номер като часа си: „9:00“ или „сутрин“.
ClockSlot slotAt(String time, {String? id, int dose = 1}) => ClockSlot(
  id: SlotId(id ?? time),
  at: slotTime(time),
  dose: SameDose(dose: storedPills(dose)),
);

ClockRule storedClock(List<ClockSlot> slots, {Days days = const EveryDay()}) =>
    ClockRule(days: days, slots: slots);

/// През часове, които се повтарят, от първия час нататък.
FixedHoursRule storedHours(
  FixedInterval interval,
  String first, {
  required String countFrom,
  String mark = '',
  Dose? dose,
}) {
  final start = hour(first);
  final count = interval.hours < 24 ? 24 ~/ interval.hours : 1;
  return FixedHoursRule(
    interval: interval,
    firstTime: start,
    countFrom: at(countFrom),
    slots: [
      for (var i = 0; i < count; i++)
        TimedSlot(
          id: SlotId('$mark$i'),
          time: LocalTime((start.hour + i * interval.hours) % 24, start.minute),
          dose: dose ?? storedPills(1),
        ),
    ],
  );
}

Timetable timetable(
  String startDate,
  TimeRule rule, {
  PhaseEnd end = const NoEnd(),
}) => Timetable(
  startDate: day(startDate),
  phases: [IntakePhase(end: end, rule: rule)],
);

/// План с номер [id]: версиите му са по реда на записване.
Plan storedPlan(String id, List<PlanVersion> versions) => Plan(
  head: PlanHead(
    id: PlanId(id),
    person: person,
    subject: MedicineSubject(id: MedicineId('medicine-$id')),
    recordedAt: versions.first.recordedAt,
  ),
  versions: versions,
);

/// Версия [number] на план [plan], която важи от [from].
PlanVersion storedVersion(
  int number,
  String from,
  Timetable? timetable, {
  String plan = 'plan',
  String? recorded,
  PlanStatus status = PlanStatus.active,
  List<int> cancels = const [],
  int? position,
  String zone = sofia,
}) => PlanVersion(
  id: PlanVersionId('$plan-$number'),
  plan: PlanId(plan),
  changeNumber: number,
  effectiveFrom: at(from),
  cancels: [for (final one in cancels) PlanVersionId('$plan-$one')],
  zone: ZoneId(zone),
  status: status,
  sequence: position == null
      ? null
      : SequencePlace(id: const SequenceId('sequence'), position: position),
  timetable: timetable,
  recordedAt: at(recorded ?? from),
);

PlanSet storedSet(
  List<Plan> plans, {
  List<DayPartHours> hours = const [],
  List<PersonStop> stops = const [],
}) => PlanSet(plans: plans, activities: const [], hours: hours, stops: stops);

/// Отговор за приема на място [slot] в деня [date].
LastIntake answered(
  String date,
  String slot,
  LastIntakeState state, {
  String plan = 'plan',
  required String planned,
  String? recorded,
}) => LastIntake(
  plan: PlanId(plan),
  key: DatedKey(plan: PlanId(plan), date: day(date), slot: SlotId(slot)),
  plannedAt: at(planned),
  state: state,
  recordedAt: at(recorded ?? planned),
);

Taken taken(String when) => Taken(takenAt: at(when));
