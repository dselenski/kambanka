@Tags(['u1'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';

import '../acceptance/support/fake_ports.dart';
import 'support.dart';

void main() {
  testWidgets('първото отваряне казва какво прави приложението', (
    tester,
  ) async {
    final world = TestWorld(now: nine);
    await openApp(tester, world);

    expect(
      find.text('Камбанка звъни, когато е време за лекарство'),
      findsOneWidget,
    );
    expect(
      find.text('Данните остават на този телефон. Без регистрация.'),
      findsOneWidget,
    );
    expect(world.files.contents, isEmpty);
    await closeApp(tester);
  });

  testWidgets('без екран приложението не се отваря', (tester) async {
    // Ringer пуска същия код за карта, без никой да гледа.
    final world = TestWorld(now: nine, firstRing: savedRecord());
    hide(tester);
    await openApp(tester, world);
    expect(world.phone.mapResults, isEmpty);

    await show(tester);
    expect(byKey('name_row_medicine-1'), findsOneWidget);
    expect(world.phone.mapResults, ['accepted']);
    await closeApp(tester);
  });

  testWidgets('„По-късно“ важи до следващото отваряне', (tester) async {
    final world = TestWorld(now: nine, firstRing: savedRecord());
    world.phone.permissions['exactAlarm'] = 'blocked';
    await openApp(tester, world);
    await tapKey(tester, 'permissions_later_button');
    expect(byKey('name_row_medicine-1'), findsOneWidget);

    // Връщане от друго приложение не е ново отваряне.
    hide(tester);
    await show(tester);
    expect(byKey('permissions_later_button'), findsNothing);

    hide(tester, isClosed: true);
    await show(tester);
    expect(byKey('permissions_later_button'), findsOneWidget);
    await closeApp(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets('контрастът, размерът и имената на бутоните стигат, '
        '${brightness.name}', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        for (final guideline in [
          textContrastGuideline,
          androidTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline));
        }
      }

      final fresh = TestWorld(now: nine);
      fresh.phone.permissions['exactAlarm'] = 'blocked';
      await openApp(tester, fresh);
      await check();
      await tapKey(tester, 'start_button');
      await check();
      await tapKey(tester, 'permissions_later_button');
      await tapKey(tester, 'save_button');
      await check();
      await tapKey(tester, 'time_field');
      await check();
      await closeApp(tester);

      final used = TestWorld(
        now: nine + 5 * minute,
        firstRing: savedRecord(
          entries: [
            entry('noAnswer', nine - 2 * day + 60 * minute, daysAgo: 2),
            entry('taken', nine - day + 7 * minute, daysAgo: 1),
            entry('waiting', nine + 3 * minute),
          ],
        ),
      );
      used.phone.refuseMapsWith = 'noSpace';
      await openApp(tester, used);
      await check();
      await tapKey(tester, 'intake_row_${intakeKey('2027-01-11')}');
      await check();
      await closeApp(tester);
      semantics.dispose();
    });
  }

  testWidgets('с два пъти по-едър текст всичко се побира и се стига', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final world = TestWorld(now: nine);
    for (final kind in world.phone.permissions.keys.toList()) {
      world.phone.permissions[kind] = 'blocked';
    }
    await openApp(tester, world);
    await tapKey(tester, 'start_button');
    await tapKey(tester, 'permissions_later_button');
    await tapKey(tester, 'save_button');
    await tester.enterText(byKey('name_field'), 'Примерол');
    await tapKey(tester, 'time_field');
    await tapKey(tester, 'time_done_button');
    world.files.failWith = WriteProblem.noSpace;
    await tapKey(tester, 'save_button');
    world.files.failWith = null;
    await tapKey(tester, 'retry_button');
    expect(byKey('name_row_medicine-1'), findsNothing);
    expect(find.text('Примерол'), findsOneWidget);
    // Препълнен ред би провалил теста сам.
    await closeApp(tester);
  });
}
