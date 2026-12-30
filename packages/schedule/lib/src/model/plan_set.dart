import 'keys.dart';
import 'records.dart';
import 'value.dart';

/// План с всичките му версии, по реда на записването.
final class Plan extends Value {
  Plan({required this.head, required List<PlanVersion> versions})
    : versions = List.unmodifiable(versions);

  final PlanHead head;
  final List<PlanVersion> versions;

  @override
  List<Object?> get props => [head, versions];
}

/// Всичко записано, по което се смята, за един човек или за всички.
final class PlanSet extends Value {
  PlanSet({
    required List<Plan> plans,
    required List<Activity> activities,
    required List<DayPartHours> hours,
    required List<PersonStop> stops,
  }) : plans = List.unmodifiable(plans),
       activities = List.unmodifiable(activities),
       hours = List.unmodifiable(hours),
       stops = List.unmodifiable(stops);

  final List<Plan> plans;
  final List<Activity> activities;
  final List<DayPartHours> hours;
  final List<PersonStop> stops;

  @override
  List<Object?> get props => [plans, activities, hours, stops];
}

/// Приложението го изпълнява над базата; пакетът не знае за нея.
abstract interface class PlanStore {
  /// Планове, версии със зоната им, дейности, часове и спирания; без [person]
  /// за всички.
  Future<PlanSet> load(PersonId? person);

  /// Всички или нито един.
  Future<void> append(List<PlanRecord> records);
}
