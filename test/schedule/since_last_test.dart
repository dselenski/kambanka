// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/since_last.dart' show aheadOrdinals;

import '../acceptance/schedule/support/zones.dart';
import 'rules_data.dart';

final _eight = version(
  single(since(8, from: '5.01 14:00')),
  from: '5.01 10:00',
);

/// На 8 часа от 5.01 12:00. Версиите с тези данни са с една основа.
PlanVersion _noon({
  int number = 1,
  String from = '5.01 1:00',
  String? recorded,
  int dose = 1,
  PhaseEnd end = const NoEnd(),
}) => version(
  single(
    since(8, from: '5.01 12:00', dose: dose),
    start: '5.01',
    end: end,
  ),
  number: number,
  from: from,
  recorded: recorded,
);

/// Двата ѝ приема на 5.01, взети в часа си.
final _noonTaken = [
  entry(numbered(1), '5.01 12:00', taken('5.01 12:00')),
  entry(numbered(2), '5.01 20:00', taken('5.01 20:00')),
];

LastIntake _first(LastIntakeState state, {String? recorded}) =>
    entry(numbered(1), '5.01 14:00', state, recorded: recorded);

LastIntake _other(String takenAt, {String? recorded}) => LastIntake(
  plan: plan1,
  state: taken(takenAt),
  recordedAt: at(recorded ?? takenAt),
);

IntakeForecast _find(
  List<LastIntake> last, {
  List<PlanVersion>? versions,
  List<PersonStop> stops = const [],
}) => rulesOf(
  versions ?? [_eight],
  last: last,
  stops: stops,
).intakes(at('5.01 0:00'), at('9.01 0:00'));

/// Единственият прием: номерът и часът му.
(DueKey, String) _only(
  List<LastIntake> last, {
  List<PlanVersion>? versions,
  List<PersonStop> stops = const [],
}) {
  final one = _find(last, versions: versions, stops: stops).intakes.single;
  return (one.key, local(one.plannedAt));
}

List<NotComputedReason> _reasons(IntakeForecast forecast) => [
  for (final one in forecast.notComputed) one.reason,
];

