import 'package:schedule/schedule.dart';

import '../first_ring/first_ring.dart';

const _minute = 60 * 1000;

/// Тишината след „Спри звука“ и „Не е взето“ (BR4.5, BR5.4).
const silenceMs = 5 * _minute;

/// Отклонението, до което часовникът не се смята за преместен (BR4.10).
const clockToleranceMs = _minute;

/// Картата е за толкова дни напред (BR3.1).
const mapDays = 30;

/// Приемите от временния запис: кога са и какво действа за тях.
///
/// Чисто смятане върху един запис: моментът и разликата с UTC идват отвън.
final class Intakes {
  Intakes(this.record, this.offsetAt)
    : _waits = {for (final wait in record.waits) wait.intakeKey: wait},
      _last = {for (final entry in record.entries) entry.intakeKey: entry};

  final FirstRing record;
  final UtcOffset offsetAt;
  final Map<String, IntakeWait> _waits;

  /// Последният ред за всеки прием.
  final Map<String, IntakeEntry> _last;

  /// Приемът на името за датата.
  ///
  /// Който вече чака, пази момента си: нова карта не мести звъненето му, и
  /// когато зоната на телефона е сменена (BR3.3).
  PlannedIntake? intakeOn(MedicineName name, LocalDate date) {
    final intake = name.schedule(offsetAt).intakeOn(date);
    return intake == null ? null : _asWaiting(intake);
  }

  PlannedIntake? intakeFor(IntakeKey key) {
    final name = record.nameOf(key);
    return name == null ? null : intakeOn(name, key.date);
  }

  /// Чакането на приема или null, когато не чака или вече е с друг час.
  IntakeWait? waitFor(PlannedIntake intake) {
    final wait = _waits[intake.intakeKey];
    return wait?.planVersionId == intake.planVersionId ? wait : null;
  }

  PlannedIntake _asWaiting(PlannedIntake intake) {
    final wait = waitFor(intake);
    return wait == null ? intake : movedTo(intake, wait.plannedAt);
  }

  IntakeEntry? lastEntry(String intakeKey) => _last[intakeKey];

  /// Редът, който действа за приема в дадения момент (BR5.5).
  ///
  /// „Няма отговор“ не важи, докато границата му е напред с повече от минута:
  /// часовникът е бил върнат (BR4.10). Отговорът на човек важи винаги.
  IntakeEntry? activeEntry(PlannedIntake intake, int at) {
    final entry = _last[intake.intakeKey];
    if (entry == null || entry.state != IntakeState.noAnswer) return entry;
    // Същата версия в друга зона е същият прием: гледа се записаният му час.
    final limit = entry.planVersionId == intake.planVersionId
        ? movedTo(intake, entry.plannedAt).limitAt
        : intake.limitAt;
    return limit > at + clockToleranceMs ? null : entry;
  }

  bool isAnswered(PlannedIntake intake, int at) =>
      switch (activeEntry(intake, at)?.state) {
        IntakeState.taken || IntakeState.noAnswer => true,
        IntakeState.waiting || null => false,
      };

  /// Приемите, които чакат в дадения момент, с началото на опитите им.
  List<IntakeWait> waitsAt(int now) => [
    for (final (_, intake) in _between(now, now))
      if (intake.plannedAt <= now &&
          now < intake.limitAt &&
          !isAnswered(intake, now))
        _waitAt(intake, now),
  ];

  IntakeWait _waitAt(PlannedIntake intake, int now) {
    final from = waitFor(intake)?.attemptsFrom ?? intake.plannedAt;
    // Тишина, която свършва след повече от 6 минути, е от избързал часовник.
    final isFromFuture = from > now + silenceMs + clockToleranceMs;
    return IntakeWait(
      intakeKey: intake.intakeKey,
      planVersionId: intake.planVersionId,
      plannedAt: intake.plannedAt,
      windowStart: intake.plannedAt,
      attemptsFrom: isFromFuture ? intake.plannedAt : from,
    );
  }

  /// Приемите, чиято граница е минала след последната проверка, но никой не ги
  /// е записал: не са били в нито една карта (BR4.11).
  List<PlannedIntake> missedOutsideMaps(int now) => [
    for (final (_, intake) in _between(record.checkedUntil, now))
      if (intake.limitAt > record.checkedUntil &&
          intake.limitAt <= now &&
          lastEntry(intake.intakeKey) == null)
        intake,
  ]..sort((a, b) => a.plannedAt.compareTo(b.plannedAt));

  /// Неотговорените приеми, чиято граница е напред и чийто час е до
  /// [until] (BR3.1), с името им.
  Iterable<(MedicineName, PlannedIntake)> open(int now, int until) =>
      _between(now, until).where(
        (pair) =>
            pair.$2.plannedAt <= until &&
            pair.$2.limitAt > now &&
            !isAnswered(pair.$2, now),
      );

  /// Всички приеми около периода. Двата дни в повече хващат приема от вчера и
  /// смяната на зоната; точният период се проверява от викащия.
  Iterable<(MedicineName, PlannedIntake)> _between(int from, int to) sync* {
    final first = LocalDate.at(from, offsetAt).addDays(-2);
    final last = LocalDate.at(to, offsetAt).addDays(1);
    for (final name in record.names) {
      for (final intake
          in name.schedule(offsetAt).intakesBetween(first, last)) {
        yield (name, _asWaiting(intake));
      }
    }
  }
}

/// Същият прием с друг планиран момент.
PlannedIntake movedTo(PlannedIntake intake, int plannedAt) => PlannedIntake(
  intakeKey: intake.intakeKey,
  planVersionId: intake.planVersionId,
  plannedAt: plannedAt,
  nextIntakeAt: intake.nextIntakeAt,
);
