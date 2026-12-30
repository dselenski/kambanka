@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'change_desk.dart';

/// А в 9:00 и Б след 10 минути; от 10.01 в поредицата влиза и новото В.
Future<(Desk, PlanId, PlanId, PlanId)> _joining({bool isFirst = false}) async {
  final desk = Desk('5.01 0:30');
  final [a, b] = await desk.create([
    draft(clock(['9:00'])),
    draft(afterPrevious(10)),
  ]);
  final [c] = await desk.join(
    a,
    isFirst
        ? [
            (null, draft(clock(['8:00']))),
            (a, draft(afterPrevious(15))),
            (b, draft(afterPrevious(10))),
          ]
        : [
            (a, draft(clock(['9:00']))),
            (b, draft(afterPrevious(10))),
            (null, draft(afterPrevious(15))),
          ],
    from: '10.01',
  );
  desk.moveTo('6.01 8:00');
  return (desk, a, b, c);
}

/// А е сам в 9:00; от 10.01 след него влизат [count] нови лекарства.
Future<(Desk, PlanId, List<PlanId>)> _joiningAlone(int count) async {
  final desk = Desk('5.01 0:30');
  final [a] = await desk.create([
    draft(clock(['9:00'])),
  ]);
  final fresh = await desk.join(a, [
    (a, draft(clock(['9:00']))),
    for (var i = 0; i < count; i++) (null, draft(afterPrevious(15))),
  ], from: '10.01');
  desk.moveTo('6.01 8:00');
  return (desk, a, fresh);
}

