import 'dart:math';

import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/zones.dart';
import '../support/records.dart' show Ids, Records;
import '../support/wall_clock.dart';
import 'model_lives.dart';
import 'needed_intakes.dart';
import 'sequence_changes.dart';
import 'sequence_model.dart';

void liveSequences(int seed, ScheduleMaker create, ModelReport report) {
  final life = SequenceLife(seed, create: create, report: report);
  try {
    life.run();
  } on SilentRule catch (gap) {
    report.gap(gap.label, life.describe(gap.difference));
  } on Difference catch (difference) {
    report.differences.add(life.describe('$difference'));
  } on Object catch (error, stack) {
    report.differences.add(life.describe('$error\n$stack'));
  }
}

final _zones = KnownZones(const TestZones());

/// Най-ранната поправка на час на прием е 5 часа назад.
const _lookBack = 6 * hourMs;

/// Какво ще направи човекът с чакащ прием и кога.
typedef _Plan = ({int at, MedState state});

/// Поредици и отделни планове по часовник: времето тече, приемите се
/// отговарят, графикът се сменя. След всяка стъпка пакетът се сравнява с
/// модела.
final class SequenceLife {
  SequenceLife(this.seed, {required this.create, required this.report})
    : random = Random(seed);

  final int seed;
  final ScheduleMaker create;
  final ModelReport report;
  final Random random;

  final zones = _zones;
  final model = SequenceModel(_zones);
  final records = Records();
  final ids = Ids();

  /// Приемите, както се подават на пакета, по същите ключове като в модела.
  final _stored = <(String, RoundId), LastIntake>{};
  final planIds = <String, PlanId>{};
  final _names = <PlanId, String>{};
  final _log = <String>[];
  final _reactions = <(String, RoundId), _Plan>{};
  final _markedEarly = <(String, RoundId)>{};

  /// Мълчащите правила, през които минава сегашното, и докога.
  final _gaps = <SequenceGap, int>{};
  final _remarks = <String>{};

  String phone = sofia;
  late int now;

  late final changes = SequenceChanges(this);

  // Последният отговор, за времето и за действията
  late IntakeForecast _given;
  late SequenceForecast _expected;

  Schedule get schedule => create(zones: zones, ids: ids);
  ZoneId get phoneZone => ZoneId(phone);
  DayClock get phoneClock => model.clock(phone);
  int get today => phoneClock.dayOf(now);

  bool chance(int percent) => random.nextInt(100) < percent;
  int between(int first, int last) => first + random.nextInt(last - first + 1);
  T pick<T>(List<T> all) => all[random.nextInt(all.length)];

  // Дневникът

  String text(int? moment) {
    if (moment == null || moment >= never) return 'няма';
    final seconds = moment % minuteMs ~/ 1000;
    return local(Moment(moment)) + (seconds == 0 ? '' : ':$seconds');
  }

  void note(String what) => _log.add(
    '${text(now)}${phone == sofia ? '' : ' (телефонът е в $phone)'} $what',
  );

  String describe(String difference) =>
      'Начало $seed:\n  ${_log.join('\n  ')}\n  >> $difference';

  void unclear(SequenceGap gap, {int days = 2}) =>
      _gaps[gap] = max(_gaps[gap] ?? 0, now + days * dayMs);

  Never differ(String what) {
    for (final MapEntry(key: gap, value: until) in _gaps.entries) {
      if (now <= until) throw SilentRule(gap.label, what);
    }
    throw Difference(what);
  }

  /// Разлика, която не мести приемите: животът продължава, за да се види и
  /// останалото. От всеки вид [kind] се пише първата.
  void remark(String kind, String what) {
    if (!_remarks.add(kind)) return;
    final difference = describe('$kind: $what');
    for (final MapEntry(key: gap, value: until) in _gaps.entries) {
      if (now <= until) return report.gap(gap.label, difference);
    }
    report.differences.add(difference);
  }

  // Какво се подава на пакета

  LastIntakes get last => LastIntakes(intakes: [..._stored.values]);

