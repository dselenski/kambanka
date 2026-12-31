import 'dart:math';

import '../model/forecast.dart';
import '../model/keys.dart';
import '../model/last_intakes.dart';
import '../model/records.dart';
import '../model/timetable.dart';
import '../time/dates.dart';
import '../time/zone_gap.dart';
import 'engine.dart';
import 'planned.dart';
import 'sequences.dart';
import 'since_last.dart';
import 'timeline.dart';

/// Следващите приеми на промяна, сякаш всеки е взет в часа си (BR7.5).
final class PreviewFinder {
  PreviewFinder(this.engine, this.fresh, this.now)
    : lines = [
        for (final one in engine.lines)
          if (one.versions.any((info) => fresh.contains(info.version.id))) one,
      ];

  final RulesEngine engine;
  final Set<PlanVersionId> fresh;
  final Moment now;
  final List<PlanTimeline> lines;

  final _reasons = <NotComputed>{};

  bool _isFresh(VersionInfo info) => fresh.contains(info.version.id);

  IntakeForecast find() {
    final isNew = lines.every((one) => one.versions.every(_isFresh));
    if (isNew) return _forecast(_simulate(engine, 3));

    // При „според последния прием“ следващият зависи от стария: той се взима в
    // часа си, преди да се търсят новите.
    final old = {
      for (final line in lines) ...{
        for (final one in _known([line], () => _oldOfOtherKind(line)))
          one.key: one,
        for (final one in _known([line], () => _oldSinceLast(line)))
          one.key: one,
      },
    }.values.toList();
    final found = _simulate(engine.withEntries([...old.map(_taken)]), 2);
    // Курсът свършва по стария график: има само стар прием.
    if (found.isEmpty && (_reasons.isNotEmpty || !lines.every(_isBounded))) {
      return _forecast(const []);
    }
    final before = found.isEmpty ? _afterOld() : found.first.plannedAt;
    final groups = {for (final one in lines) ?engine.groupOf(one.id)};
    final last =
        [
          ...old,
          for (final line in lines)
            ..._known([line], () => [?_lastPlanned(line, before)]),
          for (final group in groups)
            ..._known(
              lines.where(group.lines.contains),
              () => _lastRepeated(group, before),
            ),
        ].where((one) => one.plannedAt.ms < before.ms).fold<DueIntake?>(null, (
          a,
          b,
        ) {
          return a == null || b.plannedAt.ms > a.plannedAt.ms ? b : a;
        });
    return _forecast([?last, ...found]);
  }

  /// Старите приеми само допълват прегледа: в непозната зона се пропускат, а
  /// плановете [of] получават причина (NFR7.11).
  List<DueIntake> _known(
    Iterable<PlanTimeline> of,
    Iterable<DueIntake> Function() compute,
  ) {
    try {
      return compute().toList();
    } on ZoneGap catch (gap) {
      for (final one in of) {
        _reasons.add(
          NotComputed(plan: one.id, reason: RulesEngine.reasonOf(gap)),
        );
      }
      return const [];
    }
  }

  /// Чакащите, които промяната мести на нов час (BR6.3).
  Iterable<DueIntake> _movedOpen(RulesEngine rules, PlanTimeline line) => rules
      .openOf(rules.line(line.id))
      .where((one) => fresh.contains(one.version) && one.plannedAt.ms > now.ms);

  /// Те са сред новите, затова не са и последният стар.
  late final _moved = {
    for (final line in lines)
      for (final one in _movedOpen(engine, line)) one.key,
  };

  IntakeForecast _forecast(List<DueIntake> intakes) =>
      IntakeForecast(intakes: intakes, notComputed: _reasons.toList());

  /// Началото на новата версия.
  Moment _freshFrom(PlanTimeline line) =>
      line.versions.firstWhere(_isFresh).start;

  /// Без нов прием: два дни след новото начало и след всеки отговорен
  /// предварително. Дотогава свършва и повторението, започнато по стария график
  /// (BR5.3, BR7.4).
  Moment _afterOld() => Moment(
    [
          for (final line in lines) ...[
            _freshFrom(line).ms,
            for (final one in line.byKey.values) ?one.plannedAt?.ms,
          ],
        ].reduce(max) +
        2 * dayMs,
  );

  /// Дали новата версия е активна и има край.
  bool _isBounded(PlanTimeline line) {
    final version = line.versions.lastWhere(_isFresh).version;
    return version.status == PlanStatus.active &&
        switch (version.timetable) {
          Timetable(repeats: false, phases: [..., IntakePhase(:final end)]) =>
            end is CountEnd || end is DayEnd,
          _ => false,
        };
  }

