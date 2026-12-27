/// Всичко, което логиката и екраните получават отвън.
///
/// Приемните тестове дават измислени варианти на тези интерфейси, а
/// приложението истинските. Описанието е в `contracts/README.md`.
library;

import 'dart:async';

/// Документ от договорите: само стойности, които JSON познава.
typedef JsonMap = Map<String, Object?>;

/// Връзката с Ringer и с телефона (К1, К2, К4, К5).
///
/// Имената на извикванията и видът на отговорите са в
/// `contracts/README.md`, раздел „Извиквания от Dart към Kotlin“.
abstract interface class PhonePort {
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]);
}

/// Причината един запис на диска да не стане.
enum WriteProblem { noSpace, failed }

/// Записът не е станал; старото съдържание е същото.
class DataWriteException implements Exception {
  const DataWriteException(this.problem);

  final WriteProblem problem;

  @override
  String toString() => 'DataWriteException(${problem.name})';
}

/// Файловете на Dart в защитената памет. Имената им са в `contracts/README.md`.
abstract interface class DataFiles {
  /// Цялото съдържание или null, когато файлът го няма.
  Future<String?> read(String name);

  /// Сменя целия файл наведнъж. При провал хвърля [DataWriteException] и
  /// старият файл остава.
  Future<void> replace(String name, String content);
}

/// Часовникът и зоната на телефона.
abstract interface class PhoneClock {
  /// Сегашният момент: милисекунди от 1.1.1970 в UTC.
  int now();

  /// Разликата на местния час с UTC в дадения момент, в секунди.
  int offsetSecondsAt(int moment);
}

/// Изпълнява тежка работа извън нишката на екрана.
abstract interface class BackgroundWork {
  Future<R> run<R>(FutureOr<R> Function() work);
}

/// Нови глобални идентификатори.
abstract interface class IdSource {
  String newId();
}

/// Всичко отвън, събрано на едно място.
class AppPorts {
  const AppPorts({
    required this.phone,
    required this.files,
    required this.clock,
    required this.background,
    required this.ids,
    required this.appVersion,
  });

  final PhonePort phone;
  final DataFiles files;
  final PhoneClock clock;
  final BackgroundWork background;
  final IdSource ids;
  final String appVersion;
}
