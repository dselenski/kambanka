import 'package:flutter/widgets.dart';

import 'app_ui/app.dart';
import 'phone/phone_channel.dart';
import 'phone/phone_ports.dart';
import 'probe/probe_reminders.dart';
import 'unhandled_errors.dart';

/// Начална точка на пробната версия. Само тя включва кода за пробите (К14).
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final ports = createPhonePorts();
  final reminders = createProbeReminders(ports);
  recordUnhandledErrors(reminders);
  answerWakes(reminders);
  runApp(createKambankaApp(ports, reminders: reminders));
}
