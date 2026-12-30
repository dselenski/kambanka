import 'dart:math';

import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/drafts.dart';

/// Видовете графици, които се правят на случаен принцип.
enum Kind {
  everyDay('всеки ден'),
  weekdays('определени дни'),
  everyNDays('през N дни'),
  everyNWeeks('през N седмици'),
  everyNMonths('през N месеца'),
  dayParts('части от деня'),
  alternating('редуване на доза'),
  dates('изброени дати'),
  busyDay('100 часа на ден'),
  fixedHours('през часове, които се повтарят'),
  elapsedHours('през изминало време'),
  sinceLast('според последния прием'),
  sequence('поредица'),
  cycle('цикъл прием и почивка'),
  countCycle('цикъл с фаза с край по брой'),
  phases('няколко фази'),
  event('събитие'),
  asNeeded('при нужда'),
  noTimetable('засега без график'),
  packageEmpty('до края на опаковката');

  const Kind(this.label);

  final String label;
}

/// Прави чернови от зададено начало: същото начало дава същите чернови.
///
/// Имената и числата са измислени. Граничните стойности идват от
/// `ScheduleLimits`, а не са преписани.
final class RandomDrafts {
  RandomDrafts(this.random);

  final Random random;

  /// Граничните стойности, които са използвани в последната чернова.
  final used = <String>{};

  bool chance(int percent) => random.nextInt(100) < percent;
  int between(int min, int max) => min + random.nextInt(max - min + 1);
  T pick<T>(List<T> items) => items[random.nextInt(items.length)];

  /// Обикновено число, а понякога една от двете граници на полето.
  int _number(String name, NumberRange range, int usualMax) {
    if (!chance(12)) return between(range.min, usualMax);
    final isMax = chance(60);
    used.add('граница: $name, ${isMax ? 'най-много' : 'най-малко'}');
    return isMax ? range.max : range.min;
  }

  /// Графикът [kind] за някой, чийто телефон показва дата [today]. При поредица
  /// черновите са няколко.
  List<PlanDraft> of(Kind kind, LocalDate today) {
    used.clear();
    final usual = [draft(_clock(const DraftEveryDay()), end: _end(today))];
    return switch (kind) {
      Kind.everyDay => usual,
      Kind.weekdays => [draft(_clock(onDays(_weekdays())), end: _end(today))],
      Kind.everyNDays => [
        draft(
          _clock(
            DraftEveryNDays(
              every: _number('през дни', ScheduleLimits.everyDays, 9),
              anchorDate: _anchor(today),
            ),
          ),
          end: _end(today),
        ),
      ],
      Kind.everyNWeeks => [
        draft(
          _clock(
            DraftEveryNWeeks(
              every: _number('през седмици', ScheduleLimits.everyWeeks, 4),
              weekdays: _weekdays(),
              anchorDate: _anchor(today),
            ),
          ),
          end: _end(today),
        ),
      ],
      Kind.everyNMonths => [
        draft(
          _clock(
            DraftEveryNMonths(
              every: _number('през месеци', ScheduleLimits.everyMonths, 3),
              // По-често края на месеца, когато числото липсва.
              anchorDate: chance(50)
                  ? _anchor(today)
                  : LocalDate(today.year, today.month + 2, 1).addDays(-1),
            ),
          ),
          end: _end(today),
        ),
      ],
      Kind.dayParts => [draft(_dayParts(), end: _end(today))],
      Kind.alternating => [draft(_alternating(), end: _end(today))],
      Kind.dates => [
        draft(
          DraftDates(
            slots: [
              for (final time in times(between(1, 3)))
                DraftDatedSlot(
                  time: time,
                  dose: dose(),
                  dates: {
                    for (var i = 0; i < 4; i++) today.addDays(between(1, 40)),
                  }.toList(),
                ),
            ],
          ),
        ),
      ],
      Kind.busyDay => [draft(_busyDay(), end: _end(today))],
      Kind.fixedHours => [
        draft(
          everyHoursOf(pick([1, 2, 3, 4, 6, 8, 12, 24, 48, 72])),
          end: _end(today),
        ),
      ],
      Kind.elapsedHours => [
        draft(
          everyHoursOf(pick([5, 7, 9, 10, 11, 13, 18, 20, 36, 71])),
          end: _end(today),
        ),
      ],
      Kind.sinceLast => [
        draft(
          DraftSinceLast(
            everyMinutes: pick([4, 6, 8, 12, 24, 72]) * 60,
            dose: dose(),
          ),
          end: chance(60) ? const DraftNoEnd() : _end(today),
        ),
      ],
      Kind.sequence => _sequence(today),
      Kind.cycle => [
        // Най-честият цикъл е 21 дни прием и 7 почивка.
        chance(50)
            ? cycle(21, 7, _cycleRule())
            : cycle(
                _number('дни прием', ScheduleLimits.days, 12),
                _number('дни почивка', ScheduleLimits.days, 9),
                _cycleRule(),
              ),
      ],
      Kind.countCycle => [
        draftOf([
          DraftIntakes(
            end: DraftCount(count: between(1, 9)),
            rule: _clock(const DraftEveryDay()),
          ),
          DraftRest(end: DraftDays(days: between(1, 6))),
        ], repeats: true),
      ],
      Kind.phases => [_phases()],
      Kind.event => [draft(_event())],
      Kind.asNeeded => [
        draft(
          DraftAsNeeded(dose: dose()),
          constraints: [
            MaxPerDay(
              count: _number('брой на ден', ScheduleLimits.constraintCount, 5),
            ),
            MinBetween(
              minutes: _number(
                'минути между приемите',
                ScheduleLimits.constraintMinutes,
                600,
              ),
            ),
          ],
        ),
      ],
      Kind.noTimetable => [draftOf(const [])],
      Kind.packageEmpty => [
        draft(_clock(const DraftEveryDay()), end: const DraftPackageEmpty()),
      ],
    };
  }

