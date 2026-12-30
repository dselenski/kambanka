@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'change_desk.dart';

const _times = {Chosen.times};
const _tomorrow = FromTomorrow();

/// „Преди лягане“ е след полунощ.
final _lateHours = hoursSet(fourHours('8:00', '13:00', '20:00', '0:30'));

/// Лекарства с имена, за да се чете кое звъни.
final class _Shelf {
  _Shelf(this.desk);

  /// Поредица с имена А, Б, В и край за всяко.
  static Future<_Shelf> sequence(
    String now,
    DraftRule first, {
    int others = 1,
    int wait = 10,
    List<DraftEnd> ends = const [],
    bool isLate = false,
    String phone = sofia,
  }) async {
    final shelf = _Shelf(Desk(now, phone: phone));
    if (isLate) await shelf.desk.apply(shelf.desk.hoursOf(_lateHours));
    final plans = await shelf.desk.create([
      for (var index = 0; index <= others; index++)
        draft(
          index == 0 ? first : afterPrevious(wait),
          end: index < ends.length ? ends[index] : const DraftNoEnd(),
        ),
    ]);
    for (final (index, plan) in plans.indexed) {
      shelf.names[plan] = 'АБВ'[index];
    }
    return shelf;
  }

  final Desk desk;
  final names = <PlanId, String>{};

  PlanId operator [](String name) =>
      names.entries.singleWhere((one) => one.value == name).key;

  /// Новите лекарства от промяната, с имена по реда им.
  Future<ChangeOutcome> apply(
    PlanChange change, {
    List<String> fresh = const [],
  }) async {
    final outcome = await desk.apply(change);
    for (final (index, one) in outcome.records.whereType<PlanHead>().indexed) {
      names[one.id] = fresh[index];
    }
    return outcome;
  }

  /// Подредба по имена; непознато име е ново лекарство.
  EditSequence arranging(
    List<(String, PlanDraft)> drafts, {
    StartFrom from = _tomorrow,
  }) {
    final known = [
      for (final (name, one) in drafts)
        if (names.containsValue(name)) (this[name], one),
    ];
    final own = desk.arranging(known.first.$1, known, from: from).drafts;
    final added = [
      for (final (name, one) in drafts)
        if (!names.containsValue(name)) one,
    ];
    final fresh = added.isEmpty
        ? const <PlanDraft>[]
        : desk.creating(added).drafts;
    var (ownIndex, freshIndex) = (0, 0);
    return EditSequence(
      plan: known.first.$1,
      drafts: [
        for (final (name, _) in drafts)
          names.containsValue(name) ? own[ownIndex++] : fresh[freshIndex++],
      ],
      from: from,
      phoneZone: desk.phoneZone,
    );
  }

  /// Какво звъни до [until], когато всеки прием се взима в часа си.
  Future<List<String>> ringing(String until) async {
    final found = <String>[];
    while (true) {
      final due = (await desk.rules)
          .intakes(desk.now, at(until, zone: desk.phone))
          .intakes
          .where((one) => !desk.history.any((entry) => entry.key == one.key))
          .firstOrNull;
      if (due == null) return found;
      if (found.length > 200) fail('Приемите не свършват.');
      found.addAll(rows([due], names: names));
      desk
        // Без секунда отгоре: в същата минута може да звъни и друг.
        ..now = due.plannedAt
        ..hold(due, Taken(takenAt: due.plannedAt));
    }
  }

  Future<LocalDate> startOf(String name) async =>
      (await desk.newest(this[name])).timetable!.startDate;
}

SlotId _slotOf(PlanVersion version) =>
    switch (version.timetable!.phases.single) {
      IntakePhase(rule: AfterPreviousRule(:final slot)) => slot.id,
      _ => fail('Лекарството не е „след предишното“.'),
    };

List<String> _repeated(Iterable<String> days, List<(String, String)> each) => [
  for (final one in days)
    for (final (name, time) in each) '$name $one $time, доза 1',
];