  String? nameIn(DueKey key) => _names[key.plan];
  String nameOf(DueKey key) => nameIn(key)!;

  void remember(Iterable<PlanHead> heads) {
    for (final head in heads) {
      final name = (head.subject as MedicineSubject).id.value;
      planIds[name] = head.id;
      _names[head.id] = name;
    }
  }

  static int doseOf(DueIntake one) =>
      (one.dose! as AmountDose).amount.numerator;

  void _put(
    String med,
    RoundId round,
    DueKey key,
    PlanVersionId version, {
    required int plannedAt,
    required int dose,
    required MedState state,
    required int at,
    int? takenAt,
    bool isLate = false,
  }) {
    final id = (med, round);
    model.intakes[id] = MedIntake(
      med: med,
      round: round,
      plannedAt: plannedAt,
      dose: dose,
      state: state,
      recordedAt: at,
      firstRecordedAt: model.intakes[id]?.firstRecordedAt ?? at,
      takenAt: takenAt,
      isLate: isLate,
    );
    _stored[id] = LastIntake(
      plan: key.plan,
      key: key,
      version: version,
      plannedAt: Moment(plannedAt),
      recordedAt: Moment(at),
      state: switch (state) {
        MedState.waiting => const Waiting(),
        MedState.snoozed => const Snoozed(),
        MedState.taken => Taken(takenAt: Moment(takenAt!)),
        MedState.skipped => const Skipped(),
        MedState.noAnswer => NoAnswer(late: isLate),
      },
    );
    report.seen('отговор: ${state.name}');
  }

  void _answerAs(
    (String, RoundId) id,
    MedState state, {
    int? at,
    int? takenAt,
    bool isLate = false,
  }) {
    final stored = _stored[id]!;
    _put(
      id.$1,
      id.$2,
      stored.key!,
      stored.version!,
      plannedAt: model.intakes[id]!.plannedAt,
      dose: model.intakes[id]!.dose,
      state: state,
      at: at ?? now,
      takenAt: takenAt,
      isLate: isLate,
    );
  }

  void _drop((String, RoundId) id) {
    model.intakes.remove(id);
    _stored.remove(id);
    _reactions.remove(id);
  }

  // Сравнението

  void compare(int from, int to) {
    final expected = model.forecast(from, to);
    final given = schedule.intakes(records.set, Moment(from), Moment(to), last);
    report.seen('сравнено: приеми');
    final reasons = given.notComputed.map((one) => one.reason.name);
    if (reasons.isNotEmpty) differ('несметнато: ${reasons.join(', ')}');
    _same(
      'приеми от ${text(from)}',
      [
        for (final one in expected.dues)
          '${text(one.at)} ${one.med} x${one.dose}',
      ],
      [
        for (final one in given.intakes)
          '${text(one.plannedAt.ms)} ${nameOf(one.key)} x${doseOf(one)}',
      ],
    );
    _same(
      'няма да звънят, от ${text(from)}',
      [for (final one in expected.expired) '${text(one.at)} ${one.med}'],
      [
        for (final one in given.expired)
          '${text(one.plannedAt.ms)} ${nameOf(one.key)}',
      ],
    );
    for (final one in given.intakes) {
      _sameFollowing(_dueOf(expected, one), one);
    }
    _keysAreNew(given);
    _sameWithNeeded(from, to, given);
    _sameNext(from, given, expected);
    _given = given;
    _expected = expected;
  }

  void _same(String what, List<String> expected, List<String> given) {
    expected.sort();
    given.sort();
    if ('$expected' == '$given') return;
    differ('$what:\n     модел $expected\n     пакет $given');
  }

  SequenceDue _dueOf(SequenceForecast expected, DueIntake given) =>
      expected.dues.firstWhere(
        (one) => one.med == nameOf(given.key) && one.at == given.plannedAt.ms,
      );

