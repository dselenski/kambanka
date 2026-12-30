import '../local_time.dart';
import '../model/keys.dart';
import '../model/zones.dart';
import 'dates.dart';
import 'day_parts.dart';
import 'zone_gap.dart';

/// Часовникът на една зона, по таблицата от телефона (BR2.1, BR2.2, BR2.7).
///
/// Всеки метод хвърля `ZoneGap.zoneRangeMissing`, когато му трябва момент извън
/// таблицата.
final class ZoneClock {
  /// Хвърля `ZoneGap.unknownZone`, когато таблица за зоната няма.
  factory ZoneClock.of(ZoneSource zones, ZoneId zone) {
    final table = zones.changesFor(zone);
    if (table == null || table.offsets.isEmpty) throw ZoneGap.unknownZone;
    return ZoneClock._(table);
  }

  ZoneClock._(this._table);

  final ZoneChanges _table;

  /// Номерът на първата разлика, за която [isBefore] е вярно за края ѝ.
  int _find(bool Function(ZoneOffset current, Moment end) isBefore) {
    final offsets = _table.offsets;
    var low = 0;
    var high = offsets.length - 1;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (isBefore(offsets[middle], offsets[middle + 1].from)) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    return low;
  }

  /// Дали таблицата стига дотам.
  bool isCovered(Moment moment) =>
      moment.ms >= _table.coversFrom.ms && moment.ms <= _table.coversUntil.ms;

  Moment _covered(Moment moment) =>
      isCovered(moment) ? moment : throw ZoneGap.zoneRangeMissing;

  /// Разликата с UTC в секунди. Часът в две зони е различен, когато тя е
  /// различна в сегашния момент (BR6.5, BR6.6).
  int offsetAt(Moment moment) {
    _covered(moment);
    return _nearOffset(moment);
  }

  int _nearOffset(Moment moment) =>
      _table.offsets[_find((_, end) => moment.ms < end.ms)].seconds;

  /// Датата и часът по този часовник, като милисекунди.
  int wallAt(Moment moment) => moment.ms + offsetAt(moment) * 1000;

  /// Номерът на датата по този часовник.
  int dayAt(Moment moment) => nearDayAt(_covered(moment));

  /// Датата по този часовник.
  LocalDate dateAt(Moment moment) => dateOfDay(dayAt(moment));

  /// Кога е този час на тази дата. Липсващ час е първата съществуваща минута
  /// след него, а повторен е първият (BR2.2).
  Moment momentAt(LocalDate date, LocalTime time) =>
      momentOn(dayNumber(date), time);

  /// Същото за дата, дадена с номера ѝ.
  Moment momentOn(int day, LocalTime time) =>
      _covered(nearMomentOn(day, time).moment);

  // Извън таблицата долните четири ползват най-близката разлика. С тях се
  // подреждат и броят приеми, но такъв момент не се дава (BR2.7).

  int nearWallAt(Moment moment) => moment.ms + _nearOffset(moment) * 1000;

  int nearDayAt(Moment moment) => (nearWallAt(moment) / dayMs).floor();

  /// Денят, чийто час [time] идва в [moment]: предният, когато часът липсва и
  /// смяната прескача полунощ (BR2.2, BR3.2).
  int nearDayOf(Moment moment, LocalTime time) {
    final day = nearDayAt(moment);
    return nearMomentOn(day - 1, time).moment == moment ? day - 1 : day;
  }

  /// Моментът и дали е преместен, защото часът липсва.
  ({Moment moment, bool isShifted}) nearMomentOn(int day, LocalTime time) {
    final wall = day * dayMs + minutesOf(time) * minuteMs;
    final index = _find((one, end) => wall - one.seconds * 1000 < end.ms);
    final ZoneOffset(:from, :seconds) = _table.offsets[index];
    final moment = wall - seconds * 1000;
    // Преди началото на разликата часът липсва и важи самата смяна.
    return index > 0 && moment < from.ms
        ? (moment: from, isShifted: true)
        : (moment: Moment(moment), isShifted: false);
  }

  /// Полунощ: началото на избран ден (BR2.6).
  Moment startOf(LocalDate date) => momentAt(date, midnight);

  /// Първото настъпване на часа в [from] или след него (BR3.2, BR3.3, BR3.5).
  /// За „след сегашния момент“ се подава следващата милисекунда.
  Moment nextTime(LocalTime time, {required Moment from}) {
    var day = dayAt(from);
    while (true) {
      final moment = momentOn(day++, time);
      if (moment.ms >= from.ms) return moment;
    }
  }
}
