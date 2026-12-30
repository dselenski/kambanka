// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import '../acceptance/schedule/support/drafts.dart' show fourHours, hoursSet;
import '../acceptance/schedule/support/zones.dart';
import 'rules_data.dart';

IntakePhase _phase(int dose, PhaseEnd end) => IntakePhase(
  end: end,
  rule: atTimes(['9:00'], dose: dose, prefix: 'фаза $dose'),
);

/// Часовете за частите от деня с това „преди лягане“.
DayPartHours _bedtime(String time) => hoursFrom(
  '1.12.2026 0:00',
  hoursSet(fourHours('8:00', '13:00', '20:00', time)),
);

void main() {
  test('последният ден е включително', () {
    for (final end in [
      DaysEnd(days: 3, lastDate: day('7.01')),
      DateEnd(lastDate: day('7.01')),
      DaysEnd(days: 3),
    ]) {
      final rules = rulesFor(atTimes(['9:00']), start: '5.01', end: end);
      expect(
        times(rules, '1.01 0:00', '1.02 0:00'),
        each(dates('5.01', 3), '9:00'),
      );
    }
  });

  test('фазите вървят една след друга, а почивката не звъни', () {
    final rules = rulesOf([
      version(
        Timetable(
          startDate: day('1.01'),
          phases: [
            _phase(3, DaysEnd(days: 2)),
            RestPhase(end: DateEnd(lastDate: day('4.01'))),
            _phase(1, DaysEnd(days: 2)),
          ],
        ),
      ),
    ]);
    expect(times(rules, '1.01 0:00', '1.02 0:00', doses: true), [
      '1.01 9:00 x3',
      '2.01 9:00 x3',
      '5.01 9:00 x1',
      '6.01 9:00 x1',
    ]);
  });

  test('цикълът се смята направо от датата', () {
    final rules = rulesOf([
      version(
        Timetable(
          startDate: day('1.01'),
          repeats: true,
          phases: [
            _phase(1, DaysEnd(days: 2)),
            RestPhase(end: DaysEnd(days: 3)),
          ],
        ),
      ),
    ]);
    expect(
      times(rules, '1.01 0:00', '13.01 0:00'),
      each(['1.01', '2.01', '6.01', '7.01', '11.01', '12.01'], '9:00'),
    );
    // 1826 дни след началото: 365 цикъла и ден.
    expect(
      times(rules, '1.01.2032 0:00', '6.01.2032 0:00'),
      each(['1.01.2032', '5.01.2032'], '9:00'),
    );
  });

  test('краят по брой брои и пропуснатите, и онези в паузата', () {
    final rule = atTimes(['9:00', '21:00']);
    final rules = rulesOf([
      version(single(rule, end: CountEnd(count: 7))),
      version(
        single(rule, end: CountEnd(count: 7)),
        number: 2,
        from: '2.01 10:00',
        status: PlanStatus.paused,
      ),
      version(
        single(rule, end: CountEnd(count: 7)),
        number: 3,
        from: '3.01 10:00',
      ),
    ]);
    // 1 и 2.01 дават три, в паузата са два.
    expect(times(rules, '1.01 0:00', '1.02 0:00'), [
      '1.01 9:00',
      '1.01 21:00',
      '2.01 9:00',
      '3.01 21:00',
      '4.01 9:00',
    ]);
  });

  test('отговор, чийто ден е махнат, се брои веднъж', () {
    final last = entry(dated('5.01'), '5.01 9:00', taken('5.01 8:30'));
    final rules = rulesOf(
      [
        version(
          single(atTimes(['9:00']), start: '4.01', end: CountEnd(count: 4)),
        ),
        version(
          single(
            atTimes(['9:00'], days: OnWeekdays(weekdays: {Weekday.friday})),
            start: '4.01',
            end: CountEnd(count: 4),
          ),
          number: 2,
          from: '5.01 8:40',
        ),
      ],
      last: [last, last],
    );
    expect(times(rules, '5.01 0:00', '1.03 0:00'), ['8.01 9:00', '15.01 9:00']);
  });

  test('броенето от записан момент', () {
    final rules = rulesFor(
      atTimes(['9:00']),
      end: CountEnd(count: 3, countFrom: at('5.01 10:00')),
    );
    expect(
      times(rules, '1.01 0:00', '1.02 0:00'),
      each(dates('1.01', 8), '9:00'),
    );
  });

  test('след фаза с край по брой следващата е от другия ден', () {
    final rules = rulesOf([
      version(
        Timetable(
          startDate: day('1.01'),
          phases: [
            IntakePhase(
              end: CountEnd(count: 3),
              rule: atTimes(['9:00', '21:00'], dose: 2),
            ),
            _phase(1, DaysEnd(days: 2)),
          ],
        ),
      ),
    ]);
    expect(times(rules, '1.01 0:00', '1.02 0:00', doses: true), [
      '1.01 9:00 x2',
      '1.01 21:00 x2',
      '2.01 9:00 x2',
      '3.01 9:00 x1',
      '4.01 9:00 x1',
    ]);
  });

  test('краят на опаковката не спира приемите, но се назовава', () {
    final rules = rulesFor(atTimes(['9:00']), end: const PackageEmptyEnd());
    final found = rules.intakes(at('5.01 0:00'), at('7.01 0:00'));
    expect(shown(found), ['5.01 9:00', '6.01 9:00']);
    expect(found.notComputed, const [
      NotComputed(plan: plan1, reason: NotComputedReason.packageEmpty),
    ]);
  });

  test('следващият прием е през почивката, а след края е празен', () {
    final rules = rulesFor(
      atTimes(['9:00'], days: OnWeekdays(weekdays: {Weekday.monday})),
      end: DateEnd(lastDate: day('12.01')),
    );
    final found = rules.intakes(at('1.01 0:00'), at('1.02 0:00')).intakes;
    expect(
      [for (final one in found) (local(one.plannedAt), one.nextIntakeAt)],
      [('4.01 9:00', at('11.01 9:00')), ('11.01 9:00', null)],
    );
  });

  test('приключил е след последния ден и последния прием', () {
    final end = DateEnd(lastDate: day('5.01'));
    final byDate = version(single(atTimes(['9:00']), end: end));
    final byCount = version(
      single(atTimes(['9:00']), end: CountEnd(count: 5)),
      plan: plan2,
    );
    final endless = version(single(atTimes(['9:00'])), plan: plan3);
    final rules = rulesOf([byDate, byCount, endless]);
    for (final one in [byDate, byCount]) {
      expect(rules.isFinished(one, at('5.01 23:00')), isFalse);
      expect(rules.isFinished(one, at('6.01 0:00')), isTrue);
      expect(rules.givesIntakes(one), isTrue);
    }
    expect(rules.isFinished(endless, at('1.01.2030 0:00')), isFalse);
    expect(
      rules.givesIntakes(
        version(
          single(
            atTimes(['9:00'], days: OnWeekdays(weekdays: {Weekday.friday})),
            start: '4.01',
            end: DateEnd(lastDate: day('7.01')),
          ),
          number: 2,
          from: '4.01 0:00',
        ),
      ),
      isFalse,
    );
    expect(rules.momentsOn(byDate, day('5.01')), [at('5.01 9:00')]);
    expect(rules.momentsOn(byDate, day('6.01')), isEmpty);
  });

  test('нова доза „от утре“ не започва отначало курс, който свършва днес '
      '(BR4.3, BR6.2)', () {
    PlanVersion twice(int number, {required String from, int dose = 1}) =>
        version(
          single(
            atTimes(['9:00', '21:00'], dose: dose),
            start: '5.01',
            end: CountEnd(count: 2),
          ),
          number: number,
          from: from,
          recorded: number == 1 ? '5.01 0:00' : '5.01 10:00',
        );
    final rules = rulesOf([
      twice(1, from: '5.01 0:00'),
      twice(2, from: '6.01 0:00', dose: 2),
    ]);
    expect(
      [
        for (final one
            in rules.intakes(at('5.01 0:00'), at('9.01 0:00')).intakes)
          local(one.plannedAt),
      ],
      ['5.01 9:00', '5.01 21:00'],
    );
  });

  test('край по брой с „преди лягане“ след полунощ: последен е най-късният '
      'ден (BR2.3, BR4.3)', () {
    List<String> given(
      String bedtime,
      String exact, {
      required String from,
      required String start,
      required int count,
      bool hasNext = false,
    }) => times(
      rulesOf(
        [
          version(
            Timetable(
              startDate: day(start),
              phases: [
                IntakePhase(
                  end: CountEnd(count: count),
                  rule: atTimes([exact, 'преди лягане']),
                ),
                if (hasNext) _phase(1, DaysEnd(days: 1)),
              ],
            ),
            from: from,
          ),
        ],
        hours: [_bedtime(bedtime)],
      ),
      from,
      '1.02 0:00',
    );
    const all = [
      '6.01 0:30',
      '6.01 1:00',
      '7.01 0:30',
      '7.01 1:00',
      '8.01 0:30',
      '8.01 1:00',
    ];
    for (final hasNext in [false, true]) {
      for (final count in [3, 4, 5, 6]) {
        expect(
          given(
            '1:00',
            '0:30',
            from: '5.01 12:00',
            start: '5.01',
            count: count,
            hasNext: hasNext,
          ),
          [
            ...all.take(count),
            // Следващата фаза е от деня след най-късния преброен.
            if (hasNext) '${count < 5 ? '8.01' : '9.01'} 9:00',
          ],
        );
      }
    }
    expect(
      given('0:30', '0:15', from: '1.01 0:20', start: '31.12.2026', count: 3),
      ['1.01 0:30', '2.01 0:15', '2.01 0:30'],
    );
  });

  test('ден 1 е най-ранният ден с предстоящ прием: тази нощ „преди лягане“ '
      'не се губи (BR4.1)', () {
    PlanVersion three(String start) => version(
      single(
        atTimes(['0:15', 'преди лягане']),
        start: start,
        end: DaysEnd(days: 3),
      ),
      from: '1.01 0:10',
    );
    final hours = [_bedtime('0:30')];
    final asked = three('1.01');
    expect(rulesOf([asked], hours: hours).firstDay(asked), day('31.12.2026'));
    expect(
      times(
        rulesOf([three('31.12.2026')], hours: hours),
        '1.01 0:10',
        '1.02 0:00',
      ),
      ['1.01 0:15', '1.01 0:30', '2.01 0:15', '2.01 0:30', '3.01 0:30'],
    );
  });

  test('редуването на доза започва отначало с всеки кръг (BR4.4, BR4.6)', () {
    final rules = rulesOf([
      version(
        Timetable(
          startDate: day('1.01'),
          repeats: true,
          phases: [
            IntakePhase(
              end: DaysEnd(days: 21),
              rule: ClockRule(
                days: const EveryDay(),
                slots: [
                  slot('9:00', byDay: [1, 2]),
                ],
              ),
            ),
            RestPhase(end: DaysEnd(days: 7)),
          ],
        ),
      ),
    ]);
    expect(times(rules, '20.01 0:00', '31.01 0:00', doses: true), [
      '20.01 9:00 x2',
      '21.01 9:00 x1',
      '29.01 9:00 x1',
      '30.01 9:00 x2',
    ]);
  });

  test('затворен и отложен прием се броят в записания си час (BR4.3, '
      'BR6.3)', () {
    for (final state in [taken('5.01 8:00'), const Snoozed()]) {
      final rules = rulesOf(
        [
          version(single(atTimes(['8:00']))),
          version(
            single(
              atTimes(['12:00']),
              end: CountEnd(count: 3, countFrom: at('5.01 10:00')),
            ),
            number: 2,
            from: '5.01 10:00',
          ),
        ],
        last: [entry(dated('5.01'), '5.01 8:00', state)],
      );
      expect(times(rules, '5.01 10:00', '1.02 0:00'), [
        if (state is Snoozed) '5.01 8:00',
        ...each(dates('6.01', 3), '12:00'),
      ]);
    }
  });

  test('график, започнат като нов, не брои приемите отпреди началото си '
      '(BR6.2)', () {
    for (final (old, stopped, from, slots, last) in [
      ('8:00', '9:00', '10:00', ['6:00', '14:00', '22:00'], '6.01 14:00'),
      ('14:00', '14:30', '15:00', ['7:00', '15:00', '23:00'], '6.01 15:00'),
    ]) {
      PlanVersion eight(
        int number,
        String start,
        CountEnd end, {
        int dose = 1,
      }) => version(
        single(
          fixed(
            FixedInterval.h8,
            slots,
            from: '6.01 ${slots.first}',
            prefix: 'нови',
            dose: dose,
          ),
          start: '5.01',
          end: end,
        ),
        number: number,
        from: start,
      );
      final before = [
        version(single(atTimes([old]))),
        version(
          single(atTimes([old])),
          number: 2,
          from: '5.01 $stopped',
          status: PlanStatus.stopped,
        ),
        eight(3, '5.01 $from', CountEnd(count: 3)),
      ];
      for (final versions in [
        before,
        // Само друга доза пренася същото броене.
        [...before, eight(4, '6.01 0:00', CountEnd(count: 3), dose: 2)],
        // Записаната полунощ на стария първи ден (BR4.2) не връща старите.
        [
          ...before,
          eight(
            4,
            '6.01 0:00',
            CountEnd(count: 3, countFrom: at('5.01 0:00')),
            dose: 2,
          ),
        ],
      ]) {
        final rules = rulesOf(
          versions,
          last: [entry(dated('5.01'), '5.01 $old', taken('5.01 $old'))],
        );
        expect(times(rules, '5.01 $from', '1.02 0:00'), [
          '5.01 ${slots.last}',
          '6.01 ${slots.first}',
          last,
        ]);
      }
    }
  });

  test('редуването на доза започва отначало във всеки кръг, и когато той не '
      'се дели на броя дози', () {
    for (final (on, off, doses) in [
      (21, 8, [1, 2]),
      (21, 7, [1, 2, 3]),
    ]) {
      final rules = rulesOf([
        version(
          Timetable(
            startDate: day('1.01'),
            repeats: true,
            phases: [
              IntakePhase(
                end: DaysEnd(days: on),
                rule: ClockRule(
                  days: const EveryDay(),
                  slots: [slot('9:00', byDay: doses)],
                ),
              ),
              RestPhase(end: DaysEnd(days: off)),
            ],
          ),
        ),
      ]);
      final found = times(rules, '1.01 0:00', '1.05 0:00', doses: true);
      expect(
        [for (final one in found) int.parse(one.split(' x').last)],
        [for (var i = 0; i < found.length; i++) doses[i % on % doses.length]],
        reason: '$on и $off дни',
      );
    }
  });

  test('приключил план само с друг край пази началото на броенето '
      '(BR6.2)', () {
    final rules = rulesOf([
      version(single(atTimes(['9:00']), end: CountEnd(count: 3))),
      version(
        single(atTimes(['9:00']), end: CountEnd(count: 6)),
        number: 2,
        from: '5.01 0:00',
      ),
    ]);
    expect(
      times(rules, '5.01 0:00', '1.02 0:00'),
      each(dates('5.01', 3), '9:00'),
    );
  });
}
