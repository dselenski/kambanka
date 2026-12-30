// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/schedule_rules.dart';
import 'package:schedule/src/rules/since_last.dart' show aheadOrdinals;

import 'change_desk.dart' hide startHours;
import 'rules_data.dart'
    show
        after,
        atTimes,
        dated,
        doseSlot,
        elapsed,
        entry,
        fixed,
        hidden,
        numbered,
        plan1,
        plan2,
        plan3,
        rulesOf,
        shown,
        since,
        single,
        taken,
        times,
        version;
import 'support/records.dart' show neededIntakes;
import 'support/wall_clock.dart';

/// Минаване от една версия към друга, когато по средата има още нещо: чакащ
/// прием, скрит човек, отказ, друг вид график.
void main() {
  group(
    'чакащ прием, звънял по промяна, започнала при скрит човек (BR6.3)',
    () {
      Future<List<String>> rung(DraftRule before, DraftRule after) async {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([draft(before)]);
        desk.moveTo('5.01 12:00');
        await desk.apply(
          desk.editing(
            plan,
            draft(after, chosen: {Chosen.times}),
            from: const FromTomorrow(),
          ),
        );
        await desk.takeUntil('5.01 21:00');
        await desk.apply(
          const HidePerson(person: person, phoneZone: ZoneId(sofia)),
        );
        desk.moveTo('6.01 10:00');
        await desk.apply(
          const ShowPerson(person: person, phoneZone: ZoneId(sofia)),
        );
        final due = await desk.ring(plan);
        return [
          ...rows([due]),
          ...await desk.waitingOf(plan),
        ];
      }

      test('остава в часа и с дозата си', () async {
        DraftClock at(String time, int dose) =>
            clock([time], dose: pills(dose));
        for (final (before, after, expected) in [
          (at('20:00', 1), at('18:00', 2), '6.01 18:00, доза 2'),
          (at('20:00', 1), at('20:00', 2), '6.01 20:00, доза 2'),
          (at('18:00', 1), at('20:00', 2), '6.01 20:00, доза 2'),
          (
            everyHours(5, '8:00'),
            everyHours(5, '8:00', dose: pills(2)),
            '6.01 14:00, доза 2',
          ),
        ]) {
          expect(await rung(before, after), List.filled(3, expected));
        }
      });

      test('а промяна, дошла докато чака, пак не го мести', () {
        List<String> given({
          List<PersonStop> stops = const [],
          List<PlanVersion> more = const [],
        }) => times(
          rulesOf(
            [
              version(single(atTimes(['9:00']))),
              version(
                single(atTimes(['9:40'], dose: 2)),
                number: 2,
                from: '5.01 9:20',
              ),
              ...more,
            ],
            last: [entry(dated('5.01'), '5.01 9:00', const Waiting())],
            stops: stops,
          ),
          '5.01 0:00',
          '6.01 0:00',
          doses: true,
        );
        expect(given(stops: [hidden('5.01 9:10', '5.01 9:30')]), [
          '5.01 9:00 x1',
        ]);
        expect(
          given(
            more: [
              version(
                single(atTimes(['9:40'], dose: 2)),
                number: 3,
                from: '5.01 9:30',
                status: PlanStatus.paused,
              ),
            ],
          ),
          ['5.01 9:40 x2'],
        );
      });
    },
  );

  group('„според последния прием“ става „през няколко часа“ (BR3.5)', () {
    /// На 8 часа, взет в 8:00 и 16:00, после смяна от 6.01.
    Future<(Desk, PlanId, EditPlan)> changed(
      DraftEveryHours rule, {
      String now = '5.01 18:00',
    }) async {
      final desk = Desk('5.01 7:00');
      final [plan] = await desk.create([
        draft(sinceLast(8)),
      ], firstAt: at('5.01 8:00'));
      await desk.takeUntil(now);
      return (
        desk,
        plan,
        desk.editing(
          plan,
          draft(rule, chosen: {Chosen.kind}),
          from: const FromTomorrow(),
        ),
      );
    }

    test('близките стари не идват: приеми, next и преглед', () async {
      for (final (rule, start, old) in [
        (everyHours(12, '9:00'), '6.01 9:00', <String>[]),
        // Първото 12:00 на поне 24 часа след 5.01 16:00 е на 7.01.
        (everyHours(24, '12:00'), '7.01 12:00', ['6.01 0:00', '6.01 8:00']),
        (everyHours(5, '9:00'), '6.01 9:00', ['6.01 0:00']),
      ]) {
        final (desk, plan, change) = await changed(rule);
        final preview = await desk.preview(change);
        expect(
          [for (final one in preview.take(2)) one.split(',').first],
          [old.isEmpty ? '5.01 16:00' : old.last, start],
        );
        await desk.apply(change);
        expect(shown((await desk.rules).next(plan, desk.now)), [
          [...old, start].first,
        ]);
        expect((await desk.takeUntil('7.01 13:00')).take(old.length + 1), [
          ...old,
          start,
        ]);
      }
    });

    test('картата и следващият прием спират преди забраненото', () async {
      final (desk, plan, change) = await changed(
        everyHours(12, '9:00'),
        now: '5.01 10:00',
      );
      await desk.apply(change);
      final due = (await desk.rules).next(plan, desk.now).intakes.single;
      expect(local(due.plannedAt), '5.01 16:00');
      expect(due.nextIntakeAt, at('6.01 9:00'));
      expect((due.followRule! as IntervalFollow).endsAt, at('5.01 21:00'));
      // Взет половин час по-късно: следващият по старото пак е близо.
      desk.moveTo('5.01 16:30');
      await desk.take(plan, '5.01 16:00');
      expect(await desk.takeUntil('6.01 10:00'), ['6.01 9:00']);
    });

    test('картата и смятането спират в една и съща минута и при смяна на '
        'часа', () {
      for (final (start, interval, slots) in [
        ('28.03 9:00', FixedInterval.h12, ['9:00', '21:00']),
        ('29.03 3:30', FixedInterval.h24, ['3:30']),
        ('31.10 9:00', FixedInterval.h12, ['9:00', '21:00']),
      ]) {
        final new_ = at(start);
        List<PlanVersion> versions(Moment first) => [
          version(
            single(
              SinceLastRule(
                everyMinutes: 60,
                countFrom: first,
                slot: doseSlot(),
              ),
            ),
            from: '1.03 0:00',
          ),
          version(
            single(fixed(interval, slots, from: start, prefix: 'нови')),
            number: 2,
            from: start,
            recorded: '2.03 0:00',
          ),
        ];
        for (var minutes = 9 * 60; minutes < 27 * 60; minutes += 10) {
          final first = Moment(new_.ms - minutes * minuteMs);
          final rules = rulesOf(versions(first));
          final due = rules.next(plan1, Moment(first.ms - 1)).intakes.single;
          if (due.plannedAt != first) continue;
          final endsAt = (due.followRule! as IntervalFollow).endsAt!;
          final next = first.ms + hourMs;
          // В повторения час картата спира по-рано, никога по-късно.
          if (next <= endsAt.ms) {
            expect(due.nextIntakeAt!.ms, next, reason: '$start, $minutes');
          } else if (start != '31.10 9:00') {
            expect(due.nextIntakeAt, new_, reason: '$start, $minutes');
          }
        }
      }
    });

    test('който вече чака, остава', () async {
      final (desk, plan, change) = await changed(
        everyHours(12, '9:00'),
        now: '5.01 15:00',
      );
      expect(local((await desk.ring(plan)).plannedAt), '5.01 16:00');
      desk.moveTo('5.01 16:20');
      await desk.apply(change);
      expect(await desk.waitingOf(plan), List.filled(2, '5.01 16:00, доза 1'));
    });

    test('при отказ спреният не се връща, а следващият е час му плюс стария '
        'интервал (решение от 30.12.2026)', () async {
      final (desk, plan, change) = await changed(everyHours(12, '9:00'));
      await desk.apply(change);
      desk.moveTo('6.01 2:00');
      final outcome = await desk.apply(desk.editing(plan, draft(sinceLast(8))));
      expect(
        outcome.records.whereType<PlanVersion>().expand((one) => one.cancels),
        isNotEmpty,
      );
      expect(await desk.rings('5.01 18:00', '7.01 0:00'), [
        '6.01 8:00, доза 1',
      ]);
      expect(await desk.takeUntil('7.01 1:00'), [
        '6.01 8:00',
        '6.01 16:00',
        '7.01 0:00',
      ]);
    });

    test('при отказ преди спрения той идва', () async {
      final (desk, plan, change) = await changed(everyHours(12, '9:00'));
      await desk.apply(change);
      desk.moveTo('5.01 20:00');
      await desk.apply(desk.editing(plan, draft(sinceLast(8))));
      expect(await desk.takeUntil('6.01 9:00'), ['6.01 0:00', '6.01 8:00']);
    });
  });

  group('новият интервал се мери и от приемите в графика (BR3.5)', () {
    Future<String> start(
      DraftRule before,
      DraftRule after, {
      required bool isNeeded,
      required String now,
      required Set<Chosen> chosen,
      String? pausedAt,
    }) async {
      final desk = Desk('4.01 7:00');
      final [plan] = await desk.create([draft(before)]);
      await desk.takeUntil(pausedAt ?? now);
      if (pausedAt != null) {
        await desk.apply(desk.pausing(plan));
        desk.moveTo(now);
      }
      if (isNeeded) {
        desk.history = neededIntakes(
          await desk.store.load(null),
          desk.history,
          desk.now.ms,
          KnownZones(const TestZones()),
          isChange: true,
        );
      }
      final outcome = await desk.apply(
        desk.editing(plan, draft(after, chosen: chosen)),
      );
      return local(outcome.effectiveFrom!);
    }

    for (final (name, before, after, expected, pausedAt, now, chosen) in [
      (
        '48 -> 72 часа',
        everyHours(48, '8:00'),
        everyHours(72, '13:00'),
        '7.01 13:00',
        null,
        '5.01 12:00',
        {Chosen.interval},
      ),
      (
        'всеки понеделник -> 48 часа',
        clock(['8:00'], days: onDays({Weekday.monday})),
        everyHours(48, '13:00'),
        '6.01 13:00',
        null,
        '5.01 12:00',
        {Chosen.kind},
      ),
      (
        'пауза над един ден',
        everyHours(6, '18:30'),
        everyHours(72, '12:30'),
        '8.01 12:30',
        '5.01 12:40',
        '7.01 12:00',
        {Chosen.interval},
      ),
    ]) {
      test('$name: еднакво с петте заявки на К6 и с всички', () async {
        for (final isNeeded in [true, false]) {
          expect(
            await start(
              before,
              after,
              isNeeded: isNeeded,
              pausedAt: pausedAt,
              now: now,
              chosen: chosen,
            ),
            expected,
            reason: isNeeded ? 'петте заявки' : 'всички приеми',
          );
        }
      });
    }

    test('и без запис: по часовник, „според последния прием“ и поредица', () {
      Moment? last(List<PlanVersion> versions, PlanId plan, String now) =>
          rulesOf(versions)
              .lastOldIntake(plan, now: at(now), everyMinutes: 72 * 60);
      expect(
        last(
          [
            version(single(atTimes(['9:00']))),
          ],
          plan1,
          '5.01 8:00',
        ),
        at('4.01 9:00'),
      );
      expect(
        last(
          [version(single(since(24, from: '5.01 7:00')), from: '4.01 0:00')],
          plan1,
          '5.01 8:00',
        ),
        at('5.01 7:00'),
      );
      expect(
        last(
          [
            version(single(atTimes(['9:00'])), sequence: ('поредица-1', 1)),
            version(
              single(after(10)),
              plan: plan2,
              sequence: ('поредица-1', 2),
            ),
          ],
          plan2,
          '5.01 9:30',
        ),
        at('5.01 9:10'),
      );
      expect(
        last(
          [
            version(single(atTimes(['9:00']))),
            version(
              single(atTimes(['9:00'])),
              number: 2,
              from: '1.01 8:00',
              status: PlanStatus.paused,
            ),
          ],
          plan1,
          '5.01 8:00',
        ),
        isNull,
      );
    });
  });

  group('причината „чака първи час“ свършва с основата си (BR1.4)', () {
    final versions = [
      version(single(since(8, from: '5.01 8:00')), from: '5.01 7:00'),
      version(
        single(since(8, from: '5.01 8:00')),
        number: 2,
        from: '5.01 18:00',
        status: PlanStatus.paused,
      ),
      version(single(since(8)), number: 3, from: '6.01 9:00'),
      version(single(atTimes(['12:00'])), number: 4, from: '6.01 10:00'),
    ];
    final last = [entry(numbered(1), '5.01 8:00', taken('5.01 8:00'))];

    test('след друг вид график я няма', () {
      final rules = rulesOf(versions, last: last);
      final now = rules.intakes(at('6.01 10:00'), at('8.01 0:00'));
      expect(shown(now), ['6.01 12:00', '7.01 12:00']);
      expect(now.notComputed, isEmpty);
      expect(rules.next(plan1, at('6.01 10:00')).notComputed, isEmpty);
      expect(rules.intakes(at('6.01 9:30'), at('8.01 0:00')).notComputed, [
        NotComputed(plan: plan1, reason: NotComputedReason.needsFirstTime),
      ]);
    });

    test('след „Спри“ също', () {
      final rules = rulesOf([
        ...versions,
        version(
          single(atTimes(['12:00'])),
          number: 5,
          from: '20.01 0:00',
          status: PlanStatus.stopped,
        ),
      ], last: last);
      expect(
        rules.intakes(at('25.01 0:00'), at('1.02 0:00')).notComputed,
        isEmpty,
      );
      expect(rules.next(plan1, at('25.01 0:00')).notComputed, isEmpty);
    });

    test('и когато тя е свършила, докато човекът е бил скрит', () {
      final rules = rulesOf(
        [
          version(single(since(24, from: '10.01 9:00')), from: '5.01 0:00'),
          version(single(atTimes(['12:00'])), number: 2, from: '11.01 0:00'),
        ],
        stops: [hidden('9.01 12:00', '12.01 12:00')],
      );
      expect(
        rules.intakes(at('9.01 0:00'), at('20.01 0:00')).notComputed,
        isEmpty,
      );
    });
  });

  group('край по брой в пренаредена поредица не зависи от реда на плановете '
      '(BR1.3)', () {
    Future<List<List<String>>> given(Set<Chosen> chosen) async {
      final desk = Desk('4.01 7:00');
      PlanDraft lead() =>
          draft(clock(['9:00']), end: DraftCount(count: 2), chosen: chosen);
      PlanDraft follow() =>
          draft(afterPrevious(10), end: DraftCount(count: 2), chosen: chosen);
      final [a, b] = await desk.create([lead(), follow()]);
      await desk.takeUntil('7.01 12:00');
      await desk.apply(
        desk.arranging(a, [
          (b, lead()),
          (a, follow()),
        ], from: const FromTomorrow()),
      );
      await desk.takeUntil('9.01 12:00');
      await desk.apply(
        desk.arranging(a, [
          (a, lead()),
          (b, follow()),
        ], from: const FromTomorrow()),
      );
      final set = await desk.store.load(null);
      final found = <List<String>>[];
      for (final plans in [set.plans, set.plans.reversed.toList()]) {
        for (final order in [
          [a, b],
          [b, a],
        ]) {
          desk
            ..moveTo('9.01 12:00')
            ..history = desk.history
                .where((one) => one.plannedAt!.ms < desk.now.ms)
                .toList();
          final own = <String>[];
          while (true) {
            final rules = createRules(
              plans: PlanSet(
                plans: plans,
                activities: set.activities,
                hours: set.hours,
                stops: set.stops,
              ),
              last: desk.last,
              zones: desk.zones,
            );
            // Питаното преди не променя следващия отговор.
            for (final plan in order) {
              rules.next(plan, desk.now);
            }
            final due = rules
                .intakes(desk.now, at('15.01 0:00'))
                .intakes
                .firstOrNull;
            if (due == null) break;
            own.add('${due.key.plan == a ? 'А' : 'Б'} ${local(due.plannedAt)}');
            desk
              ..now = due.plannedAt
              ..hold(due, Taken(takenAt: due.plannedAt));
          }
          found.add(own);
        }
      }
      return found;
    }

    test('без избран край двата приема вече са взети (BR4.2)', () async {
      expect(await given({}), List.filled(4, isEmpty));
    });

    test('с избран край броенето започва наново', () async {
      expect(
        await given({Chosen.end}),
        List.filled(4, [
          'А 10.01 9:00',
          'Б 10.01 9:10',
          'А 11.01 9:00',
          'Б 11.01 9:10',
        ]),
      );
    });
  });

  group('краят, „Спри“ и „Пауза“ в поредица не са searchLimit (BR1.4)', () {
    void expectNothing(ScheduleRules rules, PlanId plan, String from) {
      final next = rules.next(plan, at(from));
      expect(next.intakes, isEmpty);
      expect(next.notComputed, isEmpty);
    }

    List<PlanVersion> three({PhaseEnd endOfB = const NoEnd()}) => [
      version(single(atTimes(['9:00'])), sequence: ('поредица-1', 1)),
      version(
        single(after(10), start: '3.01', end: endOfB),
        plan: plan2,
        sequence: ('поредица-1', 2),
      ),
      version(single(after(10)), plan: plan3, sequence: ('поредица-1', 3)),
    ];

    test('свършил курс', () {
      expectNothing(
        rulesOf(three(endOfB: DaysEnd(days: 2, lastDate: day('4.01')))),
        plan2,
        '6.01 0:00',
      );
    });

    test('излязлото лекарство още звъни, а останалите не', () {
      for (final status in [PlanStatus.stopped, PlanStatus.paused]) {
        PlanVersion own(int number, String from, PlanStatus status) => version(
          single(atTimes(['15:00'], prefix: 'свое'), start: '5.01'),
          number: number,
          from: from,
          status: status,
        );
        List<PlanVersion> rest(int number, String from, PlanStatus status) => [
          version(
            single(atTimes(['9:00'], prefix: 'първо'), start: '5.01'),
            plan: plan2,
            number: number,
            from: from,
            status: status,
            sequence: ('поредица-2', 1),
          ),
          version(
            single(after(10), start: '5.01'),
            plan: plan3,
            number: number,
            from: from,
            status: status,
            sequence: ('поредица-2', 2),
          ),
        ];
        final left = [
          ...three(),
          own(2, '5.01 0:00', PlanStatus.active),
          ...rest(2, '5.01 0:00', PlanStatus.active),
        ];
        final rules = rulesOf([...left, ...rest(3, '6.01 8:00', status)]);
        expectNothing(rules, plan2, '6.01 8:30');
        expectNothing(rules, plan3, '6.01 8:30');
        expect(shown(rules.next(plan1, at('6.01 8:30'))), ['6.01 15:00']);

        final other = rulesOf([...left, own(3, '6.01 8:00', status)]);
        expectNothing(other, plan1, '6.01 8:30');
        expect(shown(other.next(plan2, at('6.01 8:30'))), ['6.01 9:00']);
      }
    });
  });

  test('ново броене продължава номерата на последната фаза (BR3.7)', () {
    final rules = rulesOf([
      version(
        Timetable(
          startDate: day('3.01'),
          phases: [
            IntakePhase(
              end: DaysEnd(days: 2),
              rule: elapsed(5, from: '3.01 8:00'),
            ),
            IntakePhase(
              end: const NoEnd(),
              rule: ElapsedHoursRule(
                everyMinutes: 7 * 60,
                firstTime: hour('8:00'),
                countFrom: at('3.01 8:00'),
                startOrdinal: 1000001,
                slot: doseSlot(id: 'място-2'),
              ),
            ),
          ],
        ),
        from: '3.01 0:00',
      ),
    ]);
    int ordinal(DueIntake one) => (one.key as NumberedKey).ordinal;
    final before = rules.intakes(at('7.01 0:00'), at('8.01 9:00')).intakes;
    expect(ordinal(before.last), 1000018);
    expect(
      rules.startOrdinal(
        plan1,
        countFrom: at('8.01 9:00'),
        now: at('6.01 12:00'),
      ),
      1000019 + aheadOrdinals,
    );
    // И преди втората фаза: последният от първата е на 4.01 23:00.
    expect(
      rules.startOrdinal(
        plan1,
        countFrom: at('5.01 0:00'),
        now: at('4.01 12:00'),
      ),
      ordinal(rules.intakes(at('4.01 0:00'), at('5.01 0:00')).intakes.last) +
          1 +
          aheadOrdinals,
    );
  });

  test('излязло от поредица лекарство без часове: само своята причина '
      '(BR1.4)', () {
    for (final (timetable, reasons) in [
      (null, isEmpty),
      (single(since(8)), [NotComputedReason.needsFirstTime]),
    ]) {
      final rules = rulesOf([
        version(single(atTimes(['9:00'])), sequence: ('поредица-1', 1)),
        version(single(after(10)), plan: plan2, sequence: ('поредица-1', 2)),
        version(timetable, plan: plan2, number: 2, from: '6.01 0:00'),
      ]);
      final next = rules.next(plan2, at('20.01 0:00'));
      expect(next.intakes, isEmpty);
      expect([for (final one in next.notComputed) one.reason], reasons);
    }
  });

  test('друг брой приеми „от утре“, когато старият има прием в 0:00', () async {
    final desk = Desk('4.01 7:00');
    final [plan] = await desk.create([
      draft(clock(['0:00', '12:00'])),
    ]);
    await desk.takeUntil('5.01 13:00');
    await desk.apply(
      desk.editing(
        plan,
        draft(
          clock(['9:00', '14:00', '21:00'], dose: pills(2)),
          chosen: {Chosen.times, Chosen.count},
        ),
        from: const FromTomorrow(),
      ),
    );
    expect(await desk.rings('5.01 13:00', '7.01 0:00'), [
      '6.01 9:00, доза 2',
      '6.01 14:00, доза 2',
      '6.01 21:00, доза 2',
    ]);
  });

  test('повторение, в което Б е отбелязано по-рано, се довършва по стария '
      'час (BR6.4)', () async {
    final desk = Desk('4.01 7:00');
    final [a, b] = await desk.create([
      draft(clock(['9:00'])),
      draft(afterPrevious(10)),
    ]);
    await desk.takeUntil('5.01 8:40');
    final first = (await desk.rules)
        .intakes(desk.now, at('5.01 9:01'))
        .intakes
        .single;
    final step = (first.followRule! as SequenceFollow).steps.single;
    desk.history = [
      ...desk.history,
      LastIntake(
        plan: b,
        key: step.key,
        version: step.version,
        plannedAt: at('5.01 9:10'),
        state: Taken(takenAt: desk.now),
        recordedAt: desk.now,
      ),
    ];
    desk.moveTo('5.01 8:50');
    await desk.apply(
      desk.editing(
        a,
        draft(clock(['9:30'], dose: pills(2)), chosen: {Chosen.times}),
      ),
    );
    expect(await desk.rings('5.01 8:50', '6.01 0:00'), ['5.01 9:00, доза 1']);
  });

  test('пренаредена поредица с нов край: редът на плановете не решава '
      '(BR1.3)', () async {
    final desk = Desk('4.01 7:00');
    PlanDraft lead([Set<Chosen> chosen = const {}]) =>
        draft(clock(['9:00']), end: DraftCount(count: 3), chosen: chosen);
    PlanDraft follow([Set<Chosen> chosen = const {}]) =>
        draft(afterPrevious(10), end: DraftCount(count: 3), chosen: chosen);
    final [a, b] = await desk.create([lead(), follow()]);
    await desk.takeUntil('5.01 12:00');
    await desk.apply(
      desk.arranging(a, [
        (b, lead()),
        (a, follow()),
      ], from: const FromTomorrow()),
    );
    await desk.takeUntil('7.01 12:00');
    await desk.apply(
      desk.arranging(a, [
        (b, lead({Chosen.end})),
        (a, follow({Chosen.end})),
      ], from: FromDate(date: day('12.01'))),
    );
    final set = await desk.store.load(null);
    for (final plans in [set.plans, set.plans.reversed.toList()]) {
      final rules = createRules(
        plans: PlanSet(
          plans: plans,
          activities: set.activities,
          hours: set.hours,
          stops: set.stops,
        ),
        last: desk.last,
        zones: desk.zones,
      );
      expect(shown(rules.intakes(desk.now, at('19.01 0:00'))), [
        '12.01 9:00',
        '13.01 9:00',
        '14.01 9:00',
      ]);
    }
  });

  test('от застъпващи се спирания на човека важи най-дългото (BR1.3)', () {
    PersonStop stop(String id, String from, [String? until]) => PersonStop(
      id: PersonStopId(id),
      person: person,
      stoppedFrom: at(from),
      resumedFrom: until == null ? null : at(until),
      recordedAt: at(from),
    );
    final first = stop('спиране-1', '9.01 12:00', '12.01 12:00');
    for (final second in [
      stop('спиране-2', '8.01 12:00'),
      // Продължава първото: показва се чак след края на периода.
      stop('спиране-2', '11.01 0:00', '19.01 0:00'),
    ]) {
      for (final stops in [
        [first, second],
        [second, first],
      ]) {
        final answer = rulesOf([
          version(single(since(24, from: '10.01 9:00')), from: '5.01 0:00'),
        ], stops: stops).intakes(at('8.01 13:00'), at('18.01 0:00'));
        expect(answer.intakes, isEmpty);
        expect(answer.notComputed, isEmpty);
      }
    }
  });
}