  /// Картата на прием: следващите лекарства, докога важат и `nextIntakeAt`.
  void _sameFollowing(SequenceDue expected, DueIntake given) {
    final what = '${expected.med} в ${text(expected.at)}';
    final follow = given.followRule as SequenceFollow?;
    final steps = [
      for (final one in follow?.steps ?? const <FollowStep>[])
        '${_names[one.plan]} +${one.afterTakenMinutes} мин. '
            'x${(one.dose! as AmountDose).amount.numerator}',
    ];
    final wanted = [
      for (final one in expected.steps)
        '${one.name} +${one.wait} мин. x${one.dose}',
    ];
    report.seen('сравнено: карта');
    if ('$steps' != '$wanted') {
      differ('следващи след $what: модел $wanted, пакет $steps');
    }
    if (steps.isNotEmpty) {
      report.seen('сравнено: край на повторението');
      if (follow!.endsBefore?.ms != expected.endsBefore) {
        differ(
          'край на повторението на $what: модел ${text(expected.endsBefore)}, '
          'пакет ${text(follow.endsBefore?.ms)}',
        );
      }
    }
    if (given.nextIntakeAt?.ms != expected.nextAt) {
      differ(
        'nextIntakeAt на $what: модел ${text(expected.nextAt)}, '
        'пакет ${text(given.nextIntakeAt?.ms)}',
      );
    }
  }

  /// BR1.2: един прием за ключ, а отговореният не идва пак.
  void _keysAreNew(IntakeForecast given) {
    final keys = <DueKey>{};
    final closed = {
      for (final one in _stored.values)
        if (one.state is! Waiting && one.state is! Snoozed) one.key,
    };
    for (final one in [...given.intakes, ...given.expired]) {
      if (!keys.add(one.key) || closed.contains(one.key)) {
        differ('повторен ключ: ${nameOf(one.key)} ${one.key}');
      }
    }
  }

  /// К6: повече приеми от нужните не променят отговора.
  void _sameWithNeeded(int from, int to, IntakeForecast given) {
    final needed = neededIntakes(records.set, last.intakes, zones, from: from);
    if (needed.intakes.length == _stored.length) return;
    report.seen('сравнено: само приемите по К6');
    final other = schedule.intakes(
      records.set,
      Moment(from),
      Moment(to),
      needed,
    );
    if (other != given) {
      remark(
        'приемите са други, когато се подадат само нужните по К6',
        '${_onlyIn(given, other)}, а с тях ${_onlyIn(other, given)}',
      );
    }
  }

