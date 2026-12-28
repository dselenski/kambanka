import 'package:flutter/widgets.dart';

import 'app_ui/app.dart';
import 'phone/phone_channel.dart';
import 'phone/phone_ports.dart';
import 'reminders/reminders.dart';

/// Начална точка на пробната версия. Само тя ще включва кода за пробите (К14).
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final ports = createPhonePorts();
  final reminders = createReminders(ports);
  answerWakes(reminders);
  runApp(createKambankaApp(ports, reminders: reminders));
}
