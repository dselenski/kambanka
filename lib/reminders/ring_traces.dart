import 'dart:math';

import '../app_ports.dart';
import '../diagnostics/diagnostics.dart';
import '../first_ring/first_ring.dart';

/// Закъснение на първото звънене, над което остава `ringLate` (BR8.3).
const _lateMs = 60 * 1000;

/// Кодовете на звънене от К5; само те влизат в дневника.
const _ringCodes = {
  'vibrateOnly',
  'notificationOnly',
  'soundFailed',
  'notShown',
  'afterBoot',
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
TraceReport reportTraces(
  List<RingTrace> traces, {
  required FirstRing before,
  required FirstRing after,
}) {
  final events = <DiagnosticEvent>[];
  final byIntake = <String, List<RingTrace>>{};
  for (final trace in traces) {
    if (_errorKinds[trace.code] case final kind?) {
      events.add(DiagnosticEvent(occurredAt: trace.occurredAt, kind: kind));
    } else if (trace.intakeKey case final key?) {
      (byIntake[key] ??= []).add(trace);
    }
  }
  var dropUpTo = traces.fold(0, (last, trace) => max(last, trace.id));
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
  events.addAll(_silent(before, after, traced: byIntake.keys.toSet()));
  return (events: events, dropUpTo: dropUpTo);
}

/// Приемите, които са стигнали границата без нито една следа: телефонът
/// изобщо не е пуснал приложението.
Iterable<DiagnosticEvent> _silent(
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
    yield DiagnosticEvent(
      occurredAt: entry.recordedAt,
      kind: DiagnosticKind.ringMissing,
      plannedAt: entry.plannedAt,
    );
  }
}

/// Дали приемът е звънял при по-ранно четене, чиито следи вече ги няма.
bool _hasRungBefore(String key, List<RingTrace> own, FirstRing before) {
  // Първият опит е тук, или е останал неуспешен опит, прочетен и преди.
  final isFromStart = own.any(
    (trace) =>
        trace.code != 'afterBoot' &&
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
