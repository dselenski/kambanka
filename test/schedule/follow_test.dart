// Малките тестове гледат и вътрешните части на пакета.
// ignore_for_file: implementation_imports

@Tags(['u2'])
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';
import 'package:schedule/src/rules/schedule_rules.dart';

import '../acceptance/schedule/support/zones.dart';
import 'rules_data.dart';

/// Картата срещу пълното смятане: след всеки отговор правилото, което приемът
/// носи, дава същия час, версия и доза като ново смятане (К1).
const _answers = 8;

/// Докъде се търси следващият прием.
const _days = 12;

/// Следващият прием, сметнат само от картата.
typedef _Next = ({DueKey key, Moment at, PlanVersionId version, Dose? dose});

String _shown(PhaseEnd end) => switch (end) {
  CountEnd(:final count, :final countFrom) =>
    '$count приема от ${countFrom == null ? 'ден 1' : local(countFrom)}',
  DateEnd(:final lastDate) => '${lastDate.day}.${lastDate.month}',
  _ => 'няма',
};

/// Един измислен план или поредица: времето върви, графикът се сменя, а
/// приемите се отговарят.
abstract class _Story {
  _Story(this.seed) : random = Random(seed);

  final int seed;
  final Random random;
  final versions = <PlanVersion>[];
  final entries = <DueKey, LastIntake>{};
  Moment now = at('5.01 0:30');

  /// Какво е сменяно и отговаряно, за съобщението при разминаване.
  final notes = <String>[];

  int pick(List<int> from) => from[random.nextInt(from.length)];
  bool chance(int percent) => random.nextInt(100) < percent;
  Moment plus(Moment from, int minutes) => Moment(from.ms + minutes * 60000);

  ScheduleRules get rules => rulesOf(versions, last: [...entries.values]);

  /// Приемът, който звъни пръв от [now] нататък.
  DueIntake? get due => rules
      .intakes(now, plus(now, _days * 24 * 60))
      .intakes
      .where((one) => one.followRule != null || isWatched(one.key))
      .firstOrNull;

  bool isWatched(DueKey key);

  /// Нова версия от [now] или от полунощ след [days] дни.
  void change();

  /// Отговорът след промяната е записан след нея, а не в същия миг.
  void _change() {
    change();
    now = Moment(now.ms + 1);
  }

  /// Следващият по картата, или празно.
  _Next? byCard(DueIntake due, LastIntakeState state);

  /// Дали картата по К1 не може да каже [full]: той идва с новата карта.
  bool isLeftForLater(DueIntake answered, _Next? card, DueIntake full) => false;

  void record(DueIntake due, LastIntakeState state) =>
      entries[due.key] = LastIntake(
        plan: due.key.plan,
        key: due.key,
        version: due.version,
        plannedAt: due.plannedAt,
        state: state,
        recordedAt: now,
      );

  /// Отговаря на приема и връща сравнените: по картата и по смятането.
  bool step() {
    if (chance(30)) _change();
    var one = due;
    if (one == null) return false;
    // Понякога приемът вече чака, когато графикът се смени.
    if (chance(50)) {
      if (one.plannedAt.ms > now.ms) now = one.plannedAt;
      record(one, const Waiting());
      now = plus(now, 1 + random.nextInt(30));
      if (chance(40)) _change();
      if (chance(20)) _change();
      one = due!;
    } else {
      final early = plus(one.plannedAt, -random.nextInt(90));
      if (early.ms > now.ms) now = early;
    }
    now = plus(now, chance(30) ? 0 : random.nextInt(300));
    final state = switch (random.nextInt(10)) {
      0 => const Skipped(),
      1 => const NoAnswer(),
      _ => Taken(takenAt: now),
    };
    notes.add('${one.key} ${local(one.plannedAt)}: $state в ${local(now)}');
    final card = byCard(one, state);
    record(one, state);
    final full = fullAfter(one);
    final isSame =
        card?.key == full?.key &&
        card?.at == full?.plannedAt &&
        card?.version == full?.version &&
        card?.dose == full?.dose;
    if (!isSame && (full == null || !isLeftForLater(one, card, full))) {
      fail(
        'Начало $seed\n${notes.join('\n')}\n'
        'правило: ${one.followRule?.props}\n'
        'карта: ${card == null ? 'нищо' : '${local(card.at)} $card'}\n'
        'смятане: ${full == null ? 'нищо' : '${local(full.plannedAt)} $full'}',
      );
    }
    return card != null;
  }

  /// Приемът, който новото смятане дава след отговора на [answered].
  DueIntake? fullAfter(DueIntake answered);
}

