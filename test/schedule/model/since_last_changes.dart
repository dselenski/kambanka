import 'dart:math';

import 'package:schedule/schedule.dart';

import '../../acceptance/schedule/support/drafts.dart';
import '../../acceptance/schedule/support/zones.dart';
import '../support/records.dart' show Ids, draftOfVersion, effectiveVersion;
import '../support/wall_clock.dart';
import 'model_lives.dart';
import 'needed_intakes.dart';
import 'since_last_life.dart';
import 'since_last_model.dart';

/// Какво избира човекът на екрана за промяна.
enum Edit {
  dose('доза'),
  end('край'),
  sameInterval('пак същият интервал'),
  interval('друг интервал'),
  clock('към часове на деня'),
  everyHours('към „през няколко часа“'),
  sinceLast('към „според последния прием“');

  const Edit(this.label);

  final String label;
}

/// Избраният ден и какво следва от него.
typedef _Start = ({
  StartFrom from,
  LocalDate day,

  /// Моментът на записа.
  int at,

  /// Действащата версия.
  ModelVersion current,

  /// Спрян или приключил план започва като нов (BR6.2).
  bool isNew,

  /// Телефонът е с друг час от плана.
  bool isAway,
});

/// Новият край: както е в черновата и както го смята моделът.
typedef _End = ({DraftEnd draft, LocalDate? lastDate, int? count});

/// Промените на плана: какво подава екранът и какви версии чака моделът.
final class SinceLastChanges {
  SinceLastChanges(this.life);

  final SinceLastLife life;

  SinceLastModel get _model => life.model;
  ModelReport get _report => life.report;
  int get _nextNumber => _model.versions.length + 1;

  /// Кръгъл час поне час след [moment].
  int _around(int moment) {
    final hours = life.pick([1, 2, 3, 5, 7, 8, 9, 12, 16, 23, 30]);
    final minutes = life.pick([0, 0, 10, 40]);
    const step = 10 * minuteMs;
    final rounded = (moment + step - 1) ~/ step * step;
    return rounded + hours * hourMs + minutes * minuteMs;
  }

  int _midnight(LocalDate day) =>
      life.clock(life.phone).momentOf(day, const LocalTime(0, 0));

  // Нов план

  void create() {
    final wall = life.clock(life.phone);
    final hours = life.pick([4, 6, 8, 8, 12, 24, 5, 36]);
    final firstAt = _around(life.now + 1000);
    final firstDay = wall.dateAt(firstAt);
    final _End end = switch (life.random.nextInt(6)) {
      0 => (
        draft: const DraftDays(days: 4),
        lastDate: firstDay.addDays(3),
        count: null,
      ),
      1 => (draft: const DraftCount(count: 9), lastDate: null, count: 9),
      2 => (
        draft: DraftDate(lastDate: firstDay.addDays(6)),
        lastDate: firstDay.addDays(6),
        count: null,
      ),
      _ => _noEnd,
    };
    life.now += 1000;
    final change = CreatePlans(
      drafts: [
        PlanDraft(
          person: person,
          subject: const MedicineSubject(id: MedicineId('m')),
          zone: life.phoneZone,
          phases: [DraftIntakes(end: end.draft, rule: sinceLast(hours))],
        ),
      ],
      firstAt: Moment(firstAt),
      phoneZone: life.phoneZone,
    );
    final outcome = life.schedule.change(
      life.records.set,
      change,
      Moment(life.now),
      LastIntakes(intakes: const []),
    );
    life.note(
      'нов план: на $hours часа, първи ${life.text(firstAt)}, '
      'край ${_endText(end)}',
    );
    if (outcome.problems.isNotEmpty) {
      life.differ('новият план е отказан: ${_codes(outcome.problems)}');
    }
    life.records.append(outcome.records);
    life.plan = outcome.records.whereType<PlanHead>().single.id;
    life.versionIds[1] = outcome.records.whereType<PlanVersion>().single.id;
    _model.versions.add(
      ModelVersion(
        number: 1,
        from: life.now,
        recordedAt: life.now,
        zone: life.phone,
        status: PlanStatus.active,
        kind: PlanKind.sinceLast,
        everyMinutes: hours * 60,
        firstAt: firstAt,
        startsBase: true,
        hasOwnFirst: true,
        lastDate: end.lastDate,
        count: end.count,
        countFrom: life.now,
      ),
    );
    life.compare();
  }

  static const _End _noEnd = (draft: DraftNoEnd(), lastDate: null, count: null);

  static String _endText(_End end) => switch (end) {
    (:final lastDate?, count: _, draft: _) => '$lastDate',
    (:final count?, lastDate: _, draft: _) => '$count приема',
    _ => 'няма',
  };

  static String _codes(List<ScheduleProblem> problems) =>
      problems.map((one) => '${one.code.name} (${one.field})').join(', ');

  // Промяна на графика

