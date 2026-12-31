import '../model/draft.dart';
import '../model/slots.dart';

/// Какво в новия график е друго спрямо досегашния. Гледат се само стойностите;
/// какво е избрано на екрана, е в `chosen`.
final class Difference {
  const Difference._({
    required this.kind,
    required this.isOnlyRole,
    required this.interval,
    required this.count,
    required this.times,
    required this.days,
    required this.alternation,
    required this.shape,
    required this.end,
    required this.isOnlyEnd,
    required this.isOnlyPlace,
    required this.rule,
    required this.ownRule,
  });

  factory Difference.between(PlanDraft before, PlanDraft after) {
    final (was, now) = (before.phases, after.phases);
    final pairs = [
      for (var i = 0; i < was.length && i < now.length; i++)
        if ((was[i], now[i]) case (
          DraftIntakes(rule: final a),
          DraftIntakes(rule: final b),
        ))
          (a, b),
    ];
    bool any(bool Function(DraftRule was, DraftRule now) isOther) =>
        pairs.any((pair) => isOther(pair.$1, pair.$2));

    final isMulti =
        was.length > 1 || now.length > 1 || before.repeats || after.repeats;
    final ends = [for (final one in was) _endOf(one)];
    final newEnds = [for (final one in now) _endOf(one)];
    final isOtherEnd = !_areEqual(ends, newEnds);
    final isOtherPhases =
        before.repeats != after.repeats ||
        !_areEqual(
          [for (final one in was) one.runtimeType],
          [for (final one in now) one.runtimeType],
        );
    return Difference._(
      kind:
          any((a, b) => _kindOf(a) != _kindOf(b)) ||
          !_areEqual(_kindsOf(was).toList(), _kindsOf(now).toList()),
      isOnlyRole: pairs.every(
        (one) => _kindOf(one.$1) == _kindOf(one.$2) || _isOtherRole(one),
      ),
      interval: any((a, b) => _intervalOf(a) != _intervalOf(b)),
      count: any(_isOtherCount),
      times: any((a, b) => !_haveSameItems(timesIn(a), timesIn(b))),
      days: any((a, b) => !_areEqual(_daysOf(a), _daysOf(b))),
      alternation: any((a, b) => !_areEqual(_turnsOf(a), _turnsOf(b))),
      shape: isOtherPhases || isMulti && isOtherEnd,
      end: isOtherEnd,
      isOnlyEnd:
          was.isNotEmpty &&
          before.repeats == after.repeats &&
          _areEqual(
            [for (final one in was) _ruleOf(one)],
            [for (final one in now) _ruleOf(one)],
          ),
      isOnlyPlace:
          !isOtherEnd &&
          before.repeats == after.repeats &&
          before.mealNote == after.mealNote &&
          _areEqual(before.constraints, after.constraints) &&
          was.length == now.length &&
          was.indexed.every((one) => _hasSameRest(one.$2, now[one.$1])),
      rule: isOtherPhases || any(_isOtherTiming),
      ownRule:
          isOtherPhases ||
          any((a, b) => !_isOtherRole((a, b)) && _isOtherTiming(a, b)),
    );
  }

  /// Друго правило, при часовник и друг вид дни.
  final bool kind;

  /// Дали видът е същият или е друг само защото лекарството става първо в
  /// поредица, престава да е първо, влиза в нея или излиза.
  final bool isOnlyRole;
  final bool interval;

  /// Друг брой приеми. Добавен час не е (BR6.4), нито точен час вместо част от
  /// деня (решение на архитекта, 30.12.2026).
  final bool count;
  final bool times;
  final bool days;

  /// Друго редуване на дозата.
  final bool alternation;

  /// Други фази: видът им, повторението и краищата им, когато са няколко.
  final bool shape;
  final bool end;

  /// Правилата, дозите и почивките са същите; може да е друг само краят.
  final bool isOnlyEnd;

  /// Нищо не е друго, освен може би мястото в поредица: по часовник за първото
  /// и „след предишното“ за останалите. И часът, и дните на първото са на
  /// поредицата.
  final bool isOnlyPlace;

  /// Други фази или друго правило за часовете. Краят, дозата, указанията и
  /// бележката за храненето не са правило (К6).
  final bool rule;

  /// Същото, без мястото в поредица.
  final bool ownRule;

  /// Не се решава прием по прием, а от незает ден нататък (BR6.4).
  bool get isBig => kind || interval || count;
}

DraftEnd _endOf(DraftPhase phase) => switch (phase) {
  DraftIntakes(:final end) => end,
  DraftRest(:final end) => end,
};

DraftRule? _ruleOf(DraftPhase phase) => switch (phase) {
  DraftIntakes(:final rule) => rule,
  DraftRest() => null,
};

