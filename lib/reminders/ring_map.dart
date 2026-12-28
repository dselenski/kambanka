import 'package:schedule/schedule.dart';

import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import 'intakes.dart';

const _format = 1;

/// Картата и текстовете за `applyMap` (К1).
///
/// [now] е моментът, към който е смятано чакането в записа.
JsonMap buildRingDocuments({
  required FirstRing record,
  required int mapVersion,
  required int now,
  required UtcOffset offsetAt,
}) => {
  'ringMap': _ringMap(record, mapVersion, now, offsetAt),
  'ringTexts': _ringTexts(record, mapVersion),
};

JsonMap _ringMap(
  FirstRing record,
  int mapVersion,
  int now,
  UtcOffset offsetAt,
) {
  final until = now + const Duration(days: mapDays).inMilliseconds;
  final intakes = Intakes(record, offsetAt);
  final open = intakes.open(now, until).toList()..sort(_byTimeThenName);
  return {
    'formatVersion': _format,
    'dataSetId': record.dataSetId,
    'mapVersion': mapVersion,
    'lastPressNumber': record.lastPressNumber,
    'createdAt': now,
    'coversUntil': until,
    'hideNames': false,
    'ringModes': [
      for (final name in record.names)
        {
          'medicineId': name.medicineId,
          'mode': 'intermittent',
          'durationMinutes': ringingWindowMs ~/ (60 * 1000),
        },
    ],
    'timing': {
      'attemptSeconds': record.times.attemptSeconds,
      'retrySeconds': record.times.retrySeconds,
      'afterSilenceSeconds': record.times.silenceSeconds,
      'snoozeMarginMinutes': 10,
    },
    'rings': [
      for (final (name, intake) in open)
        ringOf(
          record,
          name,
          intake,
          attemptsFrom:
              intakes.waitFor(intake)?.attemptsFrom ?? intake.plannedAt,
        ),
    ],
    'followRules': const <Object?>[],
    'soundChecks': const <Object?>[],
  };
}

/// Редът на един прием, в картата и в `restoredRings` на „Не е взето“.
JsonMap ringOf(
  FirstRing record,
  MedicineName name,
  PlannedIntake intake, {
  required int attemptsFrom,
}) => {
  'intakeKey': intake.intakeKey,
  'slotId': name.slotId,
  'planVersionId': intake.planVersionId,
  'personId': record.personId,
  'medicineId': name.medicineId,
  'plannedAt': intake.plannedAt,
  'at': intake.plannedAt,
  'windowStart': intake.plannedAt,
  'attemptsFrom': attemptsFrom,
  'countFrom': intake.plannedAt,
  'nextIntakeAt': intake.nextIntakeAt,
};

/// При равен час редът е по името; Ringer пази реда от картата (BR4.8).
int _byTimeThenName(
  (MedicineName, PlannedIntake) a,
  (MedicineName, PlannedIntake) b,
) {
  final byTime = a.$2.plannedAt.compareTo(b.$2.plannedAt);
  if (byTime != 0) return byTime;
  final byName = a.$1.name.compareTo(b.$1.name);
  return byName != 0 ? byName : a.$2.intakeKey.compareTo(b.$2.intakeKey);
}

JsonMap _ringTexts(FirstRing record, int mapVersion) => {
  'formatVersion': _format,
  'dataSetId': record.dataSetId,
  'mapVersion': mapVersion,
  'people': const <Object?>[],
  'medicines': [
    for (final name in record.names)
      {'medicineId': name.medicineId, 'name': name.name},
  ],
  'doses': const <Object?>[],
  'notes': const <Object?>[],
};
