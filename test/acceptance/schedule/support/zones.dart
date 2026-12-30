import 'dart:convert';
import 'dart:io';

import 'package:schedule/schedule.dart';

const sofia = 'Europe/Sofia';
const newYork = 'America/New_York';
const tokyo = 'Asia/Tokyo';

/// Същият час като в София под друго име.
const athens = 'Europe/Athens';

/// Прави го `tool/zones/MakeZones.java` от базата на зоните в Java.
final Map<String, Object?> _file = jsonDecode(
  File('test/acceptance/schedule/support/zones.json').readAsStringSync(),
) as Map<String, Object?>;

Map<String, Object?> _map(Object? node) => node! as Map<String, Object?>;

/// Очакваните моменти за П62: зона, после „gap“ и „overlap“.
Map<String, Object?> get expectedMoments => _map(_file['expected']);

/// Разликата на една зона с UTC, както е в базата.
final class _Zone {
  _Zone(Map<String, Object?> node)
    : from = node['from']! as int,
      until = node['until']! as int,
      offsets = [
        for (final pair in node['offsets']! as List<Object?>)
          (
            at: (pair! as List<Object?>)[0]! as int,
            seconds: (pair as List<Object?>)[1]! as int,
          ),
      ];

  final int from;
  final int until;
  final List<({int at, int seconds})> offsets;

  int secondsAt(int moment) {
    if (moment < from || moment >= until) {
      throw StateError('Моментът е извън таблицата на теста.');
    }
    return offsets.lastWhere((one) => one.at <= moment).seconds;
  }
}

final Map<String, _Zone> _zones = {
  for (final MapEntry(:key, :value) in _map(_file['zones']).entries)
    key: _Zone(_map(value)),
};

final _text = RegExp(r'^(\d+)\.(\d+)(?:\.(\d{4}))?(?: (\d+):(\d\d))?$');

(int year, int month, int day, int hour, int minute) _parts(String text) {
  final match = _text.firstMatch(text);
  if (match == null) throw ArgumentError('Очаква се „5.01 9:00“: $text');
  return (
    int.parse(match[3] ?? '2027'),
    int.parse(match[2]!),
    int.parse(match[1]!),
    int.parse(match[4] ?? '0'),
    int.parse(match[5] ?? '0'),
  );
}

/// Моментът на „5.01 9:00“ или „29.12.2026 21:00“ по часовника на зоната. Без
/// година е 2027, а без час е полунощ.
///
/// Час, който липсва или идва два пъти, не може да се напише така: очакваното за
/// него е във файла за П62 или е написано изрично в теста.
Moment at(String text, {String zone = sofia}) {
  final (year, month, day, hour, minute) = _parts(text);
  final wall = DateTime.utc(
    year,
    month,
    day,
    hour,
    minute,
  ).millisecondsSinceEpoch;
  final table = _zones[zone]!;
  final moments = {
    for (final seconds in {for (final one in table.offsets) one.seconds})
      if (wall - seconds * 1000 case final moment
          when moment >= table.from &&
              moment < table.until &&
              table.secondsAt(moment) == seconds)
        moment,
  };
  return Moment(moments.single);
}

/// Датата на „5.01“ или „29.12.2026“.
LocalDate day(String text) {
  final (year, month, date, _, _) = _parts(text);
  return LocalDate(year, month, date);
}

/// Часът „9:00“.
LocalTime hour(String text) {
  final parts = text.split(':');
  return LocalTime(int.parse(parts[0]), int.parse(parts[1]));
}

String _dateText(int year, int month, int day) =>
    '$day.${'$month'.padLeft(2, '0')}${year == 2027 ? '' : '.$year'}';

/// Обратното на [at]: „5.01 9:00“ по часовника на зоната.
String local(Moment moment, {String zone = sofia}) {
  final wall = DateTime.fromMillisecondsSinceEpoch(
    moment.ms + _zones[zone]!.secondsAt(moment.ms) * 1000,
    isUtc: true,
  );
  return '${_dateText(wall.year, wall.month, wall.day)} '
      '${wall.hour}:${'${wall.minute}'.padLeft(2, '0')}';
}

/// Датата след [days] дни като текст.
String later(String text, int days) {
  final (year, month, date, _, _) = _parts(text);
  final result = DateTime.utc(year, month, date + days);
  return _dateText(result.year, result.month, result.day);
}

/// [count] дати една след друга, а с [weekdays] само тези дни от седмицата.
List<String> dates(String first, int count, {Set<Weekday>? weekdays}) {
  final (year, month, date, _, _) = _parts(first);
  return [
    for (var i = 0; i < count; i++)
      if (DateTime.utc(year, month, date + i) case final one
          when weekdays == null ||
              weekdays.contains(Weekday.values[one.weekday - 1]))
        _dateText(one.year, one.month, one.day),
  ];
}

/// Таблиците за зоните, както ги дава телефонът.
final class TestZones implements ZoneSource {
  const TestZones() : _until = null, _missing = const {};

  /// Всяка таблица свършва в [until].
  const TestZones.until(Moment until) : _until = until, _missing = const {};

  /// Телефонът не познава тези зони.
  const TestZones.without(Set<String> missing)
    : _until = null,
      _missing = missing;

  final Moment? _until;
  final Set<String> _missing;

  @override
  ZoneChanges? changesFor(ZoneId zone) {
    final table = _zones[zone.value];
    if (table == null || _missing.contains(zone.value)) return null;
    final until = _until?.ms ?? table.until;
    return ZoneChanges(
      zone: zone,
      offsets: [
        for (final one in table.offsets)
          if (one.at < until)
            ZoneOffset(from: Moment(one.at), seconds: one.seconds),
      ],
      coversFrom: Moment(table.from),
      coversUntil: Moment(until),
    );
  }
}
