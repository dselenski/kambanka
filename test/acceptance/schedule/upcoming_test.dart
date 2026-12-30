@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/scenes.dart';

/// Всеки ден в 8:00 с доза 1; на 3.01 е записана доза 2 от 10.01.
Future<(World, PlanId)> _upcoming() async {
  final world = World('3.01 0:30');
  final plan = await world.create(draft(clock(['8:00'])));
  world.moveTo('3.01 10:00');
  await world.takeAllFrom('3.01 0:30');
  await world.edit(
    plan,
    draft(clock(['8:00'], dose: pills(2))),
    from: FromDate(date: day('10.01')),
  );
  return (world, plan);
}

/// А в 8:00 и Б в 9:00 са отделни, а от 10.01 е записана поредица: Б в 10:00 и
/// А 10 минути след него. Сега е 5.01, 12:00, и всичко дотук е взето.
Future<(World, PlanId, PlanId)> _upcomingSequence() async {
  final world = World('3.01 0:30');
  final a = await world.create(draft(clock(['8:00'])));
  final b = await world.create(draft(clock(['9:00'])));
  world.moveTo('3.01 12:00');
  await world.apply(
    world.editingSequence(b, [
      (b, draft(clock(['10:00']), chosen: {Chosen.times})),
      (a, draft(afterPrevious(10), chosen: {Chosen.kind})),
    ], from: FromDate(date: day('10.01'))),
  );
  world.moveTo('5.01 12:00');
  await world.takeAllFrom('3.01 0:30');
  expect(await world.ringsOn('10.01', names: {a: 'А', b: 'Б'}), [
    'Б 10.01 10:00, доза 1',
  ]);
  return (world, a, b);
}

/// Приемите от следващия ден до 14.01 включително.
Future<List<String>> _rest(World world, String from) =>
    world.rings('$from 10:30', '15.01 0:00');

