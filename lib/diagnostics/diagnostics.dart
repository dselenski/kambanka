import 'dart:convert';

import '../app_ports.dart';

/// Видовете събития в дневника за грешки, които U1 пише (К5).
enum DiagnosticKind {
  ringLate,
  ringMissing,
  mapRejected,
  pressFailed,
  wakeTimeout,
  wakeFailed,
  unhandledError,
}

/// Едно събитие. Няма поле за свободен текст, име или ключ на прием (BR8.2).
final class DiagnosticEvent {
  const DiagnosticEvent({
    required this.occurredAt,
    required this.kind,
    this.plannedAt,
    this.actualAt,
    this.technicalCode,
  });

  /// Необработена грешка: само видът ѝ и мястото, без съобщението, защото в
  /// него може да има име.
  DiagnosticEvent.error(Object error, {required String place, required int at})
    : this(
        occurredAt: at,
        kind: DiagnosticKind.unhandledError,
        technicalCode: '${error.runtimeType}@$place',
      );

  final int occurredAt;
  final DiagnosticKind kind;
  final int? plannedAt;
  final int? actualAt;
  final String? technicalCode;
}

/// Дневникът за грешки: единственият вход към `diagnostics.jsonl` (К5).
class Diagnostics {
  Diagnostics({
    required this._files,
    required this._clock,
    required this._appVersion,
  });

  static const fileName = 'diagnostics.jsonl';
  static const _day = 24 * 60 * 60 * 1000;
  static const _keepMs = 14 * _day;
  static const _keepBytes = 1024 * 1024;

  /// Код от списък: имена на латиница, без интервали и друг текст.
  static final _code = RegExp(r'^[A-Za-z0-9_<>?@]{1,80}$');

  final DataFiles _files;
  final PhoneClock _clock;
  final String _appVersion;
  Future<void> _last = Future.value();

  /// Добавя събитията и маха старите. Връща false, когато записът не е станал;
  /// действието, което е извикало дневника, продължава (NFR15.6).
  ///
  /// Събитие, което вече е записано, не се добавя втори път.
  Future<bool> record(List<DiagnosticEvent> events) {
    if (events.isEmpty) return Future.value(true);
    final result = _last.then((_) => _append(events));
    _last = result;
    return result;
  }

  Future<bool> _append(List<DiagnosticEvent> events) async {
    try {
      final now = _clock.now();
      final rows = _readRows(await _files.read(fileName));
      final known = rows.map(_identity).toSet();
      for (final event in events) {
        final row = _row(event);
        if (known.add(_identity(row))) rows.add(row);
      }
      // Момент, който е с повече от ден напред, е от преместен часовник.
      rows.removeWhere((row) {
        final age = now - (row['occurredAt']! as int);
        return age > _keepMs || age < -_day;
      });
      await _files.replace(fileName, _newest(rows));
      return true;
    } on Exception {
      return false;
    }
  }

  JsonMap _row(DiagnosticEvent event) {
    final code = event.technicalCode;
    return {
      'occurredAt': event.occurredAt,
      'kind': event.kind.name,
      'plannedAt': event.plannedAt,
      'actualAt': event.actualAt,
      'technicalCode': code == null || _code.hasMatch(code) ? code : 'invalid',
      'appVersion': _appVersion,
    };
  }

  /// Скъсан или чужд ред се прескача и отпада при този запис.
  static List<JsonMap> _readRows(String? content) => [
    for (final line in const LineSplitter().convert(content ?? ''))
      ?_tryRow(line),
  ];

  static JsonMap? _tryRow(String line) {
    try {
      final row = jsonDecode(line);
      return row is JsonMap && row['occurredAt'] is int ? row : null;
    } on FormatException {
      return null;
    }
  }

  static Object _identity(JsonMap row) => (
    row['occurredAt'],
    row['kind'],
    row['plannedAt'],
    row['actualAt'],
    row['technicalCode'],
  );

  /// Последните редове, които се побират в границата.
  static String _newest(List<JsonMap> rows) {
    final kept = <String>[];
    var bytes = 0;
    for (final row in rows.reversed) {
      final line = '${jsonEncode(row)}\n';
      bytes += utf8.encode(line).length;
      if (bytes > _keepBytes) break;
      kept.add(line);
    }
    return kept.reversed.join();
  }
}
