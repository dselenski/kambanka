import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Пробен тест за `integration_test`: вика се от `tool/emulator_tests.dart`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('тестът рисува на истински Android', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Text('Камбанка'),
      ),
    );
    expect(Platform.isAndroid, isTrue);
    expect(tester.view.physicalSize.isEmpty, isFalse);
    expect(tester.getSize(find.text('Камбанка')).width, greaterThan(0));
  });
}
