import 'package:flutter/widgets.dart';

import '../app_ports.dart';
import '../reminders/reminders.dart';

/// Цялото приложение с екрани 1, 3, 4 и 10. Ключовете на бутоните и редовете са
/// в `contracts/README.md`, раздел „Ключове в екраните“.
///
/// [reminders] е логиката, която вече отговаря на Ringer; без нея се прави нова.
Widget createKambankaApp(AppPorts ports, {Reminders? reminders}) =>
    throw UnimplementedError('Екраните още не са написани.');
