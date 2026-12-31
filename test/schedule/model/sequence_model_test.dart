@Tags(['u2'])
@Timeout(Duration(minutes: 30))
library;

import 'package:flutter_test/flutter_test.dart';

import 'model_checks.dart';
import 'sequence_life.dart';
import 'sequence_model.dart';

/// Пропуснатото на хиляда редици. Числото се вдига само след като е ясно защо.
const _most = {
  SequenceGap.pausedAfterEarly: 10,
  SequenceGap.leftThenStopped: 10,
  SequenceGap.undoneEarly: 5,
  SequenceGap.changedFinished: 15,
  SequenceGap.partOfFinished: 5,
  SequenceGap.beforeMorning: 5,
  SequenceGap.returnedAfterHour: 5,
  SequenceGap.previewAfterEarly: 10,
};

/// Поредици и отделни планове по часовник: пакетът срещу модел, написан само по
/// правилата.
///
/// Кратко: `flutter test test/schedule/model/sequence_model_test.dart`.
/// Дълго: същото с `--dart-define=count=2000`.
void main() => checkWithModel(
  liveSequences,
  name: 'поредици',
  short: 250,
  found: const [
    801279,
    7000193,
    7000526,
    7001525,
    8001947,
    9000001,
    9000908,
    9000942,
    9001899,
    9001945,
  ],
  silent: [
    for (final one in SequenceGap.values)
      (label: one.label, silence: one.silence, mostPerThousand: _most[one]!),
  ],
  expected: [
    'взет много по-късно',
    'върнат човек',
    'звънене',
    'изключен телефон',
    'нов график след края на курса',
    'нов график след „Спри“',
    'нов отделен план',
    'нова поредица',
    'нови часове за частите от деня',
    'няма да звъни',
    'отбелязано преди реда си',
    'отговор: noAnswer',
    'отговор: skipped',
    'отговор: snoozed',
    'отговор: taken',
    'отказ: endBeforeStart',
    'отказ: zoneFromToday',
    'отменен отговор',
    'отпаднала предстояща промяна',
    'поправен отговор',
    'скрит човек',
    'смяна към зимно време',
    'смяна към лятно време',
    'смяна между „преди лягане“ и час преди сутринта',
    'смяна при свършило лекарство в поредицата',
    'смяна: влиза',
    'смяна: дни',
    'смяна: доза',
    'смяна: друго първо лекарство',
    'смяна: излизане',
    'смяна: изчаквания',
    'смяна: край',
    'смяна: местен час',
    'смяна: ново',
    'смяна: ред',
    'смяна: час',
    'сравнено: next',
    'сравнено: засегнати планове',
    'сравнено: карта',
    'сравнено: кое лекарство губи приемите си',
    'сравнено: край на повторението',
    'сравнено: отказ без нито един прием',
    'сравнено: преглед',
    'сравнено: приеми',
    'сравнено: промяна само с приемите по К6',
    'сравнено: само приемите по К6',
    'телефонът е в America/New_York',
    'телефонът е в Asia/Tokyo',
    'телефонът е в Europe/Athens',
    'телефонът е в Europe/Sofia',
    '„Пауза“',
    '„Продължи“',
    '„Спри“',
    '„няма отговор“ на по-късен ден',
  ],
);
