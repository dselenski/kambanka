import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/app_ui/app.dart';

import '../acceptance/support/fake_ports.dart';

const minute = 60 * 1000;

/// 12.01.2027, 9:00 в София.
const nine = 1799737200000;
const day = 24 * 60 * minute;

String intakeKey(String date, {int plan = 1}) => 'plan-$plan|$date|slot-$plan';

JsonMap medicine({
  int number = 1,
  String name = 'Примерол',
  bool isTest = false,
  String time = '09:00',
  String from = '2027-01-05',
}) => {
  'medicineId': 'medicine-$number',
  'planId': 'plan-$number',
  'slotId': 'slot-$number',
  'name': name,
  'isTest': isTest,
  'createdAt': nine - 10 * day,
  'versions': [
    {
      'planVersionId': 'version-$number',
      'localTime': time,
      'zone': 'Europe/Sofia',
      'fromDate': from,
      'createdAt': nine - 10 * day,
    },
  ],
};

/// Ред за „Примерол“ в 9:00 на 12 януари или [daysAgo] по-рано.
JsonMap entry(String state, int recordedAt, {int daysAgo = 0}) => {
  'intakeKey': intakeKey(
    DateTime.utc(2027, 1, 12 - daysAgo).toIso8601String().substring(0, 10),
  ),
  'planVersionId': 'version-1',
  'state': state,
  'plannedAt': nine - daysAgo * day,
  if (state == 'taken') 'takenAt': recordedAt,
  'zone': 'Europe/Sofia',
  'recordedAt': recordedAt,
  'pressNumber': 0,
};

JsonMap savedRecord({
  List<JsonMap>? names,
  List<JsonMap> entries = const [],
  int? checkedUntil,
}) => {
  'formatVersion': 1,
  'dataSetId': 'data-set-1',
  'lastMapVersion': 1,
  'checkedUntil': checkedUntil ?? nine - 61 * minute,
  'lastPressNumber': 0,
  'personId': 'person-1',
  'names': names ?? [medicine()],
  'waits': <Object?>[],
  'entries': entries,
};

Finder byKey(String key) => find.byKey(ValueKey<String>(key));

Finder inside(String key, String text) =>
    find.descendant(of: byKey(key), matching: find.text(text));

Future<void> openApp(WidgetTester tester, TestWorld world) async {
  // Таймерът за всяка минута спира заедно с приложението.
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pumpWidget(createKambankaApp(world.ports));
  await tester.pumpAndSettle();
}

Future<void> closeApp(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox());

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(byKey(key));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// Приложението минава в заден план; с [isClosed] екранът му е затворен.
void hide(WidgetTester tester, {bool isClosed = false}) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    if (isClosed) AppLifecycleState.detached,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

Future<void> show(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpAndSettle();
}
