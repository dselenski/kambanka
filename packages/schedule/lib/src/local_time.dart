/// Разликата на местния час с UTC в даден момент, в секунди.
typedef UtcOffset = int Function(int moment);

const _minuteMs = 60 * 1000;
const _hourMs = 60 * _minuteMs;

/// Най-големите разлики с UTC на картата: 14 часа напред и 12 назад.
const _furthestAhead = 14 * _hourMs;
const _furthestBehind = 12 * _hourMs;

DateTime _localParts(int moment, UtcOffset offsetAt) =>
    DateTime.fromMillisecondsSinceEpoch(
      moment + offsetAt(moment) * 1000,
      isUtc: true,
    );

String _two(int number) => '$number'.padLeft(2, '0');

/// Дата без час и зона.
final class LocalDate implements Comparable<LocalDate> {
  LocalDate(int year, int month, int day)
    : _utc = DateTime.utc(year, month, day);

  const LocalDate._(this._utc);

  /// Местната дата в даден момент.
  factory LocalDate.at(int moment, UtcOffset offsetAt) {
    final parts = _localParts(moment, offsetAt);
    return LocalDate(parts.year, parts.month, parts.day);
  }

  /// Чете „ГГГГ-ММ-ДД“.
  factory LocalDate.parse(String text) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (match != null) {
      final date = LocalDate(
        int.parse(match[1]!),
        int.parse(match[2]!),
        int.parse(match[3]!),
      );
      // DateTime прелива 30 февруари в март; такава дата не съществува.
      if ('$date' == text) return date;
    }
    throw const FormatException('Очаква се дата ГГГГ-ММ-ДД.');
  }

  final DateTime _utc;

  int get year => _utc.year;
  int get month => _utc.month;
  int get day => _utc.day;

  LocalDate addDays(int days) =>
      LocalDate._(DateTime.utc(year, month, day + days));

  @override
  int compareTo(LocalDate other) => _utc.compareTo(other._utc);

  bool isAfter(LocalDate other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is LocalDate && other._utc == _utc;

  @override
  int get hashCode => _utc.hashCode;

  @override
  String toString() => '${'$year'.padLeft(4, '0')}-${_two(month)}-${_two(day)}';
}

/// Час и минута без дата и зона.
final class LocalTime {
  const LocalTime(this.hour, this.minute)
    : assert(hour >= 0 && hour < 24),
      assert(minute >= 0 && minute < 60);

  /// Местният час в даден момент.
  factory LocalTime.at(int moment, UtcOffset offsetAt) {
    final parts = _localParts(moment, offsetAt);
    return LocalTime(parts.hour, parts.minute);
  }

  /// Чете „ЧЧ:ММ“.
  factory LocalTime.parse(String text) {
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(text);
    if (match == null) throw const FormatException('Очаква се час ЧЧ:ММ.');
    return LocalTime(int.parse(match[1]!), int.parse(match[2]!));
  }

  final int hour;
  final int minute;

  @override
  bool operator ==(Object other) =>
      other is LocalTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() => '${_two(hour)}:${_two(minute)}';
}

/// Кога по UTC е този местен час (BR2.2).
///
/// Час, който се повтаря, е първият път. Час, който липсва, става първата
/// съществуваща минута след него.
int momentOf(LocalDate date, LocalTime time, UtcOffset offsetAt) {
  final wall = DateTime.utc(
    date.year,
    date.month,
    date.day,
    time.hour,
    time.minute,
  ).millisecondsSinceEpoch;
  var before = wall - _furthestAhead;
  var after = wall + _furthestBehind;
  final offsetBefore = offsetAt(before);
  // Първо по-ранният: така повторен час се взима при първото му идване.
  for (final offset in [offsetBefore, offsetAt(after)]) {
    final moment = wall - offset * 1000;
    if (offsetAt(moment) == offset) return moment;
  }
  // Часът липсва: търси се самата смяна.
  while (after - before > 1) {
    final middle = before + (after - before) ~/ 2;
    if (offsetAt(middle) == offsetBefore) {
      before = middle;
    } else {
      after = middle;
    }
  }
  return after;
}
