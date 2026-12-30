import '../local_time.dart';
import '../model/limits.dart';
import '../model/outcome.dart';
import '../time/dates.dart';

/// Най-късната дата, която човек може да въведе: същата след 10 години, но не
/// след последната, която се записва.
LocalDate latestDate(LocalDate today) {
  final last = addMonths(today, 12 * ScheduleLimits.yearsAhead);
  final stored = ScheduleLimits.storedDates.max;
  return last.isAfter(stored) ? stored : last;
}

/// Границите за въведена дата.
DateRange enteredDates(LocalDate today) =>
    DateRange(min: today, max: latestDate(today));