  // Части от черновите

  /// Часове, сред които са и онези около смяната на часа. Различни са и са
  /// подредени.
  List<LocalTime> times(int count) {
    const special = [
      LocalTime(0, 0),
      LocalTime(0, 30),
      LocalTime(1, 30),
      LocalTime(2, 0),
      LocalTime(2, 30),
      LocalTime(3, 0),
      LocalTime(3, 30),
      LocalTime(4, 0),
      LocalTime(23, 59),
    ];
    final found = <LocalTime>{};
    while (found.length < count) {
      found.add(
        chance(35)
            ? pick(special)
            : LocalTime(random.nextInt(24), random.nextInt(12) * 5),
      );
    }
    return found.toList()..sort(
      (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
    );
  }

  DraftDose dose() {
    if (chance(8)) return const DraftNoDose();
    if (chance(8)) return const DraftDoseAtIntake();
    final kind = pick(MeasureKind.values);
    if (chance(8)) {
      used.add('граница: доза, най-много');
      return DraftAmountDose(
        numerator: ScheduleLimits.doseAmount(kind).max,
        denominator: 1,
        measure: DoseMeasure(kind: kind),
      );
    }
    if (chance(5)) {
      used.add('граница: доза, най-малко');
      return DraftAmountDose(
        numerator: 1,
        denominator: ScheduleLimits.doseDenominator.max,
        measure: DoseMeasure(kind: kind),
      );
    }
    return DraftAmountDose(
      numerator: between(1, 9),
      denominator: between(1, 4),
      measure: DoseMeasure(kind: kind),
    );
  }

  DraftSlot slot(LocalTime time) => DraftSlot(
    at: ExactTime(time: time),
    dose: DraftSameDose(dose: dose()),
  );

  DraftClock _clock(DraftDaysOf days) => DraftClock(
    days: days,
    slots: [for (final time in times(between(1, 4))) slot(time)],
  );

  Set<Weekday> _weekdays() => {
    pick(Weekday.values),
    for (final one in Weekday.values)
      if (chance(35)) one,
  };

  /// Първият ден: днес, когато часовете може вече да са минали, или по-късно.
  LocalDate _anchor(LocalDate today) =>
      today.addDays(chance(20) ? 0 : between(1, 10));

  DraftEnd _end(LocalDate today) {
    final choice = random.nextInt(100);
    if (choice < 35) return const DraftNoEnd();
    if (choice < 60) {
      return DraftDays(days: _number('дни', ScheduleLimits.days, 25));
    }
    if (choice < 85) {
      return DraftCount(count: _number('приеми', ScheduleLimits.count, 40));
    }
    if (choice < 90) {
      used.add('граница: последна дата, най-много');
      final year = today.year + ScheduleLimits.yearsAhead;
      final isLeapDay = today.month == 2 && today.day == 29;
      return DraftDate(
        lastDate: LocalDate(year, today.month, isLeapDay ? 28 : today.day),
      );
    }
    return DraftDate(lastDate: today.addDays(between(1, 60)));
  }

  DraftClock _dayParts() {
    final parts = {
      pick(DayPart.values),
      if (chance(50)) DayPart.bedtime,
      if (chance(50)) DayPart.morning,
    };
    return DraftClock(
      days: chance(60) ? const DraftEveryDay() : onDays(_weekdays()),
      slots: [
        for (final part in DayPart.values)
          if (parts.contains(part))
            DraftSlot(
              at: PartOfDay(part: part),
              dose: DraftSameDose(dose: dose()),
            ),
        if (chance(30)) slot(const LocalTime(16, 10)),
      ],
    );
  }

  DraftClock _alternating() {
    final count = _number('дози в редуване', ScheduleLimits.dosesByDay, 5);
    return DraftClock(
      days: chance(50) ? const DraftEveryDay() : onDays(_weekdays()),
      slots: [
        for (final time in times(between(1, 2)))
          DraftSlot(
            at: ExactTime(time: time),
            dose: DraftDoseByDay(
              doses: [for (var i = 0; i < count; i++) pills(1 + i % 50)],
            ),
          ),
      ],
    );
  }

  /// Най-многото часове в един ден, на равни разстояния.
  DraftClock _busyDay() {
    used.add('граница: часове на ден, най-много');
    final count = ScheduleLimits.slotsPerDay.max;
    final step = 24 * 60 ~/ count;
    return DraftClock(
      days: const DraftEveryDay(),
      slots: [
        for (var i = 0; i < count; i++)
          slot(LocalTime(i * step ~/ 60, i * step % 60)),
      ],
    );
  }

  DraftEveryHours everyHoursOf(int hours) {
    final minutes = hours * 60;
    if (minutes == ScheduleLimits.everyMinutes.min) {
      used.add('граница: интервал, най-малко');
    }
    if (minutes == ScheduleLimits.everyMinutes.max) {
      used.add('граница: интервал, най-много');
    }
    return DraftEveryHours(
      everyMinutes: minutes,
      firstTime: times(1).single,
      dose: dose(),
    );
  }

  DraftRule _cycleRule() => chance(25)
      ? everyHoursOf(pick([6, 8, 12]))
      : _clock(chance(70) ? const DraftEveryDay() : onDays(_weekdays()));

  PlanDraft _phases() {
    final isMost = chance(10);
    if (isMost) used.add('граница: фази, най-много');
    final count = isMost ? ScheduleLimits.phases.max : between(2, 5);
    return draftOf([
      for (var i = 0; i < count; i++)
        if (i.isOdd && chance(40))
          DraftRest(end: DraftDays(days: between(1, 5)))
        else
          DraftIntakes(
            end: i == count - 1 && chance(50)
                ? const DraftNoEnd()
                : chance(20)
                ? DraftCount(count: between(1, 8))
                : DraftDays(days: between(1, 6)),
            rule: _clock(const DraftEveryDay()),
          ),
    ]);
  }

  DraftEvent _event() => DraftEvent(
    event: pick(const [
      WakeUp(),
      Bedtime(),
      FirstUnlock(),
      MealEvent(meal: Meal.breakfast),
      OtherIntake(plan: PlanId('missing-plan')),
    ]),
    offsetMinutes: _number(
      'отместване',
      ScheduleLimits.eventOffsetMinutes,
      120,
    ),
    windowStart: const LocalTime(6, 0),
    windowEnd: const LocalTime(10, 0),
    dose: dose(),
  );

  List<PlanDraft> _sequence(LocalDate today) {
    final days = pick<DraftDaysOf>([
      const DraftEveryDay(),
      const DraftEveryDay(),
      onDays({Weekday.monday, Weekday.thursday}),
      DraftEveryNDays(every: 3, anchorDate: today.addDays(1)),
    ]);
    final first = DraftClock(days: days, slots: [slot(times(1).single)]);
    final waits = [for (var i = between(1, 3); i > 0; i--) between(1, 90)];
    if (days is! DraftEveryDay && chance(25)) {
      used.add('граница: изчакване, най-много');
      waits.first = ScheduleLimits.waitMinutes.max;
    }
    return [
      if (chance(15))
        cycle(between(5, 21), between(2, 7), first)
      else
        draft(first, end: _shortEnd()),
      for (final (index, wait) in waits.indexed)
        draft(
          DraftAfterPrevious(waitMinutes: wait, dose: dose()),
          end: index == 0 && chance(50)
              ? DraftCount(count: between(1, 8))
              : _shortEnd(),
        ),
    ];
  }

  DraftEnd _shortEnd() => switch (random.nextInt(4)) {
    0 => DraftDays(days: between(1, 12)),
    1 => DraftCount(count: between(1, 12)),
    _ => const DraftNoEnd(),
  };

  // Сгрешено въвеждане

  static const _huge = 0x7fffffffffffffff;

  /// Число извън [range]: първото след границата, 0, отрицателно или най-
  /// голямото цяло.
  int _outside(NumberRange range) => pick([
    range.max + 1,
    _huge,
    range.min - 1,
    if (range.min > 0) ...[0, -1, -_huge],
  ]);

  /// Чернова, която не може да се запише, и какво ѝ е сгрешено. `check` трябва
  /// да върне проблем, а не изключение.
  (String, List<PlanDraft>) broken(LocalDate today) {
    final nine = clock(['9:00']);
    final daily = draft(nine);
    PlanDraft sized(int? count) => draft(
      DraftClock(
        days: const DraftEveryDay(),
        slots: [
          for (var i = 0; i < (count ?? 0); i++)
            slot(LocalTime(i ~/ 60, i % 60)),
        ],
      ),
    );
    DraftDays days() => DraftDays(days: _outside(ScheduleLimits.days));
    return pick([
      ('без час', [sized(null)]),
      ('повече часове', [sized(ScheduleLimits.slotsPerDay.max + 1)]),
      ('дни на край', [draft(nine, end: days())]),
      (
        'дни на почивка',
        [
          draftOf([
            DraftIntakes(end: const DraftDays(days: 3), rule: nine),
            DraftRest(end: days()),
          ], repeats: true),
        ],
      ),
      (
        'брой',
        [draft(nine, end: DraftCount(count: _outside(ScheduleLimits.count)))],
      ),
      (
        'интервал',
        [
          draft(
            DraftEveryHours(
              everyMinutes: _outside(ScheduleLimits.everyMinutes),
              firstTime: const LocalTime(9, 0),
            ),
          ),
        ],
      ),
      (
        'интервал извън целите часове',
        [
          draft(
            const DraftEveryHours(everyMinutes: 90, firstTime: LocalTime(9, 0)),
          ),
        ],
      ),
      (
        'през дни',
        [
          draft(
            clock(
              ['9:00'],
              days: DraftEveryNDays(
                every: _outside(ScheduleLimits.everyDays),
                anchorDate: today.addDays(1),
              ),
            ),
          ),
        ],
      ),
      (
        'през седмици',
        [
          draft(
            clock(
              ['9:00'],
              days: DraftEveryNWeeks(
                every: _outside(ScheduleLimits.everyWeeks),
                weekdays: {Weekday.monday},
                anchorDate: today.addDays(1),
              ),
            ),
          ),
        ],
      ),
      (
        'през месеци',
        [
          draft(
            clock(
              ['9:00'],
              days: DraftEveryNMonths(
                every: _outside(ScheduleLimits.everyMonths),
                anchorDate: today.addDays(1),
              ),
            ),
          ),
        ],
      ),
      (
        'доза',
        [
          draft(
            clock(
              ['9:00'],
              dose: DraftAmountDose(
                numerator: pick([0, -1, 51, _huge]),
                denominator: 1,
                measure: pieces,
              ),
            ),
          ),
        ],
      ),
      (
        'знаменател',
        [
          draft(
            clock(
              ['9:00'],
              dose: DraftAmountDose(
                numerator: 1,
                denominator: _outside(ScheduleLimits.doseDenominator),
                measure: pieces,
              ),
            ),
          ),
        ],
      ),
      (
        'изчакване',
        [
          daily,
          draft(
            DraftAfterPrevious(
              waitMinutes: _outside(ScheduleLimits.waitMinutes),
            ),
          ),
        ],
      ),
      (
        'почивка на второто в поредица',
        [daily, cycle(21, 7, const DraftAfterPrevious(waitMinutes: 10))],
      ),
      (
        'отместване от събитие',
        [
          draft(
            DraftEvent(
              event: const WakeUp(),
              offsetMinutes: _outside(ScheduleLimits.eventOffsetMinutes),
            ),
          ),
        ],
      ),
      (
        'последна дата',
        [
          draft(
            nine,
            end: DraftDate(
              lastDate: pick([
                today.addDays(-1),
                LocalDate(today.year + ScheduleLimits.yearsAhead + 1, 1, 2),
                LocalDate(9999, 12, 31),
              ]),
            ),
          ),
        ],
      ),
      (
        'първа дата',
        [
          draft(
            clock(
              ['9:00'],
              days: DraftEveryNDays(
                every: 2,
                anchorDate: pick([
                  today.addDays(-1),
                  LocalDate(today.year + ScheduleLimits.yearsAhead + 1, 1, 2),
                ]),
              ),
            ),
          ),
        ],
      ),
      (
        'фази',
        [
          draftOf([
            for (var i = 0; i <= ScheduleLimits.phases.max; i++)
              DraftIntakes(end: const DraftDays(days: 1), rule: nine),
          ]),
        ],
      ),
      (
        'фаза без край преди друга',
        [
          draftOf([
            DraftIntakes(end: const DraftNoEnd(), rule: nine),
            DraftIntakes(end: const DraftNoEnd(), rule: nine),
          ]),
        ],
      ),
      (
        'само почивки в цикъл',
        [
          draftOf(const [DraftRest(end: DraftDays(days: 5))], repeats: true),
        ],
      ),
      (
        'два еднакви часа',
        [
          draft(clock(['9:00', '9:00'])),
        ],
      ),
      ('празни полета', [draft(const DraftEveryHours())]),
      (
        'без избран ден',
        [
          draft(clock(['9:00'], days: DraftOnWeekdays())),
        ],
      ),
    ]);
  }

  // Смени

  /// Чернова със смяна по [current] и какво е сменено.
  (Edit, PlanDraft) edited(PlanDraft current, LocalDate today) {
    used.clear();
    final edit = pick(const [
      Edit.dose,
      Edit.dose,
      Edit.times,
      Edit.times,
      Edit.addedTime,
      Edit.count,
      Edit.days,
      Edit.sameTimes,
      Edit.end,
      Edit.sameEnd,
      Edit.meal,
      Edit.kind,
    ]);
    return (edit, change(edit, current, today));
  }

  PlanDraft change(Edit edit, PlanDraft current, LocalDate today) =>
      switch (edit) {
        Edit.dose => _with(current, rule: withDose),
        Edit.times => _with(current, rule: _withTimes, chosen: {Chosen.times}),
        Edit.addedTime => _with(
          current,
          rule: _withAddedTime,
          chosen: {Chosen.times, Chosen.count},
        ),
        Edit.count => _with(
          current,
          rule: (rule) => rule is DraftClock
              ? DraftClock(
                  days: rule.days,
                  slots: [
                    for (final time in times(rule.slots.length % 4 + 1))
                      slot(time),
                  ],
                )
              : rule,
          chosen: {Chosen.times, Chosen.count},
        ),
        Edit.days => _with(current, rule: _withDays),
        Edit.sameTimes => _with(current, chosen: {Chosen.times}),
        Edit.end => _with(
          current,
          end: current.phases.length == 1 ? _end(today) : null,
          chosen: {Chosen.end},
        ),
        Edit.sameEnd => _with(current, chosen: {Chosen.end}),
        Edit.meal => _with(
          current,
          meal: MealNote
              .values[(current.mealNote.index + 1) % MealNote.values.length],
        ),
        Edit.kind => _with(
          of(
            pick([
              for (final one in Kind.values)
                if (one != Kind.sequence && one != Kind.busyDay) one,
            ]),
            today,
          ).single,
          chosen: {Chosen.kind, Chosen.times, Chosen.count, Chosen.interval},
        ),
      };

  PlanDraft _with(
    PlanDraft current, {
    DraftRule Function(DraftRule)? rule,
    DraftEnd? end,
    MealNote? meal,
    Set<Chosen> chosen = const {},
  }) => PlanDraft(
    plan: current.plan,
    person: current.person,
    subject: current.subject,
    zone: current.zone,
    mealNote: meal ?? current.mealNote,
    phases: [
      for (final one in current.phases)
        switch (one) {
          final DraftIntakes phase => DraftIntakes(
            end: end ?? phase.end,
            rule: rule?.call(phase.rule) ?? phase.rule,
          ),
          final DraftRest phase => phase,
        },
    ],
    repeats: current.repeats,
    constraints: current.constraints,
    chosen: chosen,
  );

  /// Същото с друга доза.
  DraftRule withDose(DraftRule rule) => switch (rule) {
    DraftClock(:final days, :final slots) => DraftClock(
      days: days,
      slots: [
        for (final one in slots)
          DraftSlot(
            at: one.at,
            dose: DraftSameDose(dose: pills(between(10, 49))),
            weekdays: one.weekdays,
            details: one.details,
          ),
      ],
    ),
    DraftEveryHours(:final everyMinutes, :final firstTime) => DraftEveryHours(
      everyMinutes: everyMinutes,
      firstTime: firstTime,
      dose: pills(between(10, 49)),
    ),
    DraftSinceLast(:final everyMinutes) => DraftSinceLast(
      everyMinutes: everyMinutes,
      dose: pills(between(10, 49)),
    ),
    DraftAfterPrevious(:final waitMinutes) => DraftAfterPrevious(
      waitMinutes: waitMinutes,
      dose: pills(between(10, 49)),
    ),
    DraftDates(:final slots) => DraftDates(
      slots: [
        for (final one in slots)
          DraftDatedSlot(
            time: one.time,
            dose: pills(between(10, 49)),
            dates: one.dates,
          ),
      ],
    ),
    DraftEvent() || DraftAsNeeded() => rule,
  };

  /// Един от часовете става друг, без да съвпадне с останалите.
  DraftRule _withTimes(DraftRule rule) {
    switch (rule) {
      case DraftEveryHours(:final everyMinutes, :final dose):
        return DraftEveryHours(
          everyMinutes: everyMinutes,
          firstTime: times(1).single,
          dose: dose,
        );
      case DraftClock(:final days, :final slots) when slots.length < 50:
        final changed = random.nextInt(slots.length);
        final time = _freeTime(slots);
        return DraftClock(
          days: days,
          slots: _ordered([
            for (final (index, one) in slots.indexed)
              if (index == changed)
                DraftSlot(at: time, dose: one.dose, weekdays: one.weekdays)
              else
                one,
          ]),
        );
      default:
        return rule;
    }
  }

  DraftRule _withAddedTime(DraftRule rule) => switch (rule) {
    DraftClock(:final days, :final slots) when slots.length < 50 => DraftClock(
      days: days,
      slots: _ordered([
        ...slots,
        DraftSlot(
          at: _freeTime(slots),
          dose: DraftSameDose(dose: dose()),
        ),
      ]),
    ),
    _ => rule,
  };

  /// Точните часове по реда си, частите от деня преди тях.
  static List<DraftSlot> _ordered(List<DraftSlot> slots) {
    int placeOf(DraftSlot slot) => switch (slot.at) {
      ExactTime(:final time) => 10 + time.hour * 60 + time.minute,
      PartOfDay(:final part) => part.index,
      null => -1,
    };
    return [...slots]..sort((a, b) => placeOf(a).compareTo(placeOf(b)));
  }

  ExactTime _freeTime(List<DraftSlot> slots) {
    for (;;) {
      final time = ExactTime(time: times(1).single);
      if (!slots.any((one) => one.at == time)) return time;
    }
  }

  /// Други дни в същия вид.
  DraftRule _withDays(DraftRule rule) => switch (rule) {
    DraftClock(days: DraftOnWeekdays(), :final slots) => DraftClock(
      days: onDays(_weekdays()),
      slots: slots,
    ),
    DraftClock(
      days: DraftEveryNWeeks(:final every, :final anchorDate),
      :final slots,
    ) =>
      DraftClock(
        days: DraftEveryNWeeks(
          every: every,
          weekdays: _weekdays(),
          anchorDate: anchorDate,
        ),
        slots: slots,
      ),
    _ => rule,
  };
}

/// Какво се сменя в един график.
enum Edit {
  dose('само доза'),
  times('час'),
  addedTime('добавен час'),
  count('брой приеми'),
  days('дни в същия вид'),
  sameTimes('пак същите часове'),
  end('край'),
  sameEnd('пак същият край'),
  meal('хранене'),
  kind('вид');

  const Edit(this.label);

  final String label;
}
