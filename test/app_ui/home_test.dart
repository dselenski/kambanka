@Tags(['u1'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';

import '../acceptance/support/fake_ports.dart';
import 'support.dart';

void main() {
  final today = intakeKey('2027-01-12');
  final row = 'intake_row_$today';

  testWidgets('чакащият прием казва кога ще звънне пак и докога чака', (
    tester,
  ) async {
    final world = TestWorld(now: nine + 9 * minute, firstRing: savedRecord());
    await openApp(tester, world);
    expect(inside(row, 'Ще звънне пак в 9:10.'), findsOneWidget);
    expect(find.text('Ще звънне утре в 9:00.'), findsOneWidget);

    // Точно в опита следващият е след още 10 минути.
    world.clock.moment = nine + 10 * minute;
    await tester.pump(const Duration(minutes: 1));
    expect(inside(row, 'Ще звънне пак в 9:20.'), findsOneWidget);

    world.clock.moment = nine + 50 * minute;
    await tester.pump(const Duration(minutes: 1));
    expect(inside(row, 'Няма да звънне пак, чака до 10:00.'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('щом звънне по средата на минутата, редът казва следващия опит', (
    tester,
  ) async {
    // „Спри звука“ е било в 9:01:30, затова опитът е в 9:06:30.
    final attempt = nine + 6 * minute + 30 * 1000;
    final world = TestWorld(
      now: nine + 6 * minute,
      firstRing: {
        ...savedRecord(),
        'waits': [
          {
            'intakeKey': today,
            'planVersionId': 'version-1',
            'plannedAt': nine,
            'windowStart': nine,
            'attemptsFrom': attempt,
          },
        ],
      },
    );
    await openApp(tester, world);
    expect(inside(row, 'Ще звънне пак в 9:06.'), findsOneWidget);

    world.clock.moment = attempt;
    await tester.pump(const Duration(seconds: 30));
    expect(inside(row, 'Ще звънне пак в 9:16.'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('приемът се появява в часа си, без да се докосва нищо', (
    tester,
  ) async {
    final world = TestWorld(
      now: nine - minute,
      firstRing: savedRecord(checkedUntil: nine - minute),
    );
    await openApp(tester, world);
    expect(find.text('Ще звънне днес в 9:00.'), findsOneWidget);
    expect(find.text('Още няма записи'), findsOneWidget);

    world.clock.moment = nine;
    await tester.pump(const Duration(minutes: 1));
    expect(inside(row, 'Сега'), findsOneWidget);
    expect(find.text('Още няма записи'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('записаното е по дни, най-новият първо', (tester) async {
    final world = TestWorld(
      now: nine + 5 * minute,
      firstRing: savedRecord(
        entries: [
          entry('noAnswer', nine - 2 * day + 60 * minute, daysAgo: 2),
          entry('taken', nine - day + 7 * minute, daysAgo: 1),
          entry('taken', nine + 4 * minute),
        ],
      ),
    );
    await openApp(tester, world);
    expect(find.text('вторник, 12 януари'), findsOneWidget);
    expect(inside(row, 'взето в 9:04'), findsOneWidget);
    expect(
      inside('intake_row_${intakeKey('2027-01-10')}', 'Няма отговор'),
      findsOneWidget,
    );
    final tops = [
      for (final text in ['взето в 9:04', 'Вчера, 11 януари', '10 януари'])
        tester.getTopLeft(find.text(text)).dy,
    ];
    expect(tops, [...tops]..sort());
    await closeApp(tester);
  });

  testWidgets('500 реда история не губят нищо и не менят звъненето', (
    tester,
  ) async {
    // 125 дни по четири реда: взето, върнато, „няма отговор“, пак взето.
    final entries = [
      for (var daysAgo = 125; daysAgo > 0; daysAgo--)
        for (final (state, after) in const [
          ('taken', 2),
          ('waiting', 3),
          ('noAnswer', 60),
          ('taken', 70),
        ])
          entry(state, nine - daysAgo * day + after * minute, daysAgo: daysAgo),
    ];
    expect(entries, hasLength(500));
    TestWorld world(List<JsonMap> entries) => TestWorld(
      now: nine + minute,
      firstRing: savedRecord(
        names: [medicine(from: '2026-09-01')],
        entries: entries,
      ),
    );

    // Без история звъненето е същото: картата не зависи от старите редове.
    final empty = world(const []);
    await openApp(tester, empty);
    await closeApp(tester);
    final full = world(entries);
    await openApp(tester, full);
    expect(full.phone.map!['rings'], isNotEmpty);
    expect(full.phone.map!['rings'], empty.phone.map!['rings']);
    expect(inside(row, 'Сега'), findsOneWidget);
    expect(find.text('Вчера, 11 януари'), findsOneWidget);
    expect(full.files.firstRing['entries'], entries);

    // Новият отговор е ред 501, а старите са непокътнати.
    full.clock.moment = nine + 2 * minute;
    full.phone.press({
      'formatVersion': 1,
      'dataSetId': 'data-set-1',
      'pressNumber': 1,
      'source': 'reminder',
      'action': 'taken',
      'intakes': [
        {'intakeKey': today, 'planVersionId': 'version-1', 'plannedAt': nine},
      ],
      'mapVersion': full.phone.map!['mapVersion'],
      'pressedAt': nine + 2 * minute,
      'takenAt': nine + 2 * minute,
      'bootCount': 7,
      'elapsedMs': 1,
    });
    hide(tester);
    await show(tester);
    expect(inside(row, 'взето в 9:02'), findsOneWidget);
    final saved = full.files.firstRing['entries']! as List<Object?>;
    expect(saved, hasLength(501));
    expect(saved.take(500), entries);
    expect((saved.last! as JsonMap)['state'], 'taken');

    // И най-старият ден се стига и пази всичките си редове.
    final oldest = entries.first['intakeKey']! as String;
    await tester.scrollUntilVisible(
      byKey('intake_row_$oldest'),
      2000,
      maxScrolls: 200,
      scrollable: find.byType(Scrollable).first,
    );
    await tapKey(tester, 'intake_row_$oldest');
    expect(inside('entries_sheet', 'Взето в 9:02'), findsOneWidget);
    expect(inside('entries_sheet', 'Взето в 10:10'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('английски телефон с 12-часов часовник показва „21:05“', (
    tester,
  ) async {
    final platform = tester.platformDispatcher;
    platform.localesTestValue = const [Locale('en', 'US')];
    platform.alwaysUse24HourFormatTestValue = false;
    addTearDown(platform.clearAllTestValues);
    final world = TestWorld(
      now: nine,
      firstRing: savedRecord(names: [medicine(time: '21:05')]),
    );
    await openApp(tester, world);
    expect(find.text('Ще звънне днес в 21:05.'), findsOneWidget);
    await tapKey(tester, 'name_row_medicine-1');
    expect(inside('time_field', '21:05'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('екран 1 с редове и листът се побират и с двоен текст', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final world = TestWorld(
      now: nine + 5 * minute,
      firstRing: savedRecord(
        entries: [
          entry('noAnswer', nine - 2 * day + 60 * minute, daysAgo: 2),
          entry('taken', nine - day + 7 * minute, daysAgo: 1),
          entry('taken', nine + 2 * minute),
          entry('waiting', nine + 3 * minute),
        ],
      ),
    );
    // Препълнен ред би провалил теста сам.
    await openApp(tester, world);
    await tapKey(tester, 'intake_entries_$today');
    expect(inside('entries_sheet', 'Взето в 9:02'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapKey(tester, 'intake_row_${intakeKey('2027-01-11')}');
    await tester.ensureVisible(byKey('not_taken_button'));
    await tester.pumpAndSettle();
    expect(byKey('not_taken_button').hitTestable(), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('върнат прием с нов час се вижда и преди да звънне', (
    tester,
  ) async {
    final world = TestWorld(
      now: nine + 5 * minute,
      firstRing: savedRecord(
        names: [medicine(time: '09:20')],
        entries: [
          entry('taken', nine + 2 * minute),
          entry('waiting', nine + 3 * minute),
        ],
      ),
    );
    await openApp(tester, world);
    expect(inside(row, 'Предстои'), findsOneWidget);
    expect(inside(row, 'Ще звънне в 9:20.'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('чакащ прием с редове ги показва от „Виж записаното“', (
    tester,
  ) async {
    final world = TestWorld(
      now: nine + 5 * minute,
      firstRing: savedRecord(
        entries: [
          entry('taken', nine + 2 * minute),
          entry('waiting', nine + 3 * minute),
        ],
      ),
    );
    await openApp(tester, world);
    await tapKey(tester, 'intake_entries_$today');
    expect(inside('entries_sheet', 'Примерол, 9:00'), findsOneWidget);
    final newest = tester.getTopLeft(find.text('Не е взето, записано в 9:03'));
    expect(
      newest.dy,
      lessThan(tester.getTopLeft(find.text('Взето в 9:02')).dy),
    );
    expect(byKey('not_taken_button'), findsNothing);
    await tapText(tester, 'Назад');
    expect(byKey('entries_sheet'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('късно „Не е взето“ казва какво ще стане и показва провала', (
    tester,
  ) async {
    final world = TestWorld(
      now: nine + 90 * minute,
      firstRing: savedRecord(entries: [entry('taken', nine + 4 * minute)]),
    );
    await openApp(tester, world);
    await tapKey(tester, row);
    expect(
      find.text('Приемът ще се запише като „няма отговор“.'),
      findsOneWidget,
    );

    world.files.failWith = WriteProblem.failed;
    await tapKey(tester, 'not_taken_button');
    expect(inside('entries_sheet', 'Не се записа.'), findsOneWidget);
    expect(inside('entries_sheet', 'Взето в 9:04'), findsOneWidget);

    world.files.failWith = null;
    await tapKey(tester, 'not_taken_button');
    expect(find.text('Не се записа.'), findsNothing);
    expect(find.text('Няма отговор, записано в 10:30'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('само с пробни имена може да се добави лекарство', (
    tester,
  ) async {
    final world = TestWorld(
      now: nine,
      firstRing: savedRecord(
        names: [medicine(name: 'проба 1', isTest: true, time: '10:00')],
      ),
    );
    await openApp(tester, world);
    // Пробното име не се докосва.
    await tapKey(tester, 'name_row_medicine-1');
    expect(byKey('name_field'), findsNothing);

    await tapText(tester, 'Добави лекарство');
    await tester.enterText(byKey('name_field'), 'Примерол');
    await tapKey(tester, 'time_field');
    await tapKey(tester, 'time_done_button');
    await tapKey(tester, 'save_button');
    expect(find.text('Примерол'), findsOneWidget);
    expect(find.text('проба 1'), findsOneWidget);
    expect(find.text('Добави лекарство'), findsNothing);
    await closeApp(tester);
  });

  testWidgets('в заден план екранът не се опреснява', (tester) async {
    final world = TestWorld(now: nine - minute, firstRing: savedRecord());
    await openApp(tester, world);
    hide(tester);
    world.clock.moment = nine;
    await tester.pump(const Duration(minutes: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.byKey(ValueKey(row)), findsNothing);

    await show(tester);
    expect(byKey(row), findsOneWidget);
    await closeApp(tester);
  });
}
