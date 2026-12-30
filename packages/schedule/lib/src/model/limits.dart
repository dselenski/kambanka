import '../local_time.dart';
import 'dose.dart';
import 'outcome.dart';

/// Границите за въвеждане: пазят от случайна грешка и не са съвет.
///
/// Четат ги екраните и `check`. Създаването на типовете не ги ползва: записана
/// стойност се чете и след като границата е станала по-тясна.
abstract final class ScheduleLimits {
  /// Часове в един ден при правило по часовник.
  static const slotsPerDay = NumberRange(min: 1, max: 100);

  /// Интервалът: от 1 до 72 часа, на цели часове ([everyMinutesStep]).
  static const everyMinutes = NumberRange(min: 60, max: 72 * 60);
  static const everyMinutesStep = 60;

  /// Дните на край и на почивка.
  static const days = NumberRange(min: 1, max: 365);

  /// Приемите при край по брой.
  static const count = NumberRange(min: 1, max: 1500);

  /// Изчакването в поредица.
  static const waitMinutes = NumberRange(min: 1, max: 24 * 60);

  /// „През N“ дни. През 1 ден е „всеки ден“.
  static const everyDays = NumberRange(min: 2, max: 365);
  static const everyWeeks = NumberRange(min: 1, max: 52);
  static const everyMonths = NumberRange(min: 1, max: 12);

  static const doseDenominator = NumberRange(min: 1, max: 1000);

  /// Фазите в един план. 0 е „Засега без график“.
  static const phases = NumberRange(min: 0, max: 100);

  /// Дозите в едно редуване.
  static const dosesByDay = NumberRange(min: 1, max: 365);

  /// Минути преди или след събитие.
  static const eventOffsetMinutes = NumberRange(min: -24 * 60, max: 24 * 60);

  /// Минути и брой в граница по указание.
  static const constraintMinutes = NumberRange(min: 1, max: 365 * 24 * 60);
  static const constraintCount = NumberRange(min: 1, max: 100);

  /// Начална и крайна дата: най-късно същата дата след толкова години, считано
  /// от днес. От 29 февруари е 28 февруари.
  static const yearsAhead = 10;

  /// Всяка записана дата, и сметнатата.
  static final storedDates = DateRange(
    min: LocalDate(1900, 1, 1),
    max: LocalDate(2100, 12, 31),
  );

  /// Дозата е над 0 и до най-многото за мярката.
  static NumberRange doseAmount(MeasureKind kind) => NumberRange(
    min: 0,
    max: switch (kind) {
      MeasureKind.piece || MeasureKind.other => 50,
      MeasureKind.ml => 1000,
      MeasureKind.drops => 200,
      MeasureKind.own => 100000,
    },
    isAboveMin: true,
  );
}
