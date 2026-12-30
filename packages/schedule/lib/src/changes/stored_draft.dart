import '../model/dose.dart';
import '../model/draft.dart';
import '../model/records.dart';
import '../model/slots.dart';
import '../model/timetable.dart';

/// Записаният график, както би бил въведен. С него се сравнява новото, а
/// лекарство от поредица, което не се сменя, се записва пак от него.
PlanDraft draftOf(PlanHead head, PlanVersion version) => PlanDraft(
  plan: head.id,
  person: head.person,
  zone: version.zone,
  mealNote: version.mealNote,
  phases: [
    for (final phase in version.timetable?.phases ?? const <Phase>[])
      switch (phase) {
        IntakePhase(:final end, :final rule) => DraftIntakes(
          end: _end(end),
          rule: _rule(rule),
        ),
        RestPhase(:final end) => DraftRest(end: _dayEnd(end)),
      },
  ],
  repeats: version.timetable?.repeats ?? false,
  constraints: version.constraints,
);

/// Въведеното с празните полета, както ще се запишат. Така празен знаменател и
/// 1 са една и съща доза и не изглеждат като смяна.
PlanDraft asStored(PlanDraft draft) => PlanDraft(
  plan: draft.plan,
  person: draft.person,
  subject: draft.subject,
  zone: draft.zone,
  mealNote: draft.mealNote,
  phases: [
    for (final phase in draft.phases)
      switch (phase) {
        DraftIntakes(:final end, :final rule) => DraftIntakes(
          end: end,
          rule: _ruleAsStored(rule),
        ),
        DraftRest() => phase,
      },
  ],
  repeats: draft.repeats,
  constraints: draft.constraints,
  chosen: draft.chosen,
);

DraftRule _ruleAsStored(DraftRule rule) => switch (rule) {
  DraftClock(:final days, :final slots) => DraftClock(
    days: days,
    slots: [
      for (final one in slots)
        DraftSlot(
          at: one.at,
          dose: switch (one.dose) {
            DraftSameDose(:final dose) => DraftSameDose(
              dose: doseAsStored(dose),
            ),
            DraftDoseByDay(:final doses) => DraftDoseByDay(
              doses: [for (final one in doses) doseAsStored(one)],
            ),
          },
          weekdays: one.weekdays,
          details: one.details,
        ),
    ],
  ),
  DraftEveryHours() => DraftEveryHours(
    everyMinutes: rule.everyMinutes,
    firstTime: rule.firstTime,
    dose: doseAsStored(rule.dose),
    details: rule.details,
  ),
  DraftSinceLast() => DraftSinceLast(
    everyMinutes: rule.everyMinutes,
    dose: doseAsStored(rule.dose),
    details: rule.details,
  ),
  DraftAfterPrevious() => DraftAfterPrevious(
    waitMinutes: rule.waitMinutes,
    dose: doseAsStored(rule.dose),
    details: rule.details,
  ),
  DraftEvent() => DraftEvent(
    event: rule.event,
    offsetMinutes: rule.offsetMinutes ?? 0,
    windowStart: rule.windowStart,
    windowEnd: rule.windowEnd,
    dose: doseAsStored(rule.dose),
    details: rule.details,
  ),
  DraftAsNeeded() => DraftAsNeeded(
    dose: doseAsStored(rule.dose),
    details: rule.details,
  ),
  DraftDates(:final slots) => DraftDates(
    slots: [
      for (final one in slots)
        DraftDatedSlot(
          time: one.time,
          dose: doseAsStored(one.dose),
          details: one.details,
          dates: one.dates,
        ),
    ],
  ),
};

/// Доза без числител е липсваща, без знаменател е цяла, а без мярка е в „друго“.
DraftDose doseAsStored(DraftDose dose) => switch (dose) {
  DraftAmountDose(numerator: null) => const DraftNoDose(),
  DraftAmountDose(:final numerator, :final denominator, :final measure) =>
    DraftAmountDose(
      numerator: numerator,
      denominator: denominator ?? 1,
      measure: measure ?? const DoseMeasure(kind: MeasureKind.other),
    ),
  _ => dose,
};

