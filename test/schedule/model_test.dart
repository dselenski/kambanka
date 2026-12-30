@Tags(['u2'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

const _plan = PlanId('план-1');
const _otherPlan = PlanId('план-2');
const _person = PersonId('човек-1');
const _otherPerson = PersonId('човек-2');
const _version = PlanVersionId('версия-1');
const _otherVersion = PlanVersionId('версия-2');
const _slot = SlotId('място-1');
const _otherSlot = SlotId('място-2');
const _sofia = ZoneId('Europe/Sofia');
const _tokyo = ZoneId('Asia/Tokyo');
const _nine = Moment(1799737200000);
const _ten = Moment(1799740800000);
const _at915 = LocalTime(9, 15);
const _at2140 = LocalTime(21, 40);
final _day = LocalDate(2027, 1, 12);
final _nextDay = LocalDate(2027, 1, 13);

const _pieces = DoseMeasure(kind: MeasureKind.piece);
const _drops = DoseMeasure(kind: MeasureKind.own, text: 'мярка-1');

Dose _amount(int numerator) => AmountDose(
  amount: Fraction(numerator: numerator, denominator: 7),
  measure: _drops,
);
SlotDetails _leftEye() => SlotDetails(bodySites: ['ляво око']);
ClockSlot _clockSlot() => ClockSlot(
  id: _slot,
  at: const ExactTime(time: _at915),
);
TimedSlot _timedSlot() => TimedSlot(id: _slot, time: _at915);
DoseSlot _doseSlot() => DoseSlot(id: _slot, dose: _amount(3));
DoseSlot _otherDoseSlot() => DoseSlot(id: _slot, dose: _amount(5));
Phase _phase() => IntakePhase(
  end: const NoEnd(),
  rule: ClockRule(days: const EveryDay(), slots: [_clockSlot()]),
);
Phase _fiveDays() => IntakePhase(
  end: DaysEnd(days: 5),
  rule: AsNeededRule(slot: _doseSlot()),
);
Phase _rest() => RestPhase(end: DaysEnd(days: 7));
FourHours _hours(LocalTime morning) => FourHours(
  morning: morning,
  noon: const LocalTime(13, 0),
  evening: const LocalTime(20, 0),
  bedtime: const LocalTime(22, 0),
);
HoursSet _hoursSet(LocalTime morning) => HoursSet(
  workday: _hours(morning),
  restDay: _hours(_at915),
  restDays: {Weekday.saturday, Weekday.sunday},
);
PlanHead _head({PlanId id = _plan}) => PlanHead(
  id: id,
  person: _person,
  subject: const MedicineSubject(id: MedicineId('лекарство-1')),
  recordedAt: _nine,
);
DraftPhase _draftPhase() =>
    const DraftIntakes(end: DraftNoEnd(), rule: DraftAsNeeded());
PlanDraft _draft({ZoneId zone = _sofia}) =>
    PlanDraft(person: _person, zone: zone, phases: [_draftPhase()]);
DueKey _key(int ordinal) => NumberedKey(plan: _plan, ordinal: ordinal);
DueIntake _due({DueKey? key}) => DueIntake(
  key: key ?? _key(1),
  version: _version,
  plannedAt: _nine,
  zone: _sofia,
);
LastIntake _last({LastIntakeState state = const Waiting()}) =>
    LastIntake(plan: _plan, state: state, recordedAt: _nine);
FollowStep _step({int afterTaken = 10}) => FollowStep(
  key: _key(2),
  slot: _slot,
  plan: _otherPlan,
  version: _version,
  afterTakenMinutes: afterTaken,
  afterMissedMinutes: 10,
);

/// За всеки тип с данни: първият обект и по един, различен само в едно поле.
/// Прави се наново при всяко извикване, за да се сравняват отделни обекти.
Map<String, List<Object>> _samples() => {
  // Доза
  'Fraction': [
    Fraction(numerator: 1, denominator: 7),
    Fraction(numerator: 3, denominator: 7),
    Fraction(numerator: 1, denominator: 9),
  ],
  'DoseMeasure': [
    _drops,
    const DoseMeasure(kind: MeasureKind.other, text: 'мярка-1'),
    const DoseMeasure(kind: MeasureKind.own, text: 'мярка-2'),
    const DoseMeasure(kind: MeasureKind.own),
  ],
  'AmountDose': [
    _amount(3),
    _amount(5),
    AmountDose(
      amount: Fraction(numerator: 3, denominator: 7),
      measure: _pieces,
    ),
  ],
  'DoseAtIntake': [const DoseAtIntake()],
  'SameDose': [SameDose(dose: _amount(3)), const SameDose()],
  'DoseByDay': [
    DoseByDay(doses: [_amount(3), _amount(5)]),
    DoseByDay(doses: [_amount(5), _amount(3)]),
    DoseByDay(doses: [_amount(3)]),
  ],

  // Места
  'SlotDetails': [
    _leftEye(),
    SlotDetails(bodySites: ['ляво око', 'дясно око']),
    SlotDetails(action: SlotAction.apply, bodySites: ['ляво око']),
    const SlotDetails.none(),
  ],
  'ExactTime': [const ExactTime(time: _at915), const ExactTime(time: _at2140)],
  'PartOfDay': [
    const PartOfDay(part: DayPart.morning),
    const PartOfDay(part: DayPart.bedtime),
  ],
  'ClockSlot': [
    _clockSlot(),
    ClockSlot(
      id: _otherSlot,
      at: const ExactTime(time: _at915),
    ),
    ClockSlot(
      id: _slot,
      at: const PartOfDay(part: DayPart.morning),
    ),
    ClockSlot(
      id: _slot,
      at: const ExactTime(time: _at915),
      dose: SameDose(dose: _amount(3)),
    ),
    ClockSlot(
      id: _slot,
      at: const ExactTime(time: _at915),
      weekdays: {Weekday.friday},
    ),
    ClockSlot(
      id: _slot,
      at: const ExactTime(time: _at915),
      details: _leftEye(),
    ),
  ],
  'TimedSlot': [
    _timedSlot(),
    TimedSlot(id: _otherSlot, time: _at915),
    TimedSlot(id: _slot, time: _at2140),
    TimedSlot(id: _slot, time: _at915, dose: _amount(3)),
    TimedSlot(id: _slot, time: _at915, details: _leftEye()),
  ],
  'DoseSlot': [
    _doseSlot(),
    DoseSlot(id: _otherSlot, dose: _amount(3)),
    _otherDoseSlot(),
    DoseSlot(id: _slot, dose: _amount(3), details: _leftEye()),
  ],
  'DatedSlot': [
    DatedSlot(slot: _timedSlot(), dates: [_day, _nextDay]),
    DatedSlot(
      slot: TimedSlot(id: _slot, time: _at2140),
      dates: [_day, _nextDay],
    ),
    DatedSlot(slot: _timedSlot(), dates: [_day]),
  ],

  // Дни
  'EveryDay': [const EveryDay()],
  'OnWeekdays': [
    OnWeekdays(weekdays: {Weekday.monday, Weekday.friday}),
    OnWeekdays(weekdays: {Weekday.monday}),
  ],
  'EveryNDays': [
    EveryNDays(every: 37, anchorDate: _day),
    EveryNDays(every: 38, anchorDate: _day),
    EveryNDays(every: 37, anchorDate: _nextDay),
  ],
  'EveryNWeeks': [
    EveryNWeeks(every: 7, weekdays: {Weekday.monday}, anchorDate: _day),
    EveryNWeeks(every: 8, weekdays: {Weekday.monday}, anchorDate: _day),
    EveryNWeeks(every: 7, weekdays: {Weekday.sunday}, anchorDate: _day),
    EveryNWeeks(every: 7, weekdays: {Weekday.monday}, anchorDate: _nextDay),
  ],
  'EveryNMonths': [
    EveryNMonths(every: 7, anchorDate: _day),
    EveryNMonths(every: 8, anchorDate: _day),
    EveryNMonths(every: 7, anchorDate: _nextDay),
  ],

  // Правила
  'ClockRule': [
    ClockRule(days: const EveryDay(), slots: [_clockSlot()]),
    ClockRule(
      days: OnWeekdays(weekdays: {Weekday.monday}),
      slots: [_clockSlot()],
    ),
    ClockRule(days: const EveryDay(), slots: [_clockSlot(), _clockSlot()]),
  ],
  'FixedHoursRule': [
    for (final (interval, firstTime, countFrom, slots) in [
      (FixedInterval.h8, _at915, _nine, [_timedSlot()]),
      (FixedInterval.h12, _at915, _nine, [_timedSlot()]),
      (FixedInterval.h8, _at2140, _nine, [_timedSlot()]),
      (FixedInterval.h8, _at915, _ten, [_timedSlot()]),
      (FixedInterval.h8, _at915, _nine, [_timedSlot(), _timedSlot()]),
    ])
      FixedHoursRule(
        interval: interval,
        firstTime: firstTime,
        countFrom: countFrom,
        slots: slots,
      ),
  ],
  'ElapsedHoursRule': [
    for (final (every, firstTime, countFrom, startOrdinal, slot) in [
      (300, _at915, _nine, 41, _doseSlot()),
      (420, _at915, _nine, 41, _doseSlot()),
      (300, _at2140, _nine, 41, _doseSlot()),
      (300, _at915, _ten, 41, _doseSlot()),
      (300, _at915, _nine, 42, _doseSlot()),
      (300, _at915, _nine, 41, _otherDoseSlot()),
    ])
      ElapsedHoursRule(
        everyMinutes: every,
        firstTime: firstTime,
        countFrom: countFrom,
        startOrdinal: startOrdinal,
        slot: slot,
      ),
  ],
  'SinceLastRule': [
    SinceLastRule(everyMinutes: 480, countFrom: _nine, slot: _doseSlot()),
    SinceLastRule(everyMinutes: 540, countFrom: _nine, slot: _doseSlot()),
    SinceLastRule(everyMinutes: 480, slot: _doseSlot()),
    SinceLastRule(everyMinutes: 480, countFrom: _nine, slot: _otherDoseSlot()),
  ],
  'AfterPreviousRule': [
    AfterPreviousRule(waitMinutes: 17, slot: _doseSlot()),
    AfterPreviousRule(waitMinutes: 18, slot: _doseSlot()),
    AfterPreviousRule(waitMinutes: 17, slot: _otherDoseSlot()),
  ],
  'EventRule': [
    for (final (event, offset, start, end, slot) in [
      (const WakeUp(), -30, _at915, _at2140, _doseSlot()),
      (const Bedtime(), -30, _at915, _at2140, _doseSlot()),
      (const WakeUp(), 30, _at915, _at2140, _doseSlot()),
      (const WakeUp(), -30, null, _at2140, _doseSlot()),
      (const WakeUp(), -30, _at915, null, _doseSlot()),
      (const WakeUp(), -30, _at915, _at2140, _otherDoseSlot()),
    ])
      EventRule(
        event: event,
        offsetMinutes: offset,
        windowStart: start,
        windowEnd: end,
        slot: slot,
      ),
  ],
  'AsNeededRule': [
    AsNeededRule(slot: _doseSlot()),
    AsNeededRule(slot: _otherDoseSlot()),
  ],
  'DatesRule': [
    DatesRule(
      slots: [
        DatedSlot(slot: _timedSlot(), dates: [_day]),
      ],
    ),
    DatesRule(
      slots: [
        DatedSlot(slot: _timedSlot(), dates: [_nextDay]),
      ],
    ),
  ],
  'OtherIntake': [
    const OtherIntake(plan: _plan),
    const OtherIntake(plan: _otherPlan),
  ],
  'WakeUp': [const WakeUp()],
  'MealEvent': [
    const MealEvent(meal: Meal.breakfast),
    const MealEvent(meal: Meal.dinner),
  ],
  'Bedtime': [const Bedtime()],
  'FirstUnlock': [const FirstUnlock()],

  // Фази и край
  'IntakePhase': [
    _phase(),
    IntakePhase(
      end: DaysEnd(days: 7),
      rule: ClockRule(days: const EveryDay(), slots: [_clockSlot()]),
    ),
    IntakePhase(
      end: const NoEnd(),
      rule: AsNeededRule(slot: _doseSlot()),
    ),
  ],
  'RestPhase': [_rest(), RestPhase(end: DaysEnd(days: 8))],
  'NoEnd': [const NoEnd()],
  'CountEnd': [
    CountEnd(count: 29, countFrom: _nine),
    CountEnd(count: 30, countFrom: _nine),
    CountEnd(count: 29),
  ],
  'PackageEmptyEnd': [const PackageEmptyEnd()],
  'DaysEnd': [
    DaysEnd(days: 29, lastDate: _day),
    DaysEnd(days: 30, lastDate: _day),
    DaysEnd(days: 29),
  ],
  'DateEnd': [DateEnd(lastDate: _day), DateEnd(lastDate: _nextDay)],
  'Timetable': [
    Timetable(startDate: _day, phases: [_fiveDays(), _rest()]),
    Timetable(startDate: _nextDay, phases: [_fiveDays(), _rest()]),
    Timetable(startDate: _day, phases: [_rest(), _fiveDays()]),
    Timetable(startDate: _day, phases: [_fiveDays(), _rest()], repeats: true),
  ],

  // План и записи
  'PlanHead': [
    _head(),
    _head(id: _otherPlan),
    const PlanHead(
      id: _plan,
      person: _otherPerson,
      subject: MedicineSubject(id: MedicineId('лекарство-1')),
      recordedAt: _nine,
    ),
    const PlanHead(
      id: _plan,
      person: _person,
      subject: ActivitySubject(id: ActivityId('лекарство-1')),
      recordedAt: _nine,
    ),
    const PlanHead(
      id: _plan,
      person: _person,
      subject: MedicineSubject(id: MedicineId('лекарство-1')),
      recordedAt: _ten,
    ),
  ],
  'MedicineSubject': [
    const MedicineSubject(id: MedicineId('лекарство-1')),
    const MedicineSubject(id: MedicineId('лекарство-2')),
  ],
  'ActivitySubject': [
    const ActivitySubject(id: ActivityId('упражнение-1')),
    const ActivitySubject(id: ActivityId('упражнение-2')),
  ],
  'PlanVersion': [
    _planVersion(),
    _planVersion(id: _otherVersion),
    _planVersion(plan: _otherPlan),
    _planVersion(changeNumber: 44),
    _planVersion(effectiveFrom: _ten),
    _planVersion(cancels: [_otherVersion]),
    _planVersion(zone: _tokyo),
    _planVersion(status: PlanStatus.paused),
    _planVersion(mealNote: MealNote.after),
    _planVersion(
      sequence: const SequencePlace(id: SequenceId('поредица-1'), position: 2),
    ),
    _planVersion(
      timetable: Timetable(startDate: _day, phases: [_phase()]),
    ),
    _planVersion(constraints: [MaxPerDay(count: 3)]),
    _planVersion(recordedAt: _ten),
  ],
  'SequencePlace': [
    const SequencePlace(id: SequenceId('поредица-1'), position: 2),
    const SequencePlace(id: SequenceId('поредица-2'), position: 2),
    const SequencePlace(id: SequenceId('поредица-1'), position: 3),
  ],
  'DistanceFromPlan': [
    DistanceFromPlan(other: _plan, minutes: 120),
    DistanceFromPlan(other: _otherPlan, minutes: 120),
    DistanceFromPlan(other: _plan, minutes: 121),
  ],
  'MaxPerDay': [MaxPerDay(count: 3), MaxPerDay(count: 4)],
  'MinBetween': [MinBetween(minutes: 360), MinBetween(minutes: 361)],
  'OnTimeWindow': [OnTimeWindow(minutes: 45), OnTimeWindow(minutes: 46)],
  'Activity': [
    for (final (id, person, kind, name, instructions, recordedAt) in [
      ('у-1', _person, ActivityKind.exercise, 'Упражнение 1', 'бавно', _nine),
      ('у-2', _person, ActivityKind.exercise, 'Упражнение 1', 'бавно', _nine),
      (
        'у-1',
        _otherPerson,
        ActivityKind.exercise,
        'Упражнение 1',
        'бавно',
        _nine,
      ),
      ('у-1', _person, ActivityKind.therapy, 'Упражнение 1', 'бавно', _nine),
      ('у-1', _person, ActivityKind.exercise, 'Упражнение 2', 'бавно', _nine),
      ('у-1', _person, ActivityKind.exercise, 'Упражнение 1', null, _nine),
      ('у-1', _person, ActivityKind.exercise, 'Упражнение 1', 'бавно', _ten),
    ])
      Activity(
        id: ActivityId(id),
        person: person,
        kind: kind,
        name: name,
        instructions: instructions,
        recordedAt: recordedAt,
      ),
  ],
  'PersonStop': [
    for (final (id, person, stoppedFrom, resumedFrom, recordedAt) in [
      ('с-1', _person, _nine, _ten, _nine),
      ('с-2', _person, _nine, _ten, _nine),
      ('с-1', _otherPerson, _nine, _ten, _nine),
      ('с-1', _person, _ten, _ten, _nine),
      ('с-1', _person, _nine, null, _nine),
      ('с-1', _person, _nine, _ten, _ten),
    ])
      PersonStop(
        id: PersonStopId(id),
        person: person,
        stoppedFrom: stoppedFrom,
        resumedFrom: resumedFrom,
        recordedAt: recordedAt,
      ),
  ],
  'DayPartHours': [
    for (final (id, person, number, from, morning, recordedAt) in [
      ('ч-1', _person, 43, _nine, _at915, _nine),
      ('ч-2', _person, 43, _nine, _at915, _nine),
      ('ч-1', _otherPerson, 43, _nine, _at915, _nine),
      ('ч-1', _person, 44, _nine, _at915, _nine),
      ('ч-1', _person, 43, _ten, _at915, _nine),
      ('ч-1', _person, 43, _nine, _at2140, _nine),
      ('ч-1', _person, 43, _nine, _at915, _ten),
    ])
      DayPartHours(
        id: DayPartHoursId(id),
        person: person,
        changeNumber: number,
        effectiveFrom: from,
        hours: _hoursSet(morning),
        recordedAt: recordedAt,
      ),
  ],
  'HoursSet': [
    _hoursSet(_at915),
    _hoursSet(_at2140),
    HoursSet(
      workday: _hours(_at915),
      restDay: _hours(_at2140),
      restDays: {Weekday.saturday, Weekday.sunday},
    ),
    HoursSet(
      workday: _hours(_at915),
      restDay: _hours(_at915),
      restDays: {Weekday.sunday},
    ),
  ],
  'FourHours': [
    for (final (morning, noon, evening, bedtime) in [
      (_at915, _at915, _at915, _at915),
      (_at2140, _at915, _at915, _at915),
      (_at915, _at2140, _at915, _at915),
      (_at915, _at915, _at2140, _at915),
      (_at915, _at915, _at915, _at2140),
    ])
      FourHours(
        morning: morning,
        noon: noon,
        evening: evening,
        bedtime: bedtime,
      ),
  ],

  // Вход
  'Plan': [
    Plan(head: _head(), versions: [_planVersion()]),
    Plan(
      head: _head(id: _otherPlan),
      versions: [_planVersion()],
    ),
    Plan(
      head: _head(),
      versions: [_planVersion(id: _otherVersion)],
    ),
  ],
  'PlanSet': [
    _planSet(),
    _planSet(
      plans: [
        Plan(head: _head(), versions: [_planVersion()]),
      ],
    ),
    _planSet(
      activities: [
        const Activity(
          id: ActivityId('у-1'),
          person: _person,
          kind: ActivityKind.exercise,
          name: 'Упражнение 1',
          recordedAt: _nine,
        ),
      ],
    ),
    _planSet(
      hours: [
        DayPartHours(
          id: const DayPartHoursId('ч-1'),
          person: _person,
          changeNumber: 1,
          effectiveFrom: _nine,
          hours: _hoursSet(_at915),
          recordedAt: _nine,
        ),
      ],
    ),
    _planSet(
      stops: [
        const PersonStop(
          id: PersonStopId('с-1'),
          person: _person,
          stoppedFrom: _nine,
          recordedAt: _nine,
        ),
      ],
    ),
  ],
  'LastIntake': [
    for (final (plan, key, version, plannedAt, state, recorded, countFrom) in [
      (_plan, 1, _version, _nine, const Skipped(), _nine, _nine),
      (_otherPlan, 1, _version, _nine, const Skipped(), _nine, _nine),
      (_plan, null, _version, _nine, const Skipped(), _nine, _nine),
      (_plan, 1, null, _nine, const Skipped(), _nine, _nine),
      (_plan, 1, _version, null, const Skipped(), _nine, _nine),
      (_plan, 1, _version, _nine, const Snoozed(), _nine, _nine),
      (_plan, 1, _version, _nine, const Skipped(), _ten, _nine),
      (_plan, 1, _version, _nine, const Skipped(), _nine, null),
    ])
      LastIntake(
        plan: plan,
        key: key == null ? null : _key(key),
        version: version,
        plannedAt: plannedAt,
        state: state,
        recordedAt: recorded,
        countFrom: countFrom,
      ),
  ],
  'Waiting': [const Waiting()],
  'Snoozed': [const Snoozed()],
  'Taken': [const Taken(takenAt: _nine), const Taken(takenAt: _ten)],
  'Skipped': [const Skipped()],
  'NoAnswer': [const NoAnswer(), const NoAnswer(late: true)],
  'LastIntakes': [
    LastIntakes(intakes: [_last()]),
    LastIntakes(intakes: [_last(state: const Skipped())]),
  ],
  'ZoneOffset': [
    const ZoneOffset(from: _nine, seconds: 7200),
    const ZoneOffset(from: _ten, seconds: 7200),
    const ZoneOffset(from: _nine, seconds: 10800),
  ],
  'ZoneChanges': [
    for (final (zone, seconds, from, until) in [
      (_sofia, 7200, _nine, _ten),
      (_tokyo, 7200, _nine, _ten),
      (_sofia, 10800, _nine, _ten),
      (_sofia, 7200, _ten, _ten),
      (_sofia, 7200, _nine, _nine),
    ])
      ZoneChanges(
        zone: zone,
        offsets: [ZoneOffset(from: _nine, seconds: seconds)],
        coversFrom: from,
        coversUntil: until,
      ),
  ],

  // Чернова
  'PlanDraft': [
    _draft(),
    PlanDraft(
      plan: _plan,
      person: _person,
      zone: _sofia,
      phases: [_draftPhase()],
    ),
    PlanDraft(person: _otherPerson, zone: _sofia, phases: [_draftPhase()]),
    PlanDraft(
      person: _person,
      subject: const MedicineSubject(id: MedicineId('лекарство-1')),
      zone: _sofia,
      phases: [_draftPhase()],
    ),
    _draft(zone: _tokyo),
    PlanDraft(
      person: _person,
      zone: _sofia,
      mealNote: MealNote.after,
      phases: [_draftPhase()],
    ),
    PlanDraft(person: _person, zone: _sofia, phases: const []),
    PlanDraft(
      person: _person,
      zone: _sofia,
      phases: [_draftPhase()],
      repeats: true,
    ),
    PlanDraft(
      person: _person,
      zone: _sofia,
      phases: [_draftPhase()],
      constraints: [MaxPerDay(count: 3)],
    ),
    PlanDraft(
      person: _person,
      zone: _sofia,
      phases: [_draftPhase()],
      chosen: {Chosen.times},
    ),
  ],
  'DraftIntakes': [
    _draftPhase(),
    const DraftIntakes(end: DraftPackageEmpty(), rule: DraftAsNeeded()),
    const DraftIntakes(end: DraftNoEnd(), rule: DraftSinceLast()),
  ],
  'DraftRest': [
    const DraftRest(end: DraftDays(days: 7)),
    const DraftRest(end: DraftDays()),
  ],
  'DraftNoEnd': [const DraftNoEnd()],
  'DraftCount': [const DraftCount(count: 29), const DraftCount()],
  'DraftPackageEmpty': [const DraftPackageEmpty()],
  'DraftDays': [const DraftDays(days: 29), const DraftDays()],
  'DraftDate': [DraftDate(lastDate: _day), const DraftDate()],
  'DraftClock': [
    DraftClock(days: const DraftEveryDay(), slots: [DraftSlot()]),
    DraftClock(days: DraftOnWeekdays(), slots: [DraftSlot()]),
    DraftClock(days: const DraftEveryDay(), slots: const []),
  ],
  'DraftEveryHours': [
    const DraftEveryHours(everyMinutes: 480, firstTime: _at915),
    const DraftEveryHours(firstTime: _at915),
    const DraftEveryHours(everyMinutes: 480),
    const DraftEveryHours(
      everyMinutes: 480,
      firstTime: _at915,
      dose: DraftDoseAtIntake(),
    ),
    DraftEveryHours(everyMinutes: 480, firstTime: _at915, details: _leftEye()),
  ],
  'DraftSinceLast': [
    const DraftSinceLast(everyMinutes: 480),
    const DraftSinceLast(),
    const DraftSinceLast(everyMinutes: 480, dose: DraftDoseAtIntake()),
    DraftSinceLast(everyMinutes: 480, details: _leftEye()),
  ],
  'DraftAfterPrevious': [
    const DraftAfterPrevious(waitMinutes: 17),
    const DraftAfterPrevious(),
    const DraftAfterPrevious(waitMinutes: 17, dose: DraftDoseAtIntake()),
    DraftAfterPrevious(waitMinutes: 17, details: _leftEye()),
  ],
  'DraftEvent': [
    const DraftEvent(),
    const DraftEvent(event: WakeUp()),
    const DraftEvent(offsetMinutes: -30),
    const DraftEvent(windowStart: _at915),
    const DraftEvent(windowEnd: _at915),
    const DraftEvent(dose: DraftDoseAtIntake()),
    DraftEvent(details: _leftEye()),
  ],
  'DraftAsNeeded': [
    const DraftAsNeeded(),
    const DraftAsNeeded(dose: DraftDoseAtIntake()),
    DraftAsNeeded(details: _leftEye()),
  ],
  'DraftDates': [
    DraftDates(
      slots: [
        DraftDatedSlot(dates: [_day]),
      ],
    ),
    DraftDates(slots: const []),
  ],
  'DraftDatedSlot': [
    DraftDatedSlot(time: _at915, dates: [_day]),
    DraftDatedSlot(dates: [_day]),
    DraftDatedSlot(time: _at915, dates: [_nextDay]),
    DraftDatedSlot(
      time: _at915,
      dates: [_day],
      dose: const DraftDoseAtIntake(),
    ),
    DraftDatedSlot(time: _at915, dates: [_day], details: _leftEye()),
  ],
  'DraftEveryDay': [const DraftEveryDay()],
  'DraftOnWeekdays': [
    DraftOnWeekdays(weekdays: {Weekday.monday}),
    DraftOnWeekdays(),
  ],
  'DraftEveryNDays': [
    DraftEveryNDays(every: 37, anchorDate: _day),
    DraftEveryNDays(anchorDate: _day),
    const DraftEveryNDays(every: 37),
  ],
  'DraftEveryNWeeks': [
    DraftEveryNWeeks(every: 7, weekdays: {Weekday.monday}, anchorDate: _day),
    DraftEveryNWeeks(weekdays: {Weekday.monday}, anchorDate: _day),
    DraftEveryNWeeks(every: 7, anchorDate: _day),
    DraftEveryNWeeks(every: 7, weekdays: {Weekday.monday}),
  ],
  'DraftEveryNMonths': [
    DraftEveryNMonths(every: 7, anchorDate: _day),
    DraftEveryNMonths(anchorDate: _day),
    const DraftEveryNMonths(every: 7),
  ],
  'DraftSlot': [
    DraftSlot(),
    DraftSlot(at: const ExactTime(time: _at915)),
    DraftSlot(dose: DraftDoseByDay(doses: const [])),
    DraftSlot(weekdays: {Weekday.friday}),
    DraftSlot(details: _leftEye()),
  ],
  'DraftSameDose': [
    const DraftSameDose(),
    const DraftSameDose(dose: DraftDoseAtIntake()),
  ],
  'DraftDoseByDay': [
    DraftDoseByDay(doses: const [DraftNoDose(), DraftDoseAtIntake()]),
    DraftDoseByDay(doses: const [DraftDoseAtIntake(), DraftNoDose()]),
  ],
  'DraftNoDose': [const DraftNoDose()],
  'DraftDoseAtIntake': [const DraftDoseAtIntake()],
  'DraftAmountDose': [
    const DraftAmountDose(numerator: 37, denominator: 7, measure: _pieces),
    const DraftAmountDose(denominator: 7, measure: _pieces),
    const DraftAmountDose(numerator: 37, measure: _pieces),
    const DraftAmountDose(numerator: 37, denominator: 7),
  ],

  // Промени
  'CreatePlans': [
    CreatePlans(drafts: [_draft()], firstAt: _nine, phoneZone: _sofia),
    CreatePlans(drafts: const [], firstAt: _nine, phoneZone: _sofia),
    CreatePlans(drafts: [_draft()], phoneZone: _sofia),
    CreatePlans(drafts: [_draft()], firstAt: _nine, phoneZone: _tokyo),
  ],
  'EditPlan': [
    for (final (plan, draftZone, from, firstAt, phoneZone) in [
      (_plan, _sofia, const FromToday(), _nine, _sofia),
      (_otherPlan, _sofia, const FromToday(), _nine, _sofia),
      (_plan, _tokyo, const FromToday(), _nine, _sofia),
      (_plan, _sofia, const FromTomorrow(), _nine, _sofia),
      (_plan, _sofia, const FromToday(), null, _sofia),
      (_plan, _sofia, const FromToday(), _nine, _tokyo),
    ])
      EditPlan(
        plan: plan,
        draft: _draft(zone: draftZone),
        from: from,
        firstAt: firstAt,
        phoneZone: phoneZone,
      ),
  ],
  'EditSequence': [
    for (final (plan, drafts, from, phoneZone) in [
      (_plan, [_draft()], const FromToday(), _sofia),
      (_otherPlan, [_draft()], const FromToday(), _sofia),
      (_plan, [_draft(), _draft()], const FromToday(), _sofia),
      (_plan, [_draft()], const FromTomorrow(), _sofia),
      (_plan, [_draft()], const FromToday(), _tokyo),
    ])
      EditSequence(
        plan: plan,
        drafts: drafts,
        from: from,
        phoneZone: phoneZone,
      ),
  ],
  'LeaveSequence': [
    for (final (plan, draft, from, firstAt, phoneZone) in [
      (_plan, _draft(), const FromToday(), _nine, _sofia),
      (_otherPlan, _draft(), const FromToday(), _nine, _sofia),
      (_plan, null, const FromToday(), _nine, _sofia),
      (_plan, _draft(), const FromTomorrow(), _nine, _sofia),
      (_plan, _draft(), const FromToday(), null, _sofia),
      (_plan, _draft(), const FromToday(), _nine, _tokyo),
    ])
      LeaveSequence(
        plan: plan,
        draft: draft,
        from: from,
        firstAt: firstAt,
        phoneZone: phoneZone,
      ),
  ],
  'PausePlan': [
    const PausePlan(plan: _plan, phoneZone: _sofia),
    const PausePlan(plan: _otherPlan, phoneZone: _sofia),
    const PausePlan(plan: _plan, phoneZone: _tokyo),
  ],
  'ResumePlan': [
    const ResumePlan(plan: _plan, firstAt: _nine, phoneZone: _sofia),
    const ResumePlan(plan: _otherPlan, firstAt: _nine, phoneZone: _sofia),
    const ResumePlan(plan: _plan, phoneZone: _sofia),
    const ResumePlan(plan: _plan, firstAt: _nine, phoneZone: _tokyo),
  ],
  'StopPlan': [
    const StopPlan(plan: _plan, phoneZone: _sofia),
    const StopPlan(plan: _otherPlan, phoneZone: _sofia),
    const StopPlan(plan: _plan, phoneZone: _tokyo),
  ],
  'SetFirstTime': [
    const SetFirstTime(plan: _plan, firstAt: _nine, phoneZone: _sofia),
    const SetFirstTime(plan: _otherPlan, firstAt: _nine, phoneZone: _sofia),
    const SetFirstTime(plan: _plan, firstAt: _ten, phoneZone: _sofia),
    const SetFirstTime(plan: _plan, firstAt: _nine, phoneZone: _tokyo),
  ],
  'NewPerson': [
    const NewPerson(person: _person, phoneZone: _sofia),
    const NewPerson(person: _otherPerson, phoneZone: _sofia),
    const NewPerson(person: _person, phoneZone: _tokyo),
  ],
  'ChangeHours': [
    ChangeHours(person: _person, hours: _hoursSet(_at915), phoneZone: _sofia),
    ChangeHours(
      person: _otherPerson,
      hours: _hoursSet(_at915),
      phoneZone: _sofia,
    ),
    ChangeHours(person: _person, hours: _hoursSet(_at2140), phoneZone: _sofia),
    ChangeHours(person: _person, hours: _hoursSet(_at915), phoneZone: _tokyo),
  ],
  'HidePerson': [
    const HidePerson(person: _person, phoneZone: _sofia),
    const HidePerson(person: _otherPerson, phoneZone: _sofia),
    const HidePerson(person: _person, phoneZone: _tokyo),
  ],
  'ShowPerson': [
    const ShowPerson(person: _person, phoneZone: _sofia),
    const ShowPerson(person: _otherPerson, phoneZone: _sofia),
    const ShowPerson(person: _person, phoneZone: _tokyo),
  ],
  'FromToday': [const FromToday()],
  'FromTomorrow': [const FromTomorrow()],
  'FromDate': [FromDate(date: _day), FromDate(date: _nextDay)],

  // Отговори
  'ChangeOutcome': [
    ChangeOutcome(records: const [], problems: const []),
    ChangeOutcome(records: [_head()], problems: const []),
    ChangeOutcome(
      records: const [],
      problems: [ScheduleProblem(code: ProblemCode.noDays, field: 'days')],
    ),
    ChangeOutcome(records: const [], problems: const [], effectiveFrom: _nine),
    ChangeOutcome(
      records: const [],
      problems: const [],
      suggestedFirstAt: _nine,
    ),
    ChangeOutcome(
      records: const [],
      problems: const [],
      affectedPlans: [_plan],
    ),
    ChangeOutcome(records: const [], problems: const [], movedToNextDay: true),
    ChangeOutcome(
      records: const [],
      problems: const [],
      cancelsUpcomingFrom: _nine,
    ),
    ChangeOutcome(
      records: const [],
      problems: const [],
      sequenceFinishesOld: true,
    ),
  ],
  'ScheduleProblem': [
    ScheduleProblem(code: ProblemCode.noDays, field: 'days'),
    ScheduleProblem(code: ProblemCode.noTimes, field: 'days'),
    ScheduleProblem(code: ProblemCode.noDays, field: 'count'),
    ScheduleProblem(code: ProblemCode.noDays, field: 'days', draft: 1),
    ScheduleProblem(
      code: ProblemCode.noDays,
      field: 'days',
      range: const NumberRange(min: 1, max: 365),
    ),
    ScheduleProblem(code: ProblemCode.noDays, field: 'days', plans: [_plan]),
    ScheduleProblem(code: ProblemCode.noDays, field: 'days', slots: [_slot]),
    ScheduleProblem(code: ProblemCode.noDays, field: 'days', draftSlots: [2]),
  ],
  'NumberRange': [
    const NumberRange(min: 1, max: 365),
    const NumberRange(min: 2, max: 365),
    const NumberRange(min: 1, max: 366),
    const NumberRange(min: 1, max: 365, isAboveMin: true),
  ],
  'DateRange': [
    DateRange(min: _day, max: _nextDay),
    DateRange(min: _day, max: _day),
    DateRange(min: _nextDay, max: _nextDay),
  ],
  'IntakeForecast': [
    IntakeForecast(intakes: [_due()], notComputed: const []),
    IntakeForecast(intakes: const [], notComputed: const []),
    IntakeForecast(intakes: [_due()], expired: [_due()], notComputed: const []),
    IntakeForecast(
      intakes: [_due()],
      notComputed: const [
        NotComputed(plan: _plan, reason: NotComputedReason.eventRule),
      ],
    ),
  ],
  'NotComputed': [
    const NotComputed(plan: _plan, reason: NotComputedReason.eventRule),
    const NotComputed(plan: _otherPlan, reason: NotComputedReason.eventRule),
    const NotComputed(plan: _plan, reason: NotComputedReason.searchLimit),
  ],
  'DueIntake': [
    _due(),
    _due(key: _key(2)),
    const DueIntake(
      key: NumberedKey(plan: _plan, ordinal: 1),
      version: _otherVersion,
      plannedAt: _nine,
      zone: _sofia,
    ),
    const DueIntake(
      key: NumberedKey(plan: _plan, ordinal: 1),
      version: _version,
      plannedAt: _ten,
      zone: _sofia,
    ),
    const DueIntake(
      key: NumberedKey(plan: _plan, ordinal: 1),
      version: _version,
      plannedAt: _nine,
      zone: _tokyo,
    ),
    for (final (slot, planDate, setTime, dose, next, startedBy, rule) in [
      (_slot, null, null, null, null, null, null),
      (null, _day, null, null, null, null, null),
      (null, null, _at915, null, null, null, null),
      (null, null, null, const DoseAtIntake(), null, null, null),
      (null, null, null, null, _ten, null, null),
      (null, null, null, null, null, _key(3), null),
      (null, null, null, null, null, null, _follow()),
    ])
      DueIntake(
        key: _key(1),
        version: _version,
        slot: slot,
        plannedAt: _nine,
        planDate: planDate,
        setTime: setTime,
        zone: _sofia,
        dose: dose,
        nextIntakeAt: next,
        startedBy: startedBy,
        followRule: rule,
      ),
  ],
  'SequenceFollow': [
    SequenceFollow(startsAfter: _key(1), steps: [_step()], endsBefore: _ten),
    SequenceFollow(startsAfter: _key(2), steps: [_step()], endsBefore: _ten),
    SequenceFollow(
      startsAfter: _key(1),
      steps: [_step(afterTaken: 11)],
      endsBefore: _ten,
    ),
    SequenceFollow(startsAfter: _key(1), steps: [_step()]),
  ],
  'IntervalFollow': [
    for (final (key, version, every, newBase, later, endsAt, remaining) in [
      (1, _version, 480, null, null, null, null),
      (2, _version, 480, null, null, null, null),
      (1, _otherVersion, 480, null, null, null, null),
      (1, _version, 540, null, null, null, null),
      (1, _version, 480, _nine, null, null, null),
      (1, _version, 480, null, _nine, null, null),
      (1, _version, 480, null, null, _ten, null),
      (1, _version, 480, null, null, null, 29),
    ])
      IntervalFollow(
        startsAfter: _key(key),
        version: version,
        everyMinutes: every,
        newBase: newBase == null ? null : (baseFrom: newBase, notBefore: _ten),
        later: later == null ? null : (from: later, version: _otherVersion),
        endsAt: endsAt,
        remaining: remaining,
      ),
  ],
  'FollowStep': [
    for (final (key, slot, plan, version, dose, taken, missed, next) in [
      (1, _slot, _plan, _version, null, 17, 18, null),
      (2, _slot, _plan, _version, null, 17, 18, null),
      (1, _otherSlot, _plan, _version, null, 17, 18, null),
      (1, _slot, _otherPlan, _version, null, 17, 18, null),
      (1, _slot, _plan, _otherVersion, null, 17, 18, null),
      (1, _slot, _plan, _version, const DoseAtIntake(), 17, 18, null),
      (1, _slot, _plan, _version, null, 19, 18, null),
      (1, _slot, _plan, _version, null, 17, 19, null),
      (1, _slot, _plan, _version, null, 17, 18, _ten),
    ])
      FollowStep(
        key: _key(key),
        slot: slot,
        plan: plan,
        version: version,
        dose: dose,
        afterTakenMinutes: taken,
        afterMissedMinutes: missed,
        nextIntakeAt: next,
      ),
  ],
};

FollowRule _follow() =>
    IntervalFollow(startsAfter: _key(1), version: _version, everyMinutes: 480);

PlanVersion _planVersion({
  PlanVersionId id = _version,
  PlanId plan = _plan,
  int changeNumber = 43,
  Moment effectiveFrom = _nine,
  List<PlanVersionId> cancels = const [],
  ZoneId zone = _sofia,
  PlanStatus status = PlanStatus.active,
  MealNote mealNote = MealNote.none,
  SequencePlace? sequence,
  Timetable? timetable,
  List<PlanConstraint> constraints = const [],
  Moment recordedAt = _nine,
}) => PlanVersion(
  id: id,
  plan: plan,
  changeNumber: changeNumber,
  effectiveFrom: effectiveFrom,
  cancels: cancels,
  zone: zone,
  status: status,
  mealNote: mealNote,
  sequence: sequence,
  timetable: timetable,
  constraints: constraints,
  recordedAt: recordedAt,
);

PlanSet _planSet({
  List<Plan> plans = const [],
  List<Activity> activities = const [],
  List<DayPartHours> hours = const [],
  List<PersonStop> stops = const [],
}) => PlanSet(plans: plans, activities: activities, hours: hours, stops: stops);

ElapsedHoursRule _elapsed(int everyMinutes) => ElapsedHoursRule(
  everyMinutes: everyMinutes,
  firstTime: _at915,
  countFrom: _nine,
  startOrdinal: 1,
  slot: _doseSlot(),
);

FixedHoursRule _everyEight(List<TimedSlot> slots) => FixedHoursRule(
  interval: FixedInterval.h8,
  firstTime: _at915,
  countFrom: _nine,
  slots: slots,
);

/// Версия с изчакване след предишното; без [position] не е в поредица.
PlanVersion _waiting(
  int waitMinutes, {
  int? position,
  List<Phase> before = const [],
}) => _planVersion(
  sequence: position == null
      ? null
      : SequencePlace(id: const SequenceId('поредица-1'), position: position),
  timetable: Timetable(
    startDate: _day,
    phases: [
      ...before,
      IntakePhase(
        end: const NoEnd(),
        rule: AfterPreviousRule(waitMinutes: waitMinutes, slot: _doseSlot()),
      ),
    ],
  ),
);

/// Създаването на [broken] е дефект с [code] в полето [field].
void _expectDefect(DefectCode code, String field, Object Function() broken) =>
    expect(
      broken,
      throwsA(
        isA<ScheduleDefectError>()
            .having((one) => one.code, 'код', code)
            .having((one) => one.field, 'поле', field),
      ),
    );

/// Типовете с данни от папката на общите типове, прочетени от кода.
Set<String> _dataTypes() => {
  for (final file in Directory(
    'packages/schedule/lib/src/model',
  ).listSync().whereType<File>())
    for (final match in RegExp(
      r'^final class (\w+) extends (\w+)',
      multiLine: true,
    ).allMatches(file.readAsStringSync()))
      // Ключът и грешката имат свои тестове за текста си.
      if (!{'DueKey', 'Error'}.contains(match[2])) match[1]!,
};

/// Малки тестове за общите типове. Писани са преди кода им.
void main() {
  test('примерите тук са за всеки тип с данни', () {
    expect(_samples().keys.toSet(), _dataTypes());
  });

  group('равенство по стойност', () {
    test('два отделни обекта с еднакви полета са равни', () {
      final first = _samples();
      final second = _samples();
      for (final name in first.keys) {
        for (final (index, value) in first[name]!.indexed) {
          expect(value, second[name]![index], reason: '$name, $index');
          expect(
            value.hashCode,
            second[name]![index].hashCode,
            reason: '$name, $index',
          );
        }
      }
    });

    test('разлика само в едно поле ги прави различни', () {
      _samples().forEach((name, values) {
        for (final (index, value) in values.indexed) {
          for (final other in values.skip(index + 1)) {
            expect(value == other, isFalse, reason: '$name, след $index');
          }
        }
      });
    });

    test('различни типове с еднакви полета не са равни', () {
      const DraftEnd days = DraftDays(days: 5);
      expect(days == const DraftCount(count: 5), isFalse);
      expect(const Waiting() == const Snoozed(), isFalse);
      expect(
        const ExactTime(time: _at915) == const PartOfDay(part: DayPart.noon),
        isFalse,
      );
    });

    test('редът важи при списък, но не и при множество', () {
      final weekdays = [Weekday.monday, Weekday.friday];
      final forward = OnWeekdays(weekdays: weekdays.toSet());
      final backward = OnWeekdays(weekdays: weekdays.reversed.toSet());
      expect(forward, backward);
      expect(forward.hashCode, backward.hashCode);
      expect(
        SlotDetails(bodySites: ['ляво', 'дясно']) ==
            SlotDetails(bodySites: ['дясно', 'ляво']),
        isFalse,
      );
    });
  });

  test('подаден списък или множество се преписва и не се променя', () {
    final sites = ['ляво око'];
    final details = SlotDetails(bodySites: sites);
    final weekdays = {Weekday.monday};
    final slot = ClockSlot(
      id: _slot,
      at: const ExactTime(time: _at915),
      weekdays: weekdays,
    );
    sites.add('дясно око');
    weekdays.add(Weekday.friday);

    expect(details.bodySites, ['ляво око']);
    expect(slot.weekdays, {Weekday.monday});
    expect(() => details.bodySites.add('друго'), throwsUnsupportedError);
    expect(() => slot.weekdays!.add(Weekday.friday), throwsUnsupportedError);
    expect(
      () =>
          _planSet().plans.add(Plan(head: _head(), versions: [_planVersion()])),
      throwsUnsupportedError,
    );
  });

  group('ключ на прием', () {
    final dated = DatedKey(plan: _plan, date: _day, slot: _slot);
    const numbered = NumberedKey(plan: _plan, ordinal: 41);

    test('текстът е по К1 и се чете обратно', () {
      expect('$dated', 'план-1|2027-01-12|място-1');
      expect('$numbered', 'план-1|#41');
      expect(DueKey.tryParse('$dated'), dated);
      expect(DueKey.tryParse('$numbered'), numbered);
      // Същият текст като ключа от част 1, докато тя още го ползва.
      expect('$dated', '${IntakeKey('план-1', _day, 'място-1')}');
    });

    test('друг текст не е ключ и не е изключение', () {
      for (final text in [
        '',
        '|',
        '||',
        'план-1',
        'план-1|2027-01-12',
        'план-1|2027-02-30|място-1',
        'план-1|2027-1-2|място-1',
        'план-1|2027-01-12|място-1|още',
        'план-1|2027-01-12|',
        '|2027-01-12|място-1',
        '|#1',
        'план-1|#',
        'план-1|41',
        'план-1|#0',
        'план-1|#-1',
        'план-1|#041',
        'план-1|#1.5',
        'план-1|#99999999999999999999999',
      ]) {
        expect(DueKey.tryParse(text), isNull, reason: text);
      }
    });

    test('еднаквите ключове са равни, различните не са', () {
      final keys = <DueKey>{
        dated,
        DatedKey(plan: _plan, date: _day, slot: _slot),
        DatedKey(plan: _otherPlan, date: _day, slot: _slot),
        DatedKey(plan: _plan, date: _nextDay, slot: _slot),
        DatedKey(plan: _plan, date: _day, slot: _otherSlot),
        numbered,
        const NumberedKey(plan: _otherPlan, ordinal: 41),
        const NumberedKey(plan: _plan, ordinal: 42),
      };
      expect(keys, hasLength(7));
    });
  });

  test('текстът на тип с данни е само името му (NFR8.6)', () {
    // Равенството изключва и думите, и числата, и моментите от примерите.
    _samples().forEach((name, values) {
      for (final value in values) {
        expect('$value', name);
      }
    });
  });

  test('дефектът казва само кода и полето', () {
    final error = ScheduleDefectError(
      code: DefectCode.numberTooSmall,
      field: 'days',
    );
    expect(error, isA<Error>());
    expect('$error', 'ScheduleDefectError: numberTooSmall, days');
  });

  // Всеки ред от „Какво е дефект“ е в П79. Тук е останалото: какво още се
  // отказва и какво не бива да се отказва.
  group('дефект при създаване', () {
    test('1 е позволено за всяко число от графика', () {
      expect(Fraction(numerator: 1, denominator: 1).numerator, 1);
      expect(DaysEnd(days: 1).days, 1);
      expect(CountEnd(count: 1).count, 1);
      expect(EveryNDays(every: 1, anchorDate: _day).every, 1);
      expect(
        EveryNWeeks(
          every: 1,
          weekdays: {Weekday.monday},
          anchorDate: _day,
        ).every,
        1,
      );
      expect(EveryNMonths(every: 1, anchorDate: _day).every, 1);
      expect(_elapsed(1).everyMinutes, 1);
      expect(SinceLastRule(everyMinutes: 1, slot: _doseSlot()).everyMinutes, 1);
      expect(_waiting(1, position: 2).sequence!.position, 2);
    });

    test('изчакването се гледа само след първото в поредица', () {
      for (final wait in [0, -1]) {
        _expectDefect(
          DefectCode.numberTooSmall,
          'waitMinutes',
          () => _waiting(wait, position: 2),
        );
        // И когато не е в първата фаза.
        _expectDefect(
          DefectCode.numberTooSmall,
          'waitMinutes',
          () => _waiting(wait, position: 3, before: [_rest()]),
        );
        expect(_waiting(wait, position: 1).sequence!.position, 1);
        expect(_waiting(wait).sequence, isNull);
      }
    });

    test('„без край“ е дефект само преди друга фаза', () {
      Timetable phases(List<Phase> phases, {bool repeats = false}) =>
          Timetable(startDate: _day, phases: phases, repeats: repeats);
      Phase ending(PhaseEnd end) => IntakePhase(
        end: end,
        rule: AsNeededRule(slot: _doseSlot()),
      );
      for (final repeats in [false, true]) {
        _expectDefect(
          DefectCode.endlessPhaseNotLast,
          'phases.end',
          () => phases([ending(const NoEnd()), _rest()], repeats: repeats),
        );
        expect(
          phases([_rest(), ending(const NoEnd())], repeats: repeats).phases,
          hasLength(2),
        );
      }
      // Краят на опаковката е край, макар че денят му не се знае.
      expect(
        phases([ending(const PackageEmptyEnd()), _rest()]).phases,
        hasLength(2),
      );
      expect(phases([]).phases, isEmpty);
    });

    test('„според последния прием“ има само една фаза и без почивка '
        '(решение от 30.12.2026)', () {
      PlanVersion version(List<Phase> phases, {bool repeats = false}) =>
          _planVersion(
            timetable: Timetable(
              startDate: _day,
              phases: phases,
              repeats: repeats,
            ),
          );
      IntakePhase since(SlotId slot) => IntakePhase(
        end: DaysEnd(days: 5),
        rule: SinceLastRule(everyMinutes: 480, slot: DoseSlot(id: slot)),
      );
      final other = IntakePhase(
        end: DaysEnd(days: 5),
        rule: AsNeededRule(slot: _otherDoseSlot()),
      );
      const first = SlotId('място-а');
      const second = SlotId('място-б');
      for (final phases in [
        [since(first), since(second)],
        [since(first), _rest()],
        [_rest(), since(first)],
        [other, since(first)],
      ]) {
        for (final repeats in [false, true]) {
          _expectDefect(
            DefectCode.sinceLastPhases,
            'phases',
            () => version(phases, repeats: repeats),
          );
        }
      }
      expect(version([since(first)]).timetable!.phases, hasLength(1));
      expect(version([other, _rest()]).timetable!.phases, hasLength(2));
    });

    test('едно място два пъти във версията е дефект при всеки вид '
        'правило', () {
      final dated = DatedSlot(slot: _timedSlot(), dates: [_day, _nextDay]);
      final rules = <TimeRule>[
        ClockRule(days: const EveryDay(), slots: [_clockSlot()]),
        _everyEight([_timedSlot()]),
        _elapsed(300),
        SinceLastRule(everyMinutes: 480, slot: _doseSlot()),
        AfterPreviousRule(waitMinutes: 10, slot: _doseSlot()),
        EventRule(event: const WakeUp(), offsetMinutes: 0, slot: _doseSlot()),
        AsNeededRule(slot: _doseSlot()),
        DatesRule(slots: [dated]),
      ];
      PlanVersion version(List<TimeRule> rules) => _planVersion(
        timetable: Timetable(
          startDate: _day,
          phases: [
            for (final rule in rules)
              IntakePhase(end: DaysEnd(days: 5), rule: rule),
          ],
        ),
      );
      for (final rule in rules) {
        // Едно място на няколко дати е едно място.
        expect(version([rule]).timetable!.phases, hasLength(1));
        _expectDefect(
          DefectCode.repeatedSlot,
          'slots.id',
          () => version([rule, rules.first]),
        );
      }
      for (final rule in [
        _everyEight([_timedSlot(), _timedSlot()]),
        DatesRule(slots: [dated, dated]),
      ]) {
        _expectDefect(
          DefectCode.repeatedSlot,
          'slots.id',
          () => version([rule]),
        );
      }
    });

    test('номерът на версия е един за всички планове', () {
      _expectDefect(
        DefectCode.repeatedId,
        'versions.id',
        () => _planSet(
          plans: [
            Plan(head: _head(), versions: [_planVersion()]),
            Plan(
              head: _head(id: _otherPlan),
              versions: [_planVersion(plan: _otherPlan)],
            ),
          ],
        ),
      );
    });

    test('версии с еднакъв changeNumber и еднакви места са нормални', () {
      final timetable = Timetable(startDate: _day, phases: [_phase()]);
      final set = _planSet(
        plans: [
          Plan(
            head: _head(),
            versions: [
              _planVersion(timetable: timetable),
              _planVersion(id: _otherVersion, timetable: timetable),
            ],
          ),
        ],
      );
      expect(set.plans.single.versions, hasLength(2));
    });

    test('скрити могат да са и двама души, и един човек повторно', () {
      PersonStop stop(String id, PersonId person, {Moment? resumedFrom}) =>
          PersonStop(
            id: PersonStopId(id),
            person: person,
            stoppedFrom: _ten,
            resumedFrom: resumedFrom,
            recordedAt: _ten,
          );
      final set = _planSet(
        stops: [
          // Върнат преди да е скрит: преместен часовник.
          stop('с-1', _person, resumedFrom: _nine),
          stop('с-2', _person),
          stop('с-3', _otherPerson),
        ],
      );
      expect(set.stops, hasLength(3));
    });

    test('приеми с един ключ: еднаквото състояние минава, друг час или '
        'закъснение не', () {
      LastIntake entry(
        LastIntakeState state, {
        DueKey? key,
        Moment recordedAt = _nine,
      }) => LastIntake(
        plan: _plan,
        key: key,
        state: state,
        recordedAt: recordedAt,
      );
      const taken = Taken(takenAt: _nine);
      const later = Taken(takenAt: _ten);
      final dated = DatedKey(plan: _plan, date: _day, slot: _slot);

      for (final key in [_key(1), dated]) {
        final twice = LastIntakes(
          intakes: [
            entry(taken, key: key),
            entry(taken, key: key),
            entry(taken, key: key, recordedAt: _ten),
          ],
        );
        expect(twice.intakes, hasLength(3));
        for (final (first, second) in <(LastIntakeState, LastIntakeState)>[
          (const Waiting(), const Snoozed()),
          (taken, later),
          (const NoAnswer(), const NoAnswer(late: true)),
        ]) {
          _expectDefect(
            DefectCode.twoStatesForKey,
            'intakes.state',
            () => LastIntakes(
              intakes: [
                entry(first, key: key),
                entry(first, key: _key(2)),
                entry(second, key: key),
              ],
            ),
          );
        }
      }
      // „Друг прием“ няма ключ: всеки е отделен.
      expect(
        LastIntakes(intakes: [entry(taken), entry(later)]).intakes,
        hasLength(2),
      );
    });

    test('каквото не е в списъка, не се проверява', () {
      expect(MaxPerDay(count: 0).count, 0);
      expect(MinBetween(minutes: 0).minutes, 0);
      expect(OnTimeWindow(minutes: 0).minutes, 0);
      expect(DistanceFromPlan(other: _plan, minutes: 0).minutes, 0);
      expect(DoseByDay(doses: []).doses, isEmpty);
      expect(DatedSlot(slot: _timedSlot(), dates: []).dates, isEmpty);
      expect(
        ClockSlot(
          id: _slot,
          at: const ExactTime(time: _at915),
          weekdays: {},
        ).weekdays,
        isEmpty,
      );
    });
  });

  group('граници за въвеждане', () {
    test('са тези от „Числата“ и „Датите“', () {
      NumberRange range(int min, int max) => NumberRange(min: min, max: max);
      expect(ScheduleLimits.slotsPerDay, range(1, 100));
      expect(ScheduleLimits.everyMinutes, range(60, 4320));
      expect(ScheduleLimits.everyMinutesStep, 60);
      expect(ScheduleLimits.days, range(1, 365));
      expect(ScheduleLimits.count, range(1, 1500));
      expect(ScheduleLimits.waitMinutes, range(1, 1440));
      expect(ScheduleLimits.everyDays, range(2, 365));
      expect(ScheduleLimits.everyWeeks, range(1, 52));
      expect(ScheduleLimits.everyMonths, range(1, 12));
      expect(ScheduleLimits.doseDenominator, range(1, 1000));
      expect(ScheduleLimits.phases, range(0, 100));
      expect(ScheduleLimits.dosesByDay, range(1, 365));
      expect(ScheduleLimits.eventOffsetMinutes, range(-1440, 1440));
      expect(ScheduleLimits.constraintMinutes, range(1, 525600));
      expect(ScheduleLimits.constraintCount, range(1, 100));
      expect(ScheduleLimits.yearsAhead, 10);
      expect(
        ScheduleLimits.storedDates,
        DateRange(min: LocalDate(1900, 1, 1), max: LocalDate(2100, 12, 31)),
      );
    });

    test('дозата е над 0 и до най-многото за мярката си', () {
      final maximum = {
        for (final kind in MeasureKind.values)
          kind: ScheduleLimits.doseAmount(kind).max,
      };
      expect(maximum, {
        MeasureKind.piece: 50,
        MeasureKind.ml: 1000,
        MeasureKind.drops: 200,
        MeasureKind.other: 50,
        MeasureKind.own: 100000,
      });
      for (final kind in MeasureKind.values) {
        final range = ScheduleLimits.doseAmount(kind);
        expect((range.min, range.isAboveMin), (0, true), reason: kind.name);
      }
    });

    test('не спират четенето на стойност над тях', () {
      expect(DaysEnd(days: 5000).days, 5000);
      expect(CountEnd(count: 5000).count, 5000);
      expect(MaxPerDay(count: 5000).count, 5000);
      expect(EveryNDays(every: 5000, anchorDate: _day).every, 5000);
      expect(
        AfterPreviousRule(waitMinutes: 5000, slot: _doseSlot()).waitMinutes,
        5000,
      );
      expect(Fraction(numerator: 1, denominator: 5000).denominator, 5000);
    });
  });
}
