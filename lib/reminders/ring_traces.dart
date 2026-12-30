import 'dart:math';

import 'package:schedule/schedule.dart';

import '../app_ports.dart';
import '../diagnostics/diagnostics.dart';
import '../first_ring/first_ring.dart';
import 'intakes.dart';
import 'ring_press.dart';

/// Закъснение на първото звънене, над което остава `ringLate` (BR8.3).
const _lateMs = 60 * 1000;

/// Телефонът е бил изключен, когато е трябвало да звъни (NFR15.3).
const _afterBoot = 'afterBoot';

/// Кодовете на звънене от К5; само те влизат в дневника.
const _ringCodes = {
  'vibrateOnly',
  'notificationOnly',
  'soundFailed',
  'notShown',
  _afterBoot,
  'backupUsed',
};

/// Кодовете за грешки, които вижда само Ringer: стават събитие от същия вид.
const _errorKinds = {
  'wakeTimeout': DiagnosticKind.wakeTimeout,
  'wakeFailed': DiagnosticKind.wakeFailed,
  'pressFailed': DiagnosticKind.pressFailed,
};

/// Следа от едно звънене (К5).
final class RingTrace {
  const RingTrace({
    required this.id,
    required this.occurredAt,
    required this.code,
    this.intakeKey,
    this.attempt,
    this.plannedAt,
    this.actualAt,
  });

  factory RingTrace.fromJson(JsonMap json) => switch (json) {
    {
      'ringTraceId': final int id,
      'occurredAt': final int occurredAt,
      'code': final String code,
    } =>
      RingTrace(
        id: id,
        occurredAt: occurredAt,
        code: code,
        intakeKey: json['intakeKey'] as String?,
        attempt: json['attempt'] as int?,
        plannedAt: json['plannedAt'] as int?,
        actualAt: json['actualAt'] as int?,
      ),
    _ => throw const FormatException('Сгрешена следа.'),
  };

  final int id;
  final int occurredAt;
  final String code;
  final String? intakeKey;
  final int? attempt;
  final int? plannedAt;

  /// null, когато не е звъннало.
  final int? actualAt;
}

/// Какво влиза в дневника и докъде следите могат да се махнат.
typedef TraceReport = ({List<DiagnosticEvent> events, int dropUpTo});

/// Сравнява следите с приемите (BR8.3).
///
/// [before] е записът отпреди това събуждане: прием, който вече е чакал или има
/// ред, е звънял при по-ранно четене. Следите на чакащ прием, който още не е
/// звъннал, остават при Ringer: чак на границата се знае дали е недошъл.
/// [presses] са новите натискания, от които е станал [after].
TraceReport reportTraces(
  List<RingTrace> traces, {
  required List<RingPress> presses,
  required FirstRing before,
  required FirstRing after,
  required UtcOffset offsetAt,
}) {
  final events = <DiagnosticEvent>[];
  final byIntake = <String, List<RingTrace>>{};
  final generalRings = <int>[];
  var dropUpTo = traces.fold(0, (last, trace) => max(last, trace.id));
  for (final trace in traces) {
    if (_errorKinds[trace.code] case final kind?) {
      events.add(DiagnosticEvent(occurredAt: trace.occurredAt, kind: kind));
    } else if (trace.intakeKey case final key?) {
      (byIntake[key] ??= []).add(trace);
    } else if (trace.actualAt case final actualAt?) {
      generalRings.add(actualAt);
      // Приемите от този период още не са проверени: „няма отговор“ може да
      // дойде при следващото четене.
      if (actualAt > after.checkedUntil) {
        dropUpTo = min(dropUpTo, trace.id - 1);
      }
    }
  }
  for (final MapEntry(:key, value: own) in byIntake.entries) {
    if (_hasRungBefore(key, own, before)) continue;
    final first = own.where((trace) => trace.actualAt != null).firstOrNull;
    if (first != null) {
      if (_isLate(first)) events.add(_event(DiagnosticKind.ringLate, first));
    } else if (after.waitFor(key) != null) {
      dropUpTo = min(dropUpTo, own.first.id - 1);
    } else if (after.entriesFor(key).lastOrNull?.state ==
        IntakeState.noAnswer) {
      events.add(_event(DiagnosticKind.ringMissing, own.last));
    }
  }
  final startedAt = {
    for (final press in presses)
      if (press.elapsedMs case final elapsedMs?)
        press.pressNumber: press.pressedAt - elapsedMs,
  };
  final intakes = Intakes(after, offsetAt);
  for (final entry in _silent(before, after, traced: byIntake.keys.toSet())) {
    final plannedAt = entry.plannedAt;
    final limitAt = _limitOf(entry, intakes);
    if (generalRings.any((at) => plannedAt <= at && at < limitAt)) continue;
    final phoneStartedAt = startedAt[entry.pressNumber];
    events.add(
      DiagnosticEvent(
        occurredAt: entry.recordedAt,
        kind: DiagnosticKind.ringMissing,
        plannedAt: plannedAt,
        technicalCode: phoneStartedAt != null && phoneStartedAt > plannedAt
            ? _afterBoot
            : null,
      ),
    );
  }
  return (events: events, dropUpTo: dropUpTo);
}

/// Границата на прием с ред. Редът е минал през BR5.3, затова името и датата
/// му съществуват; пробата маха името заедно с редовете му.
int _limitOf(IntakeEntry entry, Intakes intakes) => movedTo(
  intakes.intakeFor(IntakeKey.tryParse(entry.intakeKey)!)!,
  entry.plannedAt,
).limitAt;

/// Приемите, които са стигнали границата без нито една своя следа: телефонът
/// изобщо не е пуснал приложението или е звънял общият екран.
Iterable<IntakeEntry> _silent(
  FirstRing before,
  FirstRing after, {
  required Set<String> traced,
}) sync* {
  for (final entry in after.entries) {
    final key = entry.intakeKey;
    if (traced.contains(key) ||
        before.waitFor(key) != null ||
        before.entriesFor(key).isNotEmpty ||
        after.entriesFor(key).any((e) => e.state != IntakeState.noAnswer)) {
      continue;
    }
    yield entry;
  }
}

/// Дали приемът е звънял при по-ранно четене, чиито следи вече ги няма.
bool _hasRungBefore(String key, List<RingTrace> own, FirstRing before) {
  // Първият опит е тук, или е останал неуспешен опит, прочетен и преди.
  final isFromStart = own.any(
    (trace) =>
        trace.code != _afterBoot &&
        (trace.attempt == 1 ||
            trace.actualAt == null && trace.occurredAt <= before.checkedUntil),
  );
  return !isFromStart &&
      (before.waitFor(key) != null || before.entriesFor(key).isNotEmpty);
}

bool _isLate(RingTrace trace) {
  final plannedAt = trace.plannedAt;
  return plannedAt != null && trace.actualAt! - plannedAt > _lateMs;
}

DiagnosticEvent _event(DiagnosticKind kind, RingTrace trace) => DiagnosticEvent(
  occurredAt: trace.occurredAt,
  kind: kind,
  plannedAt: trace.plannedAt,
  actualAt: trace.actualAt,
  technicalCode: _ringCodes.contains(trace.code) ? trace.code : null,
);
