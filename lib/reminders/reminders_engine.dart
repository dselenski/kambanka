import 'dart:async';
import 'dart:math';
import 'dart:ui' show Locale;

import 'package:schedule/schedule.dart';

import '../app_ports.dart';
import '../diagnostics/diagnostics.dart';
import '../first_ring/first_ring.dart';
import '../first_ring/first_ring_store.dart';
import '../l10n/app_localizations.dart';
import 'app_press.dart';
import 'intakes.dart';
import 'missed_notice.dart';
import 'name_change.dart';
import 'reminders.dart';
import 'ring_map.dart';
import 'ring_press.dart';
import 'ring_traces.dart';
import 'ringer_client.dart';

/// Временният запис липсва, а Ringer вече има карта от него (BR5.8).
class MissingRecordException implements Exception {
  const MissingRecordException();
}

/// Записът след новите натискания и моментът, към който е смятан.
typedef _Digest = ({FirstRing record, int now});

/// Какво е станало с промяната и записът, от който се прави новата карта; null,
/// когато старата остава.
typedef _Changed = ({ChangeResult result, _Digest? digest});

/// Единственият екземпляр на логиката (BR10.1).
///
/// Действията минават едно след друго през една опашка. Всяко обработва
/// натисканията, записва наведнъж и чак тогава дава карта (BR3.2).
class RemindersEngine implements Reminders {
  RemindersEngine(this._ports)
    : _ringer = RingerClient(_ports.phone),
      _store = FirstRingStore(_ports.files),
      _diagnostics = Diagnostics(
        files: _ports.files,
        clock: _ports.clock,
        appVersion: _ports.appVersion,
      );

  final AppPorts _ports;
  final RingerClient _ringer;
  final FirstRingStore _store;
  final Diagnostics _diagnostics;
  final _changes = StreamController<RemindersState>.broadcast();

  Future<void> _last = Future.value();

  /// Обновяване, което е в опашката, но още не е тръгнало.
  Future<String?>? _nextRefresh;
  bool _isOpening = false;

  RemindersState _state = const RemindersState();

  @override
  RemindersState get state => _state;

  @override
  Stream<RemindersState> get changes => _changes.stream;

  UtcOffset get _offsetAt => _ports.clock.offsetSecondsAt;

  @override
  Future<void> open() {
    _isOpening = true;
    return _refreshSoon();
  }

  @override
  Future<JsonMap> wake(JsonMap message) async {
    final problem = await _refreshSoon();
    return {
      'wakeId': message['wakeId'],
      'result': problem == null ? 'done' : 'failed',
      'mapVersion': ?_state.record?.lastMapVersion,
      'code': ?problem,
    };
  }

  @override
  Future<ChangeResult> save({
    required String name,
    required int hour,
    required int minute,
  }) => edit(
    (record, now, zone) => NameChange(
      name: name,
      time: LocalTime(hour, minute),
      zone: zone,
      now: now,
      offsetAt: _offsetAt,
      ids: _ports.ids,
    ).applyTo(record),
  );

  /// Сменя записа по реда на опашката, след новите натискания, и дава нова
  /// карта. [apply] получава записа, момента и зоната на телефона; null значи,
  /// че няма какво да се записва.
  Future<ChangeResult> edit(
    FirstRing? Function(FirstRing? record, int now, String zone) apply,
  ) => _change((digest) async {
    final now = digest?.now ?? _ports.clock.now();
    final record = apply(digest?.record, now, await _ringer.zone());
    if (record == null) return (result: ChangeResult.saved, digest: null);
    await _write(record);
    return (result: ChangeResult.saved, digest: (record: record, now: now));
  });

  @override
  Future<ChangeResult> notTaken(String intakeKey) => _change((digest) async {
    const failed = (result: ChangeResult.failed, digest: null);
    if (digest == null) return failed;
    final (:record, :now) = digest;
    await _write(record);
    final entry = record.entriesFor(intakeKey).lastOrNull;
    final key = IntakeKey.tryParse(intakeKey);
    final name = key == null ? null : record.nameOf(key);
    if (entry == null || name == null) return failed;
    // Приемът вече е върнат: второ докосване не прави нов ред.
    if (entry.state != IntakeState.taken) {
      return (result: ChangeResult.saved, digest: digest);
    }
    final undo = undoPress(record, name, entry, now: now, offsetAt: _offsetAt);
    return switch (await _ringer.addPress(undo)) {
      'ok' || 'alreadyAnswered' => (
        result: ChangeResult.saved,
        digest: await _digestAndWrite(),
      ),
      'noSpace' => (result: ChangeResult.noSpace, digest: null),
      _ => failed,
    };
  });

  @override
  Future<void> reportError(Object error, {required String place}) =>
      _logError(error, place);

