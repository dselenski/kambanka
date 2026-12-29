import 'local_time.dart';

/// Постоянният ключ на един прием: план, дата и място (BR2.1).
///
/// Не зависи от часа. Текстът му е от К1: `planId|ГГГГ-ММ-ДД|slotId`.
final class IntakeKey {
  const IntakeKey(this.planId, this.date, this.slotId);

  final String planId;
  final LocalDate date;
  final String slotId;

  /// Разчита ключа или връща null, когато видът му е друг.
  static IntakeKey? tryParse(String text) {
    final parts = text.split('|');
    if (parts.length != 3) return null;
    try {
      return IntakeKey(parts[0], LocalDate.parse(parts[1]), parts[2]);
    } on FormatException {
      return null;
    }
  }

  @override
  String toString() => '$planId|$date|$slotId';
}
