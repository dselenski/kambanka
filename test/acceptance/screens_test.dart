@Tags(['u1'])
library;

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/app_ui/app.dart';

import 'support/fake_ports.dart';

/// Приемни тестове П20 до П25: екраните с измислен Ringer.
///
/// Бутоните и редовете се намират по ключовете от `contracts/README.md`, а
/// текстовете са одобрените.
void main() {
  const minute = 60 * 1000;

  /// 12.01.2027, 9:00 в София.
  const nine = 1799737200000;
  const today = 'plan-1|2027-01-12|slot-1';

  final example = readContract('what-rings/p04-taken-twice.json');
  JsonMap map(String name) => (example['maps']! as JsonMap)[name]! as JsonMap;
  JsonMap record() =>
      ((example['dart']! as List<Object?>).first! as JsonMap)['before']!
          as JsonMap;
  JsonMap waitingRecord() => record()['firstRing']! as JsonMap;
  final taken =
      (((((example['dart']! as List<Object?>).first! as JsonMap)['steps']!
                              as List<Object?>)
                          .first!
                      as JsonMap)['presses']!
                  as List<Object?>)
              .first!
          as JsonMap;

  JsonMap takenRecord() => {
    ...waitingRecord(),
    'lastMapVersion': 2,
    'lastPressNumber': 1,
    'waits': <Object?>[],
    'entries': [
      {
        'intakeKey': today,
        'planVersionId': 'version-1',
        'state': 'taken',
        'plannedAt': nine,
        'takenAt': nine + 4 * minute,
        'zone': 'Europe/Sofia',
        'recordedAt': nine + 4 * minute,
        'pressNumber': 1,
      },
    ],
  };
  JsonMap takenMap() => {...map('новата'), 'lastPressNumber': 1};

  testWidgets('П20 искат се само трите разрешения и може и без тях', (
    tester,
  ) async {
    final world = TestWorld(now: nine - 60 * minute);
    for (final kind in world.phone.permissions.keys.toList()) {
      world.phone.permissions[kind] = 'blocked';
    }
    await _open(tester, world);

    await _tap(tester, 'start_button');
    for (final kind in ['notifications', 'exactAlarm', 'fullScreen']) {
      expect(_byKey('permission_$kind'), findsOneWidget, reason: kind);
    }
    expect(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && key.value.startsWith('permission_');
      }),
      findsNWidgets(3),
      reason: 'няма ред за друго разрешение',
    );
    expect(find.text('Известия'), findsOneWidget);
    expect(find.text('Точен час'), findsOneWidget);
    expect(find.text('Напомняне на цял екран'), findsOneWidget);

    await _tap(tester, 'permissions_next_button');
    expect(world.phone.openedSettings, ['notifications']);
    await _return(tester, world, {'notifications': 'ok'});
    expect(_inside('permission_notifications', 'разрешени'), findsOneWidget);
    expect(find.text('1 от 3 е готово'), findsOneWidget);

    await _tap(tester, 'permissions_next_button');
    expect(world.phone.openedSettings, ['notifications', 'exactAlarm']);
    await _return(tester, world, {'exactAlarm': 'ok'});
    expect(_inside('permission_exactAlarm', 'разрешен'), findsOneWidget);
    expect(find.text('2 от 3 са готови'), findsOneWidget);

    // Цял екран се отказва: стъпката остава неготова и може да се продължи.
    await _tap(tester, 'permissions_next_button');
    expect(world.phone.openedSettings, [
      'notifications',
      'exactAlarm',
      'fullScreen',
    ]);
    await _return(tester, world, {});
    expect(
      _inside(
        'permission_fullScreen',
        'не е разрешено; ще звъни, но като известие',
      ),
      findsOneWidget,
    );
    expect(find.text('2 от 3 са готови'), findsOneWidget);
    await _tap(tester, 'permissions_later_button');
    expect(_byKey('name_field'), findsOneWidget);
    expect(_byKey('time_field'), findsOneWidget);
    await _close(tester);
  });

  group('П21 „Запази“ с пропуск', () {
    const nameMissing = 'Напиши името на лекарството.';
    const timeMissing = 'Избери час.';

    Future<TestWorld> openForm(WidgetTester tester) async {
      final world = TestWorld(now: nine - 60 * minute);
      await _open(tester, world);
      await _tap(tester, 'start_button');
      expect(_byKey('name_field'), findsOneWidget);
      return world;
    }

    void expectNothingSaved(TestWorld world) {
      expect(world.files.contents[firstRingFile], isNull);
      expect(world.phone.map, isNull);
      expect(_byKey('save_button'), findsOneWidget);
    }

    testWidgets('липсват и двете', (tester) async {
      final world = await openForm(tester);
      await _tap(tester, 'save_button');
      expect(find.text(nameMissing), findsOneWidget);
      expect(find.text(timeMissing), findsOneWidget);
      expectNothingSaved(world);
      await _close(tester);
    });

    testWidgets('липсва часът, името остава', (tester) async {
      final world = await openForm(tester);
      await tester.enterText(_byKey('name_field'), 'Примерол');
      await _tap(tester, 'save_button');
      expect(find.text(nameMissing), findsNothing);
      expect(find.text(timeMissing), findsOneWidget);
      expect(_inside('name_field', 'Примерол'), findsOneWidget);
      expectNothingSaved(world);
      await _close(tester);
    });

    testWidgets('името е само от интервали, часът остава', (tester) async {
      final world = await openForm(tester);
      await tester.enterText(_byKey('name_field'), '   ');
      await _tap(tester, 'time_field');
      // Барабанът започва от сегашния час: 8:00.
      await _tap(tester, 'time_done_button');
      await _tap(tester, 'save_button');
      expect(find.text(nameMissing), findsOneWidget);
      expect(find.text(timeMissing), findsNothing);
      expect(_inside('time_field', '8:00'), findsOneWidget);
      expectNothingSaved(world);
      await _close(tester);
    });
  });

  testWidgets('П22 след „Взех“ записът се вижда', (tester) async {
    final world = TestWorld(
      now: nine + 10 * minute,
      firstRing: waitingRecord(),
      map: map('старата'),
      presses: [taken],
    );
    await _open(tester, world);

    expect(_inside('intake_row_$today', 'Примерол'), findsOneWidget);
    expect(_inside('intake_row_$today', 'Взето'), findsOneWidget);
    expect(_inside('intake_row_$today', 'взето в 9:04'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('П22 докосване на чакащ прием отваря напомнянето', (
    tester,
  ) async {
    final world = TestWorld(
      now: nine + minute,
      firstRing: waitingRecord(),
      map: map('старата'),
    );
    await _open(tester, world);

    expect(_inside('intake_row_$today', 'Сега'), findsOneWidget);
    expect(world.phone.openedReminders, isEmpty);
    await _tap(tester, 'intake_row_$today');
    expect(world.phone.openedReminders, [today]);
    expect(_byKey('entries_sheet'), findsNothing);
    await _close(tester);
  });

  testWidgets('П23 „Не е взето“ оставя и стария, и новия ред', (tester) async {
    final world = TestWorld(
      now: nine + 10 * minute,
      firstRing: takenRecord(),
      map: takenMap(),
    );
    await _open(tester, world);

    await _tap(tester, 'intake_row_$today');
    expect(_inside('entries_sheet', 'Взето в 9:04'), findsOneWidget);
    expect(
      _inside('entries_sheet', 'Приемът пак ще чака отговор.'),
      findsOneWidget,
    );
    await _tap(tester, 'not_taken_button');

    // Листът може да остане отворен или да се отвори пак от реда на приема.
    if (_byKey('entries_sheet').evaluate().isEmpty) {
      await _tap(tester, 'intake_entries_$today');
    }
    expect(_inside('entries_sheet', 'Взето в 9:04'), findsOneWidget);
    expect(
      _inside('entries_sheet', 'Не е взето, записано в 9:10'),
      findsOneWidget,
    );
    final states = [
      for (final entry in world.files.firstRing['entries']! as List<Object?>)
        (entry! as JsonMap)['state'],
    ];
    expect(states, ['taken', 'waiting']);
    await _close(tester);
  });

  group('П24 нечетим временен запис', () {
    const message =
        'Записите не могат да се прочетат. '
        'Напомнянията звънят по стария график.';

    Future<void> check(WidgetTester tester, String content) async {
      final world = TestWorld(now: nine - 60 * minute, map: map('старата'));
      world.files.contents[firstRingFile] = content;
      await _open(tester, world);

      expect(_inside('message_band', message), findsOneWidget);
      expect(_inside('message_band', 'Опитай пак'), findsOneWidget);
      expect(_byKey('start_button'), findsNothing);
      await _tap(tester, 'retry_button');
      expect(_inside('message_band', message), findsOneWidget);

      expect(world.files.contents[firstRingFile], content);
      expect(world.phone.mapResults, isEmpty, reason: 'нова карта не се прави');
      expect(world.phone.map, map('старата'));
      await _close(tester);
    }

    testWidgets('повреден', (tester) async {
      final whole = jsonEncode(waitingRecord());
      await check(tester, whole.substring(0, whole.length ~/ 2));
    });

    testWidgets('от по-нова версия', (tester) async {
      await check(tester, jsonEncode({...waitingRecord(), 'formatVersion': 2}));
    });
  });

  group('П25 записът не става', () {
    const free = 'Освободи място в телефона.';

    TestWorld saved() => TestWorld(
      now: nine - 60 * minute,
      firstRing: {...waitingRecord(), 'waits': <Object?>[]},
      map: map('старата'),
    );

    testWidgets('паметта е пълна при „Запази“', (tester) async {
      final world = saved();
      await _open(tester, world);
      final before = world.files.contents[firstRingFile];
      final accepted = world.phone.map;

      await _tap(tester, 'name_row_medicine-1');
      await tester.enterText(_byKey('name_field'), 'Образцин');
      world.files.failWith = WriteProblem.noSpace;
      await _tap(tester, 'save_button');

      expect(find.textContaining('Не се записа.'), findsOneWidget);
      expect(find.textContaining(free), findsOneWidget);
      expect(_byKey('retry_button'), findsOneWidget);
      expect(_inside('name_field', 'Образцин'), findsOneWidget);
      expect(world.files.contents[firstRingFile], before);
      expect(world.phone.map, accepted);

      // Щом има място, „Опитай пак“ записва.
      world.files.failWith = null;
      await _tap(tester, 'retry_button');
      final names = world.files.firstRing['names']! as List<Object?>;
      expect((names.single! as JsonMap)['name'], 'Образцин');
      expect(_inside('name_row_medicine-1', 'Образцин'), findsOneWidget);
      await _close(tester);
    });

    const rejected = 'Напомнянията не са обновени и звънят по стария график.';
    for (final (code, hasSpace) in [
      ('writeFailed', true),
      ('noSpace', false),
    ]) {
      testWidgets('картата е отказана с $code', (tester) async {
        final world = saved()..phone.refuseMapsWith = code;
        final accepted = world.phone.map;
        await _open(tester, world);

        expect(
          find.descendant(
            of: _byKey('message_band'),
            matching: find.textContaining(rejected),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(free),
          hasSpace ? findsNothing : findsOneWidget,
        );
        expect(world.phone.map, accepted);

        // „Опитай пак“ маха съобщението, щом картата се приеме.
        world.phone.refuseMapsWith = null;
        await _tap(tester, 'retry_button');
        expect(_byKey('message_band'), findsNothing);
        expect(
          world.phone.map!['mapVersion'],
          greaterThan(accepted!['mapVersion']! as int),
        );
        await _close(tester);
      });
    }
  });
}

Finder _byKey(String key) => find.byKey(ValueKey<String>(key));

/// Точно този текст вътре в елемента с ключа.
Finder _inside(String key, String text) =>
    find.descendant(of: _byKey(key), matching: find.text(text));

Future<void> _open(WidgetTester tester, TestWorld world) async {
  await tester.pumpWidget(createKambankaApp(world.ports));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(_byKey(key));
  await tester.pumpAndSettle();
}

/// Човекът излиза в настройките и се връща.
Future<void> _return(
  WidgetTester tester,
  TestWorld world,
  Map<String, String> permissions,
) async {
  for (final state in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  world.phone.permissions.addAll(permissions);
  for (final state in const [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await tester.pumpAndSettle();
}

/// Маха приложението, за да спре и опресняването на всяка минута.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
}
