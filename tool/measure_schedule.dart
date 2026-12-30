import 'dart:io';

import 'package:schedule/schedule.dart';

// Обемът идва от същия генератор, който прави случайните графици за тестовете.
import '../test/acceptance/schedule/support/zones.dart';
import '../test/schedule/support/volume.dart';
import '../test/schedule/support/wall_clock.dart';
import 'checks/files.dart';

const _second = Duration(seconds: 1);
const _instant = Duration(milliseconds: 100);

/// Под толкова приема измерването не казва нищо (NFR4.5).
const leastIntakes = 12000;

/// Медианата на едно извикване и границата му.
typedef Measured = ({String name, Duration median, Duration limit});

/// Мери логиката на графика с 10 измислени души и 100 лекарства (NFR4.5 до
/// NFR4.7). Пуска се от корена: `dart run tool/measure_schedule.dart`.
void main() {
  final volume = Volume(createSchedule, KnownZones(const TestZones()));
  final schedule = createSchedule(zones: const TestZones(), ids: _Ids());
  final forecasts = <List<LastIntake>, IntakeForecast>{};

  Measured period(String name, List<LastIntake> last, Duration limit) =>
      _measure(name, limit, () {
        forecasts[last] = schedule.intakes(
          readAgain(volume.set),
          Volume.now,
          Volume.until,
          LastIntakes(intakes: last),
        );
      });

  final measured = [
    period('30 дни, 100 лекарства', volume.needed, _second),
    period('същото с 5 години история', volume.history, _second * 3),
    ..._onePlan(volume, schedule),
    ..._manyPlans(volume, schedule),
  ];
  final forecast = forecasts[volume.needed]!;

  stdout.writeln(
    '${volume.set.plans.length} лекарства, '
    '${forecast.intakes.length} приема за 30 дни; история: '
    '${volume.history.length} приема, нужни ${volume.needed.length}',
  );
  for (final one in measured) {
    stdout.writeln(
      '${_text(one.median).padLeft(10)} от ${_text(one.limit).padLeft(9)}  '
      '${one.name}',
    );
  }
  exitCode = report(
    'Времената са в границите.',
    judge(
      measured,
      intakes: forecast.intakes.length,
      isSame: forecast == forecasts[volume.history],
      silent: silentPlans(volume.set, forecast),
    ),
  );
}

/// Превишеното време, малкият обем и различният отговор.
List<String> judge(
  List<Measured> measured, {
  required int intakes,
  required bool isSame,
  required List<PlanId> silent,
}) => [
  for (final (:name, :median, :limit) in measured)
    if (median > limit) '$name: ${_text(median)} при граница ${_text(limit)}.',
  if (intakes < leastIntakes)
    'Приемите са $intakes, а трябва да са поне $leastIntakes.',
  if (!isSame) 'С цялата история отговорът е друг.',
  for (final one in silent) 'План ${one.value} няма прием в периода.',
];

/// Плановете без прием в периода. Следващите в поредица ги носи първият.
List<PlanId> silentPlans(PlanSet set, IntakeForecast forecast) {
  final heard = {
    for (final one in forecast.intakes) ...[
      one.key.plan,
      if (one.followRule case SequenceFollow(:final steps))
        for (final step in steps) step.plan,
    ],
  };
  return [
    for (final one in set.plans)
      if (!heard.contains(one.head.id)) one.head.id,
  ];
}

/// Смяна в един план от всеки вид и в плана със 100 часа (NFR4.7).
Iterable<Measured> _onePlan(Volume volume, Schedule schedule) sync* {
  for (final MapEntry(key: kind, value: id) in volume.samples.entries) {
    // Поредицата е няколко плана и има своя граница.
    if (kind == 'поредица') continue;
    final set = kind == '100 часа на ден' ? volume.withBusyDay : volume.set;
    yield* _changes(
      kind,
      volume.doseEdit(set, id),
      set,
      volume.neededForChange,
      schedule,
      _instant,
    );
  }
}

/// Нови часове за частите от деня и промяна на поредица: до 1 секунда.
Iterable<Measured> _manyPlans(Volume volume, Schedule schedule) sync* {
  final set = volume.set;
  final first = set.plans.first;
  final changes = {
    'нови часове за частите от деня': volume.hoursChange(
      first.head.person,
      first.versions.last.zone,
      0,
    ),
    'поредица': volume.sequenceEdit(
      set,
      volume.samples['поредица']!,
      Volume.now,
    ),
  };
  for (final MapEntry(key: name, value: change) in changes.entries) {
    yield* _changes(
      name,
      change,
      set,
      volume.neededForChange,
      schedule,
      _second,
    );
  }
}

Iterable<Measured> _changes(
  String name,
  PlanChange change,
  PlanSet set,
  List<LastIntake> needed,
  Schedule schedule,
  Duration limit,
) sync* {
  final last = LastIntakes(intakes: needed);
  // Отказана промяна би била бърза, без да е сметнала нищо.
  final problems = schedule.check(set, change, Volume.now, last);
  if (problems.isNotEmpty) {
    throw StateError('$name: промяната е отказана, ${problems.first.code}.');
  }
  yield _measure(
    '$name: check',
    limit,
    () => schedule.check(set, change, Volume.now, last),
  );
  yield _measure(
    '$name: preview',
    limit,
    () => schedule.preview(set, change, Volume.now, last),
  );
  yield _measure(
    '$name: change',
    limit,
    () => schedule.change(set, change, Volume.now, last),
  );
}

/// Медианата от 10 измервания след едно за загряване.
Measured _measure(String name, Duration limit, void Function() body) {
  body();
  final times = [
    for (var i = 0; i < 10; i++)
      () {
        final watch = Stopwatch()..start();
        body();
        return watch.elapsed;
      }(),
  ];
  return (name: name, median: medianOf(times), limit: limit);
}

Duration medianOf(List<Duration> times) {
  final sorted = [...times]..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) ~/ 2;
}

String _text(Duration time) =>
    '${(time.inMicroseconds / 1000).toStringAsFixed(1)} мс';

final class _Ids implements IdSource {
  var _count = 0;

  @override
  String newId() => 'new-${++_count}';
}
