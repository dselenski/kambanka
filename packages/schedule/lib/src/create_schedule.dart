import 'check/schedule_changes.dart';
import 'model/change.dart';
import 'model/forecast.dart';
import 'model/keys.dart';
import 'model/last_intakes.dart';
import 'model/outcome.dart';
import 'model/plan_set.dart';
import 'model/zones.dart';
import 'rules/schedule_rules.dart';

/// Чисто смятане: същите данни и същият момент дават същия отговор (К6).
abstract interface class Schedule {
  /// Празен списък значи, че може да се запише.
  List<ScheduleProblem> check(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  );

  /// Приемите и плановете, които не могат да се сметнат, с причина.
  IntakeForecast intakes(
    PlanSet plans,
    Moment from,
    Moment to,
    LastIntakes last,
  );

  IntakeForecast next(
    PlanSet plans,
    PlanId plan,
    Moment after,
    LastIntakes last,
  );

  /// Следващите три; при смяна последният стар и първите два нови.
  IntakeForecast preview(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  );

  /// Нови версии, без запис, и какво да се каже преди тях.
  ChangeOutcome change(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  );
}

/// Общият вход на пакета.
Schedule createSchedule({required ZoneSource zones, required IdSource ids}) =>
    _Schedule(zones, ids);

/// Свързва промените с правилата. Не пази нищо между извикванията (BR1.3).
final class _Schedule implements Schedule {
  _Schedule(this._zones, IdSource ids)
    : _changes = ScheduleChanges(zones: _zones, ids: ids);

  final ZoneSource _zones;
  final ScheduleChanges _changes;

  @override
  List<ScheduleProblem> check(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => _changes.check(plans, change, now, last);

  @override
  IntakeForecast intakes(
    PlanSet plans,
    Moment from,
    Moment to,
    LastIntakes last,
  ) => _rules(plans, last).intakes(from, to);

  @override
  IntakeForecast next(
    PlanSet plans,
    PlanId plan,
    Moment after,
    LastIntakes last,
  ) => _rules(plans, last).next(plan, after);

  @override
  IntakeForecast preview(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => _changes.preview(plans, change, now, last);

  @override
  ChangeOutcome change(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => _changes.change(plans, change, now, last);

  ScheduleRules _rules(PlanSet plans, LastIntakes last) =>
      createRules(plans: plans, last: last, zones: _zones);
}
