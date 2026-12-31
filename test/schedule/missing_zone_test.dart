// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'change_desk.dart' hide startHours;
import 'rules_data.dart'
    show
        after,
        atTimes,
        dated,
        elapsed,
        entry,
        plan1,
        plan2,
        plan3,
        rulesOf,
        shown,
        since,
        single,
        taken,
        numbered,
        times,
        version;

const _noTokyo = TestZones.without({tokyo});

const _unknown = NotComputed(
  plan: plan1,
  reason: NotComputedReason.unknownZone,
);

/// А е излязло от поредицата с версия в Токио; Б и В продължават в София.
List<PlanVersion> _leftForTokyo() => [
  version(single(atTimes(['9:00'])), sequence: ('поредица-1', 1)),
  version(single(after(10)), plan: plan2, sequence: ('поредица-1', 2)),
  version(single(after(10)), plan: plan3, sequence: ('поредица-1', 3)),
  version(
    single(atTimes(['10:00'], prefix: 'ново'), start: '6.01'),
    number: 2,
    from: '6.01 0:00',
    recorded: '4.01 12:00',
    zone: tokyo,
  ),
  version(
    single(atTimes(['9:00'], prefix: 'първо'), start: '6.01'),
    plan: plan2,
    number: 2,
    from: '6.01 0:00',
    recorded: '4.01 12:00',
    sequence: ('поредица-2', 1),
  ),
  version(
    single(after(10), start: '6.01'),
    plan: plan3,
    number: 2,
    from: '6.01 0:00',
    recorded: '4.01 12:00',
    sequence: ('поредица-2', 2),
  ),
];

