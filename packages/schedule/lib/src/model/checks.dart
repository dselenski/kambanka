import 'defect.dart';

/// Проверките при създаване на типовете. Остават вътре в пакета.
///
/// Пълният им списък е „Какво е дефект“ в `security-design.md`. Нова не се
/// добавя без преглед: всяка спира цялото приложение. Границите за въвеждане
/// не са тук.
void checkFact(bool isValid, DefectCode code, String field) {
  if (!isValid) throw ScheduleDefectError(code: code, field: field);
}

/// С число под 1 не може да се смята.
void checkNumber(int value, String field) =>
    checkFact(value >= 1, DefectCode.numberTooSmall, field);

/// Никоя от стойностите не се повтаря.
void checkUnique(Iterable<Object?> values, DefectCode code, String field) {
  final seen = <Object?>{};
  checkFact(values.every(seen.add), code, field);
}