DraftEnd _end(PhaseEnd end) => switch (end) {
  NoEnd() => const DraftNoEnd(),
  CountEnd(:final count) => DraftCount(count: count),
  PackageEmptyEnd() => const DraftPackageEmpty(),
  DayEnd() => _dayEnd(end),
};

DraftDayEnd _dayEnd(DayEnd end) => switch (end) {
  DaysEnd(:final days) => DraftDays(days: days),
  DateEnd(:final lastDate) => DraftDate(lastDate: lastDate),
};

DraftRule _rule(TimeRule rule) => switch (rule) {
  ClockRule(:final days, :final slots) => DraftClock(
    days: _days(days),
    slots: [
      for (final one in slots)
        DraftSlot(
          at: one.at,
          dose: switch (one.dose) {
            SameDose(:final dose) => DraftSameDose(dose: _dose(dose)),
            DoseByDay(:final doses) => DraftDoseByDay(
              doses: [for (final one in doses) _dose(one)],
            ),
          },
          weekdays: one.weekdays,
          details: one.details,
        ),
    ],
  ),
  // Дозата и подробностите са едни за всички места.
  FixedHoursRule(:final interval, :final firstTime, :final slots) =>
    DraftEveryHours(
      everyMinutes: interval.hours * 60,
      firstTime: firstTime,
      dose: _dose(slots.first.dose),
      details: slots.first.details,
    ),
  ElapsedHoursRule(:final everyMinutes, :final firstTime, :final slot) =>
    DraftEveryHours(
      everyMinutes: everyMinutes,
      firstTime: firstTime,
      dose: _dose(slot.dose),
      details: slot.details,
    ),
  SinceLastRule(:final everyMinutes, :final slot) => DraftSinceLast(
    everyMinutes: everyMinutes,
    dose: _dose(slot.dose),
    details: slot.details,
  ),
  AfterPreviousRule(:final waitMinutes, :final slot) => DraftAfterPrevious(
    waitMinutes: waitMinutes,
    dose: _dose(slot.dose),
    details: slot.details,
  ),
  EventRule(
    :final event,
    :final offsetMinutes,
    :final windowStart,
    :final windowEnd,
    :final slot,
  ) =>
    DraftEvent(
      event: event,
      offsetMinutes: offsetMinutes,
      windowStart: windowStart,
      windowEnd: windowEnd,
      dose: _dose(slot.dose),
      details: slot.details,
    ),
  AsNeededRule(:final slot) => DraftAsNeeded(
    dose: _dose(slot.dose),
    details: slot.details,
  ),
  DatesRule(:final slots) => DraftDates(
    slots: [
      for (final DatedSlot(:slot, :dates) in slots)
        DraftDatedSlot(
          time: slot.time,
          dose: _dose(slot.dose),
          details: slot.details,
          dates: dates,
        ),
    ],
  ),
};

DraftDaysOf _days(Days days) => switch (days) {
  EveryDay() => const DraftEveryDay(),
  OnWeekdays(:final weekdays) => DraftOnWeekdays(weekdays: weekdays),
  EveryNDays(:final every, :final anchorDate) => DraftEveryNDays(
    every: every,
    anchorDate: anchorDate,
  ),
  EveryNWeeks(:final every, :final weekdays, :final anchorDate) =>
    DraftEveryNWeeks(every: every, weekdays: weekdays, anchorDate: anchorDate),
  EveryNMonths(:final every, :final anchorDate) => DraftEveryNMonths(
    every: every,
    anchorDate: anchorDate,
  ),
};

DraftDose _dose(Dose? dose) => switch (dose) {
  null => const DraftNoDose(),
  DoseAtIntake() => const DraftDoseAtIntake(),
  AmountDose(:final amount, :final measure) => DraftAmountDose(
    numerator: amount.numerator,
    denominator: amount.denominator,
    measure: measure,
  ),
};