  /// Каквото го има в [one], а в [other] го няма.
  String _onlyIn(IntakeForecast one, IntakeForecast other) {
    String shown(DueIntake due, String what) =>
        '$what ${nameOf(due.key)} за ${text(due.plannedAt.ms)}, карта '
        '${(due.followRule as SequenceFollow?)?.steps.length ?? 0} до '
        '${text((due.followRule as SequenceFollow?)?.endsBefore?.ms)}, '
        'следващ ${text(due.nextIntakeAt?.ms)}';
    return '${[for (final due in one.intakes)
      if (!other.intakes.contains(due)) shown(due, 'звъни'), for (final due in one.expired)
      if (!other.expired.contains(due)) shown(due, 'не звъни')]}';
  }

  /// `next` дава чакащия, а без него първия от `intakes` (W2). Зависимо
  /// лекарство без сметнат час няма следващ (К6).
  void _sameNext(int from, IntakeForecast given, SequenceForecast model) {
    if (given.intakes.isEmpty) return;
    final plan = pick(given.intakes).key.plan;
    final own = given.intakes.where((one) => one.key.plan == plan);
    final open = {
      for (final one in _stored.values)
        if (one.state is Waiting || one.state is Snoozed) one.key,
    };
    final expected = own.firstWhere(
      (one) => open.contains(one.key),
      orElse: () => own.first,
    );
    report.seen('сравнено: next');
    final next = schedule.next(records.set, plan, Moment(from - 1), last);
    final med = _names[plan]!;
    final due = _dueOf(model, expected);
    final isAwaited = model.awaited.any(
      (one) => one.med == med && one.round.start < due.round.start,
    );
    if (isAwaited && !due.isOpen && next.intakes.isEmpty) return;
    if (next.intakes.firstOrNull != expected) {
      remark(
        'next',
        '$med: ${text(next.intakes.firstOrNull?.plannedAt.ms)}'
            ', а intakes: ${text(expected.plannedAt.ms)}; няма да звънят '
            '${next.expired.length}, несметнати ${next.notComputed.length}',
      );
    }
  }

  // Времето

  /// Какво ще направи човекът с прием, който чака.
  void _decide((String, RoundId) id) {
    final choice = random.nextInt(100);
    _reactions[id] = switch (choice) {
      < 62 => (
        at: now + between(0, 25) * minuteMs + (chance(50) ? 0 : 13000),
        state: MedState.taken,
      ),
      < 72 => (at: now + between(1, 50) * minuteMs, state: MedState.skipped),
      < 86 => (at: now + hourMs, state: MedState.noAnswer),
      _ => (at: now + between(1, 50) * minuteMs, state: MedState.snoozed),
    };
  }

  /// Чакащ прием, който графикът вече е махнал или преместил (BR6.3). Вярно,
  /// когато има такъв: тогава се смята наново.
  bool _followMoved() {
    var isChanged = false;
    for (final id in [...model.intakes.keys]) {
      final intake = model.intakes[id]!;
      if (!intake.isOpen) continue;
      final due = _expected.dues
          .where((one) => one.med == id.$1 && one.round.id == id.$2)
          .firstOrNull;
      if (due == null || due.at > now) {
        _drop(id);
        isChanged = true;
      } else if (due.at != intake.plannedAt) {
        isChanged = true;
        report.seen('чакащ прием на друг час');
        final given = _givenOf(due.med, due.at);
        _put(
          id.$1,
          id.$2,
          given.key,
          given.version,
          plannedAt: due.at,
          dose: due.dose,
          state: intake.state,
          at: intake.recordedAt,
        );
      }
    }
    return isChanged;
  }

  DueIntake _givenOf(String med, int at) => _given.intakes.firstWhere(
    (one) => nameOf(one.key) == med && one.plannedAt.ms == at,
  );

  /// Приемите звънят и се отговарят до [until].
  void _passUntil(int until) {
    final change = phoneClock.offsetAt(until) - phoneClock.offsetAt(now);
    if (change > 0) report.seen('смяна към лятно време');
    if (change < 0) report.seen('смяна към зимно време');
    for (var step = 0; step < 3000; step++) {
      // Взето по-рано или поправено лекарство пуска следващото и за минал час.
      compare(now - _lookBack, now + 3 * dayMs);
      if (_followMoved()) continue;
      final due = _expected.dues.where((one) => !one.isOpen).firstOrNull;
      final ending = _expected.expired.map((one) => max(now, one.at));
      final reaction = _reactions.entries
          .fold<MapEntry<(String, RoundId), _Plan>?>(
            null,
            (first, one) =>
                first == null || one.value.at < first.value.at ? one : first,
          );
      final rings = due == null ? never : max(now, due.at);
      final ends = ending.fold(never, min);
      final answers = reaction == null ? never : max(now, reaction.value.at);
      final next = [rings, ends, answers].reduce(min);
      if (next > until) {
        now = until;
        return;
      }
      now = next;
      if (answers < min(rings, ends)) {
        _react(reaction!.key);
      } else if (ends <= rings) {
        _expire();
      } else if (now - due!.at < hourMs) {
        _ring(due);
      } else {
        _miss(due);
      }
    }
    differ('времето не свършва');
  }

  void _ring(SequenceDue due) {
    final given = _givenOf(due.med, due.at);
    final id = (due.med, due.round.id);
    _put(
      due.med,
      due.round.id,
      given.key,
      given.version,
      plannedAt: due.at,
      dose: due.dose,
      state: MedState.waiting,
      at: now,
    );
    _decide(id);
    report.seen('звънене');
    note(
      'звъни ${due.med}${due.at == now ? '' : ', който е за ${text(due.at)}'}',
    );
  }

  /// Записва се чак на по-късен ден (BR5.4).
  bool _isLate(int plannedAt) => today > phoneClock.dayOf(plannedAt + hourMs);

  /// Часът е минал отдавна: направо „няма отговор“ (FR2.5).
  void _miss(SequenceDue due) {
    final given = _givenOf(due.med, due.at);
    final isLate = _isLate(due.at);
    _put(
      due.med,
      due.round.id,
      given.key,
      given.version,
      plannedAt: due.at,
      dose: due.dose,
      state: MedState.noAnswer,
      at: now,
      isLate: isLate,
    );
    if (isLate) report.seen('„няма отговор“ на по-късен ден');
    note('${due.med} за ${text(due.at)}: няма отговор');
  }

  void _react((String, RoundId) id) {
    final state = _reactions.remove(id)!.state;
    final intake = model.intakes[id]!;
    int? takenAt;
    if (state == MedState.snoozed) {
      _reactions[id] = (
        at: now + between(5, chance(20) ? 1500 : 60) * minuteMs,
        state: MedState.taken,
      );
    } else if (state == MedState.taken) {
      final earlier = chance(25) ? between(1, 30) * minuteMs : 0;
      takenAt = max(intake.plannedAt - 5 * minuteMs, now - earlier);
      if (now - intake.plannedAt > hourMs) report.seen('взет много по-късно');
    }
    _answerAs(id, state, takenAt: takenAt);
    note(
      '${id.$1}: ${state.name}'
      '${takenAt == null || takenAt == now ? '' : ' в ${text(takenAt)}'}',
    );
  }

  /// Приемите, които вече няма да звънят, стават „няма отговор“ (BR5.4).
  void _expire() {
    for (final one in _expected.expired.where((one) => one.at <= now)) {
      final given = _given.expired.firstWhere(
        (other) =>
            nameOf(other.key) == one.med &&
            other.plannedAt.ms == one.at &&
            !_stored.values.any((stored) => stored.key == other.key),
      );
      _put(
        one.med,
        one.round.id,
        given.key,
        given.version,
        plannedAt: one.at,
        dose: doseOf(given),
        state: MedState.noAnswer,
        at: now,
        isLate: today > phoneClock.dayOf(one.at),
      );
      report.seen('няма да звъни');
      note('${one.med} вече няма да звъни');
    }
  }

  /// Телефонът е изключен за [duration]; после наваксва (FR2.5).
  void _turnOff(int duration) {
    final from = now;
    now += duration;
    now += 7000 - now % minuteMs;
    note('телефонът беше изключен от ${text(from)}');
    report.seen('изключен телефон');
    _reactions.clear();
    for (final id in [...model.intakes.keys]) {
      final intake = model.intakes[id]!;
      if (!intake.isOpen) continue;
      if (now - intake.plannedAt < hourMs) {
        _decide(id);
      } else {
        _answerAs(id, MedState.noAnswer, isLate: _isLate(intake.plannedAt));
        note('${id.$1}: няма отговор');
      }
    }
    for (var step = 0; step < 500; step++) {
      compare(from, now + 1);
      if (_followMoved()) continue;
      final due = _expected.dues.where((one) => !one.isOpen).firstOrNull;
      if (_expected.expired.isNotEmpty) {
        _expire();
      } else if (due == null) {
        return;
      } else if (now - due.at < hourMs) {
        _ring(due);
      } else {
        _miss(due);
      }
    }
    differ('наваксването не свършва');
  }

  // Действията извън графика

  /// Следващо лекарство, отбелязано преди реда си (BR5.1).
  void _markEarly() {
    compare(now, now + dayMs);
    final dues = [
      for (final one in _expected.dues)
        if (one.steps.isNotEmpty &&
            one.round.id.day == today &&
            phoneClock.dayOf(one.at) == today)
          one,
    ];
    if (dues.isEmpty) return;
    final due = pick(dues);
    final follow = _givenOf(due.med, due.at).followRule! as SequenceFollow;
    final step = pick(follow.steps);
    final id = (_names[step.plan]!, due.round.id);
    if (_stored.containsKey(id)) return;
    _put(
      id.$1,
      id.$2,
      step.key,
      step.version,
      plannedAt: now,
      dose: (step.dose! as AmountDose).amount.numerator,
      state: MedState.taken,
      at: now,
      takenAt: now,
    );
    _markedEarly.add(id);
    report.seen('отбелязано преди реда си');
    note('${id.$1} е взето преди реда си');
  }

  /// Отмяна или поправка на скорошен отговор (BR5.2).
  void _correct() {
    final closed = [
      for (final MapEntry(key: id, value: one) in model.intakes.entries)
        if (!one.isOpen &&
            one.plannedAt <= now &&
            now - one.plannedAt < 20 * hourMs)
          id,
    ];
    if (closed.isEmpty) return;
    final id = pick(closed);
    final intake = model.intakes[id]!;
    if (chance(50)) {
      final takenAt = max(intake.plannedAt, now - between(0, 300) * minuteMs);
      _answerAs(id, MedState.taken, takenAt: takenAt);
      report.seen('поправен отговор');
      note('поправка: ${id.$1} е взето в ${text(takenAt)}');
      return;
    }
    if (intake.state == MedState.noAnswer) return;
    report.seen('отменен отговор');
    note('отмяна на ${id.$1} за ${text(intake.plannedAt)}');
    if (_markedEarly.remove(id)) {
      unclear(SequenceGap.undoneEarly);
      return _drop(id);
    }
    _answerAs(id, MedState.waiting, at: intake.plannedAt);
    if (now - intake.plannedAt < hourMs) {
      _decide(id);
    } else {
      _reactions[id] = (at: now, state: MedState.noAnswer);
    }
  }

  bool isEarly(MedIntake one) => _markedEarly.contains((one.med, one.round));

  bool get _hasEarlyNow => _markedEarly.any(
    (id) => now - (model.intakes[id]?.recordedAt ?? 0) < dayMs,
  );

  void _travel() {
    phone = pick([sofia, tokyo, newYork, athens]);
    report.seen('телефонът е в $phone');
    note('телефонът вече е в $phone');
  }

  void _act({required bool travels}) {
    if (changes.running.isEmpty) return changes.create();
    if (travels && chance(15)) return _travel();
    if (model.isHidden(now)) {
      if (chance(70)) changes.show();
      return;
    }
    final choice = random.nextInt(100);
    if (choice < 45) {
      changes.edit();
    } else if (choice < 63) {
      if (_hasEarlyNow) unclear(SequenceGap.pausedAfterEarly);
      changes.setStatus();
    } else if (choice < 68) {
      _markEarly();
    } else if (choice < 78) {
      _correct();
    } else if (choice < 83) {
      changes.setHours();
    } else if (choice < 88) {
      changes.hide();
    } else if (choice < 95) {
      _turnOff(between(20, 3500) * minuteMs);
    } else {
      changes.create();
    }
  }

  void run() {
    // Секундите пазят действията от това да са точно в часа на прием.
    now =
        at(pick(['5.01', '1.02', '26.03', '29.10', '15.06', '23.10'])).ms +
        between(5 * 60, 23 * 60) * minuteMs +
        7000;
    changes.newPerson();
    if (chance(40)) changes.setHours();
    now += 1000;
    changes.create();
    if (chance(45)) changes.create();
    final travels = chance(30);
    final isDense = chance(60);
    for (var step = 0; step < (isDense ? 14 : 9); step++) {
      final minutes = isDense ? between(1, 500) : between(30, 3000);
      _passUntil(
        now - now % minuteMs + minutes * minuteMs + between(7, 9) * 1000,
      );
      _act(travels: travels);
      if (random.nextInt(3) > 0) now += 1000;
    }
    _passUntil(now + 3 * dayMs);
  }
}
