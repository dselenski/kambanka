import '../local_time.dart';
import '../model/keys.dart';
import '../model/records.dart';
import '../model/slots.dart';
import '../time/dates.dart';
import '../time/day_parts.dart';

typedef OldSlot = ({SlotId id, SlotTime at, Set<Weekday>? weekdays});
typedef FreshSlot = ({SlotTime at, Set<Weekday>? weekdays});

const _minutesInDay = 24 * 60;

/// Редът на местата в деня на смяната: частите от деня са с часа си за този
/// ден, а „преди лягане“ след полунощ е последно (решение на архитекта,
/// 30.12.2026).
final class DayOrder {
  DayOrder(this.hours, LocalDate date) : _day = dayNumber(date);

  final HoursSet hours;
  final int _day;

  int of(SlotTime at) {
    final wall = wallTimeOf(at, hours, _day);
    return (wall.day - _day) * _minutesInDay + minutesOf(wall.time);
  }

  /// Дали мястото е „преди лягане“ и поне в едни от дните е след полунощ.
  bool isLateBedtime(SlotTime at) =>
      at == const PartOfDay(part: DayPart.bedtime) &&
      (isBedtimeLate(hours.workday) || isBedtimeLate(hours.restDay));
}

/// Номерът на всяко ново място, по реда на [fresh] (BR6.13). Без двойка
/// мястото е ново.
List<SlotId> matchSlots({
  required List<OldSlot> old,
  required List<FreshSlot> fresh,
  required DayOrder order,
  required IdSource ids,
}) => [
  for (final match in pairsOf(
    old: [for (final one in old) (at: one.at, weekdays: one.weekdays)],
    fresh: fresh,
    order: order,
  ))
    match == null ? SlotId(ids.newId()) : old[match].id,
];

/// За всяко ново място кое поред старо продължава; празно, когато няма такова.
///
/// Първо се сдвояват местата с еднакъв час или част от деня, като еднаквите
/// дни от седмицата са с предимство; после останалите по реда си в деня.
List<int?> pairsOf({
  required List<FreshSlot> old,
  required List<FreshSlot> fresh,
  required DayOrder order,
}) {
  final left = [for (var index = 0; index < old.length; index++) index];
  final found = <int, int>{};
  void pair(bool Function(FreshSlot was, FreshSlot now) isSame) {
    for (final (index, now) in fresh.indexed) {
      if (found.containsKey(index)) continue;
      final match = left.indexWhere((was) => isSame(old[was], now));
      if (match >= 0) found[index] = left.removeAt(match);
    }
  }

  pair(
    (was, now) => was.at == now.at && _areSameDays(was.weekdays, now.weekdays),
  );
  pair((was, now) => was.at == now.at);

  int byOrder(FreshSlot a, FreshSlot b) =>
      order.of(a.at).compareTo(order.of(b.at));
  final open = [
    for (var index = 0; index < fresh.length; index++)
      if (!found.containsKey(index)) index,
  ]..sort((a, b) => byOrder(fresh[a], fresh[b]));
  left.sort((a, b) => byOrder(old[a], old[b]));
  for (final (place, index) in open.indexed) {
    if (place < left.length) found[index] = left[place];
  }
  return [for (var index = 0; index < fresh.length; index++) found[index]];
}

bool _areSameDays(Set<Weekday>? a, Set<Weekday>? b) =>
    a == null || b == null ? a == b : a.length == b.length && a.containsAll(b);
