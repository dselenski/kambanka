import '../local_time.dart';
import '../model/slots.dart';

const minuteMs = 60 * 1000;
const dayMs = 24 * 60 * minuteMs;

/// Поредният номер на датата; 1.1.1970 е 0. Дните се смятат като числа.
int dayNumber(LocalDate date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/
    dayMs;

/// Датата с този номер.
LocalDate dateOfDay(int day) {
  final date = DateTime.fromMillisecondsSinceEpoch(day * dayMs, isUtc: true);
  return LocalDate(date.year, date.month, date.day);
}

/// Денят от седмицата; 1.1.1970 е четвъртък.
Weekday weekdayOf(int day) => Weekday.values[(day + 3) % 7];

/// Същото число след толкова месеца; в по-къс месец е последният му ден
/// (BR4.5).
///
/// Границата от 10 години е 120 месеца: от 29 февруари е 28 февруари.
LocalDate addMonths(LocalDate date, int months) {
  final lastDay = LocalDate(date.year, date.month + months + 1, 0);
  return date.day >= lastDay.day
      ? lastDay
      : LocalDate(date.year, date.month + months, date.day);
}