  /// Курсът е свършил преди [moment]: последният ден е минал, а при край по
  /// брой е минал денят на последния преброен прием (BR4.3, BR6.2).
  bool _isFinished(ModelVersion version, int moment) {
    final wall = life.clock(version.zone);
    final day = wall.dateAt(moment);
    if (version.lastDate case final last?) return day.isAfter(last);
    final count = version.count;
    if (count == null) return false;
    final counted = _model.countedIn(version, life.history);
    return counted.length >= count &&
        day.isAfter(wall.dateAt(counted[count - 1]));
  }

  bool _hasLastIntake(ModelVersion version) =>
      version.count != null &&
      _model.countedIn(version, life.history).length >= version.count!;

  /// Зает ден (BR6.4): по датата на приема, а при минаване на местния час по
  /// телефона.
  bool _isBusy(LocalDate day, {required bool isMoving}) => life.history.any(
    (one) =>
        one.key != null &&
        life
                .clock(
                  isMoving ? life.phone : _model.version(one.version!).zone,
                )
                .dateAt(one.plannedAt) ==
            day,
  );

  void edit() {
    final at = life.now + 1000;
    final current = _model.effective(at);
    final today = life.clock(life.phone).dateAt(at);
    final (from, day) = switch (life.random.nextInt(6)) {
      0 || 1 => (const FromToday() as StartFrom, today),
      2 || 3 || 4 => (const FromTomorrow(), today.addDays(1)),
      _ => _fromDate(today.addDays(life.pick([2, 3]))),
    };
    final _Start start = (
      from: from,
      day: day,
      at: at,
      current: current,
      isNew: current.status == PlanStatus.stopped || _isFinished(current, at),
      isAway:
          life.clock(life.phone).offsetAt(at) !=
          life.clock(current.zone).offsetAt(at),
    );
    final edit = current.kind == PlanKind.sinceLast
        ? life.pick([
            Edit.dose,
            Edit.dose,
            Edit.end,
            Edit.interval,
            Edit.interval,
            Edit.interval,
            Edit.sameInterval,
            Edit.clock,
            Edit.everyHours,
            Edit.everyHours,
          ])
        : Edit.sinceLast;
    if (_hasLastIntake(current) && !start.isNew) {
      life.gaps.add(SinceLastGap.extendedSameDay);
    }
    switch (edit) {
      case Edit.dose || Edit.end || Edit.sameInterval:
        _editSame(edit, start);
      case Edit.interval || Edit.sinceLast:
        _editInterval(edit, start);
      case Edit.clock:
        _toClock(start);
      case Edit.everyHours:
        _toEveryHours(start);
    }
  }

  static (StartFrom, LocalDate) _fromDate(LocalDate date) =>
      (FromDate(date: date), date);

  bool _isToday(_Start start) => start.from is FromToday;

  String _when(_Start start) => _isToday(start) ? 'от днес' : 'от ${start.day}';

  Set<int> _upcoming(int at) => {
    for (final one in _model.upcoming(at)) one.number,
  };

  PlanStatus _statusAfter(_Start start) =>
      start.isNew ? PlanStatus.active : start.current.status;

  /// Нова версия „според последния прием“, която започва след края на курса, е
  /// като нов план (уточнението на BR6.2 в К6).
  bool _isNewFrom(_Start start, int from) =>
      start.isNew || _isFinished(start.current, from);

  EditPlan _change(
    _Start start,
    DraftRule rule,
    DraftEnd end, {
    required String zone,
    required Set<Chosen> chosen,
    int? firstAt,
  }) => EditPlan(
    plan: life.plan,
    draft: PlanDraft(
      plan: life.plan,
      person: person,
      zone: ZoneId(zone),
      phases: [DraftIntakes(end: end, rule: rule)],
      chosen: chosen,
    ),
    from: start.from,
    firstAt: firstAt == null ? null : Moment(firstAt),
    phoneZone: life.phoneZone,
  );

  /// Записаният край, както стои на екрана, преди човекът да го пипне.
  _End _endOf(_Start start) {
    final stored = life.records.set.plans.single;
    final draft = draftOfVersion(
      stored,
      effectiveVersion(stored, start.at),
      life.phoneZone,
    );
    return (
      draft: (draft.phases.single as DraftIntakes).end,
      lastDate: start.current.lastDate,
      count: start.current.count,
    );
  }

  /// Избран край: дните се броят от деня, от който важи смяната, а при нов
  /// график от първия прием (BR4.1, BR4.2).
  _End _chooseEnd(LocalDate first, LocalDate day) {
    switch (life.random.nextInt(4)) {
      case 0:
        final days = life.pick([3, 5, 8]);
        return (
          draft: DraftDays(days: days),
          lastDate: first.addDays(days - 1),
          count: null,
        );
      case 1:
        final count = life.pick([4, 7]);
        return (draft: DraftCount(count: count), lastDate: null, count: count);
      case 2:
        final last = day.addDays(life.pick([1, 4, 7]));
        return (draft: DraftDate(lastDate: last), lastDate: last, count: null);
      default:
        return _noEnd;
    }
  }

