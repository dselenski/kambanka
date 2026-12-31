import 'dart:math';

import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/drafts.dart' show person;
import '../../acceptance/schedule/support/zones.dart';
import '../support/records.dart' show Ids, Records;
import '../support/wall_clock.dart';
import 'model_lives.dart';
import 'needed_intakes.dart';
import 'since_last_changes.dart';
import 'since_last_model.dart';

/// Най-дългият интервал тук е 48 часа: следващият винаги е в този срок.
const _farMs = 40 * dayMs;

void liveSinceLast(int seed, ScheduleMaker create, ModelReport report) =>
    _live(SinceLastLife(seed, create: create, report: report), report);

/// Какво често става преди „Друг прием“, докато прием чака. Случайният избор
/// рядко го уцелва, а новото действие в самите редици би сменило вече намерените
/// начала.
enum WhileWaiting {
  usual,

  /// Приемът минава през две нови основи (BR5.7).
  crossesTwice,

  /// Краят става днес или утре (BR4.3, К6).
  endsSoon,
}

void liveCrossingTwice(int seed, ScheduleMaker create, ModelReport report) =>
    _live(
      SinceLastLife(
        seed,
        create: create,
        report: report,
        whileWaiting: WhileWaiting.crossesTwice,
      ),
      report,
    );

void liveEndingSoon(int seed, ScheduleMaker create, ModelReport report) =>
    _live(
      SinceLastLife(
        seed,
        create: create,
        report: report,
        whileWaiting: WhileWaiting.endsSoon,
      ),
      report,
    );

