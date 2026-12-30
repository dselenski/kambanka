import 'package:schedule/schedule.dart';

const minuteMs = 60 * 1000;
const hourMs = 60 * minuteMs;
const dayMs = 24 * hourMs;

/// Стенният час като число: сякаш часовникът е в UTC.
int wallOf(LocalDate date, LocalTime time) => DateTime.utc(
  date.year,
  date.month,
  date.day,
  time.hour,
  time.minute,
).millisecondsSinceEpoch;

LocalDate dateOfWall(int wall) {
  final parts = DateTime.fromMillisecondsSinceEpoch(wall, isUtc: true);
  return LocalDate(parts.year, parts.month, parts.day);
}

Weekday weekdayOf(LocalDate date) =>
    Weekday.values[DateTime.utc(date.year, date.month, date.day).weekday - 1];

/// Дните от [first] до [second].
int daysBetween(LocalDate first, LocalDate second) =>
    (wallOf(second, const LocalTime(0, 0)) -
        wallOf(first, const LocalTime(0, 0))) ~/
    dayMs;

/// Часовникът на една зона, сметнат по най-простия начин от таблицата ѝ.
///
/// Нарочно не ползва `momentOf` на пакета: с него се сравнява.
final class WallClock {
  WallClock(ZoneChanges table)
    : _offsets = [
        for (final one in table.offsets)
          (from: one.from.ms, ms: one.seconds * 1000),
      ],
      _different = {for (final one in table.offsets) one.seconds * 1000};

  final List<({int from, int ms})> _offsets;
  final Set<int> _different;
  final _known = <int, int>{};

  int offsetAt(int moment) =>
      _offsets.lastWhere((one) => one.from <= moment).ms;

  int wallAt(int moment) => moment + offsetAt(moment);

  LocalDate dateAt(int moment) => dateOfWall(wallAt(moment));

  /// Повторен час е първият път, а липсващ е първата съществуваща минута след
  /// него (BR2.2): опитва се минута по минута.
  int momentOf(LocalDate date, LocalTime time) {
    final wall = wallOf(date, time);
    return _known[wall] ??= _firstMoment(wall);
  }

  int _firstMoment(int wall) {
    for (var minute = wall; ; minute += minuteMs) {
      final moments = [
        for (final offset in _different)
          if (offsetAt(minute - offset) == offset) minute - offset,
      ];
      if (moments.isNotEmpty) return moments.reduce((a, b) => a < b ? a : b);
    }
  }

  /// Дали часът липсва в този ден и приемът е преместен.
  bool isMoved(LocalDate date, LocalTime time) =>
      wallAt(momentOf(date, time)) != wallOf(date, time);
}

/// Таблиците, прочетени веднъж. Подава се и на пакета, за да не се правят
/// наново при всяко извикване.
final class KnownZones implements ZoneSource {
  KnownZones(this._source);

  final ZoneSource _source;
  final _tables = <ZoneId, ZoneChanges?>{};
  final _clocks = <ZoneId, WallClock>{};

  @override
  ZoneChanges? changesFor(ZoneId zone) =>
      _tables.putIfAbsent(zone, () => _source.changesFor(zone));

  WallClock clockOf(ZoneId zone) =>
      _clocks.putIfAbsent(zone, () => WallClock(changesFor(zone)!));
}