  /// Доза, край или пак същият интервал: основата остава, освен при минаване
  /// на местния час (BR3.4, BR5.5).
  void _editSame(Edit edit, _Start start, {_End? chosenEnd}) {
    final current = start.current;
    // Само със същия интервал зоната става тази на телефона (BR6.5, BR6.6).
    final takesZone = edit == Edit.sameInterval;
    final isMoving = takesZone && start.isAway && !start.isNew;
    final zone = takesZone ? life.phone : current.zone;
    // При минаване на местния час началото не е в зает ден (BR6.5).
    final chosenFrom = _isToday(start) ? start.at : _midnight(start.day);
    var day = start.day;
    while (isMoving &&
        !_isToday(start) &&
        !_isNewFrom(start, chosenFrom) &&
        _isBusy(day, isMoving: true)) {
      day = day.addDays(1);
    }
    final from = day == start.day ? chosenFrom : _midnight(day);
    // Смяна, която започва след края на курса, е като нов план и иска първи
    // час (BR6.2 и уточнението към К6).
    final isNew = _isNewFrom(start, from);
    final wantsFirst = isMoving || isNew;
    final firstAt = wantsFirst && life.chance(80)
        ? _around(life.chance(50) ? chosenFrom : from)
        : null;
    var end = _endOf(start);
    var countFrom = current.countFrom;
    if (edit == Edit.end || isNew) {
      final wall = life.clock(zone);
      end =
          chosenEnd ??
          _chooseEnd(wall.dateAt(isNew ? firstAt ?? from : from), start.day);
      if (end.count != null) countFrom = from;
    }
    final dose = edit == Edit.end ? current.dose : _anyDose();
    final lastDate = end.lastDate;
    final fresh = ModelVersion(
      number: _nextNumber,
      from: from,
      recordedAt: start.at,
      cancels: _upcoming(start.at),
      zone: zone,
      status: isNew ? PlanStatus.active : current.status,
      kind: PlanKind.sinceLast,
      everyMinutes: current.everyMinutes,
      firstAt: firstAt ?? current.firstAt,
      startsBase: wantsFirst,
      hasOwnFirst: wantsFirst,
      dose: dose,
      lastDate: end.lastDate,
      count: end.count,
      countFrom: countFrom,
    );
    final ProblemCode? problem;
    if (isMoving && _isToday(start)) {
      problem = ProblemCode.zoneFromToday;
    } else if (wantsFirst && (firstAt == null || firstAt < from)) {
      problem = ProblemCode.noFirstTime;
    } else if (wantsFirst) {
      problem = _emptyCourse(start, fresh);
    } else if (edit == Edit.end &&
        !isNew &&
        lastDate != null &&
        // Последният ден е по зоната на плана, а не по телефона (BR4.3).
        life
            .clock(zone)
            .dateAt(from)
            .addDays(_isToday(start) ? 0 : -1)
            .isAfter(lastDate)) {
      problem = ProblemCode.endBeforeStart;
    } else {
      problem = null;
    }
    if (isNew) _report.seen('смяна: свършило лекарство');
    _apply(
      edit,
      '${edit.label} ${_when(start)}: доза $dose, край ${_endText(end)}'
      '${firstAt == null ? '' : ', първи ${life.text(firstAt)}'}',
      _change(
        start,
        sinceLast(current.everyMinutes ~/ 60, dose: pills(dose)),
        end.draft,
        zone: zone,
        chosen: {
          if (takesZone) Chosen.interval,
          if (edit == Edit.end || isNew) Chosen.end,
        },
        firstAt: firstAt,
      ),
      problem: problem,
      movesDay: day != start.day,
      versions: [fresh],
    );
  }

  /// Проблемът, когато по новото правило до края няма прием (К6, BR7.2).
  /// Отбелязаното предварително не се гледа.
  ProblemCode? _emptyCourse(_Start start, ModelVersion fresh) {
    final wall = life.clock(fresh.zone);
    if (fresh.lastDate case final last?) {
      final from = wall.dateAt(fresh.from);
      final earliest = _isToday(start)
          ? wall.dateAt(start.at)
          : from.addDays(start.isNew ? 0 : -1);
      if (earliest.isAfter(last)) return ProblemCode.endBeforeStart;
      if (wall.dateAt(fresh.firstAt!).isAfter(last)) {
        return ProblemCode.noIntakes;
      }
    }
    final passed = [
      for (final one in life.history)
        if (one.plannedAt < fresh.from) one,
    ];
    final count = fresh.count;
    return count != null && _model.countedIn(fresh, passed).length >= count
        ? ProblemCode.noIntakes
        : null;
  }

  int _anyDose() => 1 + life.random.nextInt(9);

  /// Денят, от който важи смяна на вида или интервала (BR6.4, BR6.5).
  ({LocalDate day, int from, bool moved}) _freeDay(
    _Start start, {
    required bool isMoving,
  }) {
    var day = start.day;
    while (_isBusy(day, isMoving: isMoving)) {
      day = day.addDays(1);
    }
    final moved = day != start.day;
    if (moved && isMoving) life.gaps.add(SinceLastGap.localHourOnBusyDay);
    return (
      day: day,
      from: _isToday(start) && !moved ? start.at : _midnight(day),
      moved: moved,
    );
  }