  /// Нареждане в опашката: нищо не работи едновременно с друго.
  Future<T> _enqueue<T>(Future<T> Function() work) {
    final result = _last.then((_) => work());
    // Грешката стига до този, който чака result; опашката продължава.
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Събуждане, дошло докато друго чака реда си, се закача за него; дошло
  /// докато работи, чака още една проверка след края му.
  Future<String?> _refreshSoon() => _nextRefresh ??= _enqueue(() {
    _nextRefresh = null;
    return _guarded(_refresh);
  });

  /// Връща кода, с който обновяването се е провалило, или null.
  Future<String?> _refresh() async {
    final isOpening = _isOpening;
    _isOpening = false;
    if (isOpening) await _tryOnPhone(_ringer.hideMissed);
    final before = await _load();
    if (before == null) return _state.isUnreadable ? 'unreadable' : null;
    final digest = await _digest(before);
    await _write(digest.record);
    await _tryOnPhone(() => _moveTraces(before, digest.record));
    // В отвореното приложение пропуснатите приеми се виждат направо.
    if (!isOpening) await _showMissed(before, digest);
    return _updateMap(digest);
  }

  /// Промяна от екран: първо натисканията, после промяната, после картата (W3).
  Future<ChangeResult> _change(
    Future<_Changed> Function(_Digest? digest) apply,
  ) => _enqueue(() async {
    var result = ChangeResult.failed;
    await _guarded(() async {
      final before = await _load();
      if (_state.isUnreadable) return null;
      final digest = before == null ? null : await _digest(before);
      final _Changed changed;
      try {
        changed = await apply(digest);
      } on DataWriteException catch (error) {
        result = switch (error.problem) {
          WriteProblem.noSpace => ChangeResult.noSpace,
          WriteProblem.failed => ChangeResult.failed,
        };
        return null;
      }
      result = changed.result;
      if (before != null && digest != null) {
        // Без записана промяна следите чакат следващото обновяване.
        final after = _state.record!;
        if (!identical(after, before)) {
          await _tryOnPhone(() => _moveTraces(before, after));
        }
        await _showMissed(before, digest);
      }
      final next = changed.digest;
      return next == null ? null : _updateMap(next);
    });
    return result;
  });

  /// Всяка грешка спира само това действие: записва се и се вижда, а звъненето
  /// остава по старата карта.
  Future<String?> _guarded(Future<String?> Function() work) async {
    try {
      return await work();
    } on DataWriteException catch (error) {
      _publishProblem(error.problem);
      return switch (error.problem) {
        WriteProblem.noSpace => 'noSpace',
        WriteProblem.failed => 'writeFailed',
      };
    } catch (error) {
      await _logError(error, 'reminders');
      _publishProblem(WriteProblem.failed);
      return 'unhandledError';
    }
  }

  /// Действие, без което натисканията и картата продължават.
  Future<void> _tryOnPhone(Future<void> Function() work) async {
    try {
      await work();
    } catch (error) {
      await _logError(error, 'ringer');
    }
  }

  // Временният запис.

  /// Чете записа веднъж. Нечетим файл не се заменя и се чете пак при следващия
  /// опит (BR5.8).
  Future<FirstRing?> _load() async {
    if (_state.record case final record?) return record;
    switch (await _store.read()) {
      case FirstRingFound(:final record):
        _publish(RemindersState(isLoaded: true, record: record));
        return record;
      case FirstRingUnreadable(:final error):
        await _markUnreadable(error);
      case FirstRingAbsent():
        if ((await _ringer.state()).acceptedDataSetId == null) {
          _publish(const RemindersState(isLoaded: true));
        } else {
          await _markUnreadable(const MissingRecordException());
        }
    }
    return null;
  }

  Future<void> _markUnreadable(Object error) async {
    await _logError(error, 'firstRing');
    _publish(const RemindersState(isLoaded: true, isUnreadable: true));
  }

  Future<void> _write(FirstRing record) async {
    await _store.write(record);
    _publish(
      RemindersState(
        isLoaded: true,
        record: record,
        mapProblem: _state.mapProblem,
      ),
    );
  }

  void _publishProblem(WriteProblem? problem) => _publish(
    RemindersState(
      isLoaded: _state.isLoaded,
      isUnreadable: _state.isUnreadable,
      record: _state.record,
      mapProblem: problem,
    ),
  );

  void _publish(RemindersState state) {
    _state = state;
    _changes.add(state);
  }

  // Натисканията (W7).

  Future<_Digest> _digest(FirstRing before) async {
    final zone = await _ringer.zone();
    var record = await _takePresses(before, zone);
    final now = _ports.clock.now();
    final missed = Intakes(record, _offsetAt).missedOutsideMaps(now);
    var isChecked = true;
    if (missed.isNotEmpty) {
      isChecked = await _addNoAnswers(record, missed, now);
      record = await _takePresses(record, zone);
    }
    return (
      record: record.copyWith(
        checkedUntil: isChecked ? now : null,
        waits: Intakes(record, _offsetAt).waitsAt(now),
      ),
      now: now,
    );
  }

  Future<_Digest> _digestAndWrite() async {
    final before = _state.record!;
    final digest = await _digest(before);
    await _write(digest.record);
    await _showMissed(before, digest);
    return digest;
  }

  Future<FirstRing> _takePresses(FirstRing record, String zone) async {
    final applied = applyPresses(
      record,
      await _newPresses(record),
      zone: zone,
      offsetAt: _offsetAt,
    );
    if (applied.unknown > 0) {
      await _log(DiagnosticKind.pressFailed, 'unknownIntake');
    }
    return applied.record;
  }

  Future<List<RingPress>> _newPresses(FirstRing record) =>
      _ringer.presses(record.dataSetId, after: record.lastPressNumber);

  /// „Няма отговор“ за приеми извън всяка карта (BR4.11). Връща false, когато
  /// някое не е записано: тогава периодът се проверява пак.
  Future<bool> _addNoAnswers(
    FirstRing record,
    List<PlannedIntake> missed,
    int now,
  ) async {
    for (final intake in missed) {
      final press = noAnswerPress(record, intake, now: now);
      final result = await _ringer.addPress(press);
      if (result != 'ok' && result != 'alreadyAnswered') return false;
    }
    return true;
  }

  // Следите, дневникът и тихото известие.

  Future<void> _moveTraces(FirstRing before, FirstRing after) async {
    final traces = await _ringer.traces();
    final report = reportTraces(
      traces,
      // Приетите в новия запис: Ringer ги пази, докато не вземе картата му.
      presses: await _newPresses(before),
      before: before,
      after: after,
      offsetAt: _offsetAt,
    );
    // Незаписано събитие не се губи: следите остават за следващия път.
    if (await _diagnostics.record(report.events) &&
        traces.isNotEmpty &&
        report.dropUpTo >= traces.first.id) {
      await _ringer.dropTraces(report.dropUpTo);
    }
  }

  Future<void> _showMissed(FirstRing before, _Digest digest) async {
    final missed = missedWhileOff(before, digest.record, _offsetAt);
    if (missed.isEmpty) return;
    final notice = missedNotice(
      missed,
      now: digest.now,
      offsetAt: _offsetAt,
      texts: lookupAppLocalizations(const Locale('bg')),
    );
    await _tryOnPhone(
      () => _ringer.showMissed(title: notice.title, body: notice.body),
    );
  }

  Future<void> _log(DiagnosticKind kind, String code) => _diagnostics.record([
    DiagnosticEvent(
      occurredAt: _ports.clock.now(),
      kind: kind,
      technicalCode: code,
    ),
  ]);

  Future<void> _logError(Object error, String place) => _diagnostics.record([
    DiagnosticEvent.error(error, place: place, at: _ports.clock.now()),
  ]);

  // Картата (W4).

  /// Подава картата, най-много с едно повторение (BR3.4). След приета карта
  /// проверява още веднъж за нови натискания (BR10.1).
  Future<String?> _updateMap(_Digest digest) async {
    var code = await _applyMap(digest);
    if (code == 'olderVersion') {
      // Номерът се смята пак от приетия при Ringer.
      code = await _applyMap(digest);
    } else if (code == 'missingPresses' ||
        code == 'accepted' && (await _newPresses(digest.record)).isNotEmpty) {
      final before = _state.record!;
      final next = await _digestAndWrite();
      await _tryOnPhone(() => _moveTraces(before, next.record));
      code = await _applyMap(next);
    }
    if (code == 'accepted') {
      _publishProblem(null);
      return null;
    }
    await _log(DiagnosticKind.mapRejected, code);
    _publishProblem(
      code == 'noSpace' ? WriteProblem.noSpace : WriteProblem.failed,
    );
    return code;
  }

  Future<String> _applyMap(_Digest digest) async {
    final accepted = (await _ringer.state()).acceptedMapVersion;
    final version = max(digest.record.lastMapVersion, accepted) + 1;
    final documents = await _buildApart(
      _ports.background,
      digest.record,
      version,
      digest.now,
      _offsetAt,
    );
    final code = await _ringer.applyMap(documents);
    if (code == 'accepted') {
      try {
        await _write(digest.record.copyWith(lastMapVersion: version));
      } on DataWriteException catch (error) {
        // Картата е приета; следващият номер се смята и от този при Ringer.
        await _logError(error, 'firstRing');
      }
    }
    return code;
  }
}

/// Смята картата извън нишката на екрана. Функцията е отделна, за да не
/// тръгне с нея и връзката с телефона, която не може да мине в друга нишка.
Future<JsonMap> _buildApart(
  BackgroundWork background,
  FirstRing record,
  int mapVersion,
  int now,
  UtcOffset offsetAt,
) => background.run(
  () => buildRingDocuments(
    record: record,
    mapVersion: mapVersion,
    now: now,
    offsetAt: offsetAt,
  ),
);