void main() {
  test('първият е в първия час, а следващите са от отговора', () {
    expect(_only([]), (numbered(1), '5.01 14:00'));
    expect(_only([_first(taken('5.01 15:30'))]), (numbered(2), '5.01 23:30'));
    expect(_only([_first(const NoAnswer(), recorded: '5.01 16:00')]), (
      numbered(2),
      '5.01 22:00',
    ));
    final next = _find([_first(taken('5.01 15:30'))]).intakes.single;
    expect(next.startedBy, numbered(1));
    expect(next.nextIntakeAt, at('6.01 7:30'));
    expect(
      next.followRule,
      IntervalFollow(
        startsAfter: numbered(2),
        version: versionId(1),
        everyMinutes: 480,
      ),
    );
  });

  test('пропуснат при преместен часовник се брои от countFrom', () {
    final moved = LastIntake(
      plan: plan1,
      key: numbered(1),
      version: versionId(1),
      plannedAt: at('5.01 14:00'),
      state: const Skipped(),
      recordedAt: at('5.01 14:30'),
      countFrom: at('5.01 13:00'),
    );
    expect(_only([moved]), (numbered(2), '5.01 21:00'));
  });

  test('„Друг прием“ мести следващия, но не му взема номера', () {
    expect(_only([_other('5.01 11:00')]), (numbered(1), '5.01 19:00'));
    expect(_only([_first(taken('5.01 14:00')), _other('5.01 12:00')]), (
      numbered(2),
      '5.01 22:00',
    ));
    // Отпреди началото, но записан след него: първият не е на по-малко от 8 ч.
    expect(_only([_other('5.01 9:00', recorded: '5.01 10:30')]), (
      numbered(1),
      '5.01 17:00',
    ));
    expect(_only([_other('5.01 9:00', recorded: '5.01 9:30')]), (
      numbered(1),
      '5.01 14:00',
    ));
  });

  test('докато прием чака, следващ няма, а при поправка се мести той', () {
    final waiting = entry(numbered(2), '5.01 22:00', const Waiting());
    expect(_only([_first(taken('5.01 14:00')), waiting]), (
      numbered(2),
      '5.01 22:00',
    ));
    expect(_only([_first(taken('5.01 15:30')), waiting]), (
      numbered(2),
      '5.01 23:30',
    ));
    final snoozed = entry(numbered(2), '5.01 22:00', const Snoozed());
    expect(_only([_first(taken('5.01 14:00')), snoozed]), (
      numbered(2),
      '5.01 22:00',
    ));
  });

  test('нов интервал: старата основа до началото си, после новата', () {
    final six = version(
      single(since(6, from: '6.01 4:00')),
      number: 2,
      from: '6.01 0:00',
      recorded: '5.01 21:00',
    );
    final versions = [_eight, six];
    expect(_only([], versions: versions), (numbered(1), '5.01 14:00'));
    final a = _first(taken('5.01 20:00'));
    expect(_only([a], versions: versions), (numbered(2), '6.01 4:00'));
    expect(_only([a, _other('5.01 23:30')], versions: versions), (
      numbered(2),
      '6.01 5:30',
    ));
    final waiting = _find(
      [_first(const Waiting())],
      versions: [
        _eight,
        version(
          single(since(6, from: '5.01 23:00')),
          number: 2,
          from: '5.01 20:00',
        ),
      ],
    ).intakes.single;
    expect(waiting.nextIntakeAt, at('5.01 23:00'));
    expect((waiting.followRule! as IntervalFollow).newBase, (
      baseFrom: at('5.01 20:00'),
      notBefore: at('5.01 23:00'),
    ));
  });

  test('само друга доза пази основата', () {
    final versions = [
      _eight,
      version(
        single(since(8, from: '5.01 14:00', dose: 2)),
        number: 2,
        from: '6.01 0:00',
      ),
    ];
    final before = _find([], versions: versions).intakes.single;
    expect((before.followRule! as IntervalFollow).later, (
      from: at('6.01 0:00'),
      version: versionId(2),
    ));
    final next = _find([
      _first(taken('5.01 18:00')),
    ], versions: versions).intakes.single;
    expect(next.plannedAt, at('6.01 2:00'));
    expect(next.version, versionId(2));
    expect(next.dose, doseSlot(dose: 2).dose);
    expect((next.followRule! as IntervalFollow).later, isNull);
  });

  test('след пауза се чака първи час', () {
    PlanVersion next(
      int number,
      String from,
      String? first,
      PlanStatus status,
    ) => version(
      single(since(8, from: first)),
      number: number,
      from: from,
      status: status,
    );
    final paused = next(2, '5.01 16:00', '5.01 14:00', PlanStatus.paused);
    final resumed = next(3, '6.01 10:00', null, PlanStatus.active);
    final a = _first(taken('5.01 14:00'));
    final none = _find([a], versions: [_eight, paused]);
    expect([...none.intakes, ...none.notComputed], isEmpty);
    final asks = _find([a], versions: [_eight, paused, resumed]);
    expect(asks.intakes, isEmpty);
    expect(_reasons(asks), [NotComputedReason.needsFirstTime]);
    expect(
      _only(
        [a],
        versions: [
          _eight,
          paused,
          resumed,
          next(4, '6.01 11:00', '6.01 12:00', PlanStatus.active),
        ],
      ),
      (numbered(2), '6.01 12:00'),
    );
    // Чакащият остава в часа си и при пауза.
    expect(_only([_first(const Waiting())], versions: [_eight, paused]), (
      numbered(1),
      '5.01 14:00',
    ));
  });

  test('скрит човек: прием след връщането остава, иначе се чака първи '
      'час', () {
    final a = _first(taken('5.01 14:00'));
    expect(_only([a], stops: [hidden('5.01 15:00', '5.01 21:00')]), (
      numbered(2),
      '5.01 22:00',
    ));
    final missed = _find([a], stops: [hidden('5.01 15:00', '6.01 9:00')]);
    expect(missed.intakes, isEmpty);
    expect(_reasons(missed), [NotComputedReason.needsFirstTime]);
    final still = _find([a], stops: [hidden('5.01 15:00')]);
    expect([...still.intakes, ...still.notComputed], isEmpty);
  });

  test('край по брой и по дата', () {
    PlanVersion until(PhaseEnd end) => version(
      single(
        since(8, from: '5.01 14:00'),
        start: '5.01',
        end: end,
      ),
      from: '5.01 10:00',
    );
    final a = _first(taken('5.01 14:00'));
    final two = _find([a], versions: [until(CountEnd(count: 2))]);
    expect(shown(two), ['5.01 22:00']);
    expect(two.intakes.single.nextIntakeAt, isNull);
    expect(two.intakes.single.followRule, isNull);
    final first = _find([], versions: [until(CountEnd(count: 2))]);
    expect((first.intakes.single.followRule! as IntervalFollow).remaining, 1);
    final b = entry(numbered(2), '5.01 22:00', taken('5.01 22:00'));
    expect(
      _find([a, b], versions: [until(CountEnd(count: 2))]).intakes,
      isEmpty,
    );

    final today = until(DateEnd(lastDate: day('5.01')));
    final last = _find([a], versions: [today]).intakes.single;
    expect(last.nextIntakeAt, isNull);
    expect(
      (last.followRule! as IntervalFollow).endsAt!.ms,
      at('6.01 0:00').ms - 1,
    );
    expect(_find([a, b], versions: [today]).intakes, isEmpty);
  });

  test('номерът продължава след предишния график', () {
    final versions = [
      version(single(elapsed(5, from: '5.01 0:00')), from: '5.01 0:00'),
      version(
        single(since(8, from: '5.01 14:00')),
        number: 2,
        from: '5.01 12:00',
      ),
    ];
    // 0:00, 5:00 и 10:00 са първите три номера; после има разстояние.
    final found = _find([], versions: versions);
    expect(
      [for (final one in found.intakes) one.key],
      [
        for (final n in [1, 2, 3, 4 + aheadOrdinals]) numbered(n),
      ],
    );
    expect(_only([entry(numbered(50), '5.01 13:00', taken('5.01 13:00'))]), (
      numbered(51),
      '5.01 21:00',
    ));
  });

  test('от часовник към „според последния прием“ и обратно', () {
    final found = _find(
      [],
      versions: [
        version(single(atTimes(['9:00', '21:00']))),
        version(
          single(since(8, from: '6.01 14:00')),
          number: 2,
          from: '6.01 0:00',
        ),
        version(
          single(atTimes(['10:00'], prefix: 'нови')),
          number: 3,
          from: '7.01 0:00',
        ),
      ],
    );
    expect(shown(found), [
      '5.01 9:00',
      '5.01 21:00',
      '6.01 14:00',
      '7.01 10:00',
      '8.01 10:00',
    ]);
    expect(found.intakes[1].nextIntakeAt, at('6.01 14:00'));
    expect(found.intakes[2].nextIntakeAt, at('6.01 22:00'));
  });

  test('прегледът смята, сякаш всеки прием е взет в часа си', () {
    final now = at('5.01 10:00');
    expect(shown(rulesOf([_eight]).preview({versionId(1)}, now)), [
      '5.01 14:00',
      '5.01 22:00',
      '6.01 6:00',
    ]);
    final six = version(
      single(since(6, from: '7.01 4:00')),
      number: 2,
      from: '7.01 0:00',
      recorded: '5.01 10:00',
    );
    expect(shown(rulesOf([_eight, six]).preview({versionId(2)}, now)), [
      '6.01 22:00',
      '7.01 4:00',
      '7.01 10:00',
    ]);
    // Срещу стар график на изминало време номерът прескача.
    expect(
      rulesOf(
        [_eight],
        last: [_first(taken('5.01 14:00'))],
      ).startOrdinal(plan1, countFrom: at('6.01 1:30'), now: at('5.01 15:00')),
      1 + 1000 + 10,
    );
  });

  test(
    'нова доза „от утре“ не започва отначало курс, свършил днес (BR6.2)',
    () {
      final twice = CountEnd(count: 2);
      final versions = [
        _noon(end: twice),
        _noon(
          number: 2,
          from: '6.01 0:00',
          recorded: '5.01 2:00',
          dose: 2,
          end: twice,
        ),
      ];
      expect(_find(_noonTaken, versions: versions).intakes, isEmpty);
    },
  );

  test('отложен по стария интервал остава до чакащия по новия', () {
    final fresh = version(
      single(since(6, from: '6.01 8:00')),
      number: 2,
      from: '5.01 14:30',
    );
    final found = _find(
      [
        _first(const Snoozed()),
        entry(numbered(1018), '6.01 8:00', const Waiting(), number: 2),
      ],
      versions: [_eight, fresh],
    ).intakes;
    expect(
      [for (final one in found) (one.key, local(one.plannedAt))],
      [(numbered(1), '5.01 14:00'), (numbered(1018), '6.01 8:00')],
    );
    expect(found.first.followRule, isNull);
    expect(found.last.followRule, isA<IntervalFollow>());
  });

  test('повторно записаната версия пази основата си', () {
    final paused = version(
      single(since(8, from: '5.01 14:00')),
      number: 2,
      from: '6.01 0:00',
    );
    final again = version(
      single(since(8, from: '5.01 14:00', dose: 2)),
      number: 3,
      from: '6.01 0:00',
      recorded: '5.01 20:00',
      cancels: [paused],
    );
    expect(
      _only([_first(taken('5.01 15:30'))], versions: [_eight, paused, again]),
      (numbered(2), '5.01 23:30'),
    );
  });

  test('взет преди първия ден: следващият е от него и влиза в края по брой '
      '(BR4.3, BR5.5)', () {
    PlanVersion tomorrow(PhaseEnd end) => version(
      single(
        since(8, from: '6.01 10:00'),
        start: '6.01',
        end: end,
      ),
      from: '5.01 8:00',
    );
    final first = entry(
      numbered(1),
      '6.01 10:00',
      taken('5.01 14:00'),
      recorded: '5.01 14:00',
    );
    for (final (last, key) in [
      (first, numbered(2)),
      (_other('5.01 14:00'), numbered(1)),
    ]) {
      final next = _find(
        [last],
        versions: [tomorrow(const NoEnd())],
      ).intakes.single;
      expect((next.key, local(next.plannedAt)), (key, '5.01 22:00'));
      expect(next.followRule, isA<IntervalFollow>());
    }
    final three = [tomorrow(CountEnd(count: 3))];
    final second = _find([first], versions: three).intakes.single;
    expect((second.followRule! as IntervalFollow).remaining, 1);
    final answered = [
      first,
      entry(numbered(2), '5.01 22:00', taken('5.01 22:00')),
    ];
    expect(_only(answered, versions: three), (numbered(3), '6.01 6:00'));
    expect(
      _find([
        ...answered,
        entry(numbered(3), '6.01 6:00', taken('6.01 6:00')),
      ], versions: three).intakes,
      isEmpty,
    );
  });

  test('свършила основа не крие следващата (BR5.5)', () {
    final versions = [
      _noon(end: DateEnd(lastDate: day('5.01'))),
      version(
        single(since(12, from: '8.01 8:00'), start: '8.01'),
        number: 2,
        from: '8.01 0:00',
        recorded: '6.01 9:00',
      ),
    ];
    final rules = rulesOf(versions, last: _noonTaken);
    expect(times(rules, '6.01 9:00', '20.01 0:00'), ['8.01 8:00']);
    expect(shown(rules.next(plan1, at('6.01 9:00'))), ['8.01 8:00']);
    final last = _find([_noonTaken.first], versions: versions).intakes.single;
    expect(last.nextIntakeAt, at('8.01 8:00'));
    expect((last.followRule! as IntervalFollow).newBase, (
      baseFrom: at('8.01 0:00'),
      notBefore: at('8.01 8:00'),
    ));
  });

  test('оставащите в правилото са по версията на следващия (BR4.3)', () {
    final versions = [
      _noon(end: CountEnd(count: 2)),
      _noon(
        number: 2,
        from: '6.01 0:00',
        recorded: '5.01 18:00',
        end: CountEnd(count: 5, countFrom: at('6.01 0:00')),
      ),
    ];
    final due = _find([_noonTaken.first], versions: versions).intakes.single;
    expect(due.nextIntakeAt, at('6.01 4:00'));
    expect((due.followRule! as IntervalFollow).remaining, 5);
    final next = _find(_noonTaken, versions: versions).intakes.single;
    expect(next.plannedAt, at('6.01 4:00'));
    expect((next.followRule! as IntervalFollow).remaining, 4);
  });

  test('две смени на дозата една след друга: важи последната (BR5.7)', () {
    final versions = [
      _noon(),
      _noon(number: 2, from: '5.01 20:10', dose: 2),
      _noon(number: 3, from: '5.01 20:15', dose: 3),
    ];
    IntervalFollow rule(List<PlanVersion> versions) {
      final found = _find([
        _noonTaken.first,
        entry(numbered(2), '5.01 20:00', const Waiting()),
      ], versions: versions);
      return found.intakes.single.followRule! as IntervalFollow;
    }

    expect(rule(versions).version, versionId(1));
    expect(rule(versions).later, (
      from: at('5.01 20:15'),
      version: versionId(3),
    ));
    // И още една след следващия прием: до нея е третата.
    final more = rule([
      ...versions,
      _noon(number: 4, from: '7.01 0:00', recorded: '5.01 20:16', dose: 4),
    ]);
    expect(more.version, versionId(3));
    expect(more.later, (from: at('7.01 0:00'), version: versionId(4)));
  });

  test('старото правило свършва преди началото на новата основа (BR5.5)', () {
    final versions = [
      version(single(since(8, from: '5.01 7:50')), from: '5.01 1:00'),
      version(
        single(since(6, from: '6.01 4:00')),
        number: 2,
        from: '6.01 0:00',
        recorded: '5.01 9:00',
      ),
    ];
    final a = entry(numbered(1), '5.01 7:50', taken('5.01 7:50'));
    final due = _find([a], versions: versions).intakes.single;
    expect(due.nextIntakeAt, at('5.01 23:50'));
    expect(
      (due.followRule! as IntervalFollow).endsAt!.ms,
      at('6.01 0:00').ms - 1,
    );
    final late = entry(numbered(2), '5.01 15:50', taken('5.01 16:05'));
    expect(_only([a, late], versions: versions), (numbered(3), '6.01 4:00'));
  });

  test('удължен курс след празни дни чака първи час, а не мълчи (BR1.4, '
      'BR6.2)', () {
    PlanVersion longer(String first) => version(
      single(
        since(8, from: first),
        start: '5.01',
        end: DateEnd(lastDate: day('10.01')),
      ),
      number: 2,
      from: '7.01 0:00',
      recorded: '5.01 18:00',
    );
    final old = _noon(end: DateEnd(lastDate: day('5.01')));
    final silent = [old, longer('5.01 12:00')];
    final due = _find([_noonTaken.first], versions: silent).intakes.single;
    expect(due.nextIntakeAt, isNull);
    expect(
      (due.followRule! as IntervalFollow).endsAt!.ms,
      at('6.01 0:00').ms - 1,
    );
    final rules = rulesOf(silent, last: _noonTaken);
    final before = rules.intakes(at('6.01 0:00'), at('7.01 0:00'));
    expect([...before.intakes, ...before.notComputed], isEmpty);
    final gap = rules.intakes(at('6.01 0:00'), at('8.01 0:00'));
    expect(gap.intakes, isEmpty);
    expect(_reasons(gap), [NotComputedReason.needsFirstTime]);
    // С въведен час броенето е от него.
    expect(_only(_noonTaken, versions: [old, longer('7.01 9:00')]), (
      numbered(3),
      '7.01 9:00',
    ));
  });

  test('дали версията има прием: гледа се следващият след последния взет '
      '(BR5.5, BR7.2)', () {
    // Записана е, докато курсът още тече.
    final old = _noon(end: DateEnd(lastDate: day('5.01')));
    PlanVersion until(
      String date, {
      String from = '6.01 0:00',
      String recorded = '5.01 18:00',
    }) => _noon(
      number: 2,
      from: from,
      recorded: recorded,
      end: DateEnd(lastDate: day(date)),
    );
    final longer = until('15.01');
    expect(_only(_noonTaken, versions: [old, longer]), (
      numbered(3),
      '6.01 4:00',
    ));
    final rules = rulesOf([old], last: _noonTaken);
    expect(rules.givesIntakes(longer), isTrue);
    expect(rules.givesIntakes(until('5.01')), isFalse);
    // Следващият е между двата курса: без първи час прием няма.
    expect(rules.givesIntakes(until('15.01', from: '7.01 0:00')), isFalse);
    // Записана след края му без първи час: чака го, вместо да продължи.
    final cut = until('15.01', from: '6.01 1:00', recorded: '6.01 1:00');
    final asks = _find(_noonTaken, versions: [old, cut]);
    expect(asks.intakes, isEmpty);
    expect(_reasons(asks), [NotComputedReason.needsFirstTime]);
    // Стар чакащ остава в часа си, и когато отговорът преди него се смени.
    expect(
      _only(
        [
          entry(numbered(1), '5.01 12:00', taken('5.01 23:00')),
          entry(numbered(2), '5.01 20:00', const Waiting()),
        ],
        versions: [old, cut],
      ),
      (numbered(2), '5.01 20:00'),
    );
    // С подаден час има прием, когато той е в курса.
    PlanVersion entered(String first, String last) => version(
      single(
        since(8, from: first),
        start: '6.01',
        end: DateEnd(lastDate: day(last)),
      ),
      number: 2,
      from: '6.01 1:00',
    );
    expect(rules.givesIntakes(entered('6.01 9:00', '15.01')), isTrue);
    expect(rules.givesIntakes(entered('8.01 9:00', '7.01')), isFalse);
    // Друга доза от по-късен ден, докато старата още върви.
    expect(
      rulesOf(
        [_noon()],
        last: [_noonTaken.first],
      ).givesIntakes(_noon(number: 2, from: '6.01 0:00', dose: 2)),
      isTrue,
    );
  });

  test('при равен час редът на записите не мени кой пуска следващия '
      '(BR1.3)', () {
    final records = [
      _first(taken('5.01 15:00'), recorded: '5.01 15:00'),
      entry(
        numbered(2),
        '5.01 14:30',
        taken('5.01 15:00'),
        recorded: '5.01 15:00',
      ),
      _other('5.01 15:00'),
    ];
    // Във втория случай взетите са отпреди основата, но записани след нея.
    final later = version(
      single(since(8, from: '5.01 22:00')),
      from: '5.01 16:00',
      recorded: '5.01 14:20',
    );
    for (final one in [_eight, later]) {
      for (final last in [
        records,
        [...records.reversed],
        [records[1], records[2], records[0]],
      ]) {
        final next = _find(last, versions: [one]).intakes.single;
        expect(
          (local(next.plannedAt), next.startedBy),
          ('5.01 23:00', numbered(2)),
        );
      }
    }
  });
}
