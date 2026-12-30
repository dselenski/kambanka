// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/schedule_rules.dart';

import '../acceptance/schedule/support/zones.dart';
import 'rules_data.dart';

const _names = {plan1: 'А', plan2: 'Б', plan3: 'В'};

/// А в [first], Б и В през 10 минути, в поредица [id].
List<PlanVersion> _three({
  String first = '9:00',
  int number = 1,
  String from = '1.01 0:00',
  int waitB = 10,
  int dose = 1,
  List<PhaseEnd> ends = const [NoEnd(), NoEnd(), NoEnd()],
  PlanStatus status = PlanStatus.active,
  Days days = const EveryDay(),
}) => [
  for (final (index, rule) in [
    atTimes([first], days: days, dose: dose),
    after(waitB, dose: dose),
    after(10, dose: dose),
  ].indexed)
    version(
      single(rule, end: ends[index]),
      plan: _names.keys.elementAt(index),
      number: number,
      from: from,
      status: status,
      sequence: ('поредица-1', index + 1),
    ),
];

DatedKey _key(PlanId plan, String date) => dated(date, plan: plan);

List<String> _rows(IntakeForecast forecast) => [
  for (final one in forecast.intakes)
    '${_names[one.key.plan]} ${local(one.plannedAt)}',
];

List<String> _expired(IntakeForecast forecast) => [
  for (final one in forecast.expired)
    '${_names[one.key.plan]} ${local(one.plannedAt)}',
];

IntakeForecast _on(
  String date,
  List<LastIntake> last, {
  List<PlanVersion>? versions,
  List<PersonStop> stops = const [],
}) => rulesOf(
  versions ?? _three(),
  last: last,
  stops: stops,
).intakes(at('$date 0:00'), at('${later(date, 1)} 0:00'));