void main() {
  group('ден 1 е на цялата поредица (BR4.2, BR6.11)', () {
    final daily3 = [('А', '9:00'), ('Б', '9:10'), ('В', '9:20')];

    test('други дни преди първия ден: идват всички лекарства', () async {
      final friday = clock(['9:00'], days: onDays({Weekday.friday}));
      for (final (days, given) in <(DraftDaysOf, List<String>)>[
        (const DraftEveryDay(), ['6.01', '7.01', '8.01']),
        (onDays({Weekday.wednesday, Weekday.friday}), ['6.01', '8.01']),
        (onDays({Weekday.wednesday}), ['6.01']),
      ]) {
        for (final isWhole in [true, false]) {
          final shelf = await _Shelf.sequence('5.01 12:00', friday, others: 2);
          final first = draft(clock(['9:00'], days: days));
          final change = isWhole
              ? shelf.arranging([
                  ('А', first),
                  ('Б', draft(afterPrevious(10))),
                  ('В', draft(afterPrevious(10))),
                ])
              : shelf.desk.editing(shelf['А'], first, from: _tomorrow);
          final preview = await shelf.desk.preview(change);
          expect(preview, hasLength(2));
          expect(preview.every((one) => one.startsWith('6.01')), isTrue);
          await shelf.apply(change);
          expect(await shelf.ringing('9.01 0:00'), _repeated(given, daily3));
        }
      }
    });

    test('по-късен час „от днес“: и останалите звънят същия ден', () async {
      for (final wait in [10, 45]) {
        for (final order in ['АБВ', 'БАВ', 'ВБА']) {
          final shelf = await _Shelf.sequence(
            '5.01 14:00',
            clock(['10:00']),
            others: 2,
            wait: wait,
          );
          shelf.desk.moveTo('5.01 15:00');
          final outcome = await shelf.apply(
            shelf.arranging([
              for (final (index, name) in order.split('').indexed)
                (
                  name,
                  index == 0
                      ? draft(clock(['20:00']), chosen: _times)
                      : draft(afterPrevious(wait)),
                ),
            ], from: const FromToday()),
          );
          expect(outcome.movedToNextDay, isFalse);
          for (final name in order.split('')) {
            expect(await shelf.startOf(name), day('5.01'));
          }
          final last = 20 * 60 + 2 * wait;
          expect(await shelf.ringing('6.01 0:00'), [
            '${order[0]} 5.01 20:00, доза 1',
            '${order[1]} 5.01 20:$wait, доза 1',
            '${order[2]} 5.01 ${last ~/ 60}:${last % 60}, доза 1',
          ]);
        }
      }
    });

    test('размяна и друг местен час не губят приема тази нощ (К6)', () async {
      for (final order in ['АБ', 'БА']) {
        final shelf = await _Shelf.sequence(
          '1.02 7:00',
          clock(['22:22']),
          isLate: true,
        );
        await shelf.ringing('3.02 18:50');
        shelf.desk
          ..phone = 'America/New_York'
          ..now = at('3.02 18:50');
        await shelf.apply(
          shelf.arranging([
            for (final (index, name) in order.split('').indexed)
              (
                name,
                draft(
                  index == 0 ? clock(['преди лягане']) : afterPrevious(10),
                  chosen: _times,
                ),
              ),
          ]),
        );
        shelf.desk
          ..phone = sofia
          ..moveTo('4.02 6:59');
        // 0:30 в Ню Йорк е 7:30 тук и е към вечерта на 3.02.
        expect(await shelf.ringing('5.02 0:00'), [
          '${order[0]} 4.02 7:30, доза 1',
          '${order[1]} 4.02 7:40, доза 1',
        ], reason: order);
      }
    });

    test('„преди лягане“ минава след полунощ чак след смяната на реда, а '
        'приемът тази нощ пак идва (BR6.5)', () async {
      final bedtime = draft(clock(['преди лягане']), chosen: _times);
      // Поредица А, Б, В и отделно лекарство Г; „-В“ значи, че В излиза.
      for (final (order, given) in [
        ('АБВ', 'АБВ'),
        ('БАВ', 'БАВ'),
        ('ВБА', 'ВБА'),
        ('АБВГ', 'АБВГ'),
        ('ГАБВ', 'ГАБВ'),
        ('-В', 'В'),
        ('-А', 'А'),
      ]) {
        final shelf = await _Shelf.sequence(
          '1.02 7:00',
          clock(['21:00']),
          others: 2,
        );
        final desk = shelf.desk;
        final [added] = await desk.create([
          draft(clock(['21:00'])),
        ]);
        shelf.names[added] = 'Г';
        await shelf.ringing('3.02 18:50');
        desk
          ..phone = 'America/New_York'
          ..now = at('3.02 18:50');
        await shelf.apply(
          order.startsWith('-')
              ? desk.leaving(shelf[order[1]], bedtime)
              : shelf.arranging([
                  for (final (index, name) in order.split('').indexed)
                    (name, index == 0 ? bedtime : draft(afterPrevious(10))),
                ]),
        );
        desk.phone = sofia;
        await shelf.ringing('4.02 4:18');
        desk
          ..phone = 'America/New_York'
          ..now = at('4.02 4:18');
        await desk.apply(desk.hoursOf(_lateHours));
        desk.phone = sofia;
        // 0:30 в Ню Йорк е 7:30 тук.
        expect(await shelf.ringing('4.02 12:00'), [
          for (final (index, name) in given.split('').indexed)
            '$name 4.02 ${['7:30', '7:40', '7:50', '8:00'][index]}, доза 1',
        ], reason: order);
      }
    });
  });

  group('лекарство от една поредица влиза в друга (BR4.2, BR6.4)', () {
    /// Поредица А, Б, В в [first] и поредица Г, Д в [second].
    Future<_Shelf> two(String now, DraftRule first, DraftRule second) async {
      final shelf = await _Shelf.sequence(now, first, others: 2);
      final plans = await shelf.desk.create([
        draft(second),
        draft(afterPrevious(10)),
      ]);
      for (final (index, plan) in plans.indexed) {
        shelf.names[plan] = 'ГД'[index];
      }
      return shelf;
    }

    test(
      'ден 1 е по новата поредица, и когато старата започва по-късно',
      () async {
        final shelf = await two(
          '1.01 7:00',
          clock([
            '9:00',
          ], days: DraftEveryNDays(every: 2, anchorDate: day('5.01'))),
          clock(['13:00']),
        );
        await shelf.apply(
          shelf.arranging([
            ('Г', draft(clock(['13:00']))),
            ('Б', draft(afterPrevious(10))),
            ('Д', draft(afterPrevious(10))),
          ]),
        );
        expect(await shelf.startOf('Б'), day('2.01'));
        shelf.desk.moveTo('2.01 0:00');
        expect(
          await shelf.ringing('4.01 0:00'),
          _repeated(
            ['2.01', '3.01'],
            [('Г', '13:00'), ('Б', '13:10'), ('Д', '13:20')],
          ),
        );
      },
    );

    test('ново лекарство в поредица „преди лягане“ брои дните си от първата '
        'своя нощ', () async {
      // Нощта в 0:30 е към предния ден и е на стария график (BR2.3).
      for (final order in ['АГБ', 'ГАБ']) {
        final shelf = await _Shelf.sequence(
          '4.01 12:00',
          clock(['преди лягане']),
          isLate: true,
        );
        await shelf.ringing('5.01 12:00');
        shelf.desk.moveTo('5.01 12:00');
        await shelf.apply(
          shelf.arranging([
            for (final (index, name) in order.split('').indexed)
              (
                name,
                draft(
                  index == 0 ? clock(['преди лягане']) : afterPrevious(10),
                  end: name == 'Г'
                      ? const DraftDays(days: 3)
                      : const DraftNoEnd(),
                ),
              ),
          ]),
          fresh: ['Г'],
        );
        expect(await shelf.startOf('Г'), day('6.01'), reason: order);
        final rung = await shelf.ringing('12.01 0:00');
        expect(
          [
            for (final one in rung)
              if (one.startsWith('Г')) one.split(' ')[1],
          ],
          ['7.01', '8.01', '9.01'],
          reason: order,
        );
      }
    });

    test('минал час на останалите не отлага новото', () async {
      final shelf = await two('5.01 13:00', clock(['7:00']), clock(['18:00']));
      shelf.desk.moveTo('5.01 17:50');
      final outcome = await shelf.apply(
        shelf.arranging([
          ('Г', draft(clock(['21:00']), chosen: _times)),
          ('Б', draft(afterPrevious(10))),
          ('Д', draft(afterPrevious(10))),
        ], from: const FromToday()),
      );
      expect(outcome.movedToNextDay, isFalse);
      expect(await shelf.ringing('6.01 8:00'), [
        'Г 5.01 21:00, доза 1',
        'Б 5.01 21:10, доза 1',
        'Д 5.01 21:20, доза 1',
        'А 6.01 7:00, доза 1',
        'В 6.01 7:10, доза 1',
      ]);
    });
  });

  group('свършило лекарство и час на поредицата (BR5.9, К6)', () {
    const week = DraftDays(days: 7);
    final ends = <DraftEnd>[
      week,
      DraftDate(lastDate: day('7.01')),
      const DraftCount(count: 7),
    ];

    PlanChange moved(_Shelf shelf, DraftRule rule, DraftEnd end, int others) {
      final first = draft(rule, end: end, chosen: _times);
      return others == 0
          ? shelf.desk.editing(shelf['А'], first, from: _tomorrow)
          : shelf.arranging([
              ('А', first),
              for (var index = 1; index <= others; index++)
                ('АБВ'[index], draft(afterPrevious(10))),
            ]);
    }

    test('докато друго върви, остава свършило', () async {
      for (final end in ends) {
        for (final others in [0, 2]) {
          for (final (rule, time, given) in [
            (clock(['10:00']), '10:0', ['16.01', '17.01', '18.01']),
            (
              clock(['9:00'], days: onDays({Weekday.saturday})),
              '9:0',
              ['16.01'],
            ),
          ]) {
            final shelf = await _Shelf.sequence(
              '1.01 0:10',
              clock(['9:00']),
              others: 2,
              ends: [end],
            );
            await shelf.ringing('15.01 8:00');
            shelf.desk.moveTo('15.01 9:30');
            await shelf.apply(moved(shelf, rule, end, others));
            expect(await shelf.startOf('А'), day('1.01'));
            expect(
              await shelf.ringing('19.01 0:00'),
              _repeated(given, [
                ('Б', '${time}0'),
                ('В', '${time.substring(0, time.length - 1)}10'),
              ]),
            );
          }
        }
      }
    });

    test('курс от вчера с нов час не започва отново', () async {
      for (final end in <DraftEnd>[
        const DraftDays(days: 1),
        const DraftCount(count: 1),
      ]) {
        final shelf = await _Shelf.sequence(
          '5.01 0:10',
          clock(['9:00']),
          ends: [end],
        );
        await shelf.ringing('6.01 0:00');
        shelf.desk.moveTo('6.01 0:10');
        await shelf.apply(
          shelf.desk.editing(
            shelf['А'],
            draft(clock(['10:00']), end: end, chosen: _times),
          ),
        );
        expect(await shelf.ringing('8.01 0:00'), [
          'Б 6.01 10:00, доза 1',
          'Б 7.01 10:00, доза 1',
        ]);
      }
    });

    test('свършили ли са всички, започват всички', () async {
      PlanDraft first(DraftRule rule) => draft(rule, end: week, chosen: _times);
      PlanDraft next(int wait, [int dose = 1]) =>
          draft(afterPrevious(wait, dose: pills(dose)), end: week);
      final nine = clock(['9:00']);
      for (final (name, change) in <(String, PlanChange Function(_Shelf))>[
        (
          'час',
          (shelf) => shelf.arranging([
            ('А', first(clock(['10:00']))),
            ('Б', next(10)),
          ]),
        ),
        (
          'час само на А',
          (shelf) => shelf.desk.editing(
            shelf['А'],
            first(clock(['10:00'])),
            from: _tomorrow,
          ),
        ),
        (
          'дни',
          (shelf) => shelf.desk.editing(
            shelf['А'],
            first(clock(['9:00'], days: onDays({...Weekday.values}))),
            from: _tomorrow,
          ),
        ),
        (
          'доза',
          (shelf) =>
              shelf.desk.editing(shelf['Б'], next(10, 2), from: _tomorrow),
        ),
        (
          'изчакване',
          (shelf) => shelf.arranging([('А', first(nine)), ('Б', next(20))]),
        ),
        (
          'ред',
          (shelf) => shelf.arranging([('Б', first(nine)), ('А', next(10))]),
        ),
        (
          'ново лекарство',
          (shelf) => shelf.arranging([
            ('А', first(nine)),
            ('Б', next(10)),
            ('В', next(10)),
          ]),
        ),
      ]) {
        final shelf = await _Shelf.sequence(
          '1.01 0:10',
          nine,
          ends: [week, week],
        );
        await shelf.ringing('15.01 8:00');
        shelf.desk.moveTo('15.01 8:00');
        await shelf.apply(change(shelf), fresh: ['В']);
        final rings = await shelf.ringing('1.02 0:00');
        for (final one in shelf.names.values) {
          expect(
            [
              for (final each in rings)
                if (each.startsWith(one)) each.split(' ')[1],
            ],
            dates('16.01', 7),
            reason: '$name: $one',
          );
        }
      }
    });

    test('свършили ли са всички, новият край връща само своето', () async {
      final shelf = await _Shelf.sequence(
        '1.01 0:10',
        clock(['9:00']),
        ends: [week, week],
      );
      await shelf.ringing('15.01 8:00');
      shelf.desk.moveTo('15.01 8:00');
      await shelf.apply(
        shelf.desk.editing(
          shelf['Б'],
          draft(
            afterPrevious(10),
            end: const DraftDays(days: 2),
            chosen: {Chosen.end},
          ),
          from: _tomorrow,
        ),
      );
      expect(await shelf.ringing('25.01 0:00'), [
        'Б 16.01 9:00, доза 1',
        'Б 17.01 9:00, доза 1',
      ]);
    });
  });

  group('новите часове за днес са минали, а старият прием предстои '
      '(BR6.4)', () {
    test('ново лекарство става първо', () async {
      final shelf = _Shelf(Desk('1.01 0:10'));
      final [own] = await shelf.desk.create([
        draft(clock(['15:00'])),
      ]);
      shelf.names[own] = 'А';
      await shelf.ringing('5.01 12:00');
      for (final (days, isMoved) in [
        (const DraftEveryDay(), true),
        (onDays({Weekday.wednesday}), false),
      ]) {
        shelf.desk.moveTo('5.01 12:30');
        final outcome = await shelf.desk.ask(
          shelf.arranging([
            ('Н', draft(clock(['9:00'], days: days))),
            ('А', draft(afterPrevious(15))),
          ], from: const FromToday()),
        );
        expect(outcome.movedToNextDay, isMoved);
        expect(
          outcome.effectiveFrom,
          isMoved ? at('6.01 0:00') : at('5.01 12:30'),
        );
        if (!isMoved) continue;
        await shelf.desk.store.append(outcome.records);
        shelf.names[outcome.records.whereType<PlanHead>().single.id] = 'Н';
        expect(await shelf.ringing('7.01 0:00'), [
          'А 5.01 15:00, доза 1',
          'Н 6.01 9:00, доза 1',
          'А 6.01 9:15, доза 1',
        ]);
        shelf.names.removeWhere((_, name) => name == 'Н');
        return;
      }
    });

    test('днес не е ден по новия график: без преместване', () async {
      final shelf = _Shelf(Desk('1.01 0:10'));
      final [own] = await shelf.desk.create([
        draft(clock(['15:00'])),
      ]);
      shelf.names[own] = 'А';
      shelf.desk.moveTo('5.01 12:30');
      for (final days in <DraftDaysOf>[
        onDays({Weekday.wednesday}),
        DraftEveryNDays(every: 2, anchorDate: day('6.01')),
      ]) {
        final outcome = await shelf.desk.ask(
          shelf.arranging([
            ('Н', draft(clock(['9:00'], days: days))),
            ('А', draft(afterPrevious(15))),
          ], from: const FromToday()),
        );
        expect(outcome.problems, isEmpty);
        expect(outcome.movedToNextDay, isFalse);
      }
    });

    test('свършило лекарство става първо', () async {
      for (final end in <DraftEnd>[
        const DraftDays(days: 2),
        const DraftNoEnd(),
      ]) {
        final shelf = await _Shelf.sequence(
          '1.01 0:10',
          clock(['15:00']),
          ends: [const DraftNoEnd(), end],
        );
        await shelf.ringing('5.01 12:30');
        shelf.desk.moveTo('5.01 12:30');
        final outcome = await shelf.apply(
          shelf.arranging([
            ('Б', draft(clock(['9:00']), end: end)),
            ('А', draft(afterPrevious(10))),
          ], from: const FromToday()),
        );
        expect(outcome.movedToNextDay, isTrue);
        final isOver = end is DraftDays;
        expect(await shelf.ringing('7.01 0:00'), [
          'А 5.01 15:00, доза 1',
          if (!isOver) 'Б 5.01 15:10, доза 1',
          if (!isOver) 'Б 6.01 9:00, доза 1',
          isOver ? 'А 6.01 9:00, доза 1' : 'А 6.01 9:10, доза 1',
        ]);
      }
    });
  });

  group('нощен час и друг състав: по един прием за нощта (К6)', () {
    test('„преди лягане“ става точен час и обратно, с размяна и без', () async {
      for (final (before, after, old, fresh, start) in [
        ('преди лягане', '0:20', '0:30', '0:20', '0:31'),
        ('преди лягане', '4:00', '0:30', '4:00', '4:01'),
        ('0:20', 'преди лягане', '0:20', '0:30', '0:31'),
        ('4:00', 'преди лягане', '4:00', '0:30', '4:01'),
      ]) {
        for (final order in ['АБ', 'БА']) {
          final shelf = await _Shelf.sequence(
            '1.01 0:05',
            clock([before]),
            isLate: true,
          );
          await shelf.ringing('5.01 12:00');
          shelf.desk.moveTo('5.01 12:00');
          final outcome = await shelf.apply(
            shelf.arranging([
              (order[0], draft(clock([after]), chosen: _times)),
              (order[1], draft(afterPrevious(10))),
            ]),
          );
          final reason = '$before, $after, $order';
          expect(outcome.effectiveFrom, at('6.01 $start'), reason: reason);
          String later(String time) => time.replaceRange(
            time.length - 2,
            null,
            '${int.parse(time.substring(time.length - 2)) + 10}',
          );
          expect(await shelf.ringing('8.01 0:00'), [
            'А 6.01 $old, доза 1',
            'Б 6.01 ${later(old)}, доза 1',
            '${order[0]} 7.01 $fresh, доза 1',
            '${order[1]} 7.01 ${later(fresh)}, доза 1',
          ], reason: reason);
        }
      }
    });

    test('преди самия прием „от днес“ с размяна: тази нощ е стара', () async {
      final shelf = await _Shelf.sequence(
        '1.01 0:05',
        clock(['преди лягане']),
        isLate: true,
      );
      await shelf.ringing('5.01 0:10');
      shelf.desk.moveTo('5.01 0:10');
      await shelf.apply(
        shelf.arranging([
          ('Б', draft(clock(['0:20']), chosen: _times)),
          ('А', draft(afterPrevious(10))),
        ], from: const FromToday()),
      );
      // Новото започва в нощта на следващия ден, след стария ѝ прием.
      expect(await shelf.ringing('8.01 0:00'), [
        for (final date in ['5.01', '6.01']) ...[
          'А $date 0:30, доза 1',
          'Б $date 0:40, доза 1',
        ],
        'Б 7.01 0:20, доза 1',
        'А 7.01 0:30, доза 1',
      ]);
    });

    test('влизане след ново първо', () async {
      final shelf = _Shelf(Desk('1.01 0:05'));
      await shelf.desk.apply(shelf.desk.hoursOf(_lateHours));
      final [own] = await shelf.desk.create([
        draft(clock(['преди лягане'])),
      ]);
      shelf.names[own] = 'А';
      await shelf.ringing('5.01 12:00');
      shelf.desk.moveTo('5.01 12:00');
      await shelf.apply(
        shelf.arranging([
          ('Н', draft(clock(['4:00']))),
          ('А', draft(afterPrevious(10))),
        ]),
        fresh: ['Н'],
      );
      expect(await shelf.ringing('8.01 0:00'), [
        'А 6.01 0:30, доза 1',
        'Н 7.01 4:00, доза 1',
        'А 7.01 4:10, доза 1',
      ]);
    });

    test('излизане, за да се изтрие: останалите не губят нощта', () async {
      for (final name in ['А', 'Б']) {
        for (final isDeleted in [true, false]) {
          final shelf = await _Shelf.sequence(
            '1.01 0:05',
            clock(['преди лягане']),
            others: 2,
            isLate: true,
          );
          await shelf.ringing('5.01 12:00');
          shelf.desk.moveTo('5.01 12:00');
          await shelf.apply(shelf.desk.leaving(shelf[name], null));
          final gone = shelf[name];
          expect((await shelf.desk.newest(gone)).status, PlanStatus.stopped);
          if (isDeleted) {
            shelf.desk
              ..store.delete(gone)
              ..history = [
                for (final one in shelf.desk.history)
                  if (one.plan != gone) one,
              ];
          }
          final rings = [
            for (final one in await shelf.ringing('8.01 0:00'))
              if (!one.startsWith(name)) one,
          ];
          expect(
            [for (final one in rings) one.split(' ').take(2).join(' ')],
            [
              for (final date in ['6.01', '7.01'])
                for (final other in ['А', 'Б', 'В'])
                  if (other != name) '$other $date',
            ],
            reason: '$name, изтрито: $isDeleted',
          );
        }
      }
    });

    test('излизане със свой нощен час', () async {
      final shelf = await _Shelf.sequence(
        '1.01 0:05',
        clock(['преди лягане']),
        others: 2,
        isLate: true,
      );
      await shelf.ringing('5.01 12:00');
      shelf.desk.moveTo('5.01 12:00');
      await shelf.apply(shelf.desk.leaving(shelf['Б'], draft(clock(['4:00']))));
      expect(await shelf.ringing('8.01 0:00'), [
        'А 6.01 0:30, доза 1',
        'Б 6.01 0:40, доза 1',
        'В 6.01 0:50, доза 1',
        'А 7.01 0:30, доза 1',
        'В 7.01 0:40, доза 1',
        'Б 7.01 4:00, доза 1',
      ]);
    });
  });

  group('„като нов“ е въпрос за цялата поредица (BR5.9, BR6.3)', () {
    const twoDays = [DraftDays(days: 2)];

    /// А „преди лягане“ за 2 дни и Б без край, на 5.01 в 12:00.
    Future<_Shelf> finishedFirst([List<DraftEnd> ends = twoDays]) async {
      final shelf = await _Shelf.sequence(
        '1.01 0:35',
        clock(['преди лягане']),
        wait: 60,
        ends: ends,
        isLate: true,
      );
      await shelf.ringing('5.01 12:00');
      shelf.desk.moveTo('5.01 12:00');
      return shelf;
    }

    test('свършило първо: приемът през нощта е по стария план', () async {
      final bedtime = clock(['преди лягане']);
      for (final (rule, wait, dose, next) in [
        (bedtime, 60, 3, '7.01 0:30, доза 3'),
        (bedtime, 90, 1, '7.01 0:30, доза 1'),
        (clock(['9:00']), 60, 1, '6.01 9:00, доза 1'),
      ]) {
        final shelf = await finishedFirst();
        await shelf.apply(
          shelf.arranging([
            ('А', draft(rule, end: twoDays.single)),
            ('Б', draft(afterPrevious(wait, dose: pills(dose)))),
          ]),
        );
        expect((await shelf.ringing('8.01 0:00')).take(2), [
          'Б 6.01 0:30, доза 1',
          'Б $next',
        ]);
      }
    });

    test('свършилото първо сменя мястото си или излиза', () async {
      for (final isLeaving in [true, false]) {
        final shelf = await finishedFirst();
        await shelf.apply(
          isLeaving
              ? shelf.desk.leaving(shelf['А'], null)
              : shelf.arranging([
                  ('Б', draft(clock(['преди лягане']))),
                  ('А', draft(afterPrevious(60), end: twoDays.single)),
                ]),
        );
        expect(await shelf.ringing('8.01 0:00'), [
          'Б 6.01 0:30, доза 1',
          'Б 7.01 0:30, доза 1',
        ]);
      }
    });

    test('ново първо в поредица и пред отделно лекарство', () async {
      for (final others in [0, 1]) {
        final shelf = others == 0
            ? _Shelf(Desk('1.01 0:35'))
            : await _Shelf.sequence(
                '1.01 0:35',
                clock(['преди лягане']),
                isLate: true,
              );
        if (others == 0) {
          await shelf.desk.apply(shelf.desk.hoursOf(_lateHours));
          final [own] = await shelf.desk.create([
            draft(clock(['преди лягане'])),
          ]);
          shelf.names[own] = 'А';
        }
        await shelf.ringing('5.01 12:00');
        shelf.desk.moveTo('5.01 12:00');
        await shelf.apply(
          shelf.arranging([
            ('Н', draft(clock(['преди лягане']))),
            ('А', draft(afterPrevious(10))),
            if (others > 0) ('Б', draft(afterPrevious(10))),
          ]),
          fresh: ['Н'],
        );
        expect(await shelf.ringing('8.01 0:00'), [
          'А 6.01 0:30, доза 1',
          if (others > 0) 'Б 6.01 0:40, доза 1',
          'Н 7.01 0:30, доза 1',
          'А 7.01 0:40, доза 1',
          if (others > 0) 'Б 7.01 0:50, доза 1',
        ]);
      }
    });

    test('свършилата цяла започва като нова', () async {
      final shelf = await finishedFirst([twoDays.single, twoDays.single]);
      await shelf.apply(
        shelf.arranging([
          ('А', draft(clock(['преди лягане']), end: twoDays.single)),
          ('Б', draft(afterPrevious(90), end: twoDays.single)),
        ]),
      );
      expect(await shelf.ringing('12.01 0:00'), [
        'А 6.01 0:30, доза 1',
        'Б 6.01 2:00, доза 1',
        'А 7.01 0:30, доза 1',
        'Б 7.01 2:00, доза 1',
      ]);
    });

    test('зает ден на друго лекарство: свършилата започва от следващата '
        'нощ (BR6.2)', () async {
      final shelf = await _Shelf.sequence(
        '1.01 0:35',
        clock(['9:00']),
        ends: [const DraftDays(days: 4), const DraftDays(days: 5)],
        isLate: true,
      );
      await shelf.ringing('6.01 0:10');
      shelf.desk.moveTo('6.01 0:10');
      await shelf.apply(
        shelf.arranging([
          (
            'А',
            draft(
              clock(['преди лягане']),
              end: const DraftDays(days: 4),
              chosen: _times,
            ),
          ),
          ('Б', draft(afterPrevious(10), end: const DraftDays(days: 5))),
        ], from: const FromToday()),
      );
      expect((await shelf.ringing('8.01 0:00')).first, 'А 7.01 0:30, доза 1');
    });
  });

  group('зает ден по зоната на плана (BR6.4)', () {
    test('размяна „от утре“ и с дата, след ранно отбелязване', () async {
      for (final zone in [sofia, tokyo, 'America/New_York']) {
        for (final early in ['Б', 'В']) {
          for (final from in <StartFrom>[
            _tomorrow,
            FromDate(date: day('3.02')),
          ]) {
            final shelf = await _Shelf.sequence(
              '1.02 0:10',
              clock(['20:30']),
              others: 2,
              wait: 15,
            );
            await shelf.ringing('2.02 5:00');
            shelf.desk.moveTo('2.02 5:00');
            final lead = (await shelf.desk.rules)
                .intakes(shelf.desk.now, at('3.02 0:00'), plans: {shelf['А']})
                .intakes
                .single;
            final step = (lead.followRule! as SequenceFollow).steps.singleWhere(
              (one) => one.plan == shelf[early],
            );
            shelf.desk
              ..history = [
                ...shelf.desk.history,
                LastIntake(
                  plan: step.plan,
                  key: step.key,
                  version: step.version,
                  plannedAt: at('2.02 21:00'),
                  state: Taken(takenAt: shelf.desk.now),
                  recordedAt: shelf.desk.now,
                ),
              ]
              ..phone = zone
              ..now = at('2.02 16:00');
            final outcome = await shelf.apply(
              shelf.arranging([
                ('Б', draft(clock(['20:30']))),
                ('А', draft(afterPrevious(15))),
                ('В', draft(afterPrevious(15))),
              ], from: from),
            );
            shelf.desk.phone = sofia;
            final reason = '$zone, $early, $from';
            final isMoved = zone == tokyo;
            expect(outcome.movedToNextDay, isMoved, reason: reason);
            expect(await shelf.ringing('4.02 0:00'), [
              'А 2.02 20:30, доза 1',
              early == 'Б' ? 'В 2.02 20:45, доза 1' : 'Б 2.02 20:45, доза 1',
              'Б 3.02 20:30, доза 1',
              'А 3.02 20:45, доза 1',
              'В 3.02 21:00, доза 1',
            ], reason: reason);
          }
        }
      }
    });
  });

  test('курс, който още върви, не е „приключил“ и когато свършва преди '
      'новото (BR6.3, BR7.5)', () async {
    for (final end in <DraftEnd>[
      const DraftDays(days: 5),
      DraftDate(lastDate: day('5.01')),
      const DraftCount(count: 5),
    ]) {
      for (final others in [0, 1]) {
        final shelf = _Shelf(Desk('1.01 0:35'));
        await shelf.desk.apply(shelf.desk.hoursOf(_lateHours));
        final plans = await shelf.desk.create([
          draft(clock(['15:30']), end: end),
          if (others > 0) draft(afterPrevious(10), end: end),
        ]);
        for (final (index, plan) in plans.indexed) {
          shelf.names[plan] = 'АБ'[index];
        }
        await shelf.ringing('5.01 12:00');
        shelf.desk.moveTo('5.01 12:00');
        final change = shelf.desk.editing(
          shelf['А'],
          draft(clock(['преди лягане']), end: end, chosen: _times),
          from: _tomorrow,
        );
        final expected = [
          'А 5.01 15:30, доза 1',
          if (others > 0) 'Б 5.01 15:40, доза 1',
        ];
        // Последният по старата версия, а по новата няма нито един.
        expect(await shelf.desk.preview(change), [expected.last.substring(2)]);
        await shelf.apply(change);
        expect(await shelf.desk.rings('5.01 12:00', '9.01 0:00'), [
          '5.01 15:30, доза 1',
        ]);
        // „Пауза“ и „Продължи“ записват предстоящото пак.
        shelf.desk.moveTo('5.01 13:00');
        await shelf.apply(shelf.desk.pausing(shelf['А']));
        shelf.desk.moveTo('5.01 14:00');
        await shelf.apply(shelf.desk.resuming(shelf['А']));
        expect(await shelf.ringing('9.01 0:00'), expected);
      }
    }
  });

  test('спряно повторение не крие следващия прием (W2)', () async {
    final shelf = await _Shelf.sequence(
      '5.01 7:00',
      clock(['9:00']),
      others: 2,
    );
    final desk = shelf.desk..moveTo('5.01 7:30');
    // В е взето преди реда си и човекът е скрит, преди да дойде часът.
    final key = DatedKey(
      plan: shelf['В'],
      date: day('5.01'),
      slot: _slotOf(await desk.newest(shelf['В'])),
    );
    desk.history = [
      LastIntake(
        plan: shelf['В'],
        key: key,
        version: (await desk.newest(shelf['В'])).id,
        plannedAt: at('5.01 9:20'),
        state: Taken(takenAt: desk.now),
        recordedAt: desk.now,
      ),
    ];
    desk.moveTo('5.01 8:00');
    await desk.apply(HidePerson(person: person, phoneZone: desk.phoneZone));
    desk.moveTo('5.01 8:30');
    await desk.apply(ShowPerson(person: person, phoneZone: desk.phoneZone));
    for (final name in ['А', 'Б']) {
      final rules = await desk.rules;
      final plans = {shelf[name]};
      final found = rules
          .intakes(desk.now, at('7.01 0:00'), plans: plans)
          .intakes
          .firstOrNull;
      expect(rules.next(shelf[name], desk.now).intakes.firstOrNull, found);
    }
    expect((await desk.rules).next(shelf['А'], desk.now).intakes, hasLength(1));
  });

  test('прекъснато повторение не крие следващия прием (BR5.4, W2)', () async {
    final shelf = await _Shelf.sequence(
      '5.01 7:00',
      clock(['9:00']),
      ends: [DraftDate(lastDate: day('6.01'))],
    );
    // Телефонът е бил изключен: А е „няма отговор“ и Б вече няма да звъни.
    shelf.desk.moveTo('7.01 7:00');
    final version = await shelf.desk.newest(shelf['А']);
    final slot = switch (version.timetable!.phases.single) {
      IntakePhase(rule: ClockRule(slots: [final one])) => one.id,
      _ => fail('Лекарството не е с един час.'),
    };
    shelf.desk.history = [
      for (final date in ['5.01', '6.01'])
        LastIntake(
          plan: shelf['А'],
          key: DatedKey(plan: shelf['А'], date: day(date), slot: slot),
          version: version.id,
          plannedAt: at('$date 9:00'),
          state: const NoAnswer(late: true),
          recordedAt: shelf.desk.now,
        ),
    ];
    final rules = await shelf.desk.rules;
    final next = rules.next(shelf['Б'], at('6.01 1:00')).intakes;
    expect(rows(next), ['7.01 9:00, доза 1']);
  });

  test(
    'същият час под друго име на зоната не е нов местен час (BR6.6)',
    () async {
      // Часът става „преди лягане“ след полунощ, а нощта е към взетия ден.
      for (final phone in [sofia, 'Europe/Athens']) {
        final shelf = await _Shelf.sequence('5.01 7:00', clock(['17:15']));
        await shelf.desk.apply(shelf.desk.hoursOf(_lateHours));
        await shelf.ringing('6.01 0:00');
        shelf.desk
          ..phone = phone
          ..moveTo('5.01 22:00');
        await shelf.apply(
          shelf.desk.editing(
            shelf['А'],
            draft(clock(['преди лягане']), chosen: _times),
            from: _tomorrow,
          ),
        );
        expect(await shelf.ringing('8.01 0:00'), [
          'А 7.01 0:30, доза 1',
          'Б 7.01 0:40, доза 1',
        ], reason: phone);
      }
    },
  );

  test('старо повторение, което не се довършва, е същото и само с приемите по '
      'К6', () async {
    final shelf = await _Shelf.sequence(
      '1.01 7:00',
      clock(['9:00']),
      others: 2,
      ends: [
        const DraftNoEnd(),
        DraftDate(lastDate: day('3.01')),
      ],
    );
    await shelf.ringing('15.01 12:00');
    shelf.desk.moveTo('15.01 12:00');
    // От свършилото е само последният му ден, от другите са 5 дни.
    shelf.desk.history.removeWhere((one) {
      final date = (one.key! as DatedKey).date;
      return one.plan == shelf['Б']
          ? date != day('3.01')
          : day('10.01').isAfter(date);
    });
    final outcome = await shelf.apply(
      shelf.desk.editing(
        shelf['А'],
        draft(clock(['10:00']), chosen: _times),
        from: _tomorrow,
      ),
    );
    expect(outcome.sequenceFinishesOld, isFalse);
  });

  group('засегнати са само плановете с местени приеми (К6)', () {
    Future<Set<String>> affected(
      List<DraftEnd> ends,
      List<(String, PlanDraft)> drafts,
    ) async {
      final shelf = await _Shelf.sequence(
        '1.01 7:00',
        clock(['9:00']),
        others: 2,
        ends: ends,
      );
      shelf.desk.moveTo('5.01 12:00');
      final outcome = await shelf.apply(shelf.arranging(drafts));
      return {for (final one in outcome.affectedPlans) ?shelf.names[one]};
    }

    const none = DraftNoEnd();
    const endChosen = {Chosen.end};

    test('друг край на едно лекарство мести следващите след него', () async {
      final early = DraftDate(lastDate: day('8.01'));
      for (final (before, after, expected) in <(DraftEnd, DraftEnd, String)>[
        (early, none, 'В'),
        (none, early, 'В'),
        (const DraftCount(count: 8), none, 'В'),
        (none, none, ''),
      ]) {
        expect(
          await affected(
            [none, before],
            [
              ('А', draft(clock(['9:00']))),
              ('Б', draft(afterPrevious(10), end: after, chosen: endChosen)),
              ('В', draft(afterPrevious(10))),
            ],
          ),
          expected.split('').toSet(),
          reason: '$before, $after',
        );
      }
    });

    test('край след свършването на другото не мести нищо', () async {
      final last = DraftDate(lastDate: day('10.01'));
      expect(
        await affected(
          [none, DraftDate(lastDate: day('20.01')), last],
          [
            ('А', draft(clock(['9:00']))),
            ('Б', draft(afterPrevious(10), chosen: endChosen)),
            ('В', draft(afterPrevious(10), end: last)),
          ],
        ),
        isEmpty,
      );
    });

    test('свършило лекарство няма приеми, които да се местят', () async {
      final past = DraftDate(lastDate: day('3.01'));
      expect(
        await affected(
          [none, past],
          [
            ('А', draft(clock(['10:00']), chosen: _times)),
            ('Б', draft(afterPrevious(10), end: past)),
            ('В', draft(afterPrevious(10))),
          ],
        ),
        {'А', 'В'},
      );
    });

    test(
      'днешният прием, който остава по стария график, не е местен',
      () async {
        final desk = Desk('1.01 7:00');
        final last = DraftDate(lastDate: day('5.01'));
        final [a] = await desk.create([
          draft(clock(['9:00']), end: last),
        ]);
        desk.moveTo('5.01 8:30');
        final change = desk.editing(
          a,
          draft(clock(['8:00']), end: last, chosen: _times),
          from: const FromToday(),
        );
        final outcome = await desk.apply(change);
        expect(await desk.rings('5.01 8:30', '9.01 0:00'), [
          '5.01 9:00, доза 1',
        ]);
        expect(outcome.affectedPlans, isEmpty);
      },
    );

    test('последният ден: часът е минал, а смяната му е за по-късно', () async {
      final shelf = await _Shelf.sequence(
        '1.01 7:00',
        clock(['9:00']),
        ends: [
          DraftDate(lastDate: day('5.01')),
          DraftDate(lastDate: day('5.01')),
        ],
      );
      await shelf.ringing('5.01 10:00');
      shelf.desk.moveTo('5.01 10:00');
      final outcome = await shelf.apply(
        shelf.desk.editing(
          shelf['А'],
          draft(
            clock(['20:00']),
            end: DraftDate(lastDate: day('5.01')),
            chosen: _times,
          ),
          from: const FromToday(),
        ),
      );
      expect(await shelf.ringing('9.01 0:00'), isEmpty);
      expect(outcome.affectedPlans, isEmpty);
    });

    test(
      'последният ден: днес още е по-старият час, а новите дни го махат',
      () async {
        final shelf = await _Shelf.sequence(
          '1.01 7:00',
          clock(['20:00']),
          ends: [
            const DraftNoEnd(),
            DraftDate(lastDate: day('5.01')),
          ],
        );
        await shelf.ringing('5.01 7:00');
        shelf.desk.moveTo('5.01 7:00');
        await shelf.apply(
          shelf.desk.editing(
            shelf['А'],
            draft(clock(['6:00']), chosen: _times),
            from: const FromToday(),
          ),
        );
        shelf.desk.moveTo('5.01 10:00');
        final before = await shelf.desk.rings(
          '5.01 10:00',
          '6.01 0:00',
          plan: shelf['А'],
        );
        expect(before, ['5.01 20:00, доза 1']);
        final outcome = await shelf.apply(
          shelf.desk.editing(
            shelf['А'],
            draft(clock(['6:00'], days: onDays({Weekday.friday}))),
            from: const FromToday(),
          ),
        );
        expect(await shelf.ringing('6.01 0:00'), isEmpty);
        expect(outcome.affectedPlans, [shelf['А'], shelf['Б']]);
      },
    );

    test('последният ден: старият час остава, а изчакването е ново', () async {
      final last = DraftDate(lastDate: day('5.01'));
      final shelf = await _Shelf.sequence(
        '1.01 7:00',
        clock(['9:00']),
        wait: 60,
        ends: [const DraftNoEnd(), last],
      );
      await shelf.ringing('5.01 8:30');
      shelf.desk.moveTo('5.01 8:30');
      final outcome = await shelf.apply(
        shelf.arranging([
          ('А', draft(clock(['8:00']), chosen: _times)),
          ('Б', draft(afterPrevious(15), end: last)),
        ], from: const FromToday()),
      );
      expect(await shelf.ringing('6.01 0:00'), [
        'А 5.01 9:00, доза 1',
        'Б 5.01 9:15, доза 1',
      ]);
      expect(outcome.affectedPlans, contains(shelf['Б']));
    });

    test('последният ден: взет прием няма какво да премести', () async {
      for (final others in [0, 1]) {
        final last = DraftDate(lastDate: day('5.01'));
        final shelf = await _Shelf.sequence(
          '1.01 7:00',
          clock(['8:00']),
          others: others,
          ends: [last, last],
        );
        await shelf.ringing('5.01 10:00');
        shelf.desk.moveTo('5.01 10:00');
        final outcome = await shelf.apply(
          shelf.desk.editing(
            shelf['А'],
            draft(clock(['19:15']), end: last, chosen: _times),
            from: const FromToday(),
          ),
        );
        expect(await shelf.ringing('9.01 0:00'), isEmpty);
        expect(outcome.affectedPlans, isEmpty, reason: '$others');
      }
    });

    test('същото време, разделено другояче, не мести последното', () async {
      expect(
        await affected(const [], [
          ('А', draft(clock(['9:00']))),
          ('Б', draft(afterPrevious(5))),
          ('В', draft(afterPrevious(15))),
        ]),
        {'Б'},
      );
    });

    test('същият момент по друг местен час не е местене', () async {
      final april = DraftDate(lastDate: day('1.04'));
      for (final (now, phone, time, end, isMoved)
          in <(String, String, String, DraftEnd, bool)>[
            // От 28.03 в София е лятно време: 7:15 вече е 13:15 в Токио.
            ('27.03 12:00', tokyo, '13:15', april, false),
            ('27.03 12:00', tokyo, '14:15', april, true),
            // През октомври София пак се отдалечава, а курсът още върви.
            ('27.03 12:00', tokyo, '13:15', none, true),
            ('5.01 12:00', tokyo, '14:15', april, true),
            ('5.01 12:00', athens, '7:15', none, false),
          ]) {
        final desk = Desk('1.01 7:00');
        final [plan] = await desk.create([
          draft(clock(['7:15']), end: end),
        ]);
        desk
          ..moveTo(now)
          ..phone = phone;
        final outcome = await desk.apply(
          desk.editing(
            plan,
            draft(clock([time]), end: end, chosen: _times),
            from: _tomorrow,
          ),
        );
        expect(
          outcome.affectedPlans,
          isMoved ? [plan] : isEmpty,
          reason: '$now, $phone, $time, $end',
        );
      }
    });

    test('първото става второ, но идва в същия час', () async {
      final march = DraftDate(lastDate: day('27.03'));
      final april = DraftDate(lastDate: day('1.04'));
      for (final (time, first, end, expected)
          in <(String, String, DraftEnd, String)>[
            ('8:45', '4:45', none, 'Б'),
            // На 28.03 от 1:00 до 6:00 минават 4 часа, затова А не идва в 5:00.
            ('5:00', '1:00', none, 'АБ'),
            ('5:00', '1:00', april, 'АБ'),
            ('5:00', '1:00', march, 'Б'),
          ]) {
        final shelf = await _Shelf.sequence(
          '1.01 7:00',
          clock([time]),
          ends: [end],
        );
        shelf.desk.moveTo('5.01 12:00');
        final outcome = await shelf.apply(
          shelf.arranging([
            ('Б', draft(clock([first]), chosen: _times)),
            ('А', draft(afterPrevious(240), end: end)),
          ]),
        );
        expect(
          {for (final one in outcome.affectedPlans) shelf.names[one]},
          expected.split('').toSet(),
          reason: '$time, $first, $end',
        );
      }
    });
  });
}
