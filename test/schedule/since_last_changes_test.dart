// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'change_desk.dart';

extension on Desk {
  /// „Друг прием“, взет в [takenAt] и вписан сега.
  void other(PlanId plan, String takenAt) => history = [
    ...history,
    LastIntake(
      plan: plan,
      state: Taken(takenAt: at(takenAt)),
      recordedAt: now,
    ),
  ];

  /// „Да“, преди да е звънял: приемът в [planned] е взет сега.
  Future<DueKey> takeEarly(PlanId plan, String planned) async {
    final moment = at(planned);
    final due = (await rules)
        .intakes(now, Moment(moment.ms + 1), plans: {plan})
        .intakes
        .singleWhere((one) => one.plannedAt == moment);
    hold(due, Taken(takenAt: now));
    return due.key;
  }

  /// Приемите за период; ключовете им са винаги различни.
  Future<List<String>> found(String from, String to) async {
    final intakes = (await rules).intakes(at(from), at(to)).intakes;
    expect({for (final one in intakes) one.key}, hasLength(intakes.length));
    return [for (final one in intakes) local(one.plannedAt)];
  }

  Future<List<NotComputedReason>> reasons(String from, String to) async => [
    for (final one in (await rules).intakes(at(from), at(to)).notComputed)
      one.reason,
  ];

  Future<List<String>> nextOf(PlanId plan) async =>
      rows((await rules).next(plan, now).intakes);
}

/// На толкова часа според последния прием, с избран интервал.
PlanDraft _every(
  int hours, {
  int dose = 1,
  DraftEnd end = const DraftNoEnd(),
  Set<Chosen> chosen = const {Chosen.interval},
}) => draft(
  sinceLast(hours, dose: pills(dose)),
  end: end,
  chosen: chosen,
);

Future<(Desk, PlanId)> _start(
  PlanDraft draft, {
  String first = '5.01 8:00',
}) async {
  final desk = Desk('5.01 7:00');
  final [plan] = await desk.create([draft], firstAt: at(first));
  return (desk, plan);
}