/// „Според последния прием“ с нова доза, край, интервал или вид.
final class _SinceLast extends _Story {
  _SinceLast(super.seed) {
    _add(
      now,
      since(_every, from: '5.01 ${1 + random.nextInt(20)}:00', dose: 1),
      _end(),
    );
  }

  late var _every = pick([5, 6, 8, 12, 24]);
  var _dose = 1;
  final _doses = <PlanVersionId, Dose?>{};

  PhaseEnd _end([Moment? countFrom]) => switch (random.nextInt(4)) {
    0 => CountEnd(count: 1 + random.nextInt(9), countFrom: countFrom),
    1 => DateEnd(lastDate: day('5.01').addDays(random.nextInt(9))),
    _ => const NoEnd(),
  };

  void _add(Moment from, TimeRule rule, PhaseEnd end) {
    final upcoming = [
      for (final one in versions)
        if (one.effectiveFrom.ms > now.ms) one.id,
    ];
    final next = PlanVersion(
      id: versionId(versions.length + 1),
      plan: plan1,
      changeNumber: versions.length + 1,
      effectiveFrom: from,
      cancels: upcoming,
      zone: const ZoneId(sofia),
      status: PlanStatus.active,
      timetable: single(rule, start: '5.01', end: end),
      recordedAt: now,
    );
    versions.add(next);
    _doses[next.id] = rule is SinceLastRule ? rule.slot.dose : null;
    final hours = switch (rule) {
      SinceLastRule(:final everyMinutes, :final countFrom?) =>
        'на ${everyMinutes ~/ 60} ч. от ${local(countFrom)}',
      _ => 'в часове',
    };
    notes.add(
      '${next.id.value} от ${local(from)}: $hours, край ${_shown(end)}',
    );
  }

  static IntakePhase _phaseOf(PlanVersion version) =>
      version.timetable!.phases.single as IntakePhase;

  @override
  bool isWatched(DueKey key) => key is NumberedKey;

  @override
  void change() {
    final days = pick([0, 0, 1, 2]);
    final today = local(now).split(' ').first;
    final from = days == 0 ? now : at('${later(today, days)} 0:00');
    var old = _phaseOf(versions.last);
    if (old.rule case SinceLastRule(:final countFrom?)
        when countFrom.ms < from.ms) {
      // Първият час на още незапочнала версия не се пренася след себе си:
      // тогава важи броенето, което вече тече.
      final cancelled = {for (final one in versions) ...one.cancels};
      old = _phaseOf(
        versions.lastWhere(
          (one) =>
              one.effectiveFrom.ms <= now.ms && !cancelled.contains(one.id),
        ),
      );
    }
    final rule = old.rule;
    if (rule is! SinceLastRule) return;
    switch (random.nextInt(6)) {
      case 0 || 1 || 2:
        _dose++;
        _add(
          from,
          SinceLastRule(
            everyMinutes: rule.everyMinutes,
            countFrom: rule.countFrom,
            slot: doseSlot(dose: _dose),
          ),
          old.end,
        );
      case 3:
        _add(from, rule, _end(from));
      case 4:
        _every = pick([5, 6, 8, 12, 24]);
        _add(
          from,
          SinceLastRule(
            everyMinutes: _every * 60,
            countFrom: plus(from, 1 + random.nextInt(20 * 60)),
            slot: doseSlot(dose: ++_dose),
          ),
          old.end is CountEnd ? _end(from) : old.end,
        );
      case _:
        if (chance(30)) {
          _add(from, atTimes(['9:00'], prefix: 'нови'), const NoEnd());
        }
    }
  }

  @override
  _Next? byCard(DueIntake due, LastIntakeState state) {
    final rule = due.followRule;
    if (rule is! IntervalFollow || (rule.remaining ?? 1) <= 0) return null;
    final counted = switch (state) {
      Taken(:final takenAt) => takenAt,
      _ => due.plannedAt,
    };
    var next = plus(counted, rule.everyMinutes);
    if (rule.newBase case (:final baseFrom, :final notBefore)
        when counted.ms < baseFrom.ms) {
      final isLater = state is Taken && next.ms > notBefore.ms;
      if (!isLater) next = notBefore;
    }
    if (rule.endsAt case final end? when next.ms > end.ms) return null;
    final version = switch (rule.later) {
      (:final from, :final version) when next.ms >= from.ms => version,
      _ => rule.version,
    };
    return (
      key: numbered((rule.startsAfter as NumberedKey).ordinal + 1),
      at: next,
      version: version,
      dose: _doses[version],
    );
  }