bool _hasSameRest(DraftPhase was, DraftPhase now) =>
    switch ((_ruleOf(was), _ruleOf(now))) {
      // Часът и дните са на поредицата, а не на първото в нея (К6).
      (DraftClock(slots: [final a]), DraftClock(slots: [final b])) =>
        a.dose == b.dose && a.details == b.details,
      (
        DraftClock(
          slots: [DraftSlot(dose: DraftSameDose(:final dose), :final details)],
        ),
        DraftAfterPrevious(dose: final other, details: final otherDetails),
      ) ||
      (
        DraftAfterPrevious(dose: final other, details: final otherDetails),
        DraftClock(
          slots: [DraftSlot(dose: DraftSameDose(:final dose), :final details)],
        ),
      ) => dose == other && details == otherDetails,
      (final a, final b) => a == b,
    };

/// Часовете на правилото, както са въведени.
List<SlotTime> timesIn(DraftRule rule) => switch (rule) {
  DraftClock(:final slots) => [for (final one in slots) ?one.at],
  DraftEveryHours(:final firstTime?) => [ExactTime(time: firstTime)],
  DraftDates(:final slots) => [
    for (final DraftDatedSlot(:time) in slots)
      if (time != null) ExactTime(time: time),
  ],
  _ => const [],
};

bool _isOtherRole((DraftRule, DraftRule) pair) => switch (pair) {
  (DraftClock(), DraftAfterPrevious()) ||
  (DraftAfterPrevious(), DraftClock()) => true,
  _ => false,
};

/// Дали правилото дава други часове, каквато и да е дозата.
bool _isOtherTiming(DraftRule was, DraftRule now) => switch ((was, now)) {
  (DraftClock(), DraftClock()) || (DraftDates(), DraftDates()) =>
    !_areEqual([_daysIn(was)], [_daysIn(now)]) ||
        !_haveSameItems(_slotTimesIn(was), _slotTimesIn(now)),
  _ => !_areEqual(_timingOf(was), _timingOf(now)),
};

DraftDaysOf? _daysIn(DraftRule rule) => switch (rule) {
  DraftClock(:final days) => days,
  _ => null,
};

/// Местата без дозата и указанията.
List<Object?> _slotTimesIn(DraftRule rule) => switch (rule) {
  DraftClock(:final slots) => [
    for (final one in slots) DraftSlot(at: one.at, weekdays: one.weekdays),
  ],
  DraftDates(:final slots) => [
    for (final one in slots) DraftDatedSlot(time: one.time, dates: one.dates),
  ],
  _ => const [],
};

List<Object?> _timingOf(DraftRule rule) => [
  rule.runtimeType,
  ...switch (rule) {
    DraftEveryHours(:final everyMinutes, :final firstTime) => [
      everyMinutes,
      firstTime,
    ],
    DraftSinceLast(:final everyMinutes) => [everyMinutes],
    DraftAfterPrevious(:final waitMinutes) => [waitMinutes],
    DraftEvent(
      :final event,
      :final offsetMinutes,
      :final windowStart,
      :final windowEnd,
    ) =>
      [event, offsetMinutes, windowStart, windowEnd],
    DraftClock() || DraftDates() || DraftAsNeeded() => const [],
  },
];

Object _kindOf(DraftRule rule) => switch (rule) {
  DraftClock(:final days) => days.runtimeType,
  _ => rule.runtimeType,
};

Set<Object> _kindsOf(List<DraftPhase> phases) => {
  for (final one in phases.whereType<DraftIntakes>()) _kindOf(one.rule),
};

int? _intervalOf(DraftRule rule) => switch (rule) {
  DraftEveryHours(:final everyMinutes) ||
  DraftSinceLast(:final everyMinutes) => everyMinutes,
  _ => null,
};

List<Object?> _daysOf(DraftRule rule) => switch (rule) {
  DraftClock(:final days, :final slots) => [
    days,
    for (final one in slots) one.weekdays,
  ],
  DraftDates(:final slots) => [for (final one in slots) ...one.dates],
  _ => const [],
};

List<Object?> _turnsOf(DraftRule rule) => switch (rule) {
  DraftClock(:final slots) => [
    for (final one in slots)
      if (one.dose is DraftDoseByDay) one.dose,
  ],
  _ => const [],
};

bool _isOtherCount(DraftRule was, DraftRule now) {
  final (before, after) = (timesIn(was), timesIn(now));
  if (before.length == after.length) return false;
  if (before.length > after.length) return true;
  // Добавен час: всички досегашни са останали.
  final left = [...after];
  return !before.every(left.remove);
}

bool _haveSameItems(List<Object?> a, List<Object?> b) {
  final left = [...b];
  return a.length == b.length && a.every(left.remove);
}

bool _areEqual(List<Object?> a, List<Object?> b) =>
    a.length == b.length &&
    a.indexed.every((one) => _isSame(one.$2, b[one.$1]));

bool _isSame(Object? a, Object? b) => switch ((a, b)) {
  (final Set<Object?> a, final Set<Object?> b) =>
    a.length == b.length && a.containsAll(b),
  _ => a == b,
};