void main() {
  group('прием, отговорен предварително, не маха друг (BR3.7):', () {
    for (final isEarly in [false, true]) {
      final name = isEarly ? 'с „да“ предварително' : 'без „да“';

      test('предстоящ „през 5 часа“, $name', () async {
        final (desk, plan) = await _start(_every(4));
        await desk.takeUntil('5.01 11:00');
        await desk.apply(
          desk.editing(
            plan,
            draft(everyHours(5, '5:00'), chosen: {Chosen.kind}),
            from: const FromTomorrow(),
          ),
        );
        await desk.takeUntil('5.01 19:00');
        if (isEarly) await desk.takeEarly(plan, '6.01 5:00');
        final rest = [if (!isEarly) '6.01 5:00', '6.01 10:00', '6.01 15:00'];
        final late = isEarly ? '5.01 23:00' : '5.01 20:00';
        expect(await desk.found('5.01 19:00', '6.01 16:00'), [late, ...rest]);
        expect(await desk.takeUntil('5.01 23:30'), [late]);
        expect(await desk.found('6.01 0:01', '6.01 16:00'), rest);
      });

      test('предстоящ „според последния прием“, $name', () async {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([draft(everyHours(36, '8:00'))]);
        await desk.takeUntil('5.01 9:00');
        await desk.apply(
          desk.editing(
            plan,
            _every(8, chosen: {Chosen.kind}),
            from: const FromTomorrow(),
            firstAt: at('6.01 5:00'),
          ),
        );
        desk.moveTo('5.01 20:00');
        if (isEarly) await desk.takeEarly(plan, '6.01 5:00');
        desk.moveTo('5.01 21:00');
        await desk.apply(
          desk.editing(
            plan,
            _every(8, chosen: {Chosen.kind}),
            from: FromDate(date: day('9.01')),
            firstAt: at('9.01 5:00'),
          ),
        );
        expect(await desk.found('5.01 21:00', '9.01 6:00'), [
          '6.01 20:00',
          '8.01 8:00',
          '9.01 5:00',
        ]);
      });

      test('предстоящ „през 5 часа“ след „през 7 часа“, $name', () async {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([draft(everyHours(7, '8:00'))]);
        await desk.takeUntil('5.01 9:00');
        PlanChange change(String date) => desk.editing(
          plan,
          draft(everyHours(5, '5:00'), chosen: {Chosen.interval}),
          from: FromDate(date: day(date)),
        );
        await desk.apply(change('7.01'));
        if (isEarly) await desk.takeEarly(plan, '7.01 5:00');
        await desk.apply(change('9.01'));
        expect(await desk.found('6.01 20:00', '7.01 20:00'), [
          '7.01 2:00',
          '7.01 9:00',
          '7.01 16:00',
        ]);
      });
    }
  });

  group('кога е записана основата (BR5.5):', () {
    /// 48 часа „от утре“, а следобедният прием е взет след записа.
    Future<(Desk, PlanId)> upcoming() async {
      final (desk, plan) = await _start(_every(8));
      await desk.takeUntil('5.01 9:00');
      await desk.apply(
        desk.editing(
          plan,
          _every(48),
          from: const FromTomorrow(),
          firstAt: at('6.01 9:40'),
        ),
      );
      await desk.takeUntil('5.01 21:40');
      return (desk, plan);
    }

    test('без пауза, за сравнение', () async {
      final (desk, _) = await upcoming();
      expect(await desk.found('5.01 21:40', '9.01 0:00'), ['7.01 16:00']);
    });

    for (final (name, pauses, first) in [
      ('„Пауза“ и „Продължи“ без час', 1, null),
      ('„Пауза“ и „Продължи“ с час', 1, '5.01 23:00'),
      ('две паузи подред', 2, null),
    ]) {
      test('$name не я прави нова', () async {
        final (desk, plan) = await upcoming();
        for (var i = 0; i < pauses; i++) {
          await desk.apply(desk.pausing(plan));
          desk.moveTo('5.01 21:${45 + i}');
          await desk.apply(
            desk.resuming(plan, firstAt: first == null ? null : at(first)),
          );
          desk.moveTo('5.01 21:${50 + i}');
        }
        expect(await desk.found('6.01 0:00', '9.01 0:00'), ['7.01 16:00']);
      });
    }

    test(
      'нова промяна със същия интервал е нова: важи въведеният час',
      () async {
        final (desk, plan) = await _start(_every(24), first: '5.01 10:00');
        await desk.takeUntil('5.01 11:00');
        PlanChange change(String first, int dose) => desk.editing(
          plan,
          _every(48, dose: dose),
          from: const FromTomorrow(),
          firstAt: at(first),
        );
        await desk.apply(change('6.01 6:00', 1));
        desk
          ..moveTo('5.01 13:00')
          ..other(plan, '5.01 12:00')
          ..moveTo('5.01 19:40');
        await desk.apply(change('6.01 9:40', 2));
        expect(await desk.nextOf(plan), ['6.01 9:40, доза 2']);
      },
    );
  });

  group('друго име на зоната със същия час е същата основа (BR6.6):', () {
    for (final chosen in [Chosen.interval, Chosen.kind]) {
      test('„от днес“, избрано ${chosen.name}', () async {
        final (desk, plan) = await _start(_every(8));
        await desk.takeUntil('5.01 9:00');
        desk.phone = athens;
        await desk.apply(desk.editing(plan, _every(8, chosen: {chosen})));
        expect(await desk.nextOf(plan), ['5.01 16:00, доза 1']);
        expect(await desk.takeUntil('6.01 9:00'), [
          '5.01 16:00',
          '6.01 0:00',
          '6.01 8:00',
        ]);
      });
    }

    for (final state in const [Skipped(), NoAnswer()]) {
      test('„от утре“, ${state.runtimeType}, после „Продължи“ с час', () async {
        final (desk, plan) = await _start(_every(8));
        await desk.takeUntil('5.01 9:00');
        desk.phone = athens;
        await desk.apply(
          desk.editing(plan, _every(8), from: const FromTomorrow()),
        );
        final due = (await desk.rules).next(plan, desk.now).intakes.single;
        expect(local(due.plannedAt), '5.01 16:00');
        desk
          ..hold(due, state)
          ..moveTo('5.01 17:00');
        expect(await desk.nextOf(plan), ['6.01 0:00, доза 1']);
        await desk.apply(desk.pausing(plan));
        desk.moveTo('5.01 18:00');
        await desk.apply(desk.resuming(plan, firstAt: at('5.01 20:00')));
        expect(await desk.takeUntil('6.01 13:00'), [
          '5.01 20:00',
          '6.01 4:00',
          '6.01 12:00',
        ]);
      });
    }
  });

  group('вписан „Друг прием“ преди новата основа (FR9.4):', () {
    for (final (name, takenAt, expected) in [
      ('по-стар от последния взет не мести нищо', '5.01 9:00', '6.01 5:00'),
      ('по-нов мести първия нов', '5.01 12:30', '7.01 12:30'),
    ]) {
      test(name, () async {
        final (desk, plan) = await _start(_every(24), first: '5.01 12:00');
        await desk.takeUntil('5.01 13:00');
        await desk.apply(
          desk.editing(
            plan,
            _every(48),
            from: const FromTomorrow(),
            firstAt: at('6.01 5:00'),
          ),
        );
        desk
          ..moveTo('5.01 13:10')
          ..other(plan, takenAt);
        expect(await desk.nextOf(plan), ['$expected, доза 1']);
        // Последният взет стига: заявките не дават повече.
        final all = desk.history;
        desk.history = [
          all.reduce(
            (a, b) =>
                (a.state as Taken).takenAt.ms > (b.state as Taken).takenAt.ms
                ? a
                : b,
          ),
        ];
        expect(await desk.nextOf(plan), ['$expected, доза 1']);
      });
    }
  });

  group('първи час се чака и когато има предстояща промяна (BR1.4):', () {
    Future<void> comes(Desk desk, PlanId plan) => desk.apply(
      desk.editing(
        plan,
        _every(6),
        from: FromDate(date: day('9.01')),
        firstAt: at('9.01 8:00'),
      ),
    );

    test('след „Продължи“ без час', () async {
      final (desk, plan) = await _start(_every(8));
      await desk.takeUntil('5.01 9:00');
      await desk.apply(desk.pausing(plan));
      desk.moveTo('6.01 9:00');
      await desk.apply(desk.resuming(plan));
      await comes(desk, plan);
      const needed = [NotComputedReason.needsFirstTime];
      expect(await desk.reasons('6.01 9:01', '7.01 9:00'), needed);
      expect(await desk.reasons('6.01 9:01', '10.01 0:00'), needed);
      final next = (await desk.rules).next(plan, at('6.01 9:01'));
      expect(rows(next.intakes), ['9.01 8:00, доза 1']);
      expect([for (final one in next.notComputed) one.reason], needed);
      // Свърши ли чакането, няма причина.
      expect(await desk.reasons('9.01 0:00', '10.01 0:00'), isEmpty);
      final later = (await desk.rules).next(plan, at('9.01 0:01'));
      expect(later.notComputed, isEmpty);
      // И прегледът на промяна от 9.01 не я казва: той е само за новото.
      final preview = desk.changes.preview(
        await desk.store.load(null),
        desk.editing(
          plan,
          _every(6, dose: 2),
          from: FromDate(date: day('9.01')),
          firstAt: at('9.01 8:00'),
        ),
        desk.now,
        desk.last,
      );
      expect(preview.notComputed, isEmpty);
    });

    test('след върнат скрит човек', () async {
      final (desk, plan) = await _start(_every(8));
      await desk.takeUntil('5.01 9:00');
      await comes(desk, plan);
      await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
      desk.moveTo('6.01 9:00');
      await desk.apply(ShowPerson(person: person, phoneZone: desk.phoneZone));
      const needed = [NotComputedReason.needsFirstTime];
      expect(await desk.reasons('6.01 9:01', '7.01 9:00'), needed);
      expect(await desk.reasons('9.01 0:00', '10.01 0:00'), isEmpty);
    });

    test('„Продължи“ два пъти без час', () async {
      final (desk, plan) = await _start(_every(8));
      await desk.takeUntil('5.01 9:00');
      for (final hour in [10, 12]) {
        desk.moveTo('5.01 $hour:00');
        await desk.apply(desk.pausing(plan));
        expect(await desk.reasons('5.01 $hour:01', '6.01 0:00'), isEmpty);
        desk.moveTo('5.01 ${hour + 1}:00');
        await desk.apply(desk.resuming(plan));
        expect(await desk.reasons('5.01 ${hour + 1}:01', '6.01 0:00'), [
          NotComputedReason.needsFirstTime,
        ]);
      }
    });

    test('чака се само до края на курса', () async {
      final (desk, plan) = await _start(
        _every(8, end: DraftDate(lastDate: day('6.01'))),
      );
      await desk.takeUntil('5.01 9:00');
      await desk.apply(desk.pausing(plan));
      desk.moveTo('6.01 10:00');
      await desk.apply(desk.resuming(plan));
      expect(await desk.reasons('6.01 23:59', '9.01 0:00'), isNotEmpty);
      expect(await desk.reasons('7.01 0:00', '9.01 0:00'), isEmpty);
    });
  });

  group('чакащ прием и вписан „Друг прием“ (BR5.7):', () {
    /// На 6 часа; приемът в 14:00 чака, а друг е взет в 11:00.
    Future<Desk> waiting({required bool isHidden}) async {
      final (desk, plan) = await _start(_every(6));
      await desk.takeUntil('5.01 9:00');
      await desk.ring(plan);
      desk.moveTo('5.01 14:10');
      if (isHidden) {
        await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
      }
      desk
        ..moveTo('5.01 14:20')
        ..other(plan, '5.01 11:00');
      return desk;
    }

    test('мести се от последния взет', () async {
      final desk = await waiting(isHidden: false);
      expect(await desk.found('5.01 14:20', '5.01 18:00'), ['5.01 17:00']);
    });

    test('на скрит човек остава в часа си (BR6.3)', () async {
      final desk = await waiting(isHidden: true);
      expect(await desk.found('5.01 14:20', '5.01 18:00'), ['5.01 14:00']);
    });

    for (final isResumed in [true, false]) {
      final name = isResumed
          ? 'след „Продължи“ минава на първия час'
          : 'остава';
      test('на пауза, $name', () async {
        final (desk, plan) = await _start(_every(6));
        await desk.takeUntil('5.01 9:00');
        await desk.ring(plan);
        desk.moveTo('5.01 14:10');
        await desk.apply(desk.pausing(plan));
        if (isResumed) {
          desk.moveTo('5.01 14:15');
          await desk.apply(desk.resuming(plan, firstAt: at('6.01 7:00')));
        }
        desk
          ..moveTo('5.01 14:20')
          ..other(plan, '5.01 11:00');
        expect(await desk.found('5.01 14:20', '6.01 12:00'), [
          if (isResumed) '6.01 7:00' else '5.01 14:00',
        ]);
      });
    }

    /// Предстоящ „през 48 часа“ от 7.01 спира приемите и после отпада.
    Future<(Desk, PlanId)> cancelled() async {
      final (desk, plan) = await _start(_every(6));
      await desk.takeUntil('5.01 20:10');
      await desk.apply(
        desk.editing(
          plan,
          draft(everyHours(48, '20:30'), chosen: {Chosen.kind}),
          from: FromDate(date: day('7.01')),
        ),
      );
      desk.moveTo('6.01 10:00');
      return (desk, plan);
    }

    test('спреният от отменена промяна се прескача (BR6.7)', () async {
      final (desk, plan) = await cancelled();
      await desk.apply(
        desk.editing(
          plan,
          _every(6, dose: 2, chosen: const {}),
          from: FromDate(date: day('9.01')),
        ),
      );
      // 2:00 и 8:00 са прескочени.
      expect((await desk.ring(plan)).plannedAt, at('6.01 14:00'));
      desk
        ..moveTo('6.01 14:10')
        ..other(plan, '5.01 21:00');
      // 3:00 и 9:00 също, затова е в 15:00.
      expect(await desk.found('6.01 14:10', '6.01 16:00'), ['6.01 15:00']);
    });

    test('отпадне ли промяната, старият прием днес остава (Q14)', () async {
      final (desk, plan) = await cancelled();
      await desk.apply(
        desk.editing(plan, draft(clock(['9:00']), chosen: {Chosen.kind})),
      );
      expect(await desk.found('6.01 10:01', '8.01 0:00'), [
        '6.01 14:00',

        '7.01 9:00',
      ]);
    });
  });

  group('свършил курс не иска първи час (BR1.4):', () {
    test('върнат скрит човек', () async {
      final (desk, _) = await _start(
        _every(8, end: DraftDate(lastDate: day('5.01'))),
      );
      await desk.takeUntil('5.01 23:00');
      expect(await desk.reasons('5.01 23:00', '9.01 0:00'), isEmpty);
      await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
      desk.moveTo('6.01 10:00');
      await desk.apply(ShowPerson(person: person, phoneZone: desk.phoneZone));
      expect(await desk.reasons('6.01 10:00', '9.01 0:00'), isEmpty);
      expect(await desk.found('6.01 10:00', '9.01 0:00'), isEmpty);
    });

    test('върнат скрит човек с недовършен курс го иска', () async {
      final (desk, _) = await _start(
        _every(8, end: DraftDate(lastDate: day('8.01'))),
      );
      await desk.takeUntil('5.01 23:00');
      await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
      desk.moveTo('6.01 10:00');
      await desk.apply(ShowPerson(person: person, phoneZone: desk.phoneZone));
      expect(await desk.reasons('6.01 10:00', '9.01 0:00'), [
        NotComputedReason.needsFirstTime,
      ]);
    });

    for (final (name, before, after, dose, isNeeded)
        in <(String, DraftEnd, DraftEnd, int, bool)>[
          (
            'само нова доза',
            DraftCount(count: 2),
            DraftCount(count: 2),
            2,
            false,
          ),
          ('още приеми', DraftCount(count: 2), DraftCount(count: 5), 1, true),
          ('вече без край', DraftCount(count: 2), const DraftNoEnd(), 1, true),
          (
            'нова доза и дата, която идва след часа',
            DraftCount(count: 2),
            DraftDate(lastDate: day('6.01')),
            2,
            true,
          ),
        ]) {
      test('$name след последния прием в същия ден', () async {
        final (desk, plan) = await _start(_every(5, end: before));
        // Взети са 8:00 и 13:00; 18:00 вече е минал.
        await desk.takeUntil('5.01 19:00');
        expect(await desk.reasons('5.01 19:00', '7.01 0:00'), isEmpty);
        await desk.apply(
          desk.editing(
            plan,
            _every(
              5,
              dose: dose,
              end: after,
              chosen: {if (before != after) Chosen.end},
            ),
          ),
        );
        expect(await desk.reasons('5.01 19:01', '7.01 0:00'), [
          if (isNeeded) NotComputedReason.needsFirstTime,
        ]);
        expect(await desk.found('5.01 19:01', '7.01 0:00'), isEmpty);
      });
    }

    test('на пауза не се чака (BR1.4)', () async {
      final (desk, plan) = await _start(_every(5, end: DraftCount(count: 2)));
      await desk.takeUntil('5.01 19:00');
      await desk.apply(
        desk.editing(plan, _every(5, end: DraftCount(count: 5))),
      );
      expect(await desk.reasons('5.01 19:01', '7.01 0:00'), isNotEmpty);
      desk.moveTo('5.01 20:00');
      await desk.apply(desk.pausing(plan));
      expect(await desk.reasons('5.01 20:01', '7.01 0:00'), isEmpty);
    });

    test('по-късна дата в последния ден само продължава', () async {
      final (desk, plan) = await _start(
        _every(12, end: DraftDate(lastDate: day('5.01'))),
      );
      await desk.takeUntil('5.01 21:00');
      await desk.apply(
        desk.editing(
          plan,
          _every(
            12,
            end: DraftDate(lastDate: day('6.01')),
            chosen: {Chosen.end},
          ),
        ),
      );
      expect(await desk.reasons('5.01 21:01', '9.01 0:00'), isEmpty);
      expect(await desk.found('5.01 21:01', '9.01 0:00'), ['6.01 8:00']);
    });
  });

  group('зает ден мести „от днес“ след края на курса (BR6.2, К6):', () {
    /// На 7.01 в 9:00 вече има приеми, затова новият интервал е от 8.01.
    Future<(Desk, PlanVersion)> moved(
      String last, {
      bool isPaused = false,
    }) async {
      final (desk, plan) = await _start(
        _every(6, end: DraftDate(lastDate: day(last))),
      );
      await desk.takeUntil('7.01 9:00');
      if (isPaused) await desk.apply(desk.pausing(plan));
      desk.moveTo('7.01 9:01');
      final outcome = await desk.apply(
        desk.editing(
          plan,
          _every(
            4,
            end: const DraftDays(days: 8),
            chosen: {Chosen.interval, Chosen.end},
          ),
          firstAt: at('9.01 6:00'),
        ),
      );
      expect(outcome.movedToNextDay, isTrue);
      expect(local(outcome.effectiveFrom!), '8.01 0:00');
      return (desk, await desk.newest(plan));
    }

    test('дните се броят от първия прием', () async {
      for (final (last, start, end) in [
        ('7.01', '9.01', '16.01'),
        // Курсът още върви: дните са от деня на смяната (BR4.2).
        ('8.01', '5.01', '15.01'),
      ]) {
        final (_, version) = await moved(last);
        expect(version.timetable!.startDate, day(start), reason: last);
        expect(
          phaseOf(version).end,
          DaysEnd(days: 8, lastDate: day(end)),
          reason: last,
        );
      }
    });

    test('паузата остава само докато курсът върви', () async {
      for (final (last, status, rings) in [
        ('7.01', PlanStatus.active, ['9.01 6:00']),
        ('8.01', PlanStatus.paused, isEmpty),
      ]) {
        final (desk, version) = await moved(last, isPaused: true);
        expect(version.status, status, reason: last);
        expect(await desk.found('7.01 9:02', '9.01 7:00'), rings);
      }
    });
  });
}
