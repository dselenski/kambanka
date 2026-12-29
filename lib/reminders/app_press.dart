import 'package:schedule/schedule.dart';

import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import 'intakes.dart';
import 'ring_map.dart';

/// Натисканията, които Dart подава на Ringer с `addPress` (К2).

/// „Няма отговор“ за прием, който не е бил в никоя карта (BR4.11).
JsonMap noAnswerPress(
  FirstRing record,
  PlannedIntake intake, {
  required int now,
}) => _press(record, intake, source: 'system', action: 'noAnswer', now: now);

/// „Не е взето“ върху реда [taken] (BR5.4). Носи реда на приема за картата:
/// Ringer може вече да го няма.
JsonMap undoPress(
  FirstRing record,
  MedicineName name,
  IntakeEntry taken, {
  required int now,
  required UtcOffset offsetAt,
}) {
  final date = IntakeKey.tryParse(taken.intakeKey)!.date;
  final planned = Intakes(record, offsetAt).intakeOn(name, date)!;
  // Приемът е по версията за датата си, а същата версия пази и момента си.
  final intake = planned.planVersionId == taken.planVersionId
      ? movedTo(planned, taken.plannedAt)
      : planned;
  return {
    ..._press(record, intake, source: 'app', action: 'undo', now: now),
    'undoesPressNumber': taken.pressNumber,
    'restoredRings': [
      ringOf(
        record,
        name,
        intake,
        attemptsFrom: intake.plannedAt > now
            ? intake.plannedAt
            : now + record.times.silenceMs,
      ),
    ],
  };
}

JsonMap _press(
  FirstRing record,
  PlannedIntake intake, {
  required String source,
  required String action,
  required int now,
}) => {
  'formatVersion': 1,
  'dataSetId': record.dataSetId,
  'source': source,
  'action': action,
  'intakes': [
    {
      'intakeKey': intake.intakeKey,
      'planVersionId': intake.planVersionId,
      'plannedAt': intake.plannedAt,
    },
  ],
  'mapVersion': record.lastMapVersion,
  'pressedAt': now,
};