  /// Друг интервал или друг вид към „според последния прием“.
  void _editInterval(Edit edit, _Start start) {
    final current = start.current;
    final hours = life.pick([
      for (final one in [4, 6, 8, 12, 24, 5, 48])
        if (edit == Edit.sinceLast || one * 60 != current.everyMinutes) one,
    ]);
    final isMoving = start.isAway && !start.isNew;
    // Няма стари приеми, които да пази зает ден (BR6.2), и когато курсът
    // свършва преди избрания ден (К6).
    final chosenFrom = _isToday(start) ? start.at : _midnight(start.day);
    final (:day, :from, :moved) = _isNewFrom(start, chosenFrom)
        ? (day: start.day, from: chosenFrom, moved: false)
        : _freeDay(start, isMoving: isMoving);
    final isNew = _isNewFrom(start, from);
    final kind = edit == Edit.sinceLast ? Chosen.kind : Chosen.interval;
    var firstAt = switch (life.random.nextInt(12)) {
      0 => null,
      1 => from - 10 * minuteMs,
      2 when !_isToday(start) => from,
      _ => _around(from),
    };
    if (!(isMoving && _isToday(start))) {
      final suggested = _suggested(start, hours, kind, from);
      if (suggested != null && life.chance(40)) firstAt = suggested;
    }
    final isFirstValid =
        firstAt != null && firstAt >= from && firstAt > start.at;
    final isKindNew = edit == Edit.sinceLast || isNew;
    var end = isKindNew ? _noEnd : _endOf(start);
    var countFrom = current.countFrom;
    final choosesEnd = isNew || life.chance(25);
    if (choosesEnd) {
      final wall = life.clock(life.phone);
      end = _chooseEnd(wall.dateAt(isNew ? firstAt ?? from : from), day);
      if (end.count != null) countFrom = from;
    }
    final dose = _anyDose();
    final fresh = ModelVersion(
      number: _nextNumber,
      from: from,
      recordedAt: start.at,
      cancels: _upcoming(start.at),
      zone: life.phone,
      status: isNew ? PlanStatus.active : current.status,
      kind: PlanKind.sinceLast,
      everyMinutes: hours * 60,
      firstAt: firstAt,
      startsBase: true,
      hasOwnFirst: true,
      dose: dose,
      lastDate: end.lastDate,
      count: end.count,
      countFrom: countFrom,
    );
    if (isNew) _report.seen('смяна: свършило лекарство');
    _apply(
      edit,
      '${edit.label}, на $hours часа ${_when(start)}: доза $dose, '
      'първи ${life.text(firstAt)}, край ${_endText(end)}',
      _change(
        start,
        sinceLast(hours, dose: pills(dose)),
        end.draft,
        zone: life.phone,
        chosen: {kind, if (choosesEnd) Chosen.end},
        firstAt: firstAt,
      ),
      problem: isMoving && _isToday(start)
          ? ProblemCode.zoneFromToday
          : isFirstValid
          ? _emptyCourse(start, fresh)
          : ProblemCode.noFirstTime,
      movesDay: moved,
      versions: [fresh],
    );
  }

  /// BR5.6: екранът вика `change` още без първи час и получава насрочения
  /// прием, ако той е след началото на смяната.
  int? _suggested(_Start start, int hours, Chosen chosen, int from) {
    final outcome = life.schedule.change(
      life.records.set,
      _change(
        start,
        sinceLast(hours),
        const DraftNoEnd(),
        zone: life.phone,
        chosen: {chosen},
      ),
      Moment(start.at),
      life.lastOf(life.history),
    );
    final suggested = outcome.suggestedFirstAt?.ms;
    final isPlain =
        start.current.kind == PlanKind.sinceLast &&
        start.current.status == PlanStatus.active &&
        !start.isNew &&
        !life.history.any((one) => one.isOpen) &&
        !_model.isStillHidden &&
        _model.upcoming(start.at).isEmpty;
    if (isPlain) {
      final due = _model
          .forecast(life.history, start.at, start.at + 60 * dayMs)
          .dues
          .firstOrNull
          ?.at;
      final expected = due != null && due >= from ? due : null;
      _report.seen('сравнено: предложен първи час');
      if (suggested != expected) {
        life.differ(
          'предложен първи час: модел ${life.text(expected)}, '
          'пакет ${life.text(suggested)}',
        );
      }
    }
    return suggested;
  }