  /// Взет в часа си и записан след промяната: иначе не би местил новия първи
  /// час (BR5.5).
  LastIntake _taken(DueIntake one) => LastIntake(
    plan: one.key.plan,
    key: one.key,
    version: one.version,
    plannedAt: one.plannedAt,
    state: Taken(takenAt: one.plannedAt),
    recordedAt: Moment(max(one.plannedAt.ms, now.ms + 1)),
  );

  /// Първите [count] нови приема, един след друг.
  List<DueIntake> _simulate(RulesEngine start, int count) {
    var rules = start;
    final found = <DueIntake>[];
    while (found.length < count) {
      DueIntake? first;
      for (final line in lines) {
        final from = _freshFrom(line).ms - 1;
        for (final one in [
          ..._movedOpen(rules, line),
          ...rules.firstAfter(
            rules.line(line.id),
            Moment(from > now.ms ? from : now.ms),
            only: fresh,
            explain: (line, reason) =>
                _reasons.add(NotComputed(plan: line.id, reason: reason)),
          ),
        ]) {
          if (first == null || one.plannedAt.ms < first.plannedAt.ms) {
            first = one;
          }
        }
      }
      if (first == null) break;
      found.add(first);
      rules = rules.withEntries([_taken(first)]);
    }
    return found;
  }

  /// Приемите по стария график „според последния прием“ преди новата версия,
  /// ако всеки е взет в часа си. Чакащ, който не е сметнат за взет, би спрял
  /// броенето. При край по брой са всички, иначе стигат първите и последният.
  Iterable<DueIntake> _oldSinceLast(PlanTimeline line) sync* {
    final open = _oldDue(engine, line);
    if (open == null) return;
    final first = _dueIntake(line, open);
    yield first;
    // Чакащият може да е по-стар от сегашния интервал: оттук се брои по него.
    final next = _oldDue(engine.withEntries([_taken(first)]), line);
    if (next == null) return;
    final steps = next.steps;
    final hasCount = line.versions.any(
      (one) => switch (one.version.timetable?.phases) {
        [..., IntakePhase(end: CountEnd())] => true,
        _ => false,
      },
    );
    for (final step
        in hasCount ? Iterable<int>.generate(steps + 1) : {0, steps}) {
      yield _dueIntake(line, next, step);
    }
  }

  /// Следващият по стара версия и колко още идват след него преди новата.
  ({SinceLastDue due, int steps})? _oldDue(
    RulesEngine rules,
    PlanTimeline line,
  ) {
    final since = rules.sinceLastOf(rules.line(line.id));
    final due = since.due(notBefore: now).due;
    final until = _freshFrom(line);
    if (due == null ||
        _isFresh(due.time.info) ||
        due.time.moment.ms >= until.ms) {
      return null;
    }
    return (due: due, steps: since.stepsBefore(due, until));
  }

  DueIntake _dueIntake(
    PlanTimeline line,
    ({SinceLastDue due, int steps}) from, [
    int step = 0,
  ]) {
    final SinceLastTime(:base, :info, moment: start) = from.due.time;
    final moment = Moment(start.ms + step * base.rule.everyMinutes * minuteMs);
    return DueIntake(
      key: NumberedKey(plan: line.id, ordinal: from.due.key.ordinal + step),
      version: info.version.id,
      plannedAt: moment,
      planDate: dateOfDay(info.clock.nearDayAt(moment)),
      zone: info.version.zone,
      dose: info.sinceLast!.slot.dose,
    );
  }

  /// Приемите по стария график от друг вид, които местят първия час на новия
  /// „според последния прием“: чакащите и последният, който още ще звънне.
  Iterable<DueIntake> _oldOfOtherKind(PlanTimeline line) sync* {
    final since = line.versions.where(_isFresh).first;
    if (since.sinceLast == null) return;
    final until = since.start;
    yield* engine
        .openOf(line)
        .where(
          (one) => !fresh.contains(one.version) && one.plannedAt.ms < until.ms,
        );
    final group = engine.groupOf(line.id);
    yield* [
      ?_lastPlanned(line, until, isAwaited: true),
      if (group != null) ..._lastRepeated(group, until),
    ].where(
      (one) =>
          one.key.plan == line.id &&
          !line.byKey.containsKey(one.key) &&
          one.plannedAt.ms > now.ms &&
          one.plannedAt.ms < until.ms,
    );
  }

