@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/world.dart';

/// „Според последния прием“ на 8 часа, записан в [now], с първи час [first].
Future<(World, PlanId)> _everyEight(
  String first, {
  String now = '5.01 0:30',
}) async {
  final world = World(now);
  final plan = await world.create(draft(sinceLast(8)), firstAt: at(first));
  return (world, plan);
}

/// Единственият прием, който се дава: докато няма отговор, следващ няма.
Future<DueIntake> _only(World world) async =>
    (await world.intakes('5.01 0:00', '8.01 0:00')).single;

/// Приеми няма и причината е, че се чака първи час.
Future<void> _expectNeedsFirstTime(World world, PlanId plan, String now) async {
  final result = await world.between(
    at(now),
    Moment(at(now).ms + 30 * 24 * 60 * 60 * 1000),
  );
  expect(result.intakes, isEmpty);
  expect(result.notComputed, [
    NotComputed(plan: plan, reason: NotComputedReason.needsFirstTime),
  ]);
}

/// П46: според последния прием, интервал 8 часа.
void main() {
  test('П46.1 взет в 6:40: следващият е в 14:40', () async {
    final (world, plan) = await _everyEight('5.01 6:30');
    world.moveTo('5.01 6:40');
    final taken = await world.take(plan, '5.01 6:30', takenAt: '5.01 6:40');

    final next = await _only(world);
    expect(rows([next]), ['5.01 14:40, доза 1']);
    expect(taken.key, NumberedKey(plan: plan, ordinal: 1));
    expect(next.key, NumberedKey(plan: plan, ordinal: 2));
    expect(next.startedBy, taken.key);
    expect(next.setTime, isNull);
    expect(next.nextIntakeAt, at('5.01 22:40'));
    expect(next.followRule!.startsAfter, next.key);
  });

  test('П46.2 пропуснат или без отговор за 14:00: следващият е в '
      '22:00', () async {
    for (final state in <LastIntakeState>[const Skipped(), NoAnswer()]) {
      final (world, plan) = await _everyEight('5.01 14:00');
      world.moveTo('5.01 15:00');
      final due = await world.due(plan, '5.01 14:00');
      world.answer(due, state, at('5.01 15:00'));

      expect(rows([await _only(world)]), ['5.01 22:00, доза 1']);
    }
  });

  test('П46.3 без отговор за 14:00, после взет в 15:30: следващият е в '
      '23:30', () async {
    final (world, plan) = await _everyEight('5.01 14:00');
    world.moveTo('5.01 16:00');
    final due = await world.noAnswer(
      plan,
      '5.01 14:00',
      recorded: '5.01 15:00',
    );
    world.answer(due, Taken(takenAt: at('5.01 15:30')), at('5.01 16:00'));

    expect(rows([await _only(world)]), ['5.01 23:30, доза 1']);
  });

  test('П46.4 насрочен за 14:00, вписан взет в 12:00: следващият е в '
      '20:00', () async {
    for (final isPlanned in [true, false]) {
      final (world, plan) = await _everyEight('5.01 14:00');
      world.moveTo('5.01 12:10');
      if (isPlanned) {
        await world.take(
          plan,
          '5.01 14:00',
          takenAt: '5.01 12:00',
          recorded: '5.01 12:10',
        );
      } else {
        world.other(plan, takenAt: '5.01 12:00', recorded: '5.01 12:10');
      }

      expect(rows([await _only(world)]), [
        '5.01 20:00, доза 1',
      ], reason: isPlanned ? 'с „да“' : 'с „Друг прием“');
    }
  });

  test('П46.5 вписан взет вчера, по-стар от последния: остава 14:00', () async {
    final (world, plan) = await _everyEight('4.01 14:00', now: '4.01 12:00');
    world.moveTo('5.01 10:00');
    expect(rows(await world.takeAllFrom('4.01 12:00')), [
      '4.01 14:00, доза 1',
      '4.01 22:00, доза 1',
      '5.01 6:00, доза 1',
    ]);
    world.other(plan, takenAt: '4.01 20:00', recorded: '5.01 10:00');

    expect(rows([await _only(world)]), ['5.01 14:00, доза 1']);
  });

  test('П46.6 нов план в 10:00 с първи час 14:00, вписан взет в 11:00: '
      'следващият е в 19:00', () async {
    final (world, plan) = await _everyEight('5.01 14:00', now: '5.01 10:00');
    world.moveTo('5.01 11:05');
    world.other(plan, takenAt: '5.01 11:00', recorded: '5.01 11:05');

    expect(rows([await _only(world)]), ['5.01 19:00, доза 1']);
  });

  test('П46.7 следващият чака от 22:45, а в 23:40 първият е отбелязан взет в '
      '15:30: същият прием е за 23:30', () async {
    final (world, plan) = await _everyEight('5.01 14:45');
    world.moveTo('5.01 23:40');
    final first = await world.noAnswer(
      plan,
      '5.01 14:45',
      recorded: '5.01 15:45',
    );
    final waiting = await world.wait(plan, '5.01 22:45');
    world.answer(first, Taken(takenAt: at('5.01 15:30')), at('5.01 23:40'));

    final moved = await _only(world);
    expect(rows([moved]), ['5.01 23:30, доза 1']);
    expect(moved.key, waiting.key);
    expect(moved.nextIntakeAt, at('6.01 7:30'));
  });

  test('П46.8 чака от 14:00, в 14:10 е вписан „Друг прием“ в 12:00: същият '
      'минава на 20:00', () async {
    final (world, plan) = await _everyEight('5.01 14:00');
    world.moveTo('5.01 14:10');
    final waiting = await world.wait(plan, '5.01 14:00');
    world.other(plan, takenAt: '5.01 12:00', recorded: '5.01 14:10');

    final moved = await _only(world);
    expect(rows([moved]), ['5.01 20:00, доза 1']);
    expect(moved.key, waiting.key);
  });

  test('П46.9 чака от 20:00, дозата става 2 от утре, вписан е взет в 19:00: '
      'същият минава на 3:00 с доза 2', () async {
    final (world, plan) = await _everyEight('5.01 12:00');
    await world.take(plan, '5.01 12:00');
    world.moveTo('5.01 20:05');
    final waiting = await world.wait(plan, '5.01 20:00');
    final old = await world.newest(plan);
    await world.edit(
      plan,
      draft(sinceLast(8, dose: pills(2))),
      from: const FromTomorrow(),
    );
    final fresh = await world.newest(plan);
    final still = await _only(world);
    expect(rows([still]), ['5.01 20:00, доза 1']);
    expect(still.version, old.id);
    expect(
      still.followRule,
      IntervalFollow(
        startsAfter: waiting.key,
        version: old.id,
        everyMinutes: 480,
        later: (from: at('6.01 0:00'), version: fresh.id),
      ),
    );
    world.moveTo('5.01 20:15');
    world.other(plan, takenAt: '5.01 19:00', recorded: '5.01 20:15');

    final moved = await _only(world);
    expect(rows([moved]), ['6.01 3:00, доза 2']);
    expect(moved.key, waiting.key);
    expect(moved.version, (await world.newest(plan)).id);
  });

  test('П46.10 „Продължи“ след пауза: няма прием, докато не се въведе първи '
      'час', () async {
    final (world, plan) = await _everyEight('5.01 6:00');
    world.moveTo('5.01 10:00');
    await world.take(plan, '5.01 6:00');
    await world.pause(plan);
    world.moveTo('6.01 10:00');
    await world.resume(plan);
    await _expectNeedsFirstTime(world, plan, '6.01 10:00');

    await world.apply(
      SetFirstTime(
        plan: plan,
        firstAt: at('6.01 14:00'),
        phoneZone: world.phoneZone,
      ),
    );
    expect(await world.rings('6.01 10:00', '9.01 0:00'), [
      '6.01 14:00, доза 1',
    ]);
  });

  test('П46.11 човекът е скрит на 1.01 и върнат на 20.01: няма прием, докато '
      'не се въведе първи час', () async {
    final (world, plan) = await _everyEight('1.01 6:00', now: '1.01 0:30');
    world.moveTo('1.01 10:00');
    await world.take(plan, '1.01 6:00');
    await world.hide();
    world.moveTo('20.01 10:00');
    await world.show();
    await _expectNeedsFirstTime(world, plan, '20.01 10:00');

    await world.apply(
      SetFirstTime(
        plan: plan,
        firstAt: at('20.01 14:00'),
        phoneZone: world.phoneZone,
      ),
    );
    expect(await world.rings('20.01 10:00', '23.01 0:00'), [
      '20.01 14:00, доза 1',
    ]);
  });

  test('П46.12 скрит в 9:00 и върнат в 10:00, насрочен за 14:00: остава '
      '14:00', () async {
    final (world, plan) = await _everyEight('5.01 6:00');
    world.moveTo('5.01 9:00');
    await world.take(plan, '5.01 6:00');
    await world.hide();
    world.moveTo('5.01 10:00');
    await world.show();

    expect(await world.rings('5.01 10:00', '8.01 0:00'), [
      '5.01 14:00, доза 1',
    ]);
  });

  /// Взет в 20:00, насрочен за 4:00; в 21:00 интервалът става 6 часа от утре.
  Future<(World, PlanId)> sixHours() async {
    final (world, plan) = await _everyEight('5.01 12:00');
    world.moveTo('5.01 21:00');
    await world.take(plan, '5.01 12:00');
    await world.take(plan, '5.01 20:00');
    final entered = draft(sinceLast(6), chosen: {Chosen.interval});
    final change = world.editing(plan, entered, from: const FromTomorrow());

    // Екранът първо пита без първи час, за да попълни полето (BR5.6).
    expect(codes(await world.refuse(change)), [
      (ProblemCode.noFirstTime, 'firstAt'),
    ]);
    final asked = await world.tryChange(change);
    expect(asked.suggestedFirstAt, at('6.01 4:00'));
    expect(asked.effectiveFrom, at('6.01 0:00'));

    await world.edit(
      plan,
      entered,
      from: const FromTomorrow(),
      firstAt: at('6.01 4:00'),
    );
    return (world, plan);
  }

  test('П46.13 интервалът става 6 часа: предложен е 4:00, после през 6 '
      'часа', () async {
    final (world, plan) = await sixHours();
    expect(rows([await _only(world)]), ['6.01 4:00, доза 1']);
    world.moveTo('6.01 4:05');
    await world.take(plan, '6.01 4:00');
    expect(rows([await _only(world)]), ['6.01 10:00, доза 1']);

    // Отделно: старият прием още чака, когато интервалът се сменя.
    final (other, late) = await _everyEight('5.01 12:00');
    await other.take(late, '5.01 12:00');
    other.moveTo('5.01 20:05');
    final waiting = await other.wait(late, '5.01 20:00');
    other.moveTo('5.01 20:30');
    await other.edit(
      late,
      draft(sinceLast(6), chosen: {Chosen.interval}),
      from: const FromTomorrow(),
      firstAt: at('6.01 4:00'),
    );
    final still = await _only(other);
    expect(rows([still]), ['5.01 20:00, доза 1']);
    expect(still.nextIntakeAt, at('6.01 4:00'));
    expect(
      still.followRule,
      IntervalFollow(
        startsAfter: waiting.key,
        version: (await other.newest(late)).id,
        everyMinutes: 360,
        newBase: (baseFrom: at('6.01 0:00'), notBefore: at('6.01 4:00')),
      ),
    );
    other.moveTo('5.01 20:35');
    other.answer(waiting, Taken(takenAt: other.now), other.now);
    expect(rows([await _only(other)]), ['6.01 4:00, доза 1']);
  });

  test('П46.14 същото, но в 23:30 е вписан още един взет: 5:30', () async {
    final (world, plan) = await sixHours();
    world.moveTo('5.01 23:30');
    world.other(plan, takenAt: '5.01 23:30');
    expect(rows([await _only(world)]), ['6.01 5:30, доза 1']);
  });
}