  void _toClock(_Start start) {
    if (start.isNew) return;
    final wall = life.clock(life.phone);
    final times = life
        .pick([
          ['9:00'],
          ['8:00', '20:00'],
          ['6:30', '14:00', '22:00'],
        ])
        .map(hour)
        .toList();
    var (:day, :from, :moved) = _freeDay(start, isMoving: start.isAway);
    // Q14 в BR6.4: новите часове за днес са минали, а по стария график днес
    // още има прием.
    if (_isToday(start) &&
        !moved &&
        times.every((one) => wall.momentOf(day, one) <= start.at)) {
      final hasOld = _model
          .withoutUpcoming(start.at)
          .forecast(life.history, start.at, start.at + 3 * dayMs)
          .dues
          .any((one) => wall.dateAt(one.at) == day);
      if (hasOld) {
        do {
          day = day.addDays(1);
        } while (_isBusy(day, isMoving: start.isAway));
        from = _midnight(day);
        moved = true;
      }
    }
    final dose = _anyDose();
    _apply(
      Edit.clock,
      '${Edit.clock.label} ${times.join(', ')} ${_when(start)}: доза $dose',
      _change(
        start,
        clock([for (final one in times) '$one'], dose: pills(dose)),
        const DraftNoEnd(),
        zone: life.phone,
        chosen: {Chosen.kind, Chosen.times},
      ),
      problem: start.isAway && _isToday(start)
          ? ProblemCode.zoneFromToday
          : null,
      movesDay: moved,
      versions: [
        ModelVersion(
          number: _nextNumber,
          from: from,
          recordedAt: start.at,
          cancels: _upcoming(start.at),
          zone: life.phone,
          status: _statusAfter(start),
          kind: PlanKind.clock,
          everyMinutes: 0,
          times: times,
          dose: dose,
        ),
      ],
    );
  }

  void _toEveryHours(_Start start) {
    if (start.isNew) return;
    final wall = life.clock(life.phone);
    final hours = life.pick([6, 8, 12, 12, 24, 48, 5, 36]);
    final time = LocalTime(life.random.nextInt(24), life.pick([0, 30]));
    final dose = _anyDose();
    final isElapsed = 24 % hours != 0 && hours != 48;
    var (:day, from: _, :moved) = _freeDay(start, isMoving: start.isAway);
    var from = wall.momentOf(day, time);
    if (_isToday(start) && !moved && from <= start.at) {
      day = day.addDays(1);
      from = wall.momentOf(day, time);
    }
    ModelVersion versionFrom(int from) => ModelVersion(
      number: _nextNumber,
      from: from,
      recordedAt: start.at,
      cancels: _upcoming(start.at),
      zone: life.phone,
      status: _statusAfter(start),
      kind: isElapsed ? PlanKind.elapsedHours : PlanKind.fixedHours,
      everyMinutes: hours * 60,
      firstAt: from,
      dose: dose,
      times: [
        for (var one = 0; one < max(1, 24 ~/ hours); one++)
          LocalTime((time.hour + one * hours) % 24, time.minute),
      ],
    );
    // BR3.5: не по-рано от новия интервал след последния звънял прием.
    final rang = [
      for (final one in life.history)
        if (one.key != null) one.plannedAt,
    ];
    if (rang.isNotEmpty) {
      final last = rang.reduce(max);
      while (_model.distance(last, from, versionFrom(from)) < hours * hourMs) {
        day = day.addDays(1);
        from = wall.momentOf(day, time);
      }
    }
    _apply(
      Edit.everyHours,
      '${Edit.everyHours.label}, през $hours часа, първи $time '
      '${_when(start)}: доза $dose',
      _change(
        start,
        everyHours(hours, '$time', dose: pills(dose)),
        const DraftNoEnd(),
        zone: life.phone,
        chosen: {Chosen.kind, Chosen.interval, Chosen.times},
      ),
      problem: start.isAway && _isToday(start)
          ? ProblemCode.zoneFromToday
          : null,
      movesDay: moved,
      versions: [versionFrom(from)],
    );
  }

  // Състояние

  void pauseOrResume() {
    if (_model.isStillHidden) return;
    final current = _model.effective(life.now + 1000);
    if (current.status == PlanStatus.stopped) return;
    if (current.status == PlanStatus.active) {
      if (_isFinished(current, life.now)) return;
      if (life.chance(15)) return _stop(current);
      return _setStatus(PlanStatus.paused, '„Пауза“', (firstAt: null));
    }
    final isSinceLast = current.kind == PlanKind.sinceLast;
    var firstAt = isSinceLast && life.chance(60)
        ? _around(life.now) - (life.chance(10) ? 40 * hourMs : 0)
        : null;
    // Във всяка четвърта редица е въведен същият час, щом още не е минал
    // (BR5.5): случайният избор рядко го уцелва.
    final same = current.firstAt;
    if (life.seed % 4 == 3 &&
        firstAt != null &&
        same != null &&
        same > life.now + 1000) {
      firstAt = same;
      _report.seen('„Продължи“ със същия първи час');
    }
    _setStatus(
      PlanStatus.active,
      firstAt == null && isSinceLast
          ? '„Продължи“ без първи час'
          : '„Продължи“',
      (firstAt: firstAt),
    );
  }

