import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import 'reminders_engine.dart';

/// Какво е станало с промяна, поискана от екран.
enum ChangeResult {
  /// Записано е. Дали картата е приета, е отделен въпрос (BR3.4).
  saved,

  /// Няма място в телефона; старото остава (BR1.5).
  noSpace,

  /// Друг провал; старото остава (BR1.5).
  failed,
}

/// Какво знае логиката в момента; от него се рисуват екраните.
final class RemindersState {
  const RemindersState({
    this.isLoaded = false,
    this.isUnreadable = false,
    this.record,
    this.mapProblem,
  });

  /// false, докато временният запис още не е четен.
  final bool isLoaded;

  /// Временният запис не може да се прочете; звъни по старата карта (BR5.8).
  final bool isUnreadable;

  /// Последният запис, който е на диска; null, докато няма нито едно име.
  final FirstRing? record;

  /// Защо напомнянията не са обновени; null, когато последната карта е приета
  /// (BR3.4).
  final WriteProblem? mapProblem;
}

/// Логиката на напомнянето в Dart: един екземпляр за приложението (BR10.1).
abstract interface class Reminders {
  RemindersState get state;

  /// Всяка промяна на [state], без сегашната стойност.
  Stream<RemindersState> get changes;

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

  /// Грешка извън логиката: в дневника остават само видът ѝ и мястото.
  Future<void> reportError(Object error, {required String place});
}

/// Прави логиката.
Reminders createReminders(AppPorts ports) => RemindersEngine(ports);