  /// Последният стар прием с час, и когато вече е отговорен; с [isAwaited] само
  /// онзи, който още ще звънне.
  DueIntake? _lastPlanned(
    PlanTimeline line,
    Moment before, {
    bool isAwaited = false,
  }) {
    Planned? last;
    void offer(Planned one) {
      if (one.moment.ms < before.ms &&
          !_isFresh(one.info) &&
          !_moved.contains(one.key) &&
          one.info.version.sequence == null &&
          (last == null || one.moment.ms > last!.moment.ms)) {
        last = one;
      }
    }

    if (!isAwaited) {
      // Отговорен прием остава в часа си, а чакащ минава на местения (BR1.2).
      // Отпадналият след последния ден вече не е прием (К6).
      final dropped = engine.sinceLastOf(line).dropped;
      for (final one in line.byKey.values) {
        if (dropped.contains(one.key)) continue;
        if (line.openPlanned(one) case final planned?) offer(planned);
      }
    }
    if (line.hasOwnTimes) {
      final first = isAwaited ? now : line.versions.first.start;
      final from = (before.ms / dayMs).floor() + 1;
      for (
        var bucket = from;
        bucket >= (first.ms / dayMs).floor() - 1 &&
            bucket > from - 3653 &&
            (last == null || bucket * dayMs > last!.moment.ms - 2 * dayMs);
        bucket--
      ) {
        line.on(bucket).where(line.isGiven).forEach(offer);
      }
    }
    return switch (last) {
      null => null,
      final one => DueIntake(
        key: one.key,
        version: one.info.version.id,
        slot: one.slot,
        plannedAt: one.moment,
        planDate: dateOfDay(one.day),
        setTime: one.setTime,
        zone: one.info.version.zone,
        dose: one.dose,
      ),
    };
  }

  /// Приемите на променените лекарства в последното им старо повторение, от
  /// което нещо е дошло или ще дойде преди [before].
  Iterable<DueIntake> _lastRepeated(SequenceGroup group, Moment before) {
    var found = const <DueIntake>[];
    group.lastBefore(before, (one) {
      if (!one.members.any(_isOldMember)) return false;
      final old = _oldIn(one)
          .where((due) => due.plannedAt.ms < before.ms)
          .toList();
      if (old.isNotEmpty) found = old;
      return old.isNotEmpty;
    });
    return [...found, ?_lastAnswered(group, before)];
  }

  /// Последният по час със запис: може да е от по-старо повторение, което е
  /// продължило след началото на следващото.
  DueIntake? _lastAnswered(SequenceGroup group, Moment before) {
    final entries = [
      for (final line in lines)
        if (group.lines.contains(line))
          for (final one in line.byKey.values)
            if (one.key is DatedKey &&
                one.plannedAt != null &&
                one.plannedAt!.ms < before.ms)
              one,
    ]..sort((a, b) => b.plannedAt!.ms.compareTo(a.plannedAt!.ms));
    for (final entry in entries) {
      final key = entry.key! as DatedKey;
      for (final one in group.on(dayNumber(key.date))) {
        if (!one.members.any((member) => member.key == key)) continue;
        final due = _oldIn(one).where((due) => due.key == key).firstOrNull;
        if (due != null) return due;
      }
    }
    return null;
  }

  bool _isOldMember(Member one) =>
      lines.contains(one.line) &&
      !_isFresh(one.info) &&
      !_moved.contains(one.key);

  /// Старите приеми в повторението: отговорените в часа, в който са били, а
  /// другите, сякаш всеки преди тях е взет в часа си. Като при напомнянето се
  /// чака най-късният от всички преди приема (BR5.2), а спреният не идва
  /// (BR5.3, BR6.11).
  Iterable<DueIntake> _oldIn(Repetition repetition) sync* {
    int? last;
    var isStopped = false;
    for (final (index, one) in repetition.members.indexed) {
      final entry = one.entry;
      final from = last == null
          ? repetition.start.ms
          : last + one.waitMinutes * minuteMs;
      final planned = Moment(entry?.plannedAt?.ms ?? from);
      if (entry == null) {
        if (SequenceGroup.isGone(repetition, one, planned)) continue;
        // И следващите без запис чакат него.
        isStopped = isStopped || SequenceGroup.isStopped(repetition, planned);
        if (isStopped) continue;
      }
      if (_isOldMember(one)) {
        yield DueIntake(
          key: one.key,
          version: one.info.version.id,
          slot: one.key.slot,
          plannedAt: planned,
          planDate: one.key.date,
          setTime: index == 0 ? repetition.first.setTime : null,
          zone: one.info.version.zone,
          dose: one.dose,
        );
      }
      final answered = switch (entry?.state) {
        Taken(:final takenAt) => takenAt.ms,
        Skipped() || NoAnswer() => entry!.recordedAt.ms,
        _ => planned.ms,
      };
      last = last == null ? answered : max(last, answered);
    }
  }
}
