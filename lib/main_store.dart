import 'package:flutter/widgets.dart';

import 'app_ui/app.dart';
import 'phone/phone_ports.dart';

/// Начална точка на изданието. Не споменава кода за пробите, затова той не се
/// компилира в него.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(createKambankaApp(createPhonePorts()));
}