  /// Докато прием чака, краят става днес или утре: новият му час често е след
  /// последния ден и той отпада (К6). Невярно, когато не може.
  bool endSoon() {
    final at = life.now + 1000;
    final current = _model.effective(at);
    if (_model.isStillHidden ||
        current.kind != PlanKind.sinceLast ||
        current.status != PlanStatus.active ||
        _isFinished(current, at)) {
      return false;
    }
    final last = life
        .clock(current.zone)
        .dateAt(at)
        .addDays(life.pick([0, 0, 0, 1]));
    // Край преди ден 1, когато прием е отбелязан предварително, е отделен
    // въпрос (7001340): пакетът смята курса за свършил още в последния ден.
    final first = current.firstAt;
    if (first != null && life.clock(current.zone).dateAt(first).isAfter(last)) {
      return false;
    }
    _editSame(
      Edit.end,
      (
        from: const FromToday(),
        day: life.clock(life.phone).dateAt(at),
        at: at,
        current: current,
        isNew: false,
        isAway:
            life.clock(life.phone).offsetAt(at) !=
            life.clock(current.zone).offsetAt(at),
      ),
      chosenEnd: (
        draft: DraftDate(lastDate: last),
        lastDate: last,
        count: null,
      ),
    );
    return true;
  }

  /// Чакащ прием минава през две нови основи (BR5.7): „Пауза“, друг интервал
  /// от утре и „Продължи“ с първи час, в който важи вече вторият. Случайният
  /// избор не стига дотук, докато приемът още чака. Невярно, когато не може.
  bool resumeBeyondUpcoming() {
    final at = life.now + 1000;
    final current = _model.effective(at);
    if (_model.isStillHidden ||
        current.kind != PlanKind.sinceLast ||
        current.status != PlanStatus.active ||
        _isFinished(current, at)) {
      return false;
    }
    _setStatus(PlanStatus.paused, '„Пауза“', (firstAt: null));
    final changedAt = life.now + 1000;
    final today = life.clock(life.phone).dateAt(changedAt);
    final paused = _model.effective(changedAt);
    _editInterval(Edit.interval, (
      from: const FromTomorrow(),
      day: today.addDays(1),
      at: changedAt,
      current: paused,
      isNew: false,
      isAway:
          life.clock(life.phone).offsetAt(changedAt) !=
          life.clock(paused.zone).offsetAt(changedAt),
    ));
    final coming = _model.upcoming(life.now + 1000).firstOrNull;
    if (coming?.firstAt case final first?) {
      final minutes = life.pick([0, 0, 1, 90]);
      _setStatus(PlanStatus.active, '„Продължи“', (
        firstAt: first + minutes * minuteMs,
      ));
      _report.seen('чакащ прием пред две нови основи');
    }
    return true;
  }

  /// Въвежда първи час, когато планът го чака; невярно, когато не го чака.
  bool enterFirstTime() {
    if (_model.isStillHidden) return false;
    final waits = _model
        .forecast(life.history, life.now + 1000, life.now + 5 * dayMs)
        .needsFirstTime;
    if (!waits) return false;
    _setStatus(null, 'първи час', (firstAt: _around(life.now)));
    return true;
  }

  void _stop(ModelVersion current) {
    final at = life.now + 1000;
    _apply(
      null,
      '„Спри“',
      StopPlan(plan: life.plan, phoneZone: life.phoneZone),
      versions: [
        current.rerecorded(
          _nextNumber,
          at: at,
          from: at,
          status: PlanStatus.stopped,
          cancels: _upcoming(at),
        ),
      ],
    );
  }

  /// „Пауза“, „Продължи“ и въведен първи час: нова действаща версия, а
  /// предстоящата се записва пак (BR6.8). Без [status] то остава същото.
  void _setStatus(PlanStatus? status, String what, ({int? firstAt}) entered) {
    final at = life.now + 1000;
    final current = _model.effective(at);
    final firstAt = entered.firstAt;
    final isSinceLast = current.kind == PlanKind.sinceLast;
    if (firstAt != null && current.lastDate != null) {
      final day = life.clock(current.zone).dateAt(firstAt);
      if (day.isAfter(current.lastDate!)) return;
    }
    // След „Продължи“ часът е празен, докато човекът не го въведе (BR5.6).
    final losesFirst =
        isSinceLast && status == PlanStatus.active && firstAt == null;
    var number = _nextNumber;
    final now = current.rerecorded(
      number++,
      at: at,
      from: at,
      status: status ?? current.status,
      firstAt: (at: losesFirst ? null : firstAt ?? current.firstAt),
      startsBase: firstAt != null,
    );
    final upcoming = [
      for (final one in _model.upcoming(at))
        one.rerecorded(
          number++,
          at: at,
          from: one.from,
          firstRecordedAt: one.firstRecordedAt,
          status: status ?? one.status,
          cancels: {one.number},
          startsBase: one.startsBase,
          hasOwnFirst: one.hasOwnFirst,
          // Само пренесеният час идва от новата действаща версия (BR6.8).
          firstAt: (
            at:
                isSinceLast &&
                    one.kind == PlanKind.sinceLast &&
                    !one.hasOwnFirst
                ? now.firstAt
                : one.firstAt,
          ),
        ),
    ];
    final plan = life.plan;
    final phoneZone = life.phoneZone;
    final first = firstAt == null ? null : Moment(firstAt);
    _report.seen(what);
    _apply(
      null,
      '$what${firstAt == null ? '' : ' ${life.text(firstAt)}'}',
      switch (status) {
        PlanStatus.paused => PausePlan(plan: plan, phoneZone: phoneZone),
        null => SetFirstTime(plan: plan, firstAt: first!, phoneZone: phoneZone),
        _ => ResumePlan(plan: plan, firstAt: first, phoneZone: phoneZone),
      },
      problem: firstAt != null && firstAt <= at
          ? ProblemCode.noFirstTime
          : null,
      versions: [now, ...upcoming],
    );
  }

