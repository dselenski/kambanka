import 'package:flutter/widgets.dart';

import 'app_ui/app.dart';
import 'phone/phone_ports.dart';

/// Начална точка на пробната версия. Само тя ще включва кода за пробите (К14).
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(createKambankaApp(createPhonePorts()));
}
