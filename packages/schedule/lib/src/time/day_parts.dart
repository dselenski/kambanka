import '../local_time.dart';
import '../model/records.dart';
import '../model/slots.dart';
import 'dates.dart';

const _startHours = FourHours(
  morning: LocalTime(8, 0),
  noon: LocalTime(13, 0),
  evening: LocalTime(20, 0),
  bedtime: LocalTime(22, 0),
);

/// Часовете, с които започва нов човек: 8:00, 13:00, 20:00 и 22:00, еднакви в
/// делник и в почивен ден; почивни са събота и неделя (BR2.4).
HoursSet get startHours => HoursSet(
  workday: _startHours,
  restDay: _startHours,
  restDays: {Weekday.saturday, Weekday.sunday},
);

int minutesOf(LocalTime time) => time.hour * 60 + time.minute;

/// Дали „преди лягане“ от този набор е след полунощ (BR2.3).
bool isBedtimeLate(FourHours hours) =>
    minutesOf(hours.bedtime) < minutesOf(hours.morning);

/// Часът на мястото и датата, на която се пада, когато денят на плана е
/// [planDay] (BR2.3, BR2.4).
({int day, LocalTime time}) wallTimeOf(
  SlotTime slot,
  HoursSet hours,
  int planDay,
) {
  switch (slot) {
    case ExactTime(:final time):
      return (day: planDay, time: time);
    case PartOfDay(:final part):
      final four = hours.restDays.contains(weekdayOf(planDay))
          ? hours.restDay
          : hours.workday;
      return switch (part) {
        DayPart.morning => (day: planDay, time: four.morning),
        DayPart.noon => (day: planDay, time: four.noon),
        DayPart.evening => (day: planDay, time: four.evening),
        DayPart.bedtime => (
          day: isBedtimeLate(four) ? planDay + 1 : planDay,
          time: four.bedtime,
        ),
      };
  }
}

const midnight = LocalTime(0, 0);
