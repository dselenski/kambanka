import '../model/dose.dart';
import '../model/draft.dart';
import '../model/keys.dart';
import '../model/slots.dart';
import '../model/timetable.dart';
import '../rules/every_hours.dart';
import 'slot_match.dart';

/// Откъде се брои правило „през няколко часа“ или „според последния прием“.
typedef Counting = ({Moment? from, int ordinal});

/// Правилото за запис. Въведеното вече е проверено за липси.
///
/// С [old] местата продължават старите по BR6.13, а без него са нови.
TimeRule ruleOf(
  DraftRule rule, {
  required TimeRule? old,
  required Counting counting,
  required DayOrder order,
  required IdSource ids,
}) {
  final oldSlots = _slotsOf(old);
  SlotId next(int index) =>
      index < oldSlots.length ? oldSlots[index].id : SlotId(ids.newId());

  switch (rule) {
    case DraftClock(:final days, :final slots):
      final places = matchSlots(
        old: oldSlots,
        fresh: [for (final one in slots) (at: one.at!, weekdays: one.weekdays)],
        order: order,
        ids: ids,
      );
      return ClockRule(
        days: _days(days),
        slots: [
          for (final (index, one) in slots.indexed)
            ClockSlot(
              id: places[index],
              at: one.at!,
              dose: switch (one.dose) {
                DraftSameDose(:final dose) => SameDose(dose: _dose(dose)),
                DraftDoseByDay(:final doses) => DoseByDay(
                  doses: [for (final one in doses) ?_dose(one)],
                ),
              },
              weekdays: one.weekdays,
              details: one.details,
            ),
        ],
      );
    case DraftEveryHours(
      everyMinutes: final everyMinutes!,
      firstTime: final firstTime!,
      :final dose,
      :final details,
    ):
      final interval = fixedIntervalOf(everyMinutes);
      if (interval == null) {
        return ElapsedHoursRule(
          everyMinutes: everyMinutes,
          firstTime: firstTime,
          countFrom: counting.from!,
          startOrdinal: counting.ordinal,
          slot: DoseSlot(id: next(0), dose: _dose(dose), details: details),
        );
      }
      return FixedHoursRule(
        interval: interval,
        firstTime: firstTime,
        countFrom: counting.from!,
        slots: [
          for (final (index, time) in timesOf(interval, firstTime).indexed)
            TimedSlot(
              id: next(index),
              time: time,
              dose: _dose(dose),
              details: details,
            ),
        ],
      );
    case DraftSinceLast(:final everyMinutes, :final dose, :final details):
      return SinceLastRule(
        everyMinutes: everyMinutes!,
        countFrom: counting.from,
        slot: DoseSlot(id: next(0), dose: _dose(dose), details: details),
      );
    case DraftAfterPrevious(:final waitMinutes, :final dose, :final details):
      return AfterPreviousRule(
        waitMinutes: waitMinutes!,
        slot: DoseSlot(id: next(0), dose: _dose(dose), details: details),
      );
    case DraftEvent(:final dose, :final details):
      return EventRule(
        event: rule.event!,
        offsetMinutes: rule.offsetMinutes ?? 0,
        windowStart: rule.windowStart,
        windowEnd: rule.windowEnd,
        slot: DoseSlot(id: next(0), dose: _dose(dose), details: details),
      );
    case DraftAsNeeded(:final dose, :final details):
      return AsNeededRule(
        slot: DoseSlot(id: next(0), dose: _dose(dose), details: details),
      );
    case DraftDates(:final slots):
      final places = matchSlots(
        old: oldSlots,
        fresh: [
          for (final one in slots)
            (at: ExactTime(time: one.time!), weekdays: null),
        ],
        order: order,
        ids: ids,
      );
      return DatesRule(
        slots: [
          for (final (index, one) in slots.indexed)
            DatedSlot(
              slot: TimedSlot(
                id: places[index],
                time: one.time!,
                dose: _dose(one.dose),
                details: one.details,
              ),
              dates: one.dates,
            ),
        ],
      );
  }
}

/// Местата на старото правило; без час, когато видът няма свой.
List<OldSlot> _slotsOf(TimeRule? rule) => switch (rule) {
  ClockRule(:final slots) => [
    for (final one in slots) (id: one.id, at: one.at, weekdays: one.weekdays),
  ],
  FixedHoursRule(:final slots) => [for (final one in slots) _timed(one)],
  DatesRule(:final slots) => [for (final one in slots) _timed(one.slot)],
  ElapsedHoursRule(:final slot) ||
  SinceLastRule(:final slot) ||
  AfterPreviousRule(:final slot) ||
  EventRule(:final slot) ||
  AsNeededRule(:final slot) => [
    (id: slot.id, at: const PartOfDay(part: DayPart.morning), weekdays: null),
  ],
  null => const [],
};

OldSlot _timed(TimedSlot slot) =>
    (id: slot.id, at: ExactTime(time: slot.time), weekdays: null);

Days _days(DraftDaysOf days) => switch (days) {
  DraftEveryDay() => const EveryDay(),
  DraftOnWeekdays(:final weekdays) => OnWeekdays(weekdays: weekdays),
  DraftEveryNDays(:final every, :final anchorDate) => EveryNDays(
    every: every!,
    anchorDate: anchorDate!,
  ),
  DraftEveryNWeeks(:final every, :final weekdays, :final anchorDate) =>
    EveryNWeeks(every: every!, weekdays: weekdays, anchorDate: anchorDate!),
  DraftEveryNMonths(:final every, :final anchorDate) => EveryNMonths(
    every: every!,
    anchorDate: anchorDate!,
  ),
};

Dose? _dose(DraftDose dose) => switch (dose) {
  DraftNoDose() || DraftAmountDose(numerator: null) => null,
  DraftDoseAtIntake() => const DoseAtIntake(),
  DraftAmountDose(:final numerator?, :final denominator, :final measure) =>
    AmountDose(
      amount: Fraction(numerator: numerator, denominator: denominator ?? 1),
      measure: measure ?? const DoseMeasure(kind: MeasureKind.other),
    ),
};
