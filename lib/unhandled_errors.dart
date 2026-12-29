import 'package:flutter/foundation.dart';

import 'reminders/reminders.dart';

/// Необработените грешки отиват в дневника само с вида и мястото си.
///
/// Без това Flutter пише съобщението в системния дневник, а в него може да има
/// име на лекарство (BR8.2). В debug грешката се вижда и на компютъра.
void recordUnhandledErrors(Reminders reminders) {
  FlutterError.onError = (details) {
    if (kDebugMode) FlutterError.presentError(details);
    reminders.reportError(details.exception, place: 'flutter');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    reminders.reportError(error, place: 'app');
    return !kDebugMode;
  };
}