void _live(SinceLastLife life, ModelReport report) {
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

/// Едно лекарство „според последния прием“: времето тече, приемите се
/// отговарят, графикът се сменя. След всяка стъпка пакетът се сравнява с
/// модела.
final class SinceLastLife {
  SinceLastLife(
    this.seed, {
    required this.create,
    required this.report,
    this.whileWaiting = WhileWaiting.usual,
  }) : random = Random(seed);

  final int seed;
  final WhileWaiting whileWaiting;
  final ScheduleMaker create;
  final ModelReport report;
  final Random random;

  final zones = _zones;
  final model = SinceLastModel(_zones);
  final records = Records();
  final ids = Ids();
  final history = <ModelIntake>[];

  /// Номерът на версията в модела към номера ѝ в пакета.
  final versionIds = <int, PlanVersionId>{};
  final _log = <String>[];
  final _rung = <Object>{};
  final _dropped = Set<ModelIntake>.identity();
  int _snoozedUntil = 0;

  late PlanId plan;
  late int now;
  String phone = sofia;

  /// Мълчащите правила, през които минава сегашното действие.
  final gaps = <SinceLastGap>{};

  late final changes = SinceLastChanges(this);

  Schedule get schedule => create(zones: zones, ids: ids);
  ZoneId get phoneZone => ZoneId(phone);

  bool chance(int percent) => random.nextInt(100) < percent;
  T pick<T>(List<T> all) => all[random.nextInt(all.length)];
  WallClock clock(String zone) => zones.clockOf(ZoneId(zone));

  // Дневникът

  String text(int? moment) => switch (moment) {
    null => 'няма',
    >= never => 'без край',
    final ms => local(Moment(ms)),
  };

  void note(String what) => _log.add(
    '${text(now)}${phone == sofia ? '' : ' (телефонът е в $phone)'} $what',
  );

  String describe(String difference) =>
      'Начало $seed:\n  ${_log.join('\n  ')}\n  >> $difference';

  Never differ(String what, {Set<SinceLastGap> unclear = const {}}) {
    final silent = {...unclear, ...gaps};
    if (silent.isNotEmpty) throw SilentRule(silent.first.label, what);
    throw Difference(what);
  }

  // Какво се подава на пакета

  LastIntakes lastOf(List<ModelIntake> intakes) => LastIntakes(
    intakes: [
      for (final one in intakes)
        LastIntake(
          plan: plan,
          key: one.key as DueKey?,
          version: versionIds[one.version],
          plannedAt: one.key == null ? null : Moment(one.plannedAt),
          state: switch (one.state) {
            IntakeState.waiting => const Waiting(),
            IntakeState.snoozed => const Snoozed(),
            IntakeState.taken => Taken(takenAt: Moment(one.takenAt!)),
            IntakeState.skipped => const Skipped(),
            IntakeState.noAnswer => const NoAnswer(),
          },
          recordedAt: Moment(one.recordedAt),
        ),
    ],
  );

  int numberOf(PlanVersionId id) =>
      versionIds.entries.firstWhere((one) => one.value == id).key;

  static int doseOf(DueIntake one) =>
      (one.dose! as AmountDose).amount.numerator;

  ModelIntake intakeOf(
    DueIntake due,
    IntakeState state, {
    int? takenAt,
    required int at,
  }) => ModelIntake(
    key: due.key,
    version: numberOf(due.version),
    plannedAt: due.plannedAt.ms,
    state: state,
    takenAt: takenAt,
    recordedAt: at,
    ordinal: switch (due.key) {
      NumberedKey(:final ordinal) => ordinal,
      DatedKey() => null,
    },
  );

  bool hasIntake(DueKey key) => history.any((one) => one.key == key);

  // Сравнението

  String _dues(Iterable<ModelDue> all) => all
      .take(6)
      .map((one) => '${text(one.at)} x${one.version.dose}')
      .join(', ');

  String _given(Iterable<DueIntake> all) => all
      .take(6)
      .map((one) => '${text(one.plannedAt.ms)} x${doseOf(one)} ${one.key}')
      .join(', ');

  static Object _asValue(int at, int version, int dose) => (at, version, dose);

  /// Приемите без запис с минал час: който пита, започва от най-ранния (К6).
  int _askFrom(ModelForecast expected) =>
      [now, for (final one in expected.dues) one.at].reduce(min);

  void compare() {
    final to = now + 5 * dayMs;
    final expected = model.forecast(history, now, to);
    final from = _askFrom(expected);
    final last = lastOf(history);
    final given = schedule.intakes(records.set, Moment(from), Moment(to), last);
    report.seen('сравнено: приеми');
    _sameDues(expected, expected.dues, given);
    final hasPast = expected.dues.any(
      (one) => one.open == null && one.at < now,
    );
    if (hasPast) {
      report.seen('сравнено: приеми, когато по-ранен няма запис');
      _sameFromNow(
        expected,
        schedule.intakes(records.set, Moment(now), Moment(to), last),
      );
    }
    _sameReason(expected, given);
    _sameWithNeeded(from, to, given);
    _sameNext(expected, from, given);
    _keysAreNew(given);
    if (model.isStillHidden) return;
    for (final one in given.intakes) {
      final isSinceLast =
          model.version(numberOf(one.version)).kind == PlanKind.sinceLast;
      if (isSinceLast) _sameFollowing(one);
    }
  }

  void _sameDues(
    ModelForecast expected,
    Iterable<ModelDue> dues,
    IntakeForecast given,
  ) {
    final wanted = [
      for (final one in dues)
        _asValue(one.at, one.version.number, one.version.dose),
    ];
    final got = [
      for (final one in given.intakes)
        _asValue(one.plannedAt.ms, numberOf(one.version), doseOf(one)),
    ];
    if ('$wanted' == '$got') return;
    differ(
      'приеми: модел [${_dues(dues)}], пакет [${_given(given.intakes)}]',
      unclear: expected.gaps,
    );
  }

  /// Питане отсега, когато по-ранен прием няма запис. Той не се връща, а дали
  /// идва следващият след него, правилата не казват; другите видове графици не
  /// зависят от него.
  void _sameFromNow(ModelForecast expected, IntakeForecast given) {
    final rest = expected.dues.where(
      (one) => one.open != null || one.at >= now,
    );
    final later = [
      for (final one in given.intakes)
        if (!hasIntake(one.key) &&
            model.version(numberOf(one.version)).kind == PlanKind.sinceLast)
          one,
    ];
    if (later.any((one) => one.plannedAt.ms < now)) {
      differ('прием отпреди началото на периода: [${_given(later)}]');
    }
    if (later.isNotEmpty) {
      report.gap(SinceLastGap.laterAfterPast.label, describe('различно'));
    }
    _sameDues(
      expected,
      rest,
      IntakeForecast(
        intakes: [
          for (final one in given.intakes)
            if (!later.contains(one)) one,
        ],
        notComputed: const [],
      ),
    );
  }

  /// BR1.4: празното без причина е грешка, а и излишната причина.
  void _sameReason(ModelForecast expected, IntakeForecast given) {
    final needsFirstTime = given.notComputed.any(
      (one) => one.reason == NotComputedReason.needsFirstTime,
    );
    if (needsFirstTime != expected.needsFirstTime) {
      if (model.isStillHidden) {
        return report.gap(
          SinceLastGap.reasonWhileHidden.label,
          describe('различно'),
        );
      }
      if (expected.gaps.contains(SinceLastGap.reasonBeforeNew)) {
        return report.gap(
          SinceLastGap.reasonBeforeNew.label,
          describe('различно'),
        );
      }
      differ(
        'чака първи час: модел ${expected.needsFirstTime}, '
        'пакет $needsFirstTime',
      );
    }
    if (needsFirstTime) report.seen('сравнено: чака първи час');
    if (expected.dues.isEmpty && !needsFirstTime) report.seen('няма приеми');
  }

  /// К6: повече приеми от нужните не променят отговора.
  void _sameWithNeeded(int from, int to, IntakeForecast given) {
    final needed = neededIntakes(
      records.set,
      lastOf(history).intakes,
      zones,
      from: from,
    );
    if (needed.intakes.length == history.length) return;
    report.seen('сравнено: само приемите по К6');
    final other = schedule.intakes(
      records.set,
      Moment(from),
      Moment(to),
      needed,
    );
    if (other == given) return;
    differ(
      'с всички приеми [${_given(given.intakes)}], '
      'само с приемите по К6 [${_given(other.intakes)}]',
    );
  }

  /// `next` дава чакащия, а без него първия от `intakes` (W2).
  void _sameNext(ModelForecast expected, int from, IntakeForecast given) {
    final next = schedule.next(
      records.set,
      plan,
      Moment(from - 1),
      lastOf(history),
    );
    final open = [
      for (final one in expected.dues)
        if (one.open != null) one.open!.key,
    ];
    final first = open.isEmpty
        ? given.intakes.firstOrNull
        : given.intakes.firstWhere((one) => open.contains(one.key));
    report.seen('сравнено: next');
    final got = next.intakes.firstOrNull;
    // `next` търси и след периода.
    final isLater =
        first == null && got != null && got.plannedAt.ms >= now + 5 * dayMs;
    if (got != first && !isLater) {
      differ('next: ${_given(next.intakes)}; intakes: ${_given([?first])}');
    }
  }

  /// BR1.2, BR3.7: един прием за ключ, а отговореният не идва пак.
  void _keysAreNew(IntakeForecast given) {
    final keys = <DueKey>{};
    for (final one in given.intakes) {
      final isClosed = history.any(
        (other) => other.key == one.key && !other.isOpen,
      );
      if (!keys.add(one.key) || isClosed) {
        differ('повторен ключ ${one.key} в [${_given(given.intakes)}]');
      }
    }
  }

  /// `nextIntakeAt` и картата за [due] (BR5.8, BR5.5).
  void _sameFollowing(DueIntake due) {
    final planned = due.plannedAt.ms;
    final answeredAt = max(planned, now);
    final others = [
      for (final one in history)
        if (one.key != due.key) one,
    ];
    final onTime = intakeOf(
      due,
      IntakeState.taken,
      takenAt: planned,
      at: answeredAt + 1,
    );
    final next = model
        .forecast([...others, onTime], answeredAt, answeredAt + _farMs)
        .dues
        .where((one) => one.open == null && one.at > planned)
        .firstOrNull;
    final given = due.nextIntakeAt?.ms;
    report.seen('сравнено: nextIntakeAt');
    if (given != next?.at) {
      if (others.any((one) => one.key != null && one.plannedAt == given)) {
        // Не спира редицата: полето не сменя нищо нататък.
        report.gap(SinceLastGap.nextIsAnswered.label, describe('различно'));
      } else {
        differ(
          'nextIntakeAt на ${_given([due])}: модел ${text(next?.at)}, '
          'пакет ${text(given)}',
        );
      }
    }
    if (due.followRule case final IntervalFollow follow) {
      _sameMap(due, follow, others, answeredAt);
    } else if (next?.version.kind == PlanKind.sinceLast &&
        model.effective(now).status == PlanStatus.active) {
      differ('няма карта за ${_given([due])}, а следва ${text(next?.at)}');
    }
  }

  /// Какво насрочва Ringer по картата за различни отговори.
  void _sameMap(
    DueIntake due,
    IntervalFollow follow,
    List<ModelIntake> others,
    int answeredAt,
  ) {
    final planned = due.plannedAt.ms;
    for (final (state, minutes) in [
      (IntakeState.taken, 0),
      (IntakeState.taken, 7),
      (IntakeState.taken, 47),
      (IntakeState.skipped, 3),
      (IntakeState.taken, -95),
    ]) {
      final shifted = planned + minutes * minuteMs;
      if (minutes < 0 && shifted > now) continue;
      final isTaken = state == IntakeState.taken;
      final at = max(answeredAt, shifted) + 1000;
      final answer = intakeOf(
        due,
        state,
        takenAt: isTaken ? shifted : null,
        at: at,
      );
      final forecast = model.forecast([...others, answer], at, at + _farMs);
      final expected = forecast.dues
          .where(
            (one) => one.open == null && one.version.kind == PlanKind.sinceLast,
          )
          .firstOrNull;
      final (:next, :version) = _byMap(
        follow,
        isTaken ? shifted : planned,
        isTaken: isTaken,
      );
      report.seen('сравнено: карта');
      final isSame =
          next == expected?.at &&
          (next == null || numberOf(version) == expected!.version.number);
      if (isSame) continue;
      if (_isBeforeLater(answer, others, next, numberOf(version), at)) {
        report.seen('карта преди по-късен отговор: важи новата');
        continue;
      }
      // „След всеки отговор се прави нова карта“ (К6): с предстояща смяна,
      // при отговор не точно в часа, следващият може да липсва или да е
      // по-късен.
      final mayBeLater = minutes != 0 && model.upcoming(answeredAt).isNotEmpty;
      if (mayBeLater &&
          (next == null || expected != null && next > expected.at)) {
        report.seen('карта, която се прави наново след отговора');
        continue;
      }
      // Единият сочи час, който вече е минал, а другият предстоящия след него.
      if (next != null &&
          (next <= answeredAt ||
              expected != null && expected.at <= answeredAt)) {
        report.gap(SinceLastGap.mapToPastHour.label, describe('различно'));
        continue;
      }
      differ(
        'карта на ${_given([due])} при $minutes мин. ${state.name}: '
        'модел ${text(expected?.at)}, карта ${text(next)}',
        unclear: forecast.gaps,
      );
    }
  }

  /// Има ли отговор с по-късен час от [answer], следващият идва с нова карта
  /// (К1, FR9.4): правилото брои само от своя прием. Затова се очаква онова,
  /// което би дошло, ако по-късните бяха отпреди всичко; в края по брой те пак
  /// се броят.
  bool _isBeforeLater(
    ModelIntake answer,
    List<ModelIntake> others,
    int? next,
    int version,
    int at,
  ) {
    bool isLater(ModelIntake one) =>
        !one.isOpen && one.countedFrom > answer.countedFrom;
    if (!others.any(isLater)) return false;
    final alone = [
      for (final one in others)
        if (!isLater(one))
          one
        else if (one.key != null)
          ModelIntake(
            key: one.key,
            version: one.version,
            plannedAt: one.plannedAt,
            state: IntakeState.taken,
            takenAt: 0,
            recordedAt: one.recordedAt,
            ordinal: one.ordinal,
          ),
      answer,
    ];
    final expected = model
        .forecast(alone, at, at + _farMs)
        .dues
        .where(
          (one) => one.open == null && one.version.kind == PlanKind.sinceLast,
        )
        .firstOrNull;
    return next == expected?.at &&
        (next == null || version == expected!.version.number);
  }

  /// Правилото в картата, както го чете Ringer (К1, `IntervalFollow`).
  static ({int? next, PlanVersionId version}) _byMap(
    IntervalFollow follow,
    int countedFrom, {
    required bool isTaken,
  }) {
    var next = countedFrom + follow.everyMinutes * minuteMs;
    if (follow.newBase case (:final baseFrom, :final notBefore)
        when countedFrom < baseFrom.ms) {
      // Само взет прием мести първия по новата основа (BR5.5).
      next = isTaken ? max(notBefore.ms, next) : notBefore.ms;
    }
    final version = switch (follow.later) {
      (:final from, :final version) when next >= from.ms => version,
      _ => follow.version,
    };
    final isPastEnd =
        next > (follow.endsAt?.ms ?? never) || (follow.remaining ?? 1) <= 0;
    return (next: isPastEnd ? null : next, version: version);
  }

  // Времето

  /// Приемите звънят и се отговарят до [until].
  void _passUntil(int until) {
    for (final zone in {sofia, phone}) {
      final change = clock(zone).offsetAt(until) - clock(zone).offsetAt(now);
      if (change > 0) report.seen('смяна към лятно време');
      if (change < 0) report.seen('смяна към зимно време');
    }
    for (var step = 0; step < 400; step++) {
      final expected = model.forecast(history, now, until + 1);
      final given = schedule.intakes(
        records.set,
        Moment(_askFrom(expected)),
        Moment(until + 1),
        lastOf(history),
      );
      final next = given.intakes
          .where((one) => !hasIntake(one.key))
          .firstOrNull;
      _forget(expected.dropped);
      final open = [
        for (final one in history)
          if (one.isOpen && !expected.dropped.contains(one)) one,
      ]..sort((a, b) => a.plannedAt.compareTo(b.plannedAt));
      if (open.firstOrNull case final waiting?) {
        final due = given.intakes
            .where((one) => one.key == waiting.key)
            .firstOrNull;
        if (!_waitUntil(until, waiting, due, next)) break;
      } else if (next != null && next.plannedAt.ms <= until) {
        _ring(next);
        _react();
      } else {
        break;
      }
    }
    now = max(now, until);
  }

  /// Отпадналият не звъни и не става „няма отговор“ (К6). Записът му се подава и
  /// нататък: без него номерът му би се паднал и на следващия прием.
  void _forget(Set<ModelIntake> dropped) {
    for (final one in dropped) {
      if (!_dropped.add(one)) continue;
      report.seen('чакащ прием отпада след последния ден');
      note('${one.key} отпада: новият му час е след последния ден');
    }
  }

  /// Чакащият се мести, пропуска се без отговор или още чака. Невярно, когато
  /// до [until] няма какво да се случи.
  bool _waitUntil(
    int until,
    ModelIntake waiting,
    DueIntake? due,
    DueIntake? next,
  ) {
    if (due != null && due.plannedAt.ms != waiting.plannedAt) {
      return _move(until, waiting, due);
    }
    final start = waiting.state == IntakeState.snoozed
        ? max(_snoozedUntil, waiting.plannedAt)
        : waiting.plannedAt;
    // До час след звъненето, но не след следващия прием (FR1.11).
    final following = due?.nextIntakeAt?.ms ?? never;
    var limit = start + hourMs;
    if (following > start) limit = min(limit, following);
    limit = max(now + 1, limit);
    if (next != null) {
      final rings = max(now, next.plannedAt.ms);
      if (rings < limit && rings <= until) {
        _ring(next);
        _react();
        return true;
      }
    }
    if (limit > until) return false;
    now = limit;
    _answer(waiting, IntakeState.noAnswer);
    return true;
  }

  /// BR5.7: приемът се дава с новия си час и дотогава не звъни.
  bool _move(int until, ModelIntake waiting, DueIntake due) {
    report.seen('чакащ прием на друг час');
    if (chance(50)) {
      history.remove(waiting);
      _rung.remove(waiting.key);
      note(
        '${waiting.key} вече не чака, мести се на ${text(due.plannedAt.ms)}',
      );
      compare();
      return true;
    }
    final rings = max(now, due.plannedAt.ms);
    if (rings > until) return false;
    now = rings + 1;
    history
      ..remove(waiting)
      ..add(intakeOf(due, IntakeState.waiting, at: now));
    _snoozedUntil = 0;
    note('звъни пак ${_given([due])}');
    compare();
    return true;
  }

  void _ring(DueIntake due) {
    now = max(now, due.plannedAt.ms) + 1;
    if (!_rung.add(due.key)) differ('звъни втори път ${_given([due])}');
    report.seen('звънене');
    history.add(intakeOf(due, IntakeState.waiting, at: now));
    note('звъни ${_given([due])}');
  }

  void _react() {
    final waiting = history.last;
    final choice = random.nextInt(100);
    if (choice < 50) {
      now += pick([1, 4, 13, 38]) * minuteMs;
      _answer(waiting, IntakeState.taken, takenAt: now);
      report.seen('взет по-късно от часа си');
    } else if (choice < 60) {
      now += 3 * minuteMs;
      final earlier = pick([10, 40, 100, 200]) * minuteMs;
      _answer(waiting, IntakeState.taken, takenAt: now - earlier);
      report.seen('взет по-рано от часа си');
    } else if (choice < 72) {
      now += pick([1, 20]) * minuteMs;
      _answer(waiting, IntakeState.skipped);
    } else if (choice < 80) {
      now += 2 * minuteMs;
      _snoozedUntil = now + 20 * minuteMs;
      _answer(waiting, IntakeState.snoozed);
    } else {
      compare();
    }
  }

  void _answer(ModelIntake one, IntakeState state, {int? takenAt}) {
    now += 1000;
    history[history.indexOf(one)] = ModelIntake(
      key: one.key,
      version: one.version,
      plannedAt: one.plannedAt,
      state: state,
      takenAt: takenAt,
      recordedAt: now,
      ordinal: one.ordinal,
    );
    report.seen('отговор: ${state.name}');
    note(
      '${one.key} за ${text(one.plannedAt)}: ${state.name}'
      '${takenAt == null ? '' : ' в ${text(takenAt)}'}',
    );
    compare();
  }

  // Действията извън графика

  void _answerWaiting(ModelIntake waiting) {
    now += pick([0, 2, 11]) * minuteMs;
    if (chance(33)) return _answer(waiting, IntakeState.skipped);
    final earlier = pick([0, 0, 30, 120]) * minuteMs;
    _answer(waiting, IntakeState.taken, takenAt: now - earlier);
  }

  /// „Друг прием“ (FR9.4).
  void _addOther() {
    final earlier = pick([0, 10, 60, 130, 300, 500, 700, 1500]) * minuteMs;
    final takenAt = now - earlier;
    now += 1000;
    history.add(
      ModelIntake(
        plannedAt: takenAt,
        state: IntakeState.taken,
        takenAt: takenAt,
        recordedAt: now,
      ),
    );
    report.seen('„Друг прием“');
    note('„Друг прием“, взет ${text(takenAt)}');
    compare();
  }

  /// „Да“ за прием, чийто час още не е дошъл.
  void _answerAhead() {
    if (model.isStillHidden ||
        model.effective(now).status != PlanStatus.active) {
      return;
    }
    final due = schedule
        .intakes(records.set, Moment(now), Moment(now + dayMs), lastOf(history))
        .intakes
        .where((one) => !hasIntake(one.key))
        .firstOrNull;
    final takenAt = now - pick([0, 10, 60, 130, 300, 500]) * minuteMs;
    if (due == null || due.plannedAt.ms - takenAt > dayMs) return;
    now += 1000;
    history.add(intakeOf(due, IntakeState.taken, takenAt: takenAt, at: now));
    _rung.add(due.key);
    report.seen('отговорен предварително');
    note('предварително ${_given([due])}, взет ${text(takenAt)}');
    compare();
  }

  /// Поправка или отмяна на скорошен отговор (BR5.2).
  void _correct() {
    final closed = [
      for (final one in history)
        if (one.key != null &&
            !one.isOpen &&
            one.plannedAt <= now &&
            now - one.plannedAt < 2 * dayMs)
          one,
    ]..sort((a, b) => a.plannedAt.compareTo(b.plannedAt));
    if (closed.isEmpty) return;
    final one = chance(70) ? closed.last : pick(closed);
    report.seen('поправен отговор');
    final canWait =
        now - one.plannedAt < hourMs &&
        identical(one, closed.last) &&
        !history.any((other) => other.isOpen);
    final choice = random.nextInt(4);
    if (choice == 0 && canWait) return _answer(one, IntakeState.waiting);
    if (choice == 1) return _answer(one, IntakeState.skipped);
    final shift = pick([-300, -90, 0, 15, 90, 180]) * minuteMs;
    _answer(one, IntakeState.taken, takenAt: min(now, one.plannedAt + shift));
  }

  void _hideOrShow() {
    now += 1000;
    final isHidden = model.isStillHidden;
    final outcome = schedule.change(
      records.set,
      isHidden
          ? ShowPerson(person: person, phoneZone: phoneZone)
          : HidePerson(person: person, phoneZone: phoneZone),
      Moment(now),
      lastOf(history),
    );
    records.append(outcome.records);
    if (isHidden) {
      final stopped = model.hidden.removeLast();
      model.hidden.add((from: stopped.from, until: now));
    } else {
      model.hidden.add((from: now, until: null));
    }
    report.seen(isHidden ? 'върнат човек' : 'скрит човек');
    note(isHidden ? 'върнат човек' : 'скрит човек');
    compare();
  }

  void _travel() {
    phone = pick([sofia, newYork, athens, tokyo]);
    report.seen('телефонът е в $phone');
    note('телефонът вече е в $phone');
    compare();
  }

  void _act() {
    // На отпаднал прием вече няма какво да се отговори.
    final gone = model.forecast(history, now, now + 1).dropped;
    final waiting = history
        .where((one) => one.isOpen && !gone.contains(one))
        .firstOrNull;
    final before = switch (whileWaiting) {
      WhileWaiting.usual => null,
      WhileWaiting.crossesTwice => changes.resumeBeyondUpcoming,
      WhileWaiting.endsSoon => changes.endSoon,
    };
    final often = whileWaiting == WhileWaiting.endsSoon ? 80 : 30;
    if (before != null && waiting != null && chance(often) && before()) {
      return _addOther();
    }
    final choice = random.nextInt(100);
    if (waiting != null && choice < 30) return _answerWaiting(waiting);
    if (choice < 45) return changes.edit();
    if (choice < 55) return changes.pauseOrResume();
    if (choice < 80 && changes.enterFirstTime()) return;
    if (choice < 68) return _addOther();
    if (choice < 78) return _answerAhead();
    if (choice < 88) return _correct();
    if (choice < 93) return _hideOrShow();
    if (choice < 97) return _travel();
  }

  void run() {
    now = at(pick(['5.01 7:00', '27.03 9:00', '30.10 9:00', '5.01 21:20'])).ms;
    changes.create();
    final steps = pick([8, 10, 14, 14, 25]);
    for (var step = 0; step < steps; step++) {
      final minutes = pick([1, 5, 20, 60, 180, 400, 700, 1500, 3000]);
      _passUntil(now + minutes * minuteMs);
      gaps.clear();
      _act();
    }
  }
}