void main() {
  test('първото носи стъпка за всяко следващо и новото начало', () {
    final first = _on('5.01', []).intakes.single;
    expect(first.key, _key(plan1, '5.01'));
    expect(first.nextIntakeAt, at('6.01 9:00'));
    expect(
      first.followRule,
      SequenceFollow(
        startsAfter: first.key,
        endsBefore: at('6.01 9:00'),
        steps: [
          for (final (plan, next) in [(plan2, '9:10'), (plan3, '9:20')])
            FollowStep(
              key: _key(plan, '5.01'),
              slot: const SlotId('място-1'),
              plan: plan,
              version: versionId(1, plan),
              dose: atTimes(['9:00']).slots.single.dose is SameDose
                  ? doseSlot().dose
                  : null,
              afterTakenMinutes: 10,
              afterMissedMinutes: 10,
              nextIntakeAt: at('6.01 $next'),
            ),
        ],
      ),
    );
  });

  test('следващото е след най-късния отговор преди него', () {
    final a = entry(_key(plan1, '5.01'), '5.01 9:00', taken('5.01 9:02'));
    expect(_rows(_on('5.01', [a])), ['Б 5.01 9:12']);
    final early = entry(_key(plan2, '5.01'), '5.01 9:12', taken('5.01 8:40'));
    final found = _on('5.01', [a, early]).intakes.single;
    expect(
      (found.key, found.plannedAt),
      (_key(plan3, '5.01'), at('5.01 9:12')),
    );
    expect(found.startedBy, a.key);
    expect(found.followRule, isNull);
    expect(found.setTime, isNull);
    expect(found.planDate, day('5.01'));

    final skipped = entry(
      _key(plan1, '5.01'),
      '5.01 9:00',
      const Skipped(),
      recorded: '5.01 9:30',
    );
    expect(_rows(_on('5.01', [skipped])), ['Б 5.01 9:40']);
  });

  test('докато предишен прием чака, следващите не звънят', () {
    final waiting = entry(_key(plan1, '5.01'), '5.01 9:00', const Waiting());
    final b = entry(_key(plan2, '5.01'), '5.01 9:12', const Waiting());
    final found = _on('5.01', [waiting, b]);
    expect(_rows(found), ['А 5.01 9:00']);
    expect(
      (found.intakes.single.followRule! as SequenceFollow).steps,
      hasLength(2),
    );
  });

  test('новото начало приключва старото повторение', () {
    // Отговорът е записан чак след началото на следващия ден.
    final late = entry(
      _key(plan1, '5.01'),
      '5.01 9:00',
      taken('5.01 9:05'),
      recorded: '6.01 9:00',
    );
    final found = _on('6.01', [late]);
    expect(_rows(found), ['А 6.01 9:00']);
    expect(_expired(found), ['Б 6.01 9:00', 'В 6.01 9:00']);
    // Преди да е дошло новото начало, още няма какво да се записва.
    expect(_expired(_on('5.01', [late])), isEmpty);
  });

  test('„няма отговор“ на по-късна дата приключва веднага', () {
    final off = entry(
      _key(plan1, '5.01'),
      '5.01 9:00',
      const NoAnswer(late: true),
      recorded: '6.01 8:00',
    );
    expect(_expired(_on('6.01', [off])), ['Б 6.01 8:00', 'В 6.01 8:00']);
  });

  test('пауза и скриване спират започнатото, без „няма отговор“', () {
    final a = entry(_key(plan1, '5.01'), '5.01 9:00', taken('5.01 9:02'));
    final paused = [
      ..._three(),
      ..._three(number: 2, from: '5.01 9:05', status: PlanStatus.paused),
      ..._three(number: 3, from: '5.01 9:08'),
    ];
    for (final found in [
      _on('5.01', [a], versions: paused),
      _on('5.01', [a], stops: [hidden('5.01 9:05', '5.01 9:08')]),
    ]) {
      expect(found.intakes, isEmpty);
      expect(found.expired, isEmpty);
      expect(found.notComputed, isEmpty);
    }
    expect(_rows(_on('6.01', [a], versions: paused)), ['А 6.01 9:00']);
    // Чакащият остава, но отговорът му не пуска нищо.
    final waiting = entry(a.key!, '5.01 9:00', const Waiting());
    final left = _on('5.01', [waiting], versions: paused).intakes.single;
    expect(left.followRule, isNull);
  });

  test('започнатото повторение е по старата версия, а другото по новата', () {
    final versions = [
      ..._three(),
      ..._three(number: 2, from: '5.01 9:05', first: '11:00', waitB: 20),
    ];
    final a = entry(_key(plan1, '5.01'), '5.01 9:00', taken('5.01 9:02'));
    final today = _on('5.01', [a], versions: versions).intakes.single;
    expect(
      (today.version, today.plannedAt),
      (versionId(1, plan2), at('5.01 9:12')),
    );
    final next = _on('6.01', [a], versions: versions).intakes.single;
    expect(next.plannedAt, at('6.01 11:00'));
    expect(
      [
        for (final one in (next.followRule! as SequenceFollow).steps)
          one.afterTakenMinutes,
      ],
      [20, 10],
    );
  });

  test('преди започването първото е в стария час, а останалите с новите '
      'дози', () {
    final found = _on(
      '5.01',
      [],
      versions: [
        ..._three(),
        ..._three(number: 2, from: '5.01 8:30', first: '8:00', dose: 2),
      ],
    ).intakes.single;
    expect(found.plannedAt, at('5.01 9:00'));
    expect(
      {
        found.dose,
        for (final one in (found.followRule! as SequenceFollow).steps) one.dose,
      },
      {doseSlot(dose: 2).dose},
    );
  });

  test('свършило лекарство не спира останалите', () {
    final week = DateEnd(lastDate: day('7.01'));
    final withoutA = _on(
      '8.01',
      [],
      versions: _three(ends: [week, const NoEnd(), const NoEnd()]),
    ).intakes.single;
    expect(withoutA.key, _key(plan2, '8.01'));
    expect(withoutA.setTime, hour('9:00'));
    expect(withoutA.startedBy, isNull);
    expect((withoutA.followRule! as SequenceFollow).steps, hasLength(1));

    final counted = _on(
      '8.01',
      [],
      versions: _three(ends: [const NoEnd(), CountEnd(count: 7), week]),
    ).intakes.single;
    expect(counted.followRule, isNull);
    expect(
      _on('8.01', [], versions: _three(ends: [week, week, week])).intakes,
      isEmpty,
    );
  });

  test('поредица в определени дни: новото начало е след няколко дни', () {
    final versions = _three(
      days: OnWeekdays(weekdays: {Weekday.tuesday, Weekday.friday}),
    );
    final a = entry(_key(plan1, '5.01'), '5.01 9:00', taken('5.01 9:02'));
    final b = entry(_key(plan2, '5.01'), '5.01 9:12', taken('5.01 23:55'));
    // Повторението продължава и след полунощ, със същия ден на плана.
    final found = _on('6.01', [a, b], versions: versions).intakes.single;
    expect(found.key, _key(plan3, '5.01'));
    expect(found.plannedAt, at('6.01 0:05'));
    expect(found.nextIntakeAt, at('8.01 9:20'));
  });

  test('next за зависимо лекарство', () {
    final a = entry(_key(plan1, '5.01'), '5.01 9:00', taken('5.01 9:02'));
    final open = rulesOf(_three(), last: [a]);
    expect(_rows(open.next(plan2, at('5.01 9:02'))), ['Б 5.01 9:12']);
    // Повторението на 6.01 още не е започнало.
    final closed = rulesOf(
      _three(),
      last: [
        a,
        entry(_key(plan2, '5.01'), '5.01 9:12', taken('5.01 9:12')),
        entry(_key(plan3, '5.01'), '5.01 9:22', taken('5.01 9:22')),
      ],
    );
    final none = closed.next(plan2, at('5.01 9:30'));
    expect([...none.intakes, ...none.notComputed], isEmpty);
    expect(_rows(closed.next(plan1, at('5.01 9:30'))), ['А 6.01 9:00']);

    expect(open.isRepetitionOpen(plan3, at('5.01 9:05')), isTrue);
    expect(open.isRepetitionOpen(plan1, at('6.01 9:00')), isTrue);
    expect(closed.isRepetitionOpen(plan3, at('5.01 9:30')), isFalse);
  });

  test('прегледът брои приемите на всичките лекарства заедно', () {
    final now = at('5.01 8:30');
    final fresh = rulesOf(_three(from: '5.01 8:30'));
    expect(
      _rows(
        fresh.preview({
          for (final plan in _names.keys) versionId(1, plan),
        }, now),
      ),
      ['А 5.01 9:00', 'Б 5.01 9:10', 'В 5.01 9:20'],
    );

    final changed = rulesOf([
      ..._three(),
      ..._three(number: 2, from: '6.01 0:00', first: '10:00'),
    ]);
    final shown = changed.preview({
      for (final plan in _names.keys) versionId(2, plan),
    }, now);
    expect(_rows(shown), ['В 5.01 9:20', 'А 6.01 10:00', 'Б 6.01 10:10']);
    expect(shown.intakes.first.followRule, isNull);
    expect(
      [
        for (final one in changed.inSequence(
          const SequenceId('поредица-1'),
          now,
        ))
          one.plan,
      ],
      [plan1, plan2, plan3, plan1, plan2, plan3],
    );
    expect(
      changed.lastOldIntake(
        plan3,
        now: now,
        everyMinutes: 8 * 60,
        leavesAt: at('6.01 0:00'),
      ),
      at('5.01 9:20'),
    );
  });

  test('поредица в непозната зона не се смята и причината е за всеки', () {
    final rules = rulesOf([
      version(single(atTimes(['9:00'])), sequence: ('поредица-1', 1)),
      version(
        single(AfterPreviousRule(waitMinutes: 10, slot: doseSlot())),
        plan: plan2,
        sequence: ('поредица-1', 2),
      ),
    ], zones: const TestZones.without({sofia}));
    final found = rules.intakes(at('5.01 0:00'), at('6.01 0:00'));
    expect(found.intakes, isEmpty);
    expect(found.notComputed, [
      for (final plan in [plan1, plan2])
        NotComputed(plan: plan, reason: NotComputedReason.unknownZone),
    ]);
  });

  test('next прескача повторение, в което лекарството вече е отбелязано', () {
    final rules = rulesOf(
      _three(),
      last: [
        entry(
          dated('6.01'),
          '6.01 9:00',
          const Skipped(),
          recorded: '5.01 8:00',
        ),
      ],
    );
    expect(_rows(rules.next(plan1, at('5.01 9:30'))), ['А 7.01 9:00']);
  });

  test('next на второто стига до деня, в който първото вече е свършило', () {
    final second = version(
      single(after(10)),
      plan: plan2,
      sequence: ('поредица-1', 2),
    );
    ScheduleRules rules(PhaseEnd end) => rulesOf([
      version(single(atTimes(['9:00']), end: end), sequence: ('поредица-1', 1)),
      second,
    ]);
    final now = at('5.01 9:30');
    final ends = rules(DateEnd(lastDate: day('7.01'))).next(plan2, now);
    expect(_rows(ends), ['Б 8.01 9:00']);
    expect(ends.notComputed, isEmpty);
    // Без край първото е винаги преди него: часът му зависи от отговора.
    final endless = rules(const NoEnd()).next(plan2, now);
    expect(endless.intakes, isEmpty);
    expect(endless.notComputed, isEmpty);
  });

  test('пауза на лекарство, което вече е извън поредицата, спира само него '
      '(BR5.3, BR6.11)', () {
    // А в 23:50, Б след 5 минути, В след 30. От 6.01 едно излиза.
    final before = [
      for (final (index, rule) in [
        atTimes(['23:50']),
        after(5),
        after(30),
      ].indexed)
        version(
          single(rule),
          plan: _names.keys.elementAt(index),
          sequence: ('поредица-1', index + 1),
        ),
    ];
    PlanVersion alone(
      PlanId plan,
      int number,
      String from,
      PlanStatus status,
    ) => version(
      single(atTimes(['15:00'], prefix: 'нови')),
      plan: plan,
      number: number,
      from: from,
      status: status,
    );
    PlanVersion stays(PlanId plan, TimeRule rule, int position) => version(
      single(rule),
      plan: plan,
      number: 2,
      from: '6.01 0:00',
      sequence: ('поредица-1', position),
    );
    final a = entry(_key(plan1, '5.01'), '5.01 23:50', taken('5.01 23:50'));
    final b = entry(_key(plan2, '5.01'), '5.01 23:55', taken('5.01 23:55'));
    IntakeForecast night(List<PlanVersion> versions, List<LastIntake> last) =>
        rulesOf(
          versions,
          last: last,
        ).intakes(at('6.01 0:00'), at('6.01 12:00'));

    final withoutA = [
      ...before,
      alone(plan1, 2, '6.01 0:00', PlanStatus.active),
      stays(plan2, atTimes(['23:50'], prefix: 'нови'), 1),
      stays(plan3, after(30), 2),
    ];
    for (final status in [PlanStatus.paused, PlanStatus.stopped]) {
      final found = night(
        [...withoutA, alone(plan1, 3, '6.01 0:10', status)],
        [a, b],
      );
      expect(_rows(found), ['В 6.01 0:25']);
    }

    // Излязлото Б още не е звъняло: не идва, но В не го чака.
    final late = entry(a.key!, '5.01 23:50', taken('6.01 0:20'));
    final withoutB = [
      ...before,
      stays(plan1, atTimes(['23:50']), 1),
      alone(plan2, 2, '6.01 0:00', PlanStatus.active),
      stays(plan3, after(30), 2),
      alone(plan2, 3, '6.01 0:10', PlanStatus.paused),
    ];
    expect(_rows(night(withoutB, [late])), ['В 6.01 0:50']);
    final waiting = entry(a.key!, '5.01 23:50', const Waiting());
    final open = night(withoutB, [waiting]).intakes.single;
    expect(
      [for (final one in (open.followRule! as SequenceFollow).steps) one.plan],
      [plan3],
    );
  });

  test('пауза след ранен отговор, но преди часа на първото, спира '
      'повторението (BR5.3)', () {
    final a = entry(
      _key(plan1, '5.01'),
      '5.01 9:00',
      taken('5.01 8:31'),
      recorded: '5.01 8:31',
    );
    final paused = [
      ..._three(waitB: 30),
      ..._three(
        waitB: 30,
        number: 2,
        from: '5.01 8:45',
        status: PlanStatus.paused,
      ),
      ..._three(waitB: 30, number: 3, from: '5.01 8:50'),
    ];
    for (final (versions, stops) in [
      (paused, const <PersonStop>[]),
      (_three(waitB: 30), [hidden('5.01 8:45', '5.01 8:50')]),
    ]) {
      final found = _on('5.01', [a], versions: versions, stops: stops);
      expect([...found.intakes, ...found.expired], isEmpty);
      expect(_rows(_on('6.01', [a], versions: versions, stops: stops)), [
        'А 6.01 9:00',
      ]);
      // Без отговор повторението още не е започнало.
      expect(_rows(_on('5.01', [], versions: versions, stops: stops)), [
        'А 5.01 9:00',
      ]);
    }
  });

  test('приемът се брои еднакво преди и след отговора (BR4.3)', () {
    // Б е след 10 минути, вече на 6.01; краят му е 2 приема от 6.01.
    List<PlanVersion> late(int number, String from, PhaseEnd end) => _three(
      first: '23:55',
      number: number,
      from: from,
      ends: [const NoEnd(), end, const NoEnd()],
    );
    final versions = [
      ...late(1, '1.01 0:00', const NoEnd()),
      ...late(2, '6.01 0:00', CountEnd(count: 2, countFrom: at('6.01 0:00'))),
    ];
    final a = entry(_key(plan1, '5.01'), '5.01 23:55', taken('5.01 23:55'));
    final b = entry(_key(plan2, '5.01'), '6.01 0:05', taken('6.01 0:05'));
    for (final last in [
      [a],
      [a, b],
    ]) {
      final rules = rulesOf(versions, last: last);
      expect(
        [
          for (final date in ['6.01', '7.01', '8.01'])
            for (final one
                in rules
                    .intakes(at('$date 23:00'), at('${later(date, 1)} 0:00'))
                    .intakes)
              if (one.key.plan == plan1)
                (one.followRule! as SequenceFollow).steps.length,
        ],
        [2, 2, 1],
      );
    }
  });

  test('отложен след отменен отговор отпада, а после идва в новия си час '
      '(BR5.1, BR5.2)', () {
    final a = entry(_key(plan1, '5.01'), '5.01 9:00', taken('5.01 9:02'));
    LastIntake b(LastIntakeState state) =>
        entry(_key(plan2, '5.01'), '5.01 9:12', state);
    final c = entry(_key(plan3, '5.01'), '5.01 9:22', const Snoozed());
    expect(_rows(_on('5.01', [a, b(const Waiting()), c])), ['Б 5.01 9:12']);
    expect(_rows(_on('5.01', [a, b(taken('5.01 9:40')), c])), ['В 5.01 9:50']);
    expect(_rows(_on('5.01', [a, b(taken('5.01 9:12')), c])), ['В 5.01 9:22']);
  });

  test('след „няма отговор“ на по-късна дата отвореният не пуска нищо '
      '(BR5.4)', () {
    final a = entry(
      _key(plan1, '5.01'),
      '5.01 9:00',
      const NoAnswer(late: true),
      recorded: '6.01 8:00',
    );
    LastIntake b(LastIntakeState state, [String? recorded]) =>
        entry(_key(plan2, '5.01'), '5.01 9:12', state, recorded: recorded);
    final open = rulesOf(
      _three(),
      last: [a, b(const Snoozed())],
    ).intakes(at('6.01 8:00'), at('6.01 9:00'));
    expect(_rows(open), ['Б 5.01 9:12']);
    expect(open.intakes.single.followRule, isNull);
    expect(_expired(open), ['В 6.01 8:00']);
    // Същото и след отговора му.
    final after = rulesOf(
      _three(),
      last: [a, b(taken('6.01 8:50'), '6.01 8:50')],
    ).intakes(at('6.01 8:00'), at('6.01 9:00'));
    expect(
      [_rows(after), _expired(after)],
      [
        isEmpty,
        ['В 6.01 8:00'],
      ],
    );
    // Отворен преди закъснелия пуска само онези преди него.
    final first = rulesOf(
      _three(),
      last: [
        entry(a.key!, '5.01 9:00', const Waiting()),
        b(const NoAnswer(late: true), '6.01 8:00'),
      ],
    ).intakes(at('6.01 8:00'), at('6.01 9:00'));
    expect(_rows(first), ['А 5.01 9:00']);
    expect(first.intakes.single.followRule, isNull);
    expect(_expired(first), ['В 6.01 8:00']);
  });
}
