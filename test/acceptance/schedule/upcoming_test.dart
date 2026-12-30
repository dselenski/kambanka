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
