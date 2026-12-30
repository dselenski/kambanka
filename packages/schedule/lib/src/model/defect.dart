/// Какво не е наред в данните, по редовете на „Какво е дефект“ в
/// `security-design.md`.
enum DefectCode {
  planWithoutVersion,
  missingActivity,
  repeatedId,
  repeatedSlot,
  endlessPhaseNotLast,
  sinceLastPhases,
  phaseWithoutSlots,
  noWeekdays,
  numberTooSmall,
  twoOpenStops,
  twoStatesForKey,
}

/// Невъзможни данни са стигнали до пакета: грешка в нашия код, а не на човека.
///
/// Носи само код и име на поле. Стойност от данните няма (NFR8.6).
final class ScheduleDefectError extends Error {
  ScheduleDefectError({required this.code, required this.field});

  final DefectCode code;
  final String field;

  @override
  String toString() => 'ScheduleDefectError: ${code.name}, $field';
}
