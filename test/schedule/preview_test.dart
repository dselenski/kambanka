// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'change_desk.dart' hide startHours;
import 'rules_data.dart' as data;
import 'rules_data.dart'
    show elapsed, numbered, plan1, rulesOf, since, single, version;

/// Прегледът преди „Запази“: последният стар прием и двата нови (BR7.5).
void main() {
  test('поредица с „преди лягане“ след полунощ, „от утре“', () async {
    final desk = Desk('4.01 7:00');
    await desk.apply(
      desk.hoursOf(hoursSet(fourHours('8:00', '13:00', '20:00', '0:30'))),
    );
    final [a, b] = await desk.create([
      draft(clock(['преди лягане'])),
      draft(afterPrevious(10)),
    ]);
    await desk.takeUntil('6.01 12:00');
    final change = desk.arranging(a, [
      (a, draft(clock(['преди лягане'], dose: pills(2)))),
      (b, draft(afterPrevious(20, dose: pills(2)))),
    ], from: const FromTomorrow());
    // Нощта от 6 към 7 е по стария план: търсенето я подминава.
    expect(await desk.preview(change), [
      '7.01 0:40, доза 1',
      '8.01 0:30, доза 2',
      '8.01 0:50, доза 2',
    ]);
  });

  test(
    'последният ден: второто е взето рано, а първото още предстои',
    () async {
      final desk = Desk('4.01 7:00');
      final last = DraftDate(lastDate: day('5.01'));
      final [a, b] = await desk.create([
        draft(clock(['15:00']), end: last),
        draft(afterPrevious(10), end: last),
      ]);
      await desk.takeUntil('5.01 2:53');
      final entry = desk.history.last;
      final slot = (entry.key! as DatedKey).slot;
      desk.history = [
        ...desk.history,
        LastIntake(
          plan: b,
          key: DatedKey(plan: b, date: day('5.01'), slot: slot),
          version: entry.version,
          plannedAt: desk.now,
          state: Taken(takenAt: desk.now),
          recordedAt: desk.now,
        ),
      ];
      desk.moveTo('5.01 9:05');
      final change = desk.editing(
        a,
        draft(clock(['15:00'], dose: pills(2)), end: last),
      );
      expect(await desk.preview(change), ['5.01 15:00, доза 1']);
      await desk.apply(change);
      expect(await desk.rings('5.01 9:05', '7.01 0:00'), [
        '5.01 15:00, доза 1',
      ]);
    },
  );

  test('без приемите на лекарство извън промяната', () async {
    final desk = Desk('6.02 7:00');
    final [_, _, left] = await desk.create([
      draft(clock(['8:00'])),
      draft(afterPrevious(10)),
      draft(afterPrevious(5)),
    ]);
    await desk.takeUntil('9.02 6:23');
    await desk.apply(
      desk.leaving(
        left,
        draft(clock(['7:00'], days: onDays({Weekday.thursday}))),
        from: const FromToday(),
      ),
    );
    await desk.takeUntil('10.02 21:08');
    final preview = desk.changes.preview(
      await desk.store.load(null),
      desk.editing(
        left,
        draft(clock(['8:00', '15:00']), chosen: {Chosen.kind, Chosen.count}),
        from: const FromTomorrow(),
      ),
      desk.now,
      desk.last,
    );
    expect({for (final one in preview.intakes) one.key.plan}, {left});
    // Последният стар е от поредицата, от която вече е излязло.
    expect(
      [for (final one in preview.intakes) local(one.plannedAt)],
      ['8.02 8:15', '11.02 8:00', '11.02 15:00'],
    );
  });

  group('чакащ прием, преместен от промяната,', () {
    Future<List<String>> preview(
      List<String> before,
      List<String> after, {
      LastIntakeState state = const Waiting(),
      String now = '5.01 10:00',
      String ringsAt = '5.01 9:00',
    }) async {
      final desk = Desk('1.01 7:00');
      final [plan] = await desk.create([draft(clock(before))]);
      desk
        ..hold(
          (await desk.rules)
              .intakes(at(ringsAt), Moment(at(ringsAt).ms + 1))
              .intakes
              .single,
          state,
        )
        ..moveTo(now);
      return desk.preview(
        desk.editing(
          plan,
          draft(clock(after, dose: pills(2)), chosen: {Chosen.times}),
        ),
      );
    }

    test('е сред новите', () async {
      expect(await preview(['9:00'], ['14:00']), [
        '4.01 9:00, доза 1',
        '5.01 14:00, доза 2',
        '6.01 14:00, доза 2',
      ]);
      expect(
        await preview(
          ['8:00', '20:00'],
          ['14:00', '20:00'],
          ringsAt: '5.01 8:00',
          now: '5.01 10:05',
        ),
        ['4.01 20:00, доза 1', '5.01 14:00, доза 2', '5.01 20:00, доза 2'],
      );
    });

    test('остава стар, когато е отложен или новият час е минал', () async {
      expect(await preview(['9:00'], ['14:00'], state: const Snoozed()), [
        '5.01 9:00, доза 1',
        '6.01 14:00, доза 2',
        '7.01 14:00, доза 2',
      ]);
      expect(await preview(['9:00'], ['8:00']), [
        '5.01 9:00, доза 1',
        '6.01 8:00, доза 2',
        '7.01 8:00, доза 2',
      ]);
    });
  });

  group('„според последния прием“ приема и чакащия за взет', () {
    Future<List<String>> preview(
      LastIntakeState state, {
      required DraftEnd end,
      int dose = 1,
    }) async {
      final desk = Desk('4.01 7:00');
      final [plan] = await desk.create([
        draft(sinceLast(8)),
      ], firstAt: at('4.01 7:40'));
      await desk.takeUntil('5.01 7:00');
      final due = (await desk.rules).next(plan, desk.now).intakes.single;
      expect(local(due.plannedAt), '5.01 7:40');
      desk
        ..hold(due, state)
        ..moveTo('5.01 10:00');
      return desk.preview(
        desk.editing(
          plan,
          draft(sinceLast(8, dose: pills(dose)), end: end),
          from: const FromTomorrow(),
        ),
      );
    }

    final states = [
      const Waiting(),
      const Snoozed(),
      Taken(takenAt: at('5.01 7:40')),
    ];

    test('след последния ден остава само последният стар (BR4.3)', () async {
      for (final state in states) {
        expect(await preview(state, end: DraftDate(lastDate: day('5.01'))), [
          '5.01 23:40, доза 1',
        ], reason: '$state');
      }
    });

    test('нова доза без край', () async {
      for (final state in states) {
        expect(await preview(state, end: const DraftNoEnd(), dose: 2), [
          '5.01 23:40, доза 1',
          '6.01 7:40, доза 2',
          '6.01 15:40, доза 2',
        ]);
      }
    });
  });

  /// Прегледът е точно каквото звъни, когато всеки прием се взима в часа си.
  Future<void> expectAsRung(
    Desk desk,
    PlanId plan,
    PlanChange change, {
    required String until,
  }) async {
    final preview = await desk.preview(change);
    final outcome = await desk.apply(change);
    final fresh = {
      for (final one in outcome.records.whereType<PlanVersion>()) one.id,
    };
    await desk.takeUntil(until);
    final rung = [
      for (final one in desk.history)
        if (one.plan == plan && one.plannedAt != null) one,
    ]..sort((a, b) => a.plannedAt!.ms.compareTo(b.plannedAt!.ms));
    final first = rung.indexWhere((one) => fresh.contains(one.version));
    final from = first < 0 ? rung.length - 1 : first - 1;
    expect(
      [for (final one in preview) one.split(',').first],
      [for (final one in rung.skip(from).take(3)) local(one.plannedAt!)],
    );
  }

  group('към „според последния прием“ от друг вид (BR5.5):', () {
    for (final (name, before, expected) in <(String, DraftRule, List<String>)>[
      (
        'по часовник',
        clock(['20:00']),
        ['5.01 20:00', '6.01 4:00', '6.01 12:00'],
      ),
      (
        'два пъти на ден',
        clock(['14:00', '20:00']),
        ['5.01 20:00', '6.01 4:00', '6.01 12:00'],
      ),
      (
        'през 12 часа',
        everyHours(12, '8:00'),
        ['5.01 20:00', '6.01 4:00', '6.01 12:00'],
      ),
      (
        'през 5 часа',
        everyHours(5, '8:00'),
        ['5.01 23:00', '6.01 7:00', '6.01 15:00'],
      ),
    ]) {
      test(name, () async {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([draft(before)]);
        await desk.takeUntil('5.01 12:00');
        final change = desk.editing(
          plan,
          draft(sinceLast(8, dose: pills(2)), chosen: {Chosen.kind}),
          from: const FromTomorrow(),
          firstAt: at('6.01 1:00'),
        );
        expect(await desk.preview(change), [
          '${expected[0]}, доза 1',
          '${expected[1]}, доза 2',
          '${expected[2]}, доза 2',
        ]);
        await expectAsRung(desk, plan, change, until: '7.01 0:00');
      });
    }

    test('от поредица', () async {
      final desk = Desk('5.01 7:00');
      final [_, left] = await desk.create([
        draft(clock(['20:00'])),
        draft(afterPrevious(10)),
      ]);
      final change = desk.leaving(
        left,
        draft(sinceLast(8, dose: pills(2)), chosen: {Chosen.kind}),
        firstAt: at('6.01 1:00'),
      );
      expect(await desk.preview(change), [
        '5.01 20:10, доза 1',
        '6.01 4:10, доза 2',
        '6.01 12:10, доза 2',
      ]);
      await expectAsRung(desk, left, change, until: '7.01 0:00');
    });

    test('чакащ и отложен се броят, взетият предварително не', () async {
      for (final (state, expected) in [
        (const Waiting(), ['5.01 9:00', '6.01 9:00', '7.01 9:00']),
        (const Snoozed(), ['5.01 9:00', '6.01 9:00', '7.01 9:00']),
        // Отговорът е отпреди промяната: първият час остава.
        (
          Taken(takenAt: at('5.01 9:00')),
          ['5.01 9:00', '6.01 1:00', '7.01 1:00'],
        ),
      ]) {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([
          draft(clock(['9:00'])),
        ]);
        desk
          ..hold((await desk.rules).next(plan, desk.now).intakes.single, state)
          ..moveTo('5.01 9:30');
        final preview = await desk.preview(
          desk.editing(
            plan,
            draft(sinceLast(24), chosen: {Chosen.kind}),
            from: const FromTomorrow(),
            firstAt: at('6.01 1:00'),
          ),
        );
        expect(preview, [for (final one in expected) '$one, доза 1']);
      }
    });
  });

  group('„според последния прием“ с край по брой (BR4.3):', () {
    for (final (name, count, taken, hours, end, first, expected)
        in <(String, int, String, int, DraftEnd, String?, List<String>)>[
          (
            'последният е по стария график',
            5,
            '5.01 7:00',
            8,
            DraftCount(count: 5),
            null,
            ['6.01 16:00'],
          ),
          (
            'старият свършва, новият е без край',
            2,
            '5.01 9:00',
            48,
            const DraftNoEnd(),
            '7.01 1:00',
            ['5.01 16:00', '7.01 16:00', '9.01 16:00'],
          ),
          (
            'старият свършва, новият продължава до 4',
            2,
            '5.01 9:00',
            48,
            DraftCount(count: 4),
            '7.01 1:00',
            ['5.01 16:00', '7.01 16:00', '9.01 16:00'],
          ),
        ]) {
      test(name, () async {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([
          draft(sinceLast(8), end: DraftCount(count: count)),
        ], firstAt: at('5.01 8:00'));
        await desk.takeUntil(taken);
        final change = desk.editing(
          plan,
          draft(
            sinceLast(hours, dose: pills(2)),
            end: end,
            chosen: {
              if (first != null) ...[Chosen.interval, Chosen.end],
            },
          ),
          from: FromDate(date: day('7.01')),
          firstAt: first == null ? null : at(first),
        );
        expect([
          for (final one in await desk.preview(change)) one.split(',').first,
        ], expected);
        await expectAsRung(desk, plan, change, until: '13.01 0:00');
      });
    }

    test(
      'без нов прием последният стар може да е отговорен предварително',
      () async {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([
          draft(sinceLast(15), end: DraftDate(lastDate: day('5.01'))),
        ], firstAt: at('5.01 8:00'));
        await desk.takeUntil('5.01 9:30');
        final due = (await desk.rules).next(plan, desk.now).intakes.single;
        desk
          ..hold(due, Taken(takenAt: at('5.01 9:30')))
          ..moveTo('5.01 9:40');
        expect(
          await desk.preview(
            desk.editing(
              plan,
              draft(
                sinceLast(15, dose: pills(2)),
                end: DraftDate(lastDate: day('5.01')),
              ),
              from: const FromToday(),
            ),
          ),
          ['5.01 23:00, доза 1'],
        );
      },
    );

    test('старият е свършил, преди да започне новият', () async {
      final desk = Desk('5.01 7:00');
      final [plan] = await desk.create([
        draft(sinceLast(8), end: DraftDate(lastDate: day('5.01'))),
      ], firstAt: at('5.01 8:00'));
      await desk.takeUntil('5.01 9:00');
      final change = desk.editing(
        plan,
        draft(sinceLast(48), chosen: {Chosen.interval, Chosen.end}),
        from: FromDate(date: day('9.01')),
        firstAt: at('9.01 1:00'),
      );
      expect(
        [for (final one in await desk.preview(change)) one.split(',').first],
        ['5.01 16:00', '9.01 1:00', '11.01 1:00'],
      );
      await expectAsRung(desk, plan, change, until: '13.01 0:00');
    });
  });

  group('последният стар прием от поредица (BR5.2, BR5.3):', () {
    /// А в 8:00, Б след 5 минути и В след още 10.
    Future<(Desk, List<PlanId>)> start() async {
      final desk = Desk('5.01 7:00');
      final plans = await desk.create([
        draft(clock(['8:00'])),
        draft(afterPrevious(5)),
        draft(afterPrevious(10)),
      ]);
      return (desk, plans);
    }

    /// Старият прием в прегледа на нова доза от утре.
    Future<String> lastOld(Desk desk, List<PlanId> plans) async {
      final preview = await desk.preview(
        desk.arranging(plans.first, [
          (plans[0], draft(clock(['8:00'], dose: pills(2)))),
          (plans[1], draft(afterPrevious(5, dose: pills(2)))),
          (plans[2], draft(afterPrevious(10, dose: pills(2)))),
        ], from: const FromTomorrow()),
      );
      expect(preview, hasLength(3));
      return preview.first;
    }

    Future<void> hide(Desk desk, String from, String until) async {
      desk.moveTo(from);
      await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
      desk.moveTo(until);
      await desk.apply(ShowPerson(person: person, phoneZone: desk.phoneZone));
    }

    test('чака най-късния преди него, а не последния по ред', () async {
      final (desk, plans) = await start();
      final due = (await desk.rules)
          .intakes(at('5.01 7:00'), at('5.01 9:00'))
          .intakes
          .first;
      desk.history = [
        LastIntake(
          plan: plans[1],
          key: (due.followRule! as SequenceFollow).steps.first.key,
          version: (await desk.newest(plans[1])).id,
          plannedAt: at('5.01 8:05'),
          state: Taken(takenAt: at('5.01 7:10')),
          recordedAt: at('5.01 7:10'),
        ),
      ];
      desk.moveTo('5.01 7:30');
      expect(await lastOld(desk, plans), '5.01 8:10, доза 1');
    });

    test('спреният от скриване няма да дойде', () async {
      final (desk, plans) = await start();
      await desk.takeUntil('5.01 8:02');
      await hide(desk, '5.01 8:02', '5.01 9:00');
      expect(await lastOld(desk, plans), '5.01 8:00, доза 1');
    });

    test('и следващите го чакат', () async {
      final (desk, plans) = await start();
      final change = [
        (plans[0], draft(clock(['8:00']))),
        (plans[1], draft(afterPrevious(60))),
        (plans[2], draft(afterPrevious(1))),
      ];
      await desk.apply(desk.arranging(plans.first, change));
      await desk.takeUntil('5.01 8:10');
      await hide(desk, '5.01 8:10', '5.01 9:30');
      expect(await lastOld(desk, plans), '5.01 8:00, доза 1');
    });

    test('отговорен по-късно, макар и от по-старо повторение', () async {
      final (desk, plans) = await start();
      final all = (await desk.rules)
          .intakes(at('5.01 7:00'), at('6.01 9:00'))
          .intakes;
      final [first, second] = [
        for (final one in all)
          if (one.key.plan == plans.first) one,
      ];
      desk
        ..hold(first, Taken(takenAt: at('5.01 8:00')))
        ..hold(second, Taken(takenAt: at('6.01 8:00')));
      desk.history = [
        ...desk.history,
        LastIntake(
          plan: plans[1],
          key: (first.followRule! as SequenceFollow).steps.first.key,
          version: (await desk.newest(plans[1])).id,
          plannedAt: at('6.01 8:30'),
          state: Taken(takenAt: at('6.01 8:30')),
          recordedAt: at('6.01 8:30'),
        ),
      ];
      desk.moveTo('6.01 9:00');
      expect(await lastOld(desk, plans), '6.01 8:30, доза 1');
    });

    test('цяло повторение в скритото време се подминава', () async {
      final (desk, plans) = await start();
      await desk.takeUntil('5.01 9:00');
      await hide(desk, '5.01 12:00', '6.01 12:00');
      expect(await lastOld(desk, plans), '5.01 8:15, доза 1');
    });
  });

  test('час, местен след отговора, не е прием (BR1.2)', () async {
    for (final (state, expected) in [
      (Taken(takenAt: at('5.01 9:00')), '5.01 9:00'),
      (const Skipped(), '5.01 9:00'),
      (const Snoozed(), '5.01 9:00'),
      // Чакащ прием наистина минава на новия час.
      (const Waiting(), '5.01 14:00'),
    ]) {
      final desk = Desk('5.01 7:00');
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      desk
        ..hold((await desk.rules).next(plan, desk.now).intakes.single, state)
        ..moveTo('5.01 9:30');
      await desk.apply(desk.editing(plan, draft(clock(['14:00']))));
      desk.moveTo('5.01 9:40');
      final preview = await desk.preview(
        desk.editing(plan, draft(clock(['15:00'])), from: const FromTomorrow()),
      );
      expect(preview, [
        '$expected, доза 1',
        '6.01 15:00, доза 1',
        '7.01 15:00, доза 1',
      ], reason: '$state');
    }
  });

  test('стара версия в непозната зона дава причина, а не изключение '
      '(NFR7.11)', () {
    const zones = TestZones.without({tokyo});
    final nine = at('5.01 9:00', zone: tokyo);
    final last = [
      LastIntake(
        plan: plan1,
        key: numbered(1),
        version: data.versionId(1),
        plannedAt: nine,
        state: Taken(takenAt: nine),
        recordedAt: nine,
      ),
    ];
    final from = local(nine);
    for (final (old, now) in [
      (since(24, from: from), since(24, from: '6.01 10:00')),
      (elapsed(5, from: from), elapsed(5, from: '6.01 10:00', ordinal: 9)),
    ]) {
      final rules = rulesOf(
        [
          version(single(old), from: '4.01 0:00', zone: tokyo),
          version(
            single(now),
            number: 2,
            from: '6.01 10:00',
            recorded: '5.01 12:00',
          ),
          version(
            single(now),
            number: 3,
            from: '21.01 0:00',
            recorded: '20.01 9:00',
          ),
        ],
        last: last,
        zones: zones,
      );
      expect(
        rules.preview({data.versionId(3)}, at('20.01 9:00')).intakes,
        isNotEmpty,
      );
    }
    for (final status in [PlanStatus.paused, PlanStatus.stopped]) {
      final rules = rulesOf(
        [
          version(
            single(since(24, from: from)),
            from: '4.01 0:00',
            zone: tokyo,
          ),
          version(
            single(since(24, from: from)),
            number: 2,
            from: '6.01 9:00',
            zone: tokyo,
            status: status,
          ),
        ],
        last: last,
        zones: zones,
      );
      final preview = rules.preview({data.versionId(2)}, at('6.01 9:00'));
      expect(preview.intakes, isEmpty);
      expect(preview.notComputed, [
        NotComputed(plan: plan1, reason: NotComputedReason.unknownZone),
      ]);
    }
  });
}