/// Липсваща зона засяга само каквото зависи от нея (BR2.7, NFR7.11).
void main() {
  group('бивше първо лекарство в непозната зона', () {
    test('не спира поредицата', () {
      final rules = rulesOf(_leftForTokyo(), zones: _noTokyo);
      final full = rulesOf(_leftForTokyo());
      for (final (from, to, days) in [
        ('4.01 12:00', '9.01 0:00', ['6.01', '7.01', '8.01']),
        ('20.01 0:00', '22.01 0:00', ['20.01', '21.01']),
      ]) {
        final answer = rules.intakes(at(from), at(to));
        List<DueIntake> others(IntakeForecast all) => [
          for (final one in all.intakes)
            if (one.key.plan != plan1) one,
        ];
        expect(
          [
            for (final one in answer.intakes)
              if (one.key.plan == plan2) local(one.plannedAt),
          ],
          [for (final day in days) '$day 9:00'],
        );
        expect(others(answer), others(full.intakes(at(from), at(to))));
        expect(answer.notComputed, [_unknown]);
      }
      final next = rules.next(plan2, at('20.01 0:00'));
      expect(shown(next), ['20.01 9:00']);
      expect(next.notComputed, isEmpty);
    });

    test('не спира друга поредица от същите лекарства', () {
      const plan4 = PlanId('план-4');
      PlanVersion second(
        TimeRule rule,
        PlanId plan,
        (String, int) sequence, {
        String zone = sofia,
      }) => version(
        single(rule, start: '6.01'),
        plan: plan,
        number: 2,
        from: '6.01 0:00',
        recorded: '4.01 12:00',
        zone: zone,
        sequence: sequence,
      );
      final rules = rulesOf([
        version(single(atTimes(['9:00'])), sequence: ('поредица-1', 1)),
        for (final (index, plan) in [plan2, plan3, plan4].indexed)
          version(
            single(after(10)),
            plan: plan,
            sequence: ('поредица-1', index + 2),
          ),
        second(atTimes(['9:00'], prefix: 'а'), plan1, (
          'поредица-2',
          1,
        ), zone: tokyo),
        second(after(10), plan2, ('поредица-2', 2), zone: tokyo),
        second(atTimes(['9:00'], prefix: 'в'), plan3, ('поредица-3', 1)),
        second(after(10), plan4, ('поредица-3', 2)),
      ], zones: _noTokyo);
      final next = rules.next(plan3, at('20.01 0:00'));
      expect(shown(next), ['20.01 9:00']);
      expect(next.notComputed, isEmpty);
      final all = rules.intakes(at('20.01 0:00'), at('21.01 0:00'));
      expect({for (final one in all.notComputed) one.plan}, {plan1, plan2});
    });

    test('не спира и смяна в останалата поредица', () async {
      final desk = Desk('4.01 7:00');
      final [a, b, c] = await desk.create([
        draft(clock(['9:00'])),
        draft(afterPrevious(10)),
        draft(afterPrevious(10)),
      ]);
      desk
        ..moveTo('4.01 12:00')
        ..phone = tokyo;
      await desk.apply(
        desk.leaving(a, draft(clock(['10:00'])), from: const FromTomorrow()),
      );
      final later = Desk('10.01 12:00', zones: _noTokyo);
      await later.store.append([
        for (final plan in (await desk.store.load(null)).plans) ...[
          plan.head,
          ...plan.versions,
        ],
      ]);
      final outcome = await later.apply(
        later.arranging(b, [
          (b, draft(clock(['9:00'], dose: pills(2)))),
          (c, draft(afterPrevious(10))),
        ]),
      );
      expect(outcome.records, isNotEmpty);
    });
  });

  group('стар график в непозната зона и нов „през няколко часа“ (BR3.5):', () {
    /// Всеки ден в 9:00 от Токио; с [movedAt] „от утре“ по местния час. После
    /// приемите до [now] са взети, а таблица за Токио вече няма.
    Future<(Desk, Desk, PlanId)> later(String now, {String? movedAt}) async {
      final desk = Desk('4.01 8:00', phone: tokyo);
      final [plan] = await desk.create([
        draft(clock(['9:00'])),
      ]);
      if (movedAt != null) {
        await desk.takeUntil(local(at(movedAt), zone: tokyo));
        desk.phone = sofia;
        await desk.apply(
          desk.editing(
            plan,
            draft(clock(['9:00']), chosen: {Chosen.times}),
            from: const FromTomorrow(),
          ),
        );
        await desk.takeUntil(now);
      }
      final gone = Desk(now, zones: _noTokyo)..history = desk.history;
      await gone.store.append([
        for (final one in (await desk.store.load(null)).plans) ...[
          one.head,
          ...one.versions,
        ],
      ]);
      return (desk, gone, plan);
    }

    PlanChange toHours(Desk desk, PlanId plan, int hours) => desk.editing(
      plan,
      draft(everyHours(hours, '14:00'), chosen: {Chosen.kind}),
    );

    test('познат по-късен прием стига', () async {
      for (final hours in [5, 8, 24, 48]) {
        for (final now in ['6.01 12:00', '7.01 1:00', '8.01 12:00']) {
          final (desk, gone, plan) = await later(now, movedAt: '5.01 12:00');
          expect(
            (await gone.apply(toHours(gone, plan, hours))).effectiveFrom,
            (await desk.apply(toHours(desk, plan, hours))).effectiveFrom,
            reason: '$hours ч., $now',
          );
        }
      }
    });

    test('без по-късен прием се отказва', () async {
      // Преместеният план още не е звънял по новата зона.
      final (_, moved, plan) = await later('6.01 8:00', movedAt: '5.01 12:00');
      final (_, same, other) = await later('6.01 12:00');
      for (final (desk, id) in [(moved, plan), (same, other)]) {
        final [problem] = await desk.refuse(toHours(desk, id, 48));
        expect(problem.code, ProblemCode.unknownZone);
      }
    });
  });

  test('минала версия в непозната зона не пречи на новата', () {
    for (final (old, now) in [
      (atTimes(['9:00']), atTimes(['10:00'])),
      (
        elapsed(5, from: '4.01 8:00'),
        elapsed(24, from: '6.01 10:00', ordinal: 99),
      ),
      (since(24, from: '4.01 8:00'), atTimes(['10:00'])),
    ]) {
      final rules = rulesOf([
        version(single(old), from: '4.01 0:00', zone: tokyo),
        version(
          single(now),
          number: 2,
          from: '6.01 0:00',
          recorded: '5.01 12:00',
        ),
      ], zones: _noTokyo);
      const expected = ['6.01 10:00', '7.01 10:00'];
      final answer = rules.intakes(at('6.01 9:00'), at('8.01 0:00'));
      expect(shown(answer), expected);
      expect(answer.notComputed, isEmpty);
      final next = rules.next(plan1, at('20.01 0:00'));
      expect(shown(next), ['20.01 10:00']);
      expect(next.notComputed, isEmpty);
      // Дотогава часовете не се знаят, но новите пак се дават.
      final early = rules.intakes(at('5.01 0:00'), at('8.01 0:00'));
      expect(shown(early), expected);
      expect(early.notComputed, [_unknown]);
    }
  });

  test('кой е следващият не се гадае, преди да започне познатата', () {
    final rules = rulesOf([
      version(single(atTimes(['9:00'])), from: '4.01 0:00', zone: tokyo),
      version(
        single(atTimes(['10:00'])),
        number: 2,
        from: '6.01 0:00',
        recorded: '5.01 12:00',
      ),
    ], zones: _noTokyo);
    final next = rules.next(plan1, at('5.01 0:00'));
    expect(next.intakes, isEmpty);
    expect(next.notComputed, [_unknown]);
  });

  test('край по брой не се смята, когато част от броенето е в непозната '
      'зона', () {
    final rules = rulesOf([
      version(
        single(atTimes(['9:00']), start: '4.01', end: CountEnd(count: 5)),
        from: '4.01 0:00',
        zone: tokyo,
      ),
      version(
        single(
          atTimes(['9:00'], dose: 2),
          start: '4.01',
          end: CountEnd(count: 5),
        ),
        number: 2,
        from: '6.01 0:00',
      ),
    ], zones: _noTokyo);
    final answer = rules.intakes(at('6.01 0:00'), at('20.01 0:00'));
    expect(answer.intakes, isEmpty);
    expect(answer.notComputed, [_unknown]);
  });

  test('извън таблицата чакащият остава в записания си час', () {
    final zones = TestZones.until(at('27.03 12:00'));
    final last = [entry(dated('29.03'), '29.03 9:00', const Waiting())];
    for (final versions in [
      [
        version(single(atTimes(['9:00']))),
      ],
      [
        version(single(atTimes(['9:00'])), sequence: ('поредица-1', 1)),
        version(single(after(10)), plan: plan2, sequence: ('поредица-1', 2)),
      ],
    ]) {
      final rules = rulesOf(versions, last: last, zones: zones);
      expect(times(rules, '29.03 0:00', '30.03 0:00'), ['29.03 9:00']);
      expect(shown(rules.next(plan1, at('29.03 9:30'))), ['29.03 9:00']);
    }
  });

  test('един чакащ в непозната зона не скрива другия', () {
    final rules = rulesOf(
      [
        version(single(atTimes(['9:00'])), from: '4.01 0:00', zone: tokyo),
        version(
          single(atTimes(['9:00'], prefix: 'ново')),
          number: 2,
          from: '6.01 0:00',
          recorded: '5.01 12:00',
        ),
      ],
      last: [
        entry(dated('5.01'), '5.01 9:00', const Waiting()),
        entry(
          dated('6.01', id: 'ново-1'),
          '6.01 9:00',
          const Waiting(),
          number: 2,
        ),
        entry(numbered(3), '5.01 10:00', taken('5.01 10:00')),
      ],
      zones: _noTokyo,
    );
    expect(times(rules, '6.01 9:30', '6.01 12:00'), contains('6.01 9:00'));
  });

  group('отворен прием „според последния прием“ с край по брой, а от утре е '
      'сменено нещо (NFR7.11, 1000231):', () {
    for (final MapEntry(key: state, value: isSnoozed) in {
      'чака': false,
      'отложен е': true,
    }.entries) {
      for (final (what, dose, count) in [('дозата', 2, 10), ('краят', 1, 12)]) {
        test('$state, $what', () async {
          final desk = Desk('5.01 7:00', phone: tokyo);
          final [broken] = await desk.create([
            draft(sinceLast(8), end: const DraftCount(count: 10)),
          ], firstAt: at('5.01 8:00', zone: tokyo));
          final due = await desk.ring(broken);
          if (isSnoozed) {
            desk.history.removeLast();
            desk.hold(due, const Snoozed());
          }
          await desk.apply(
            desk.editing(
              broken,
              draft(
                sinceLast(8, dose: pills(dose)),
                end: DraftCount(count: count),
                chosen: count == 10 ? const {} : {Chosen.end},
              ),
              from: const FromTomorrow(),
            ),
          );
          desk.phone = sofia;
          final [healthy] = await desk.create([
            draft(clock(['9:00'])),
          ]);

          final set = await desk.store.load(null);
          final schedule = createSchedule(zones: _noTokyo, ids: CountingIds());
          final reason = [
            NotComputed(plan: broken, reason: NotComputedReason.unknownZone),
          ];
          final next = schedule.next(set, broken, desk.now, desk.last);
          expect(next.intakes, isEmpty);
          expect(next.notComputed, reason);
          final all = schedule.intakes(
            set,
            desk.now,
            at('7.01 0:00'),
            desk.last,
          );
          expect(rows(all.intakes), ['5.01 9:00, доза 1', '6.01 9:00, доза 1']);
          expect(all.notComputed, reason);
          final other = schedule.next(set, healthy, desk.now, desk.last);
          expect(rows(other.intakes), ['5.01 9:00, доза 1']);
          expect(other.notComputed, isEmpty);

          // И останалите входове дават отговор, а не изключение.
          for (final PlanChange change in [
            desk.pausing(broken),
            desk.stopping(broken),
            desk.editing(
              broken,
              draft(sinceLast(8), end: const DraftCount(count: 10)),
              from: const FromTomorrow(),
            ),
            desk.pausing(healthy),
            HidePerson(person: person, phoneZone: desk.phoneZone),
          ]) {
            final outcome = schedule.change(set, change, desk.now, desk.last);
            expect(
              schedule.check(set, change, desk.now, desk.last),
              outcome.problems,
            );
            expect(
              () => schedule.preview(set, change, desk.now, desk.last),
              returnsNormally,
            );
          }
        });
      }
    }
  });

  test('next казва и какво липсва след отворения прием, като intakes', () {
    // Чакащият е по познатата версия, а следващият е в непозната зона.
    final rules = rulesOf(
      [
        version(single(atTimes(['9:00'])), from: '4.01 0:00'),
        version(
          single(atTimes(['9:00'], prefix: 'ново')),
          number: 2,
          from: '6.01 0:00',
          recorded: '5.01 12:00',
          zone: tokyo,
        ),
      ],
      last: [entry(dated('5.01'), '5.01 9:00', const Waiting())],
      zones: _noTokyo,
    );
    final all = rules.intakes(at('5.01 9:30'), at('5.01 12:00'));
    final next = rules.next(plan1, at('5.01 9:30'));
    expect(shown(next), ['5.01 9:00']);
    expect(all.notComputed, [_unknown]);
    expect(next, all);
  });
}
