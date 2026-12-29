import 'package:schedule/schedule.dart';

import '../first_ring/first_ring.dart';
import '../l10n/app_localizations.dart';
import '../l10n/time_text.dart';
import 'intakes.dart';

/// Новите „няма отговор“, които човекът не е могъл да види: записани са повече
/// от минута след границата си, защото телефонът е бил изключен (BR6.6).
///
/// Онези, които идват от късно „Не е взето“, не се броят. Връща планираните
/// моменти.
List<int> missedWhileOff(
  FirstRing before,
  FirstRing after,
  UtcOffset offsetAt,
) {
  final intakes = Intakes(after, offsetAt);
  final missed = <int>[];
  for (var i = before.entries.length; i < after.entries.length; i++) {
    final entry = after.entries[i];
    if (entry.state != IntakeState.noAnswer) continue;
    // Редът е минал през BR5.3, затова името и датата му съществуват.
    final intake = intakes.intakeFor(IntakeKey.tryParse(entry.intakeKey)!)!;
    final limit = movedTo(intake, entry.plannedAt).limitAt;
    final previous = after.entries
        .take(i)
        .where((other) => other.intakeKey == entry.intakeKey)
        .lastOrNull;
    final isFromLateUndo =
        previous?.state == IntakeState.waiting && previous!.recordedAt >= limit;
    if (entry.recordedAt > limit + clockToleranceMs && !isFromLateUndo) {
      missed.add(entry.plannedAt);
    }
  }
  return missed;
}

/// Текстът на тихото известие 8а, без имена.
({String title, String body}) missedNotice(
  List<int> plannedAt, {
  required int now,
  required UtcOffset offsetAt,
  required AppLocalizations texts,
}) {
  final moments = [...plannedAt]..sort();
  final today = LocalDate.at(now, offsetAt);
  final times = {
    for (final moment in moments) timeText(LocalTime.at(moment, offsetAt)),
  }.toList();
  final areToday = moments.every(
    (moment) => LocalDate.at(moment, offsetAt) == today,
  );
  return (
    title: texts.missedTitle(moments.length),
    body: areToday && times.length <= 3
        ? _allToday(times, moments.length, texts)
        : _lastOne(moments.last, today, offsetAt, texts),
  );
}

String _allToday(List<String> times, int count, AppLocalizations texts) {
  if (count == 1) return texts.missedOneToday(times.single);
  if (times.length == 1) return texts.missedManyToday(times.single);
  final first = times.take(times.length - 1).join(', ');
  return texts.missedManyToday(texts.listAnd(first, times.last));
}

String _lastOne(
  int moment,
  LocalDate today,
  UtcOffset offsetAt,
  AppLocalizations texts,
) {
  final time = timeText(LocalTime.at(moment, offsetAt));
  final date = LocalDate.at(moment, offsetAt);
  if (date == today) return texts.missedLastToday(time);
  if (date == today.addDays(-1)) return texts.missedLastYesterday(time);
  return texts.missedLastOnDay(dayText(date, texts), time);
}