  // Записване и сравнение

  void _apply(
    Edit? edit,
    String what,
    PlanChange change, {
    ProblemCode? problem,
    bool? movesDay,
    required List<ModelVersion> versions,
  }) {
    life.now += 1000;
    final now = Moment(life.now);
    final plans = life.records.set;
    final all = life.lastOf(life.history);
    final outcome = life.schedule.change(plans, change, now, all);
    final codes = _codes(outcome.problems);
    life.note(codes.isEmpty ? what : '$what: отказ $codes');
    final checked = life.schedule.check(plans, change, now, all);
    if (_codes(checked) != codes) life.differ('check: ${_codes(checked)}');
    _sameWithNeeded(change, all);
    if (outcome.problems.isNotEmpty) {
      if (!outcome.problems.any((one) => one.code == problem)) {
        life.differ('проблем: модел ${problem?.name ?? 'няма'}, пакет $codes');
      }
      _report.seen('отказ: ${problem!.name}');
      return;
    }
    if (problem != null) life.differ('записва се въпреки ${problem.name}');
    final preview = life.schedule.preview(plans, change, now, all);
    final stored = outcome.records.whereType<PlanVersion>().toList()
      ..sort((a, b) => a.effectiveFrom.ms.compareTo(b.effectiveFrom.ms));
    final before = _model.versions.length;
    life.records.append(outcome.records);
    _model.versions.addAll(versions);
    for (final (index, one) in stored.indexed) {
      life.versionIds[before + 1 + index] = one.id;
    }
    _sameVersions(versions, stored);
    if (movesDay != null && movesDay != outcome.movedToNextDay) {
      life.differ('минава за друг ден: модел $movesDay');
    }
    if (edit != null) {
      _report.seen('смяна: ${edit.label}');
      _samePreview(preview, versions.first);
    }
    life.compare();
  }

  /// К6: повече приеми от нужните не променят отговора и при промяна.
  void _sameWithNeeded(PlanChange change, LastIntakes all) {
    final plans = life.records.set;
    final now = Moment(life.now);
    final needed = neededIntakes(
      plans,
      all.intakes,
      life.zones,
      from: life.now,
      forChange: true,
    );
    if (needed.intakes.length == all.intakes.length) return;
    _report.seen('сравнено: промяна само с приемите по К6');
    Schedule fresh() =>
        life.create(zones: life.zones, ids: Ids(life.ids.count));
    final outcome = fresh().change(plans, change, now, all);
    final other = fresh().change(plans, change, now, needed);
    if (outcome != other) {
      life.differ(
        'промяната е друга само с приемите по К6: ${_textOf(outcome)}, '
        'а с тях ${_textOf(other)}',
      );
    }
    _sameShown(
      fresh().preview(plans, change, now, all),
      fresh().preview(plans, change, now, needed),
    );
  }

  /// Прегледът с всички приеми и само с нужните по К6.
  void _sameShown(IntakeForecast all, IntakeForecast needed) {
    if (all == needed) return;
    final last = all.intakes.firstOrNull;
    final isOnlyLastOldMissing =
        last != null &&
        last.plannedAt.ms < life.now - 5 * dayMs &&
        all.notComputed.length == needed.notComputed.length &&
        all.intakes.length == needed.intakes.length + 1 &&
        needed.intakes.indexed.every(
          (one) => one.$2 == all.intakes[one.$1 + 1],
        );
    if (!isOnlyLastOldMissing) {
      String line(IntakeForecast of) =>
          of.intakes.map((one) => life.text(one.plannedAt.ms)).join(', ');
      life.differ(
        'прегледът е друг само с приемите по К6: [${line(all)}], '
        'а с тях [${line(needed)}]',
      );
    }
    _report.gap(
      SinceLastGap.lastOldNotGiven.label,
      life.describe('с приемите по К6 го няма ${life.text(last.plannedAt.ms)}'),
    );
  }

  String _textOf(ChangeOutcome one) => one.problems.isNotEmpty
      ? 'отказ ${one.problems.map((one) => one.code.name).join(', ')}'
      : 'начало ${life.text(one.effectiveFrom?.ms)}, '
            'предложен час ${life.text(one.suggestedFirstAt?.ms)}, '
            'местят се ${one.affectedPlans.length}, '
            'записи ${one.records.length}';

