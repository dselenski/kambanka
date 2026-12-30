import '../local_time.dart';

/// Момент: милисекунди от 1.1.1970 в UTC.
extension type const Moment(int ms) {}

/// Номерът на едно назначение.
extension type const PlanId(String value) {}

/// Номерът на човек.
extension type const PersonId(String value) {}

/// Номерът на лекарство.
extension type const MedicineId(String value) {}

/// Номерът на дейност.
extension type const ActivityId(String value) {}

/// Номерът на версия на план.
extension type const PlanVersionId(String value) {}

/// Постоянният номер на място в деня (BR1.1, BR6.13).
extension type const SlotId(String value) {}

/// Номерът на поредица.
extension type const SequenceId(String value) {}

/// Номерът на едно скриване на човек.
extension type const PersonStopId(String value) {}

/// Номерът на един набор часове за частите от деня.
extension type const DayPartHoursId(String value) {}

/// Име на часова зона, например `Europe/Sofia`.
extension type const ZoneId(String value) {}

/// Нови идентификатори; в тестовете са предвидими.
abstract interface class IdSource {
  String newId();
}

/// Постоянният ключ на един прием (BR1.1). Не зависи от часа, дозата и
/// версията.
///
/// Текстът му е видът на ключа по К1, затова `toString()` го дава цял.
sealed class DueKey {
  const DueKey({required this.plan});

  /// Разчита ключа или връща null, когато текстът не е ключ.
  static DueKey? tryParse(String text) {
    final [plan, ...rest] = text.split('|');
    if (plan.isEmpty) return null;
    switch (rest) {
      case [final date, final slot] when slot.isNotEmpty:
        try {
          return DatedKey(
            plan: PlanId(plan),
            date: LocalDate.parse(date),
            slot: SlotId(slot),
          );
        } on FormatException {
          return null;
        }
      case [final number] when _ordinal.hasMatch(number):
        final ordinal = int.tryParse(number.substring(1));
        return ordinal == null
            ? null
            : NumberedKey(plan: PlanId(plan), ordinal: ordinal);
      default:
        return null;
    }
  }

  static final _ordinal = RegExp(r'^#[1-9]\d*$');

  final PlanId plan;
}

/// Ключ по дата и място: `planId|ГГГГ-ММ-ДД|slotId`.
final class DatedKey extends DueKey {
  const DatedKey({required super.plan, required this.date, required this.slot});

  final LocalDate date;
  final SlotId slot;

  @override
  bool operator ==(Object other) =>
      other is DatedKey &&
      other.plan == plan &&
      other.date == date &&
      other.slot == slot;

  @override
  int get hashCode => Object.hash(plan, date, slot);

  @override
  String toString() => '${plan.value}|$date|${slot.value}';
}

/// Ключ по пореден номер, от 1: `planId|#номер`.
final class NumberedKey extends DueKey {
  const NumberedKey({required super.plan, required this.ordinal});

  final int ordinal;

  @override
  bool operator ==(Object other) =>
      other is NumberedKey && other.plan == plan && other.ordinal == ordinal;

  @override
  int get hashCode => Object.hash(plan, ordinal);

  @override
  String toString() => '${plan.value}|#$ordinal';
}
