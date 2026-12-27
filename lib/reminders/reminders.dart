import '../app_ports.dart';

/// Какво е станало с промяна, поискана от екран.
enum ChangeResult {
  /// Записано е. Дали картата е приета, е отделен въпрос (BR3.4).
  saved,

  /// Няма място в телефона; старото остава (BR1.5).
  noSpace,

  /// Друг провал; старото остава (BR1.5).
  failed,
}

/// Логиката на напомнянето в Dart: един екземпляр за приложението (BR10.1).
abstract interface class Reminders {
  /// Отваряне на приложението: чете записа, обработва новите натискания и дава
  /// нова карта. Приключва, когато всичко това е свършило.
  Future<void> open();

  /// Събуждане от Ringer (К3). Получава съобщението `wake` и връща `wakeDone`.
  Future<JsonMap> wake(JsonMap message);

  /// „Запази“ на екран 10, за ново име и при смяна. Името и часът вече са
  /// проверени. Приключва след подадената карта.
  Future<ChangeResult> save({
    required String name,
    required int hour,
    required int minute,
  });

  /// „Не е взето“ върху взет прием. Приключва след подадената карта.
  Future<ChangeResult> notTaken(String intakeKey);
}

/// Прави логиката.
Reminders createReminders(AppPorts ports) =>
    throw UnimplementedError('Reminders още не е написан.');
