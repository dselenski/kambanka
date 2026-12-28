import 'package:schedule/schedule.dart';

import '../first_ring/first_ring.dart';
import '../reminders/intakes.dart';

/// Какво пише до един прием на екран 1.
enum IntakeStatus { waiting, upcoming, taken, noAnswer }

/// Ред с име и следващото му звънене; null, когато няма предстоящ прием.
typedef NameRow = ({MedicineName name, int? nextAt});

/// Ред с прием.
final class IntakeRow {
  const IntakeRow({
    required this.intake,
    required this.name,
    required this.date,
    required this.status,
    required this.hasEntries,
    this.at,
  });

  final PlannedIntake intake;
  final String name;
  final LocalDate date;
  final IntakeStatus status;

  /// Кога звъни пак, когато чака, и кога е взет, когато е взет.
  final int? at;
  final bool hasEntries;
}

/// Какво показва екран 1: чисто смятане върху записа и момента.
final class HomeRows {
  HomeRows(FirstRing record, this._now, this._offsetAt)
    : _record = record,
      _intakes = Intakes(record, _offsetAt);

  final FirstRing _record;
  final int _now;
  final UtcOffset _offsetAt;
  final Intakes _intakes;

  List<NameRow> get names => [
    for (final name in _record.names) (name: name, nextAt: _nextAt(name)),
  ];

  /// Следващият прием на името, който още няма отговор.
  int? _nextAt(MedicineName name) {
    // Обичайно началото е минало; напред е само при върнат часовник.
    final starts = name.versions
        .map((version) => version.time.fromDate)
        .reduce((a, b) => a.isAfter(b) ? b : a);
    final today = LocalDate.at(_now, _offsetAt);
    final first = starts.isAfter(today) ? starts : today;
    for (var day = 0; day < 3; day++) {
      final intake = _intakes.intakeOn(name, first.addDays(day));
      if (intake != null &&
          intake.plannedAt > _now &&
          !_intakes.isAnswered(intake, _now)) {
        return intake.plannedAt;
      }
    }
    return null;
  }

  /// Чакащите приеми, по реда, в който са настъпили.
  late final List<IntakeRow> waiting = () {
    final waits = {for (final w in _intakes.waitsAt(_now)) w.intakeKey: w};
    return [
      for (final (name, intake) in _intakes.open(_now, _now))
        if (waits[intake.intakeKey] case final wait?)
          _row(
            intake,
            name,
            IntakeStatus.waiting,
            at: _nextAttempt(wait.attemptsFrom, intake.limitAt),
          ),
    ]..sort((a, b) => a.intake.plannedAt.compareTo(b.intake.plannedAt));
  }();

  int? _nextAttempt(int attemptsFrom, int limitAt) {
    final everyMs = _record.times.retryMs;
    final started = _now < attemptsFrom
        ? 0
        : (_now - attemptsFrom) ~/ everyMs + 1;
    final next = attemptsFrom + started * everyMs;
    return next < limitAt ? next : null;
  }

  /// Останалите приеми с поне един ред, най-новият първо.
  late final List<IntakeRow> recorded = () {
    final waitingKeys = {for (final row in waiting) row.intake.intakeKey};
    final keys = {for (final entry in _record.entries) entry.intakeKey};
    return [for (final key in keys.difference(waitingKeys)) ?rowFor(key)]
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0
            ? byDate
            : b.intake.plannedAt.compareTo(a.intake.plannedAt);
      });
  }();

  /// Редът на приема или null, когато името му го няма.
  IntakeRow? rowFor(String intakeKey) {
    final waits = waiting.where((row) => row.intake.intakeKey == intakeKey);
    if (waits.isNotEmpty) return waits.first;
    final key = IntakeKey.tryParse(intakeKey);
    final name = key == null ? null : _record.nameOf(key);
    final planned = name == null ? null : _intakes.intakeOn(name, key!.date);
    if (planned == null) return null;
    final entry = _intakes.activeEntry(planned, _now);
    // Приемът с отговор пази часа си и след смяна на зоната.
    final isAnswered = entry != null && entry.state != IntakeState.waiting;
    final intake = isAnswered && entry.planVersionId == planned.planVersionId
        ? movedTo(planned, entry.plannedAt)
        : planned;
    return switch (entry?.state) {
      IntakeState.taken => _row(
        intake,
        name!,
        IntakeStatus.taken,
        at: entry!.takenAt,
      ),
      IntakeState.waiting || null when intake.plannedAt > _now => _row(
        intake,
        name!,
        IntakeStatus.upcoming,
      ),
      // Границата е минала: редът „няма отговор“ идва от Ringer всеки миг.
      _ => _row(intake, name!, IntakeStatus.noAnswer),
    };
  }

  IntakeRow _row(
    PlannedIntake intake,
    MedicineName name,
    IntakeStatus status, {
    int? at,
  }) => IntakeRow(
    intake: intake,
    name: name.name,
    date: IntakeKey.tryParse(intake.intakeKey)!.date,
    status: status,
    at: at,
    hasEntries: _intakes.lastEntry(intake.intakeKey) != null,
  );
}