void main() {
  Future<void> expectIdle(Desk desk, PlanId plan, PlanStatus status) async {
    final version = await desk.newest(plan);
    expect(version.sequence, isNull);
    expect(version.timetable, isNull);
    expect(version.status, status);
  }

  test('„Пауза“ и „Спри“ на чакащото не спират действащата поредица '
      '(К6)', () async {
    for (final isPause in [true, false]) {
      final (desk, a, b, c) = await _joining();
      final outcome = await desk.apply(
        isPause ? desk.pausing(c) : desk.stopping(c),
      );

      expect(outcome.cancelsUpcomingFrom, at('10.01 0:00'));
      expect(
        await desk.rings('6.01 8:00', '12.01 0:00', plan: a),
        daily(dates('6.01', 6), ['9:00']),
      );
      expect((await desk.newest(b)).status, PlanStatus.active);
      expect((await desk.newest(b)).sequence!.position, 2);
      await expectIdle(
        desk,
        c,
        isPause ? PlanStatus.paused : PlanStatus.stopped,
      );
    }
  });

  test('смяна на А преди влизането: чакащото остава без график, и когато е '
      'щяло да е първо', () async {
    for (final isFirst in [true, false]) {
      final (desk, a, b, c) = await _joining(isFirst: isFirst);
      await desk.apply(desk.editing(a, draft(clock(['9:00'], dose: pills(2)))));

      await expectIdle(desk, c, PlanStatus.active);
      expect((await desk.newest(a)).sequence!.position, 1);
      expect((await desk.newest(b)).sequence!.position, 2);
      desk.moveTo('10.01 12:00');
      await desk.take(a, '10.01 9:00');
      await desk.take(b, '10.01 9:10');
      expect(await desk.rings('10.01 0:00', '11.01 0:00'), isEmpty);
    }
  });

  test('нов ред на действащата поредица без чернова за чакащото', () async {
    final (desk, a, b, c) = await _joining();
    await desk.apply(
      desk.arranging(a, [
        (a, draft(clock(['9:00']))),
        (b, draft(afterPrevious(20))),
      ]),
    );
    await expectIdle(desk, c, PlanStatus.active);

    final rule = phaseOf(await desk.newest(b)).rule as AfterPreviousRule;
    expect(rule.waitMinutes, 20);
  });

  test('чернова и за чакащото: влиза от избрания ден', () async {
    final (desk, a, b, c) = await _joining();
    await desk.apply(
      desk.arranging(a, [
        (a, draft(clock(['9:00']))),
        (b, draft(afterPrevious(10))),
        (c, draft(afterPrevious(30))),
      ]),
    );
    final version = await desk.newest(c);
    expect(version.sequence!.position, 3);
    expect(version.effectiveFrom, desk.now);
    expect(version.sequence!.id, (await desk.newest(a)).sequence!.id);
  });

  test('чакащо лекарство излиза със свой график или се маха', () async {
    for (final hasDraft in [true, false]) {
      final (desk, a, [c, d]) = await _joiningAlone(2);
      await desk.apply(
        desk.leaving(c, hasDraft ? draft(clock(['15:00'])) : null),
      );

      expect(
        await desk.rings('6.01 8:00', '12.01 0:00', plan: a),
        daily(dates('6.01', 6), ['9:00']),
      );
      expect((await desk.newest(a)).sequence, isNull);
      await expectIdle(desk, d, PlanStatus.active);
      if (hasDraft) {
        expect(
          await desk.rings('6.01 8:00', '9.01 0:00', plan: c),
          daily(['7.01', '8.01'], ['15:00']),
        );
      } else {
        await expectIdle(desk, c, PlanStatus.stopped);
      }
    }
  });

  test('„след предишното“ за чакащо се отказва, а свой час се записва '
      '(BR7.4)', () async {
    final (desk, a, [c]) = await _joiningAlone(1);
    final entered = draft(afterPrevious(15, dose: pills(2)));
    expect(codes(await desk.refuse(desk.editing(c, entered))), [
      (ProblemCode.sequenceTooShort, 'phases'),
    ]);
    await desk.apply(desk.editing(c, draft(clock(['15:00']))));
    expect((await desk.newest(c)).sequence, isNull);
    expect((await desk.newest(a)).sequence, isNull);
  });

  test('паузата на чакащо или спряно лекарство се помни до „Продължи“ '
      '(К6)', () async {
    for (final isStopped in [true, false]) {
      final Desk desk;
      final PlanId plan;
      if (isStopped) {
        desk = Desk('3.01 0:30');
        final [a] = await desk.create([
          draft(clock(['9:00'])),
        ]);
        [plan] = await desk.create([
          draft(clock(['12:00'])),
        ]);
        desk.moveTo('4.01 10:00');
        await desk.apply(desk.stopping(plan));
        await desk.join(a, [
          (a, draft(clock(['9:00']))),
          (plan, draft(afterPrevious(10))),
        ], from: '10.01');
      } else {
        final (joined, _, [c]) = await _joiningAlone(1);
        desk = joined;
        plan = c;
      }
      desk.moveTo('6.01 8:00');
      await desk.apply(desk.pausing(plan));
      await expectIdle(desk, plan, PlanStatus.paused);
      await desk.apply(desk.editing(plan, draft(clock(['11:00']))));
      expect((await desk.newest(plan)).status, PlanStatus.paused);
      expect(await desk.rings('6.01 8:00', '8.01 0:00', plan: plan), isEmpty);
      await desk.apply(desk.resuming(plan));
      expect(
        await desk.rings('6.01 8:00', '8.01 0:00', plan: plan),
        daily(['6.01', '7.01'], ['11:00']),
      );
    }
  });

  test('върнат часовник: още незапочналата поредица се променя цяла', () async {
    for (final hasWaiting in [true, false]) {
      final desk = Desk('10.01 8:00');
      final [a, b] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10)),
      ]);
      if (hasWaiting) {
        await desk.join(a, [
          (a, draft(clock(['9:00']))),
          (b, draft(afterPrevious(10))),
          (null, draft(afterPrevious(15))),
        ], from: '15.01');
      }
      desk.moveTo('5.01 8:00');
      await desk.apply(desk.pausing(a));
      for (final (index, one) in [a, b].indexed) {
        final version = await desk.newest(one);
        expect(version.status, PlanStatus.paused);
        expect(version.sequence!.position, index + 1);
        expect(version.timetable, isNotNull);
      }
      expect(await desk.rings('5.01 8:00', '20.01 0:00'), isEmpty);
    }
  });
}
