@Tags(['u1'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/reminders/reminders.dart';

import 'support/fake_ports.dart';

/// Приемни тестове П01 до П19 откъм Dart.
///
/// Всеки случай от `contracts/what-rings/` тръгва от записаното „before“ и минава
/// през стъпките си. След всяка стъпка редовете, чакането и приетата карта са
/// точно като в примера. Същите карти минават през Ringer в
/// `WhatRingsExamplesTest.kt`; така двата езика дават едно и също звънене.
void main() {
  const examples = {
    'П01 никой не отговаря': 'p01-no-answer',
    'П02 „Спри звука“ и две нови карти': 'p02-silence',
    'П03 „Спри звука“ 3 минути преди границата': 'p03-silence-before-limit',
    'П04 „Взех“ два пъти': 'p04-taken-twice',
    'П05 „Взех“, докато Dart смята карта': 'p05-press-while-computing',
    'П06 пуснат преди границата': 'p06-started-before-limit',
    'П07 пуснат след границата': 'p07-started-after-limit',
    'П08 белегът важи веднъж': 'p08-ring-now-once',
    'П09 часовникът е върнат': 'p09-clock-back',
    'П10 „Не е взето“': 'p10-not-taken',
    'П11 нов час, докато приемът чака': 'p11-new-time-while-waiting',
    'П12 седемте случая на смяна на часа': 'p12-change-time',
    'П13 първият прием на ново име': 'p13-first-intake',
    'П14 „Не е взето“ и после нов час': 'p14-not-taken-then-new-time',
    'П15 два чакащи приема': 'p15-two-waiting',
    'П16 следващият прием е граница': 'p16-next-intake-is-limit',
    'П17 смяна на времето': 'p17-daylight-saving',
    'П18 изключен 31 дни': 'p18-off-31-days',
    'П19 нова часова зона': 'p19-zone-change',
  };
  for (final MapEntry(key: name, value: file) in examples.entries) {
    test(name, () async {
      final example = readContract('what-rings/$file.json');
      final cases = _maps(example['dart']);
      expect(cases, isNotEmpty);
      for (final one in cases) {
        await _Case(example, one).check();
      }
    });
  }

  test('П05 отказаната карта се повтаря точно веднъж', () async {
    final example = readContract('what-rings/p05-press-while-computing.json');
    final one = _Case(example, _maps(example['dart']).single);
    await one.check();
    expect(one.world.phone.mapResults.take(2), ['missingPresses', 'accepted']);
    expect(
      one.world.phone.mapResults.where((result) => result != 'accepted'),
      hasLength(1),
    );
  });
}

class _Case {
  _Case(this.example, this.node) {
    final steps = _maps(node['steps']);
    final before = node['before']! as JsonMap;
    world = TestWorld(
      now: steps.first['at']! as int,
      zone: example['zone']! as JsonMap,
      firstRing: before['firstRing'] as JsonMap?,
      map: before['map'] == null ? null : _map(before['map']! as String),
    );
  }

  final JsonMap example;
  final JsonMap node;
  late final TestWorld world;

  JsonMap _map(String name) => (example['maps']! as JsonMap)[name]! as JsonMap;

  Future<void> check() async {
    final reminders = createReminders(world.ports);
    var number = 0;
    for (final step in _maps(node['steps'])) {
      number++;
      final where = '${example['id']}, „${node['name']}“, стъпка $number';
      final mapsBefore = world.phone.map?['mapVersion'] as int? ?? 0;
      world.phone.quiet.clear();
      await _do(reminders, step, where);
      _checkAfter(step, where, mapsBefore);
    }
  }

  Future<void> _do(Reminders reminders, JsonMap step, String where) async {
    world.clock.moment = step['at']! as int;
    if (step['zone'] case final JsonMap zone) {
      world.clock.useZone(zone);
      world.phone.zone = zone['name']! as String;
    }
    _maps(step['presses']).forEach(world.phone.press);
    world.phone.pressWhileComputing = step['pressWhileComputing'] as JsonMap?;

    switch (step['do']) {
      case 'open':
        await reminders.open();
      case 'wake':
        const wakeId = 41;
        final done = await reminders.wake({
          'formatVersion': 1,
          'wakeId': wakeId,
          'reasons': step['reasons'],
        });
        expect(done['wakeId'], wakeId, reason: '$where: номер на събуждането');
        expect(done['result'], 'done', reason: '$where: wakeDone');
      case 'save':
        final time = (step['time']! as String).split(':').map(int.parse);
        final result = await reminders.save(
          name: step['name']! as String,
          hour: time.first,
          minute: time.last,
        );
        expect(result, ChangeResult.saved, reason: '$where: запис');
      case 'notTaken':
        final result = await reminders.notTaken(step['intakeKey']! as String);
        expect(result, ChangeResult.saved, reason: '$where: „Не е взето“');
      case final other:
        fail('Непозната стъпка: $other');
    }
  }

  void _checkAfter(JsonMap step, String where, int mapsBefore) {
    final after = step['after']! as JsonMap;
    final record = _known(world.files.firstRing);
    expect(
      _maps(record['entries']).map(_withoutNulls),
      _maps(after['entries']).map(_withoutNulls),
      reason: '$where: редовете в историята',
    );
    expect(
      _maps(record['waits']).map(_withoutNulls),
      unorderedEquals(_maps(after['waits']).map(_withoutNulls)),
      reason: '$where: чакащите приеми',
    );

    final expected = _map(after['map']! as String);
    final accepted = _known(world.phone.map!);
    expect(
      accepted['mapVersion'],
      greaterThan(mapsBefore),
      reason: '$where: нова карта',
    );
    expect(
      accepted['lastPressNumber'],
      expected['lastPressNumber'],
      reason: '$where: последното натискане в картата',
    );
    expect(
      _rings(accepted),
      _rings(expected),
      reason: '$where: приемите в картата',
    );
    expect(
      record['lastPressNumber'],
      expected['lastPressNumber'],
      reason: '$where: последното натискане в записа',
    );
    expect(
      record['lastMapVersion'],
      accepted['mapVersion'],
      reason: '$where: номерът на картата в записа',
    );

    final texts = world.phone.texts!;
    expect(texts['mapVersion'], accepted['mapVersion'], reason: where);
    expect(
      {for (final one in _maps(texts['medicines'])) one['name']},
      {for (final one in _maps(record['names'])) one['name']},
      reason: '$where: имената в текстовете',
    );

    if (after['quiet'] case final JsonMap quiet) {
      expect(world.phone.quiet, hasLength(1), reason: '$where: тихо известие');
      final shown = world.phone.quiet.single;
      expect(shown['target'], 'missedIntakes', reason: where);
      expect(shown['title'], quiet['title'], reason: where);
      expect(shown['body'], quiet['body'], reason: where);
    }
  }

  /// Приемите до „comparedUntil“, само с полетата, които U1 ползва. Примерите
  /// носят първите дни на картата, а не всичките 30.
  List<JsonMap> _rings(JsonMap map) => [
    for (final ring in _maps(map['rings']))
      if (ring['plannedAt']! as int <= (node['comparedUntil']! as int))
        {
          for (final field in const [
            'intakeKey',
            'slotId',
            'planVersionId',
            'personId',
            'medicineId',
            'plannedAt',
            'at',
            'windowStart',
            'attemptsFrom',
            'countFrom',
            'nextIntakeAt',
          ])
            field: ring[field],
        },
  ];

  /// Новите идентификатори са случайни. Тук те получават имената от примера по
  /// реда си във временния запис.
  JsonMap _known(JsonMap document) {
    final record = world.files.firstRing;
    final ids = <String, String>{
      record['dataSetId']! as String: 'data-set-1',
      record['personId']! as String: 'person-1',
    };
    var versions = 0;
    for (final (index, name) in _maps(record['names']).indexed) {
      ids[name['medicineId']! as String] = 'medicine-${index + 1}';
      ids[name['planId']! as String] = 'plan-${index + 1}';
      ids[name['slotId']! as String] = 'slot-${index + 1}';
      for (final version in _maps(name['versions'])) {
        ids[version['planVersionId']! as String] = 'version-${++versions}';
      }
    }
    var text = jsonEncode(document);
    ids.forEach((id, known) => text = text.replaceAll(id, known));
    return jsonDecode(text) as JsonMap;
  }
}

List<JsonMap> _maps(Object? list) =>
    (list as List<Object?>? ?? const []).cast<JsonMap>();

JsonMap _withoutNulls(JsonMap node) => {
  for (final MapEntry(:key, :value) in node.entries) key: ?value,
};
