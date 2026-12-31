@Tags(['u2'])
@Timeout(Duration(minutes: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import 'model_checks.dart';
import 'since_last_changes.dart';
import 'since_last_life.dart';
import 'since_last_model.dart';

/// Пропуснатото на хиляда редици. Числото се вдига само след като е ясно защо.
const _most = {
  SinceLastGap.nextIsAnswered: 10,
  SinceLastGap.waitingWhileHidden: 2,
  SinceLastGap.waitingToBlockedHour: 2,
  SinceLastGap.reasonWhileHidden: 1900,
  SinceLastGap.extendedSameDay: 3,
  SinceLastGap.localHourOnBusyDay: 2,
  SinceLastGap.laterAfterPast: 5,
  SinceLastGap.mapToPastHour: 3,
  SinceLastGap.firstAnsweredEarly: 3,
  SinceLastGap.previewWithoutNew: 45,
  SinceLastGap.reasonBeforeNew: 8,
  SinceLastGap.lastOldNotGiven: 2,
};

/// „Според последния прием“: пакетът срещу модел, написан само по правилата.
///
/// Кратко: `flutter test test/schedule/model/since_last_model_test.dart`.
/// Дълго: същото с `--dart-define=count=5000`.
void main() {
  _checkUsual();
  _checkCrossingTwice();
  _checkEndingSoon();
}

final _silent = [
  for (final one in SinceLastGap.values)
    (label: one.label, silence: one.silence, mostPerThousand: _most[one]!),
];

void _checkCrossingTwice() => checkWithModel(
  liveCrossingTwice,
  name: '„според последния прием“, чакащ през две основи',
  short: 300,
  // Намерените 26, 103 и 116 са сред краткото пускане.
  found: const [7000002, 7000046, 7000080, 7000097],
  silent: _silent,
  expected: [
    'чакащ прием на друг час',
    'чакащ прием пред две нови основи',
    'сравнено: next',
    'сравнено: карта',
    'сравнено: приеми',
  ],
);

void _checkEndingSoon() => checkWithModel(
  liveEndingSoon,
  name: '„според последния прием“, чакащ пред края',
  short: 300,
  found: const [7000040, 7000142],
  silent: _silent,
  expected: [
    'чакащ прием на друг час',
    'чакащ прием отпада след последния ден',
    'сравнено: next',
    'сравнено: карта',
    'сравнено: преглед',
    'сравнено: приеми',
  ],
);

void _checkUsual() => checkWithModel(
  liveSinceLast,
  name: '„според последния прием“',
  short: 1000,
  found: const [1001580, 3001110, 3001688, 3002080, 5001061, 7001965],
  silent: _silent,
  expected: [
    for (final one in Edit.values) 'смяна: ${one.label}',
    'взет по-късно от часа си',
    'взет по-рано от часа си',
    'върнат човек',
    'звънене',
    'карта, която се прави наново след отговора',
    'няма приеми',
    'отговор: noAnswer',
    'отговор: skipped',
    'отговор: snoozed',
    'отговор: taken',
    'отговорен предварително',
    'отказ: noFirstTime',
    'отказ: noIntakes',
    'отказ: zoneFromToday',
    'поправен отговор',
    'първи час',
    'скрит човек',
    'смяна към зимно време',
    'смяна към лятно време',
    'смяна: свършило лекарство',
    'сравнено: next',
    'сравнено: nextIntakeAt',
    'сравнено: карта',
    'сравнено: преглед',
    'сравнено: предложен първи час',
    'сравнено: приеми',
    'сравнено: приеми, когато по-ранен няма запис',
    'сравнено: промяна само с приемите по К6',
    'сравнено: само приемите по К6',
    'сравнено: чака първи час',
    'телефонът е в America/New_York',
    'телефонът е в Asia/Tokyo',
    'телефонът е в Europe/Athens',
    'телефонът е в Europe/Sofia',
    'чакащ прием на друг час',
    '„Друг прием“',
    '„Пауза“',
    '„Продължи“',
    '„Продължи“ без първи час',
  ],
);