  void _sameVersions(List<ModelVersion> expected, List<PlanVersion> stored) {
    String line(
      int from,
      PlanStatus status,
      int? firstAt,
      String zone,
      LocalDate? lastDate,
    ) =>
        'от ${life.text(from)} ${status.name}, първи ${life.text(firstAt)}, '
        '$zone, край ${lastDate ?? 'няма'}';
    final wanted = [
      for (final one in expected)
        line(
          one.from,
          one.status,
          one.kind == PlanKind.sinceLast ? one.firstAt : null,
          one.zone,
          one.lastDate,
        ),
    ].join('; ');
    final got = [
      for (final one in stored)
        line(
          one.effectiveFrom.ms,
          one.status,
          switch (_phaseOf(one).rule) {
            SinceLastRule(:final countFrom) => countFrom?.ms,
            _ => null,
          },
          one.zone.value,
          switch (_phaseOf(one).end) {
            DaysEnd(:final lastDate) => lastDate,
            DateEnd(:final lastDate) => lastDate,
            _ => null,
          },
        ),
    ].join('; ');
    if (wanted != got) life.differ('версии: модел $wanted\n     пакет $got');
    // Коя от новите версии носи отмяната, правилата не казват.
    final cancelled = {for (final one in expected) ...one.cancels};
    final marked = {
      for (final one in stored) ...one.cancels.map(life.numberOf),
    };
    if (cancelled.length != marked.length || !cancelled.containsAll(marked)) {
      life.differ('отменени: модел $cancelled, пакет $marked');
    }
  }

  static IntakePhase _phaseOf(PlanVersion version) =>
      version.timetable!.phases.single as IntakePhase;

  /// BR7.5: последният стар прием преди първия нов и първите два нови, ако
  /// всеки се взима в часа си.
  void _samePreview(IntakeForecast given, ModelVersion first) {
    if (_model.isStillHidden || first.status != PlanStatus.active) return;
    final (:dues, :gaps) = _onTime(first.number);
    final isNew = {
      for (final one in dues) one: one.version.number >= first.number,
    };
    final fresh = dues.where((one) => isNew[one]!).take(2).toList();
    final firstNew = fresh.firstOrNull?.at ?? never;
    final old = [
      for (final one in dues)
        if (!isNew[one]! && one.at < firstNew) (one.at, one.version.dose),
      for (final one in life.history)
        if (one.key != null && !one.isOpen && one.plannedAt < firstNew)
          (one.plannedAt, _model.version(one.version!).dose),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final wanted = [
      ...old.reversed.take(1),
      for (final one in fresh) (one.at, one.version.dose),
    ];
    final got = [
      for (final one in given.intakes)
        (one.plannedAt.ms, SinceLastLife.doseOf(one)),
    ];
    _report.seen('сравнено: преглед');
    // От два стари в един и същ час правилото не избира кой е последният.
    final last = old.lastOrNull;
    if (last != null &&
        old.any((one) => one.$1 == last.$1 && one == got.firstOrNull)) {
      wanted[0] = got.first;
    }
    if ('$wanted' == '$got') return;
    if (fresh.isEmpty && got.isEmpty) {
      return _report.gap(
        SinceLastGap.previewWithoutNew.label,
        life.describe('преглед: пакетът не дава нищо'),
      );
    }
    String line(List<(int, int)> all) =>
        all.map((one) => '${life.text(one.$1)} x${one.$2}').join(', ');
    life.differ(
      'преглед: модел [${line(wanted)}], пакет [${line(got)}]',
      unclear: gaps,
    );
  }

  /// Приемите от сега нататък, всеки взет в часа си, до втория по нова версия.
  ({List<ModelDue> dues, Set<SinceLastGap> gaps}) _onTime(int firstNew) {
    final history = [...life.history];
    final dues = <ModelDue>[];
    final gaps = <SinceLastGap>{};
    var now = life.now;
    var fresh = 0;
    for (var step = 0; step < 200 && fresh < 2; step++) {
      final forecast = _model.forecast(history, now, now + 40 * dayMs);
      gaps.addAll(forecast.gaps);
      // Отпадналият вече не е прием и в прегледа (К6).
      history.removeWhere(forecast.dropped.contains);
      final due = forecast.dues.firstOrNull;
      if (due == null) break;
      now = max(now, due.at);
      history
        ..remove(due.open)
        ..add(
          ModelIntake(
            key: due.open?.key ?? 'в часа си, $step',
            version: due.version.number,
            plannedAt: due.at,
            state: IntakeState.taken,
            takenAt: due.at,
            // Записан е след промяната, която се преглежда (BR5.5).
            recordedAt: now + 1,
            ordinal: due.open?.ordinal,
          ),
        );
      now++;
      dues.add(due);
      if (due.version.number >= firstNew) fresh++;
    }
    return (dues: dues, gaps: gaps);
  }
}
