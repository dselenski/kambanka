@Tags(['u2'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/world.dart';

final _start = at('5.01 0:30');

ClockSlot _slot(String id, {String time = '9:00', Dose? dose}) => ClockSlot(
  id: SlotId(id),
  at: slotTime(time),
  dose: SameDose(dose: dose ?? storedPills(1)),
);

ClockRule _clockRule({Days days = const EveryDay(), List<ClockSlot>? slots}) =>
    ClockRule(days: days, slots: slots ?? [_slot('slot-1')]);

IntakePhase _phase({TimeRule? rule, PhaseEnd end = const NoEnd()}) =>
    IntakePhase(end: end, rule: rule ?? _clockRule());

PlanVersion _version({
  String id = 'version-1',
  String plan = 'plan-1',
  List<Phase>? phases,
  SequencePlace? sequence,
}) => PlanVersion(
  id: PlanVersionId(id),
  plan: PlanId(plan),
  changeNumber: 1,
  effectiveFrom: _start,
  zone: const ZoneId(sofia),
  status: PlanStatus.active,
  sequence: sequence,
  timetable: Timetable(startDate: day('5.01'), phases: phases ?? [_phase()]),
  recordedAt: _start,
);

Plan _plan({
  String id = 'plan-1',
  PlanSubject subject = const MedicineSubject(id: MedicineId('medicine-1')),
  List<PlanVersion>? versions,
}) => Plan(
  head: PlanHead(
    id: PlanId(id),
    person: person,
    subject: subject,
    recordedAt: _start,
  ),
  versions: versions ?? [_version(plan: id)],
);

PlanSet _set(
  List<Plan> plans, {
  List<Activity> activities = const [],
  List<PersonStop> stops = const [],
}) => PlanSet(
  plans: plans,
  activities: activities,
  hours: const [],
  stops: stops,
);

/// План с едно правило или с един край.
PlanSet _ruled({TimeRule? rule, PhaseEnd end = const NoEnd()}) => _set([
  _plan(
    versions: [
      _version(
        phases: [_phase(rule: rule, end: end)],
      ),
    ],
  ),
]);

PersonStop _stop(String id, {String? resumed}) => PersonStop(
  id: PersonStopId(id),
  person: person,
  stoppedFrom: _start,
  resumedFrom: resumed == null ? null : at(resumed),
  recordedAt: _start,
);

/// Създаването на [broken] е дефект с [code]; съобщението е само код и поле.
void _expectDefect(DefectCode code, Object Function() broken) {
  expect(
    broken,
    throwsA(
      isA<ScheduleDefectError>()
          .having((one) => one.code, 'код', code)
          .having(
            (one) => one.field,
            'поле',
            matches(RegExp(r'^[A-Za-z]+(\.[A-Za-z]+)*$')),
          )
          .having(
            (one) => '$one',
            'текст',
            matches(RegExp('^ScheduleDefectError: ${code.name}, [A-Za-z.]+\$')),
          ),
    ),
  );
}

/// П79: всеки ред от „Какво е дефект“.
void main() {
  // Здравите данни се създават; иначе дефектът можеше да е от друго.
  setUpAll(() {
    _set(
      [
        _plan(),
        _plan(
          id: 'plan-2',
          subject: const ActivitySubject(id: ActivityId('activity-1')),
          versions: [_version(id: 'version-2', plan: 'plan-2')],
        ),
      ],
      activities: [
        Activity(
          id: const ActivityId('activity-1'),
          person: person,
          kind: ActivityKind.exercise,
          name: 'Упражнение 1',
          recordedAt: _start,
        ),
      ],
      stops: [
        _stop('stop-1', resumed: '6.01 0:30'),
        _stop('stop-2'),
      ],
    );
  });

  group('П79 план', () {
    test('П79.1 няма нито една версия', () {
      _expectDefect(
        DefectCode.planWithoutVersion,
        () => _set([_plan(versions: [])]),
      );
    });

    test('П79.2 сочи дейност, която я няма', () {
      _expectDefect(
        DefectCode.missingActivity,
        () => _set([
          _plan(subject: const ActivitySubject(id: ActivityId('activity-1'))),
        ]),
      );
    });

    test('П79.3 номерът на плана се повтаря', () {
      _expectDefect(
        DefectCode.repeatedId,
        () => _set([
          _plan(),
          _plan(versions: [_version(id: 'version-2')]),
        ]),
      );
    });
  });

  group('П79 версия', () {
    test('П79.4 номерът на версията се повтаря', () {
      _expectDefect(
        DefectCode.repeatedId,
        () => _set([
          _plan(versions: [_version(), _version()]),
        ]),
      );
    });

    test('П79.5 едно място е два пъти във версията', () {
      _expectDefect(
        DefectCode.repeatedSlot,
        () => _ruled(
          rule: _clockRule(
            slots: [
              _slot('slot-1'),
              _slot('slot-1', time: '15:00'),
            ],
          ),
        ),
      );
      _expectDefect(
        DefectCode.repeatedSlot,
        () => _set([
          _plan(
            versions: [
              _version(
                phases: [
                  _phase(end: DaysEnd(days: 5)),
                  _phase(),
                ],
              ),
            ],
          ),
        ]),
      );
    });
  });

  group('П79 фаза', () {
    test('П79.6 без край преди друга фаза', () {
      _expectDefect(
        DefectCode.endlessPhaseNotLast,
        () => _set([
          _plan(
            versions: [
              _version(
                phases: [
                  _phase(),
                  _phase(rule: _clockRule(slots: [_slot('slot-2')])),
                ],
              ),
            ],
          ),
        ]),
      );
    });

    test('П79.7 с прием, но без нито едно място', () {
      for (final rule in <TimeRule Function()>[
        () => _clockRule(slots: []),
        () => DatesRule(slots: []),
        () => FixedHoursRule(
          interval: FixedInterval.h8,
          firstTime: hour('9:00'),
          countFrom: at('5.01 9:00'),
          slots: [],
        ),
      ]) {
        _expectDefect(DefectCode.phaseWithoutSlots, () => _ruled(rule: rule()));
      }
    });

    test('П79.8 с дни от седмицата, но без нито един ден', () {
      for (final days in <Days Function()>[
        () => OnWeekdays(weekdays: {}),
        () => EveryNWeeks(every: 2, weekdays: {}, anchorDate: day('5.01')),
      ]) {
        _expectDefect(
          DefectCode.noWeekdays,
          () => _ruled(rule: _clockRule(days: days())),
        );
      }
    });

    test('П79.19 „според последния прием“ с две фази или с почивка', () {
      IntakePhase sinceLast(String slot, {PhaseEnd end = const NoEnd()}) =>
          _phase(
            rule: SinceLastRule(
              everyMinutes: 480,
              countFrom: at('5.01 9:00'),
              slot: DoseSlot(id: SlotId(slot), dose: storedPills(1)),
            ),
            end: end,
          );
      PlanSet stored(List<Phase> phases) => _set([
        _plan(versions: [_version(phases: phases)]),
      ]);

      for (final phases in [
        [sinceLast('slot-1', end: DaysEnd(days: 5)), sinceLast('slot-2')],
        [_phase(end: DaysEnd(days: 5)), sinceLast('slot-2')],
        [
          sinceLast('slot-1', end: DaysEnd(days: 21)),
          RestPhase(end: DaysEnd(days: 7)),
        ],
      ]) {
        _expectDefect(DefectCode.sinceLastPhases, () => stored(phases));
        expect(
          () => stored(phases),
          throwsA(
            isA<ScheduleDefectError>().having(
              (one) => one.field,
              'поле',
              'phases',
            ),
          ),
        );
      }

      // С една фаза същият график се приема.
      expect(stored([sinceLast('slot-1')]).plans, hasLength(1));
    });
  });

  group('П79 число в графика', () {
    /// И 0, и отрицателно число е дефект.
    void expectTooSmall(PlanSet Function(int value) broken) {
      for (final value in [0, -1]) {
        _expectDefect(DefectCode.numberTooSmall, () => broken(value));
      }
    }

    test('П79.9 дни под 1', () {
      expectTooSmall((value) => _ruled(end: DaysEnd(days: value)));
      expectTooSmall(
        (value) => _set([
          _plan(
            versions: [
              _version(
                phases: [
                  RestPhase(end: DaysEnd(days: value)),
                  _phase(),
                ],
              ),
            ],
          ),
        ]),
      );
    });

    test('П79.10 брой приеми под 1', () {
      expectTooSmall((value) => _ruled(end: CountEnd(count: value)));
    });

    test('П79.11 интервал под 1', () {
      const slot = DoseSlot(id: SlotId('slot-1'));
      expectTooSmall(
        (value) => _ruled(
          rule: ElapsedHoursRule(
            everyMinutes: value,
            firstTime: hour('9:00'),
            countFrom: at('5.01 9:00'),
            startOrdinal: 1,
            slot: slot,
          ),
        ),
      );
      expectTooSmall(
        (value) => _ruled(
          rule: SinceLastRule(
            everyMinutes: value,
            countFrom: at('5.01 9:00'),
            slot: slot,
          ),
        ),
      );
    });

    test('П79.12 „през N“ под 1', () {
      final anchor = day('5.01');
      for (final days in <Days Function(int)>[
        (every) => EveryNDays(every: every, anchorDate: anchor),
        (every) => EveryNWeeks(
          every: every,
          weekdays: {Weekday.tuesday},
          anchorDate: anchor,
        ),
        (every) => EveryNMonths(every: every, anchorDate: anchor),
      ]) {
        expectTooSmall((value) => _ruled(rule: _clockRule(days: days(value))));
      }
    });

    test('П79.13 изчакване под 1', () {
      const sequence = SequenceId('sequence-1');
      expectTooSmall(
        (value) => _set([
          _plan(
            versions: [
              _version(
                sequence: const SequencePlace(id: sequence, position: 1),
              ),
            ],
          ),
          _plan(
            id: 'plan-2',
            versions: [
              _version(
                id: 'version-2',
                plan: 'plan-2',
                sequence: const SequencePlace(id: sequence, position: 2),
                phases: [
                  _phase(
                    rule: AfterPreviousRule(
                      waitMinutes: value,
                      slot: const DoseSlot(id: SlotId('slot-2')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ]),
      );
    });

    test('П79.14 доза, която не е над 0', () {
      expectTooSmall(
        (value) => _ruled(
          rule: _clockRule(slots: [_slot('slot-1', dose: storedPills(value))]),
        ),
      );
    });

    test('П79.15 знаменател, който не е над 0', () {
      expectTooSmall(
        (value) => _ruled(
          rule: _clockRule(
            slots: [_slot('slot-1', dose: storedPills(1, value))],
          ),
        ),
      );
    });
  });

  group('П79 спиране на човек', () {
    test('П79.16 две без край за един човек', () {
      _expectDefect(
        DefectCode.twoOpenStops,
        () => _set([_plan()], stops: [_stop('stop-1'), _stop('stop-2')]),
      );
    });

    test('П79.17 номерът на спирането се повтаря', () {
      _expectDefect(
        DefectCode.repeatedId,
        () => _set(
          [_plan()],
          stops: [
            _stop('stop-1', resumed: '6.01 0:30'),
            _stop('stop-1', resumed: '7.01 0:30'),
          ],
        ),
      );
    });
  });

  test('П79.18 два приема с един ключ и различно състояние', () {
    const plan = PlanId('plan-1');
    LastIntake entry(LastIntakeState state) => LastIntake(
      plan: plan,
      key: DatedKey(
        plan: plan,
        date: day('5.01'),
        slot: const SlotId('slot-1'),
      ),
      version: const PlanVersionId('version-1'),
      plannedAt: at('5.01 9:00'),
      state: state,
      recordedAt: at('5.01 9:00'),
    );
    _expectDefect(
      DefectCode.twoStatesForKey,
      () => LastIntakes(
        intakes: [
          entry(Taken(takenAt: at('5.01 9:00'))),
          entry(const Skipped()),
        ],
      ),
    );
  });
}
