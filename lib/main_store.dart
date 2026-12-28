import 'package:flutter/widgets.dart';

import 'app_ui/app.dart';
import 'phone/phone_channel.dart';
import 'phone/phone_ports.dart';
import 'reminders/reminders.dart';
import 'unhandled_errors.dart';

/// Начална точка на изданието. Не споменава кода за пробите, затова той не се
/// компилира в него.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final ports = createPhonePorts();
  final reminders = createReminders(ports);
  recordUnhandledErrors(reminders);
  answerWakes(reminders);
  runApp(createKambankaApp(ports, reminders: reminders));
}