  /// Правилото е по една основа. Щом тя свърши, следващата е в новата карта, а
  /// отговор не в часа си може да остави следващия в по-ранна основа.
  @override
  bool isLeftForLater(DueIntake answered, _Next? card, DueIntake full) {
    final rule = answered.followRule as IntervalFollow?;
    if (card == null) {
      // Без правило курсът свършва с този прием, освен ако по-късна версия,
      // която още не важи, го удължи.
      final end = rule == null ? answered.plannedAt : rule.endsAt;
      final by = versions.firstWhere((one) => one.id == full.version);
      return end != null && by.effectiveFrom.ms > end.ms;
    }
    final baseFrom = rule!.newBase?.baseFrom;
    return now != answered.plannedAt &&
        baseFrom != null &&
        full.plannedAt.ms < baseFrom.ms;
  }

  /// При закъснял отговор часът на следващия може вече да е минал.
  @override
  DueIntake? fullAfter(DueIntake answered) =>
      _nextFrom(now) ?? _nextFrom(plus(answered.plannedAt, 1));

  DueIntake? _nextFrom(Moment from) => rules
      .intakes(from, plus(now, _days * 24 * 60))
      .intakes
      .where((one) => one.key is NumberedKey)
      .firstOrNull;
}

/// Три лекарства едно след друго.
final class _Sequence extends _Story {
  _Sequence(super.seed) {
    change();
  }

  static const _plans = [plan1, plan2, plan3];
  var _number = 0;

  @override
  bool isWatched(DueKey key) => true;

  @override
  void change() {
    _number++;
    final days = _number == 1 ? 0 : pick([0, 1, 2]);
    final today = local(now).split(' ').first;
    final from = days == 0 ? now : at('${later(today, days)} 0:00');
    final upcoming = {
      for (final one in versions)
        if (one.effectiveFrom.ms > now.ms) one.id: one.plan,
    };
    final first = '${pick([2, 9, 20, 23])}:${pick([10, 30, 50])}';
    final waits = [
      pick([5, 30, 90]),
      pick([10, 60, 240]),
    ];
    notes.add('№$_number от ${local(from)}: $first, изчакване $waits');
    for (final (index, plan) in _plans.indexed) {
      final end = switch (random.nextInt(5)) {
        0 => CountEnd(
          count: 1 + random.nextInt(4),
          countFrom: _number == 1 ? null : from,
        ),
        1 => DateEnd(lastDate: day(today).addDays(random.nextInt(4))),
        _ => const NoEnd(),
      };
      notes.add('  ${plan.value}: край ${_shown(end)}');
      versions.add(
        PlanVersion(
          id: versionId(_number, plan),
          plan: plan,
          changeNumber: _number,
          effectiveFrom: from,
          cancels: [
            for (final MapEntry(:key, :value) in upcoming.entries)
              if (value == plan) key,
          ],
          zone: const ZoneId(sofia),
          status: PlanStatus.active,
          sequence: SequencePlace(
            id: const SequenceId('поредица-1'),
            position: index + 1,
          ),
          timetable: single(
            index == 0
                ? atTimes([first], dose: _number)
                : AfterPreviousRule(
                    waitMinutes: waits[index - 1],
                    slot: doseSlot(dose: _number),
                  ),
            start: '5.01',
            end: end,
          ),
          recordedAt: now,
        ),
      );
    }
  }

  @override
  _Next? byCard(DueIntake due, LastIntakeState state) {
    final rule = due.followRule;
    if (rule is! SequenceFollow) return null;
    final step = rule.steps.first;
    final next = plus(
      now,
      state is Taken ? step.afterTakenMinutes : step.afterMissedMinutes,
    );
    final isOver = switch (rule.endsBefore) {
      null => false,
      final end => next.ms >= end.ms || now.ms >= end.ms,
    };
    return isOver
        ? null
        : (key: step.key, at: next, version: step.version, dose: step.dose);
  }

  /// Следващият в същото повторение.
  @override
  DueIntake? fullAfter(DueIntake answered) {
    final date = (answered.key as DatedKey).date;
    return rules
        .intakes(now, plus(now, 3 * 24 * 60))
        .intakes
        .where((one) => (one.key as DatedKey).date == date)
        .firstOrNull;
  }
}

/// Колко пъти правилото е дало следващ прием.
int _run(_Story Function(int seed) make, {required int starts}) {
  var given = 0;
  for (var seed = 0; seed < starts; seed++) {
    final story = make(seed);
    for (var index = 0; index < _answers; index++) {
      if (story.step()) given++;
    }
  }
  return given;
}

void main() {
  test('„според последния прием“: картата дава същото като ново смятане', () {
    expect(_run(_SinceLast.new, starts: 500), greaterThan(500));
  });

  test('поредица: картата дава същото като ново смятане', () {
    expect(_run(_Sequence.new, starts: 20), greaterThan(20));
  });
}
