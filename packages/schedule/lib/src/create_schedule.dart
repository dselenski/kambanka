import 'model/change.dart';
import 'model/forecast.dart';
import 'model/keys.dart';
import 'model/last_intakes.dart';
import 'model/outcome.dart';
import 'model/plan_set.dart';
import 'model/zones.dart';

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

// TODO: стъпка 13 от плана свързва проверката, правилата и промените. Дотогава
// входът е само колкото приемните тестове да се компилират.
final class _Schedule implements Schedule {
  const _Schedule(this.zones, this.ids);

  final ZoneSource zones;
  final IdSource ids;

  @override
  List<ScheduleProblem> check(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => throw UnimplementedError('check');

  @override
  IntakeForecast intakes(
    PlanSet plans,
    Moment from,
    Moment to,
    LastIntakes last,
  ) => throw UnimplementedError('intakes');

  @override
  IntakeForecast next(
    PlanSet plans,
    PlanId plan,
    Moment after,
    LastIntakes last,
  ) => throw UnimplementedError('next');

  @override
  IntakeForecast preview(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => throw UnimplementedError('preview');

  @override
  ChangeOutcome change(
    PlanSet plans,
    PlanChange change,
    Moment now,
    LastIntakes last,
  ) => throw UnimplementedError('change');
}