void main() {
  group('П43 предстояща промяна, пауза, спиране и скриване', () {
    test('П43.1 примерът: 2 таблетки от 10.01 отпадат, когато часът става '
        '9:00 от утре', () async {
      final (world, plan) = await _upcoming();
      final upcoming = await world.newest(plan);
      world.moveTo('5.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      final outcome = await world.edit(
        plan,
        draft(clock(['9:00']), chosen: {Chosen.times}),
        from: const FromTomorrow(),
      );

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      expect((await world.newest(plan)).cancels, [upcoming.id]);
      expect(await _rest(world, '5.01'), daily(dates('6.01', 9), ['9:00']));
    });

    test('П43.2 нова промяна: важи новата, преди и след 10.01', () async {
      final (world, plan) = await _upcoming();
      world.moveTo('5.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      final outcome = await world.edit(
        plan,
        draft(clock(['8:00'], dose: pills(3))),
      );

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      expect(
        await _rest(world, '5.01'),
        daily(dates('6.01', 9), ['8:00'], dose: 'доза 3'),
      );
    });

    test('П43.3 нова доза на пауза: не звъни, а след „Продължи“ е с '
        'нея', () async {
      final (world, plan) = await _upcoming();
      world.moveTo('4.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      await world.pause(plan);
      world.moveTo('5.01 10:00');
      final outcome = await world.edit(
        plan,
        draft(clock(['8:00'], dose: pills(3))),
      );

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      expect((await world.newest(plan)).status, PlanStatus.paused);
      expect(await _rest(world, '4.01'), isEmpty);
      world.moveTo('12.01 10:00');
      await world.resume(plan);
      expect(
        await _rest(world, '4.01'),
        daily(['13.01', '14.01'], ['8:00'], dose: 'доза 3'),
      );
    });

    test('П43.4 „Пауза“: не звъни и след 10.01; новата доза чака '
        '„Продължи“', () async {
      final (world, plan) = await _upcoming();
      world.moveTo('5.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      await world.pause(plan);

      expect(await _rest(world, '5.01'), isEmpty);
      world.moveTo('12.01 10:00');
      await world.resume(plan);
      expect(
        await _rest(world, '5.01'),
        daily(['13.01', '14.01'], ['8:00'], dose: 'доза 2'),
      );
    });

    test('П43.5 „Пауза“ и „Продължи“ на 8.01: старата доза, а от 10.01 '
        'новата', () async {
      final (world, plan) = await _upcoming();
      world.moveTo('5.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      await world.pause(plan);
      world.moveTo('8.01 7:00');
      await world.resume(plan);

      expect(await _rest(world, '5.01'), [
        ...daily(['8.01', '9.01'], ['8:00']),
        ...daily(dates('10.01', 5), ['8:00'], dose: 'доза 2'),
      ]);
    });

    test('П43.6 „Спри“: не звъни нито преди, нито след 10.01', () async {
      final (world, plan) = await _upcoming();
      world.moveTo('5.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      final outcome = await world.stop(plan);

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      expect(outcome.records.whereType<PlanVersion>(), hasLength(1));
      expect(await _rest(world, '5.01'), isEmpty);
    });

    test('П43.7 скриване и връщане: старата доза, а от 10.01 новата', () async {
      final (world, _) = await _upcoming();
      world.moveTo('5.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      await world.hide();
      expect(await _rest(world, '5.01'), isEmpty);
      world.moveTo('7.01 10:00');
      await world.show();

      expect(await _rest(world, '5.01'), [
        ...daily(['8.01', '9.01'], ['8:00']),
        ...daily(dates('10.01', 5), ['8:00'], dose: 'доза 2'),
      ]);
    });

    test('П43.8 „Пауза“ и „Продължи“ на 6.01, когато действащата е спряна: '
        'новият график от 10.01', () async {
      final world = World('3.01 0:30');
      final plan = await world.create(draft(clock(['8:00'])));
      world.moveTo('4.01 10:00');
      await world.takeAllFrom('3.01 0:30');
      await world.stop(plan);
      world.moveTo('4.01 11:00');
      await world.edit(
        plan,
        draft(clock(['9:00'], dose: pills(2)), chosen: {Chosen.times}),
        from: FromDate(date: day('10.01')),
      );
      final expected = daily(dates('10.01', 5), ['9:00'], dose: 'доза 2');
      expect(await _rest(world, '4.01'), expected);

      world.moveTo('6.01 10:00');
      final paused = await world.pause(plan);
      // Наново се записва само предстоящата (BR6.8).
      final record = paused.records.whereType<PlanVersion>().single;
      expect(record.effectiveFrom, at('10.01 0:00'));
      expect(await _rest(world, '4.01'), isEmpty);
      world.moveTo('6.01 11:00');
      await world.resume(plan);
      expect(await _rest(world, '4.01'), expected);
    });

    test('П43.9 преди поредица от 10.01 се сменя едно от двете лекарства: '
        'поредицата отпада, другото остава', () async {
      for (final changesFirst in [true, false]) {
        final (world, a, b) = await _upcomingSequence();
        final (changed, other, time) = changesFirst
            ? (b, a, '8:00')
            : (a, b, '9:00');
        final outcome = await world.edit(
          changed,
          draft(clock(['15:00'], dose: pills(2)), chosen: {Chosen.times}),
          from: const FromTomorrow(),
        );

        final reason = 'сменя се първото: $changesFirst';
        expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'), reason: reason);
        expect(
          await world.rings('5.01 12:00', '15.01 0:00', plan: changed),
          daily(dates('6.01', 9), ['15:00'], dose: 'доза 2'),
          reason: reason,
        );
        expect(
          await world.rings('5.01 12:00', '15.01 0:00', plan: other),
          daily(dates('6.01', 9), [time]),
          reason: reason,
        );
      }
    });

    test('П43.10 преди поредица от 10.01 едно от двете лекарства е на '
        'пауза: поредицата отпада, другото остава', () async {
      for (final pausesFirst in [true, false]) {
        final (world, a, b) = await _upcomingSequence();
        final (paused, pausedTime, other, time) = pausesFirst
            ? (b, '9:00', a, '8:00')
            : (a, '8:00', b, '9:00');
        final outcome = await world.pause(paused);

        final reason = 'на пауза е първото: $pausesFirst';
        expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'), reason: reason);
        expect(
          await world.rings('5.01 12:00', '15.01 0:00', plan: paused),
          isEmpty,
          reason: reason,
        );
        expect(
          await world.rings('5.01 12:00', '15.01 0:00', plan: other),
          daily(dates('6.01', 9), [time]),
          reason: reason,
        );

        // „Продължи“ не връща поредицата.
        world.moveTo('12.01 12:00');
        await world.resume(paused);
        expect(
          await world.rings('12.01 12:00', '15.01 0:00', plan: paused),
          daily(['13.01', '14.01'], [pausedTime]),
          reason: reason,
        );
        expect(
          await world.rings('12.01 12:00', '15.01 0:00', plan: other),
          daily(['13.01', '14.01'], [time]),
          reason: reason,
        );
      }
    });

    test('П43.11 спрян с нов график от 10.01, „Пауза“ и смяна на графика: '
        'не звъни до „Продължи“', () async {
      for (final from in <StartFrom>[
        const FromToday(),
        FromDate(date: day('8.01')),
      ]) {
        final world = World('3.01 0:30');
        final plan = await world.create(draft(clock(['8:00'])));
        world.moveTo('4.01 10:00');
        await world.takeAllFrom('3.01 0:30');
        await world.stop(plan);
        world.moveTo('4.01 11:00');
        await world.edit(
          plan,
          draft(clock(['9:00'], dose: pills(2)), chosen: {Chosen.times}),
          from: FromDate(date: day('10.01')),
        );
        world.moveTo('5.01 10:00');
        await world.pause(plan);
        world.moveTo('5.01 11:00');
        final outcome = await world.edit(
          plan,
          draft(clock(['15:00'], dose: pills(3)), chosen: {Chosen.times}),
          from: from,
        );

        expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
        expect((await world.newest(plan)).status, PlanStatus.paused);
        expect(await _rest(world, '4.01'), isEmpty, reason: '$from');
        world.moveTo('12.01 10:00');
        await world.resume(plan);
        expect(
          await _rest(world, '4.01'),
          daily(dates('12.01', 3), ['15:00'], dose: 'доза 3'),
          reason: '$from',
        );
      }
    });
  });

  group('П69 две предстоящи промени след преместен часовник', () {
    test('П69.1 „Пауза“ спира и двете, а „Продължи“ връща и двете', () async {
      final (world, plan) = await twoUpcoming();
      final outcome = await world.pause(plan);

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      // Нищо, също на 10, 15 и 20.01.
      expect(await world.rings('2.01 10:00', '21.01 0:00'), isEmpty);
      world.moveTo('3.01 10:00');
      await world.resume(plan);
      expect(await world.rings('3.01 10:00', '21.01 0:00'), [
        ...daily(dates('4.01', 6), ['9:00']),
        ...daily(dates('10.01', 5), ['9:00'], dose: 'доза 2'),
        ...daily(dates('15.01', 6), ['9:00'], dose: 'доза 3'),
      ]);
    });

    test('П69.2 нова промяна отменя и двете', () async {
      final (world, plan) = await twoUpcoming();
      final upcoming = (await world.plan(plan)).versions.skip(1);
      final ids = {for (final one in upcoming) one.id};
      final outcome = await world.edit(
        plan,
        draft(clock(['9:00'], dose: pills(4))),
        from: const FromTomorrow(),
      );

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      expect((await world.newest(plan)).cancels.toSet(), ids);
      expect(
        await world.rings('2.01 10:00', '21.01 0:00'),
        daily(dates('3.01', 18), ['9:00'], dose: 'доза 4'),
      );
    });

    test('П69.3 „Спри“ отменя и двете', () async {
      final (world, plan) = await twoUpcoming();
      final upcoming = (await world.plan(plan)).versions.skip(1);
      final ids = {for (final one in upcoming) one.id};
      final outcome = await world.stop(plan);

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      expect((await world.newest(plan)).cancels.toSet(), ids);
      expect(await world.rings('2.01 10:00', '21.01 0:00'), isEmpty);
    });
  });
}
