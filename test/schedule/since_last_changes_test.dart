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

/// Часът на следващия по картата на [due], взет в [takenAt], както го смята
/// Ringer; празно, когато картата не дава друг.
String? _byCard(DueIntake due, String takenAt) {
  final next = _nextByCard(due, at(takenAt));
  return next == null ? null : local(next);
}

Moment? _nextByCard(DueIntake due, Moment taken) {
  final rule = due.followRule as IntervalFollow?;
  if (rule == null) return null;
  var next = Moment(taken.ms + rule.everyMinutes * 60 * 1000);
  if (rule.newBase case (:final baseFrom, :final notBefore)
      when taken.ms < baseFrom.ms && next.ms < notBefore.ms) {
    next = notBefore;
  }
  final end = rule.endsAt;
  return end != null && next.ms > end.ms ? null : next;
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

    test('новият час е, докато човекът е бил скрит: остава (BR6.10)', () async {
      final (desk, plan) = await _start(_every(5), first: '5.01 10:20');
      await desk.ring(plan);
      desk.moveTo('5.01 10:21');
      await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
      desk
        ..moveTo('5.01 10:25')
        ..other(plan, '5.01 5:25')
        ..moveTo('5.01 10:26');
      await desk.apply(ShowPerson(person: person, phoneZone: desk.phoneZone));
      expect(await desk.waitingOf(plan), [
        '5.01 10:20, доза 1',
        '5.01 10:20, доза 1',
      ]);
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

    test('първият час от нова смяна не се мести от приема преди нея '
        '(BR5.5)', () async {
      for (final (text, change, rings) in <(String, bool?, List<String>)>[
        ('нов първи час', true, ['6.01 3:00', '6.01 11:00']),
        ('само нова бележка', false, ['6.01 4:00', '6.01 12:00']),
        // Записаната пак е от 20:00: приемът е вписан след нея.
        ('„Пауза“ и „Продължи“', null, ['6.01 5:00', '6.01 13:00']),
      ]) {
        final desk = Desk('5.01 7:00');
        final [plan] = await desk.create([
          _every(8, end: DraftDate(lastDate: day('5.01'))),
        ], firstAt: at('5.01 8:00'));
        desk.moveTo('5.01 20:00');
        await desk.apply(
          desk.editing(
            plan,
            _every(8),
            from: const FromTomorrow(),
            firstAt: at('6.01 4:00'),
          ),
        );
        desk
          ..moveTo('5.01 21:00')
          ..other(plan, '5.01 21:00')
          ..moveTo('5.01 22:00');
        if (change == null) {
          await desk.apply(desk.pausing(plan));
          desk.moveTo('5.01 22:10');
          await desk.apply(desk.resuming(plan));
        } else {
          final edit = desk.editing(
            plan,
            draft(
              sinceLast(8),
              meal: change ? MealNote.none : MealNote.after,
              chosen: const {Chosen.interval},
            ),
            from: const FromTomorrow(),
            firstAt: at(change ? '6.01 3:00' : '6.01 4:00'),
          );
          expect(await desk.preview(edit), [
            for (final one in rings) '$one, доза 1',
          ], reason: text);
          await desk.apply(edit);
        }
        expect(await desk.found('6.01 0:00', '6.01 9:00'), [
          rings.first,
        ], reason: text);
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

  group('час, въведен при „Продължи“, е нова основа, и когато е същият '
      '(BR5.5, BR5.6, 5001061):', () {
    /// `intakes`, `next`, `nextIntakeAt` и картата казват едно и също: приемите
    /// от сега до [to] са [expected], всеки взет в часа си, без причини.
    Future<void> expectRings(
      Desk desk,
      PlanId plan,
      String to,
      List<String> expected,
    ) async {
      expect(await desk.reasons(local(desk.now), to), isEmpty);
      final answered = {
        for (final one in desk.history)
          if (one.state is Taken) ?one.key,
      };
      final found = <String>[];
      Moment? promised;
      Moment? byCard;
      while (true) {
        final all = await desk.rules;
        final due = all.next(plan, desk.now).intakes.first;
        if (promised != null) {
          expect(due.plannedAt, promised);
          expect(due.plannedAt, byCard);
        }
        if (due.plannedAt.ms >= at(to).ms) break;
        expect(all.intakes(desk.now, at(to)).intakes.first, due);
        expect(answered.add(due.key), isTrue, reason: 'повторен ключ');
        found.addAll(rows([due]));
        promised = due.nextIntakeAt;
        byCard = _nextByCard(due, due.plannedAt);
        desk
          ..now = Moment(due.plannedAt.ms + 1000)
          ..history = [
            for (final one in desk.history)
              if (one.key != due.key) one,
          ]
          ..hold(due, Taken(takenAt: due.plannedAt));
      }
      expect(found, expected);
    }

    /// На 8 часа с първи прием 6.01 в 6:00; „Пауза“ в 8:00.
    Future<(Desk, PlanId)> paused({String? before}) async {
      final (desk, plan) = await _start(_every(8), first: '6.01 6:00');
      desk.moveTo('5.01 8:00');
      if (before != null) desk.other(plan, before);
      await desk.apply(desk.pausing(plan));
      return (desk, plan);
    }

    const rings = [
      '6.01 6:00, доза 1',
      '6.01 14:00, доза 1',
      '6.01 22:00, доза 1',
    ];

    for (final (name, before, during) in [
      ('без „Друг прием“', null, null),
      ('„Друг прием“ преди паузата', '5.01 7:30', null),
      ('„Друг прием“ по време на паузата', null, '5.01 8:20'),
      ('„Друг прием“ и преди, и по време', '5.01 7:30', '5.01 8:20'),
    ]) {
      test(name, () async {
        final (desk, plan) = await paused(before: before);
        desk.moveTo('5.01 16:40');
        if (during != null) desk.other(plan, during);
        desk.moveTo('5.01 17:45');
        final change = desk.resuming(plan, firstAt: at('6.01 6:00'));
        // Стар прием преди новите няма (BR7.5).
        expect(await desk.preview(change), rings.take(2));
        final set = await desk.store.load(null);
        expect(desk.changes.check(set, change, desk.now, desk.last), isEmpty);
        await desk.apply(change);
        await expectRings(desk, plan, '7.01 0:00', rings);
      });
    }

    test('„Друг прием“, вписан след „Продължи“, мести първия', () async {
      final (desk, plan) = await paused();
      desk.moveTo('5.01 23:00');
      await desk.apply(desk.resuming(plan, firstAt: at('6.01 6:00')));
      desk
        ..moveTo('5.01 23:30')
        ..other(plan, '5.01 22:30');
      await expectRings(desk, plan, '7.01 0:00', [
        '6.01 6:30, доза 1',
        '6.01 14:30, доза 1',
        '6.01 22:30, доза 1',
      ]);
    });

    test('отговорен прием преди паузата', () async {
      final (desk, plan) = await _start(_every(8), first: '6.01 6:00');
      // Приемът в 6:00 е взет още вечерта: следващият би бил в 4:00.
      desk.moveTo('5.01 20:00');
      final early = await desk.takeEarly(plan, '6.01 6:00');
      desk.history = [
        LastIntake(
          plan: plan,
          key: early,
          version: desk.history.single.version,
          plannedAt: at('6.01 6:00'),
          state: Taken(takenAt: at('5.01 20:00')),
          recordedAt: at('5.01 20:00'),
        ),
      ];
      expect(await desk.nextOf(plan), ['6.01 4:00, доза 1']);
      await desk.apply(desk.pausing(plan));
      desk.moveTo('5.01 21:00');
      await desk.apply(desk.resuming(plan, firstAt: at('6.01 6:00')));
      await expectRings(desk, plan, '7.01 0:00', rings);
    });

    test('два пъти подред', () async {
      final (desk, plan) = await paused();
      for (final (pause, other, resume) in [
        (null, '5.01 9:00', '5.01 10:00'),
        ('5.01 11:00', '5.01 12:00', '5.01 13:00'),
      ]) {
        if (pause != null) {
          desk.moveTo(pause);
          await desk.apply(desk.pausing(plan));
        }
        desk
          ..moveTo(resume)
          ..other(plan, other);
        await desk.apply(desk.resuming(plan, firstAt: at('6.01 6:00')));
        expect(await desk.nextOf(plan), [rings.first]);
      }
      await expectRings(desk, plan, '7.01 0:00', rings);
    });

    for (final state in const [Waiting(), Snoozed()]) {
      test('чакащ прием, ${state.runtimeType}', () async {
        // Приемът в 23:50 чака, а от полунощ е на 8 часа с първи прием в 7:00.
        final (desk, plan) = await _start(_every(6), first: '5.01 17:50');
        await desk.takeUntil('5.01 18:00');
        await desk.apply(
          desk.editing(
            plan,
            _every(8, dose: 2),
            from: const FromTomorrow(),
            firstAt: at('6.01 7:00'),
          ),
        );
        final due = await desk.ring(plan);
        desk
          ..history = [desk.history.first]
          ..hold(due, state)
          ..moveTo('6.01 0:05');
        await desk.apply(desk.pausing(plan));
        desk
          ..moveTo('6.01 0:10')
          ..other(plan, '6.01 0:07');
        await desk.apply(desk.resuming(plan, firstAt: at('6.01 7:00')));
        await expectRings(desk, plan, '7.01 0:00', [
          '6.01 7:00, доза 2',
          '6.01 15:00, доза 2',
          '6.01 23:00, доза 2',
        ]);
      });
    }

    test('след „Спри“ нов график със същия час', () async {
      final (desk, plan) = await _start(_every(8), first: '6.01 6:00');
      desk.moveTo('5.01 8:00');
      await desk.apply(desk.stopping(plan));
      desk
        ..moveTo('5.01 16:40')
        ..other(plan, '5.01 8:20')
        ..moveTo('5.01 17:45');
      final change = desk.editing(
        plan,
        _every(8, chosen: const {}),
        firstAt: at('6.01 6:00'),
      );
      expect((await desk.preview(change)).last, rings[1]);
      await desk.apply(change);
      await expectRings(desk, plan, '7.01 0:00', rings);
    });

    test('след „Спри“ предстоящият е на пауза и е продължен', () async {
      final (desk, plan) = await _start(_every(8));
      await desk.takeUntil('5.01 9:00');
      await desk.apply(desk.stopping(plan));
      desk.moveTo('5.01 10:00');
      await desk.apply(
        desk.editing(
          plan,
          _every(8),
          from: const FromTomorrow(),
          firstAt: at('6.01 6:00'),
        ),
      );
      desk.moveTo('5.01 11:00');
      await desk.apply(desk.pausing(plan));
      desk
        ..moveTo('5.01 23:40')
        ..other(plan, '5.01 23:30')
        ..moveTo('5.01 23:50');
      // Човекът въвежда часа, след като е вписал приема (BR5.5).
      await desk.apply(desk.resuming(plan, firstAt: at('6.01 6:00')));
      await expectRings(desk, plan, '7.01 0:00', rings);
    });

    group('предстояща версия:', () {
      /// От 7.01 е по-голяма доза със същата основа.
      Future<(Desk, PlanId)> upcoming({int hours = 8, String? first}) async {
        final (desk, plan) = await _start(_every(8), first: '6.01 6:00');
        desk.moveTo('5.01 7:30');
        await desk.apply(
          desk.editing(
            plan,
            _every(
              hours,
              dose: 2,
              chosen: {if (first != null) Chosen.interval},
            ),
            from: FromDate(date: day('7.01')),
            firstAt: first == null ? null : at(first),
          ),
        );
        desk.moveTo('5.01 8:00');
        await desk.apply(desk.pausing(plan));
        desk
          ..moveTo('5.01 16:40')
          ..other(plan, '5.01 8:20')
          ..moveTo('5.01 17:45');
        await desk.apply(desk.resuming(plan, firstAt: at('6.01 6:00')));
        return (desk, plan);
      }

      test('с нова доза продължава броенето', () async {
        final (desk, plan) = await upcoming();
        await expectRings(desk, plan, '7.01 15:00', [
          ...rings,
          '7.01 6:00, доза 2',
          '7.01 14:00, доза 2',
        ]);
      });

      test('със свой интервал пази часа си', () async {
        final (desk, plan) = await upcoming(hours: 6, first: '7.01 9:00');
        await expectRings(desk, plan, '7.01 16:00', [
          ...rings,
          '7.01 9:00, доза 2',
          '7.01 15:00, доза 2',
        ]);
      });
    });

    group('основата остава, когато час не е въведен:', () {
      // „Друг прием“ в 8:20 е по старата основа: следващият е в 16:20.
      for (final (name, change) in <(String, PlanDraft)>[
        ('доза', _every(8, dose: 2, chosen: const {})),
        ('храненето', draft(sinceLast(8), meal: MealNote.before)),
        (
          'указанието',
          draft(
            DraftSinceLast(
              everyMinutes: 480,
              dose: pills(1),
              details: SlotDetails(action: SlotAction.apply),
            ),
          ),
        ),
      ]) {
        test('смяна само на $name', () async {
          final (desk, plan) = await _start(_every(8), first: '6.01 6:00');
          desk
            ..moveTo('5.01 9:00')
            ..other(plan, '5.01 8:20');
          await desk.apply(desk.editing(plan, change));
          expect(await desk.found('5.01 9:01', '5.01 20:00'), ['5.01 16:20']);
        });
      }

      test('име на зоната със същия час', () async {
        final (desk, plan) = await _start(_every(8), first: '6.01 6:00');
        desk
          ..moveTo('5.01 9:00')
          ..other(plan, '5.01 8:20')
          ..phone = athens;
        await desk.apply(desk.editing(plan, _every(8)));
        expect(await desk.found('5.01 9:01', '5.01 20:00'), ['5.01 16:20']);
      });

      test('смяна по време на паузата: нова е чак при „Продължи“', () async {
        final (desk, plan) = await paused();
        desk
          ..moveTo('5.01 9:00')
          ..other(plan, '5.01 8:20');
        await desk.apply(
          desk.editing(plan, _every(8, dose: 2, chosen: const {})),
        );
        expect(await desk.found('5.01 9:01', '7.01 0:00'), isEmpty);
        expect(await desk.reasons('5.01 9:01', '7.01 0:00'), isEmpty);
        desk.moveTo('5.01 10:00');
        await desk.apply(desk.resuming(plan, firstAt: at('6.01 6:00')));
        await expectRings(desk, plan, '6.01 15:00', [
          '6.01 6:00, доза 2',
          '6.01 14:00, доза 2',
        ]);
      });
    });
  });

  group('чакащ прием минава през няколко нови основи (BR5.7):', () {
    /// На 6 часа от 5.01 8:00; приемът в 14:00 чака, а планът е на пауза от
    /// 14:10. После [change] е от утре и „Продължи“ е с първи час [resumed].
    /// Накрая е вписан „Друг прием“, взет в 14:14.
    Future<(Desk, PlanId)> moved(
      String resumed,
      EditPlan Function(Desk desk, PlanId plan) change, {
      LastIntakeState state = const Waiting(),
    }) async {
      final (desk, plan) = await _start(_every(6));
      await desk.takeUntil('5.01 9:00');
      final due = await desk.ring(plan);
      desk
        ..history = [desk.history.first]
        ..hold(due, state)
        ..moveTo('5.01 14:10');
      await desk.apply(desk.pausing(plan));
      desk.moveTo('5.01 14:12');
      await desk.apply(change(desk, plan));
      desk.moveTo('5.01 14:15');
      await desk.apply(desk.resuming(plan, firstAt: at(resumed)));
      desk
        ..moveTo('5.01 14:16')
        ..other(plan, '5.01 14:14');
      return (desk, plan);
    }

    EditPlan slower(Desk desk, PlanId plan, {int hours = 8}) => desk.editing(
      plan,
      _every(hours, dose: 2),
      from: const FromTomorrow(),
      firstAt: at('6.01 7:00'),
    );

    for (final state in const [Waiting(), Snoozed()]) {
      for (final resumed in ['6.01 7:00', '6.01 7:01', '6.01 0:00']) {
        test('${state.runtimeType}, „Продължи“ от $resumed: идва по '
            'предстоящата, с нейния час и доза', () async {
          final (desk, plan) = await moved(resumed, slower, state: state);
          expect(await desk.nextOf(plan), ['6.01 7:00, доза 2']);
          final due = (await desk.rules).next(plan, desk.now).intakes.single;
          expect(due.version, (await desk.newest(plan)).id);
          expect(due.key, desk.history[1].key);
          expect(await desk.found('5.01 14:17', '6.01 23:00'), ['6.01 7:00']);
          expect(due.nextIntakeAt, at('6.01 15:00'));
          expect(_byCard(due, '6.01 7:00'), '6.01 15:00');
        });
      }
    }

    test('час преди предстоящата остава по сегашната', () async {
      final (desk, plan) = await moved('5.01 23:59', slower);
      expect(await desk.nextOf(plan), ['5.01 23:59, доза 1']);
    });

    test('новият интервал се пази от последния взет (7000046)', () async {
      final (desk, plan) = await moved(
        '6.01 7:00',
        (desk, plan) => slower(desk, plan, hours: 24),
      );
      expect(await desk.nextOf(plan), ['6.01 14:14, доза 2']);
    });

    test('предстоящ график по часове: чакащият остава (7000080)', () async {
      final (desk, plan) = await moved(
        '6.01 7:00',
        (desk, plan) => desk.editing(
          plan,
          draft(
            clock(['9:00'], dose: pills(2)),
            chosen: {Chosen.kind, Chosen.times},
          ),
          from: const FromTomorrow(),
        ),
      );
      expect(await desk.nextOf(plan), ['5.01 14:00, доза 1']);
      expect(await desk.rings('5.01 14:17', '7.01 0:00'), [
        '5.01 14:00, доза 1',
        '6.01 9:00, доза 2',
      ]);
    });
  });

  // Решение на архитекта, 31.12.2026.
  group('чакащ прием с нов час след последния ден (BR4.3, BR5.7, 103):', () {
    /// На 12 часа с първи прием 5.01 в 20:00, който чака или е отложен.
    Future<(Desk, PlanId)> waiting(
      DraftEnd end, {
      LastIntakeState state = const Waiting(),
      String first = '5.01 20:00',
      String phone = sofia,
      int hours = 12,
    }) async {
      final desk = Desk('5.01 7:00', phone: phone);
      final [plan] = await desk.create([
        _every(hours, end: end),
      ], firstAt: at(first, zone: phone));
      final due = await desk.ring(plan);
      desk
        ..history = []
        ..hold(due, state)
        ..now = Moment(due.plannedAt.ms + 10 * 60 * 1000);
      return (desk, plan);
    }

    /// Какво казват `next`, `intakes` и изтеклите; без прием няма и причина.
    Future<List<String>> agreed(Desk desk, PlanId plan) async {
      final all = await desk.rules;
      final next = all.next(plan, desk.now);
      final period = all.intakes(
        desk.now,
        Moment(desk.now.ms + 5 * 24 * 60 * 60 * 1000),
      );
      expect(period.expired, isEmpty);
      expect([...next.notComputed, ...period.notComputed], isEmpty);
      expect(next.intakes, period.intakes.take(1));
      return rows(next.intakes);
    }

    final last = DraftDate(lastDate: day('5.01'));

    for (final state in const [Waiting(), Snoozed()]) {
      for (final (name, end) in <(String, DraftEnd)>[
        ('край на дата', last),
        ('край по дни', const DraftDays(days: 1)),
      ]) {
        test(
          '${state.runtimeType}, $name: отпада и планът е свършил',
          () async {
            final (desk, plan) = await waiting(end, state: state);
            expect(await agreed(desk, plan), ['5.01 20:00, доза 1']);
            desk.other(plan, '5.01 20:05');
            expect(await agreed(desk, plan), isEmpty);
            desk.moveTo('6.01 8:10');
            expect(await agreed(desk, plan), isEmpty);
          },
        );
      }

      test('${state.runtimeType}, краят е на предстоящата версия', () async {
        final (desk, plan) = await waiting(
          const DraftNoEnd(),
          state: state,
          first: '5.01 9:00',
          hours: 4,
        );
        await desk.apply(desk.pausing(plan));
        await desk.apply(
          desk.editing(
            plan,
            _every(48, dose: 4, end: DraftDate(lastDate: day('6.01'))),
            from: const FromTomorrow(),
            firstAt: at('6.01 4:00'),
          ),
        );
        await desk.apply(desk.resuming(plan, firstAt: at('6.01 4:00')));
        expect(await agreed(desk, plan), ['5.01 9:00, доза 1']);
        desk
          ..now = Moment(desk.now.ms + 60 * 1000)
          ..other(plan, '5.01 9:05');
        expect(await agreed(desk, plan), isEmpty);
      });
    }

    test('последният ден е включително', () async {
      final (desk, plan) = await waiting(DraftDate(lastDate: day('6.01')));
      desk.other(plan, '5.01 20:05');
      expect(await agreed(desk, plan), ['6.01 8:05, доза 1']);
    });

    test('денят е по зоната на плана, а не по телефона', () async {
      // В Ню Йорк 5.01 21:05 е още последният ден, а в София е 6.01 4:05.
      final (desk, plan) = await waiting(
        last,
        first: '5.01 9:00',
        phone: newYork,
      );
      desk
        ..phone = sofia
        ..other(plan, '5.01 16:05');
      expect((await agreed(desk, plan)), ['6.01 4:05, доза 1']);
    });

    test('неместен чакащ остава и след полунощ на последния ден', () async {
      final (desk, plan) = await waiting(
        last,
        state: const Snoozed(),
        first: '5.01 23:50',
      );
      desk.moveTo('6.01 0:20');
      expect(await agreed(desk, plan), ['5.01 23:50, доза 1']);
    });

    test('край по брой: чакащият вече е преброен и се мести', () async {
      for (final count in [1, 2]) {
        final (desk, plan) = await waiting(DraftCount(count: count));
        desk.other(plan, '5.01 20:05');
        expect(await agreed(desk, plan), ['6.01 8:05, доза 1']);
      }
    });

    test(
      'смяна след отпадането: check, прегледът и записът са за новия график, '
      'без отпадналия',
      () async {
        final (desk, plan) = await waiting(last);
        desk
          ..other(plan, '5.01 20:05')
          ..moveTo('5.01 20:20');
        final change = desk.editing(
          plan,
          _every(8, dose: 2, end: DraftDate(lastDate: day('9.01'))),
          from: FromDate(date: day('8.01')),
          firstAt: at('8.01 9:00'),
        );
        final set = await desk.store.load(null);
        expect(desk.changes.check(set, change, desk.now, desk.last), isEmpty);
        const fresh = ['8.01 9:00, доза 2', '8.01 17:00, доза 2'];
        expect(await desk.preview(change), fresh);
        await desk.apply(change);
        expect(await agreed(desk, plan), [fresh.first]);
        // Новият прием звъни и е взет: отпадналият не се връща на негово място.
        final due = await desk.ring(plan);
        desk
          ..history = [
            for (final one in desk.history)
              if (one.key != due.key) one,
          ]
          ..hold(due, Taken(takenAt: due.plannedAt));
        final following = (await desk.rules)
            .next(plan, desk.now)
            .intakes
            .single;
        expect(rows([following]), [fresh.last]);
        expect(due.nextIntakeAt, following.plannedAt);
        expect(
          (following.key as NumberedKey).ordinal,
          greaterThan((due.key as NumberedKey).ordinal),
        );
      },
    );

    test('смяна на края: по-късен край връща преместения', () async {
      final (desk, plan) = await waiting(last);
      desk
        ..other(plan, '5.01 20:05')
        ..moveTo('5.01 20:20');
      final longer = desk.editing(
        plan,
        _every(
          12,
          end: DraftDate(lastDate: day('7.01')),
          chosen: {Chosen.end},
        ),
      );
      expect((await desk.preview(longer)).first, '6.01 8:05, доза 1');
      await desk.apply(longer);
      expect(await agreed(desk, plan), ['6.01 8:05, доза 1']);
      desk.moveTo('5.01 20:30');
      await desk.apply(
        desk.editing(plan, _every(12, end: last, chosen: {Chosen.end})),
      );
      expect(await agreed(desk, plan), isEmpty);
    });
  });

  group('картата не дава прием след спирането (BR5.8, BR6.8, 1001580):', () {
    /// На 4 часа; спрян е в 16:31, а после е вписан „Друг прием“ в 8:16.
    /// Приемът в 12:16 е минал и няма запис.
    Future<DueIntake> pastAfter(
      Future<void> Function(Desk desk, PlanId plan) stop,
    ) async {
      final (desk, plan) = await _start(_every(4));
      desk.moveTo('5.01 16:31');
      await stop(desk, plan);
      desk
        ..moveTo('5.01 16:55')
        ..other(plan, '5.01 8:16');
      final past = (await desk.rules).intakes(at('5.01 12:00'), desk.now);
      expect(rows(past.intakes), ['5.01 12:16, доза 1']);
      return past.intakes.single;
    }

    final stops = <String, Future<void> Function(Desk, PlanId)>{
      '„Пауза“': (desk, plan) => desk.apply(desk.pausing(plan)),
      '„Спри“': (desk, plan) => desk.apply(desk.stopping(plan)),
      'скрит човек': (desk, _) =>
          desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone)),
    };
    for (final MapEntry(key: name, value: stop) in stops.entries) {
      test('$name след минал прием', () async {
        final due = await pastAfter(stop);
        expect(due.nextIntakeAt, at('5.01 16:16'));
        expect(_byCard(due, '5.01 12:16'), '5.01 16:16');
        expect(_byCard(due, '5.01 12:30'), '5.01 16:30');
        expect(_byCard(due, '5.01 12:31'), isNull);
        expect(_byCard(due, '5.01 13:03'), isNull);
      });

      test('$name, докато прием чака', () async {
        final (desk, plan) = await _start(_every(1));
        await desk.ring(plan);
        desk.moveTo('5.01 9:10');
        await stop(desk, plan);
        final due = (await desk.rules).next(plan, desk.now).intakes.single;
        expect(due.plannedAt, at('5.01 8:00'));
        expect(_byCard(due, '5.01 8:05'), '5.01 9:05');
        expect(_byCard(due, '5.01 8:20'), isNull);
      });
    }

    test('промяна по време на паузата не връща приемите', () async {
      final due = await pastAfter((desk, plan) async {
        await desk.apply(desk.pausing(plan));
        desk.moveTo('5.01 16:40');
        await desk.apply(
          desk.editing(plan, _every(4, dose: 2, chosen: const {})),
        );
      });
      expect(_byCard(due, '5.01 13:03'), isNull);
    });

    test('върнат ли е човекът, следващият е в часа си', () async {
      final due = await pastAfter((desk, _) async {
        await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
        desk.moveTo('5.01 16:50');
        await desk.apply(ShowPerson(person: person, phoneZone: desk.phoneZone));
      });
      expect(_byCard(due, '5.01 13:03'), '5.01 17:03');
    });
  });
}
