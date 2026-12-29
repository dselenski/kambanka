import 'dart:math';

import 'intake_key.dart';
import 'local_time.dart';

/// Времето за звънене: 60 минути.
const ringingWindowMs = 60 * 60 * 1000;

/// Границата: по-ранното от края на времето за звънене и следващия прием на
/// същото име (BR4.3).
int limitOf({required int windowStart, required int nextIntakeAt}) =>
    min(windowStart + ringingWindowMs, nextIntakeAt);

/// Първата дата на нов час: днес, ако още не е минал, иначе утре (BR1.4).
LocalDate firstDate(
  LocalTime time, {
  required int now,
  required UtcOffset offsetAt,
}) {
  final today = LocalDate.at(now, offsetAt);
  return momentOf(today, time, offsetAt) > now ? today : today.addDays(1);
}

/// Часът на едно име от дадена дата нататък.
final class TimeVersion {
  const TimeVersion({
    required this.planVersionId,
    required this.localTime,
    required this.fromDate,
  });

  final String planVersionId;
  final LocalTime localTime;
  final LocalDate fromDate;
}

/// Един прием за една дата. Не се пази; смята се от версиите.
final class PlannedIntake {
  const PlannedIntake({
    required this.intakeKey,
    required this.planVersionId,
    required this.plannedAt,
    required this.nextIntakeAt,
  });

  final String intakeKey;
  final String planVersionId;
  final int plannedAt;

  /// Следващият прием на същото име.
  final int nextIntakeAt;

  int get limitAt =>
      limitOf(windowStart: plannedAt, nextIntakeAt: nextIntakeAt);
}

/// Един прием на ден за едно име, по версиите на часа му.
final class DailySchedule {
  const DailySchedule({
    required this.planId,
    required this.slotId,
    required this.versions,
    required this.offsetAt,
  });

  final String planId;
  final String slotId;

  /// По реда, в който са добавени.
  final List<TimeVersion> versions;
  final UtcOffset offsetAt;

  /// От версиите с начало до датата важи последната добавена (BR2.4).
  TimeVersion? versionOn(LocalDate date) {
    for (final version in versions.reversed) {
      if (!version.fromDate.isAfter(date)) return version;
    }
    return null;
  }

  /// Приемът за датата или null преди първата дата.
  PlannedIntake? intakeOn(LocalDate date) {
    final version = versionOn(date);
    if (version == null) return null;
    final tomorrow = date.addDays(1);
    return PlannedIntake(
      intakeKey: '${IntakeKey(planId, date, slotId)}',
      planVersionId: version.planVersionId,
      plannedAt: momentOf(date, version.localTime, offsetAt),
      // Щом датата има версия, има я и следващата.
      nextIntakeAt: momentOf(
        tomorrow,
        versionOn(tomorrow)!.localTime,
        offsetAt,
      ),
    );
  }

  /// Приемите от първата до последната дата, включително.
  Iterable<PlannedIntake> intakesBetween(
    LocalDate first,
    LocalDate last,
  ) sync* {
    for (var date = first; !date.isAfter(last); date = date.addDays(1)) {
      final intake = intakeOn(date);
      if (intake != null) yield intake;
    }
  }

  /// От коя дата важи нов час, или null, когато не се добавя версия (BR2.3).
  ///
  /// [todayAnswered] значи, че днешният прием е взет или е „няма отговор“.
  LocalDate? changeDate(
    LocalTime time, {
    required int now,
    required bool todayAnswered,
  }) {
    final last = versions.last;
    final today = LocalDate.at(now, offsetAt);
    final openTime = todayAnswered ? null : versionOn(today)?.localTime;
    final from = todayAnswered
        ? today.addDays(1)
        : firstDate(time, now: now, offsetAt: offsetAt);
    // По-късно начало остава, когато датата на телефона е била избързала.
    if (time == last.localTime &&
        (openTime == null || openTime == time) &&
        !last.fromDate.isAfter(from)) {
      return null;
    }
    return time == last.localTime && from == last.fromDate ? null : from;
  }
}
