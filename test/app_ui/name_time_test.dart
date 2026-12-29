@Tags(['u1'])
library;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../acceptance/support/fake_ports.dart';
import 'support.dart';

void main() {
  Future<TestWorld> openNew(WidgetTester tester) async {
    final world = TestWorld(now: nine);
    await openApp(tester, world);
    await tapKey(tester, 'start_button');
    return world;
  }

  String name(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('името е до 100 знака, без нов ред и без учене', (tester) async {
    await openNew(tester);
    await tester.enterText(byKey('name_field'), 'Капки\nПроба');
    expect(name(tester), 'Капки Проба');
    await tester.enterText(byKey('name_field'), 'П' * 101);
    expect(name(tester), 'П' * 100);

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.enableIMEPersonalizedLearning, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(field.autocorrect, isFalse);
    expect(field.autofillHints, isNull);
    await closeApp(tester);
  });

  testWidgets('барабанът се върти с екранния четец по едно и в кръг', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await openNew(tester);
    await tapKey(tester, 'time_field');

    Future<void> act(String label, SemanticsAction action) async {
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      node.owner!.performAction(node.id, action);
      await tester.pumpAndSettle();
    }

    String value(String label) =>
        tester.getSemantics(find.bySemanticsLabel(label)).value;

    expect((value('Часове'), value('Минути')), ('9', '00'));
    await act('Часове', SemanticsAction.increase);
    await act('Минути', SemanticsAction.decrease);
    expect((value('Часове'), value('Минути')), ('10', '59'));

    await tapKey(tester, 'time_done_button');
    expect(inside('time_field', '10:59'), findsOneWidget);
    await closeApp(tester);
    semantics.dispose();
  });

  testWidgets('грешката се маха, щом полето се попълни', (tester) async {
    await openNew(tester);
    await tapKey(tester, 'save_button');
    // Курсорът е в първото сгрешено поле.
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );

    await tester.enterText(byKey('name_field'), 'Примерол');
    await tester.pumpAndSettle();
    expect(find.text('Напиши името на лекарството.'), findsNothing);
    expect(find.text('Избери час.'), findsOneWidget);
    await tapKey(tester, 'time_field');
    await tapKey(tester, 'time_done_button');
    expect(find.text('Избери час.'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('ново име се записва веднъж и се вижда на екран 1', (
    tester,
  ) async {
    final world = await openNew(tester);
    await tester.enterText(byKey('name_field'), '  Примерол ');
    await tapKey(tester, 'time_field');
    await tapKey(tester, 'time_done_button');
    await tester.tap(byKey('save_button'));
    // Второ докосване, преди записът да е свършил.
    await tester.tap(byKey('save_button'), warnIfMissed: false);
    await tester.pumpAndSettle();

    final names = world.files.firstRing['names']! as List<Object?>;
    expect((names.single! as JsonMap)['name'], 'Примерол');
    // 9:00 вече е минал.
    expect(find.text('Ще звънне утре в 9:00.'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('„Назад“ след въведено пита и нищо не записва', (tester) async {
    final world = await openNew(tester);
    await tester.enterText(byKey('name_field'), 'Примерол');
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Да изляза ли без запис?'), findsOneWidget);
    await tapText(tester, 'Остани');
    expect(name(tester), 'Примерол');

    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Излез');
    expect(byKey('start_button'), findsOneWidget);
    expect(world.files.contents[firstRingFile], isNull);
    await closeApp(tester);
  });

  testWidgets('„Запази“ стои над клавиатурата', (tester) async {
    await openNew(tester);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 250 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    final screen =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      tester.getBottomLeft(byKey('save_button')).dy,
      lessThanOrEqualTo(screen - 250),
    );
    expect(byKey('name_field').hitTestable(), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('смяната започва от записаното, а „Назад“ не пита', (
    tester,
  ) async {
    final world = TestWorld(now: nine, firstRing: savedRecord());
    await openApp(tester, world);
    await tapKey(tester, 'name_row_medicine-1');
    expect(find.text('Промени'), findsOneWidget);
    expect(inside('name_field', 'Примерол'), findsOneWidget);
    expect(inside('time_field', '9:00'), findsOneWidget);

    await tester.enterText(byKey('name_field'), 'Образцин');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(inside('name_row_medicine-1', 'Примерол'), findsOneWidget);
    await closeApp(tester);
  });
}
