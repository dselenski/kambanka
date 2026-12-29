@Tags(['u1'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/app_ui/app.dart';

import '../acceptance/support/fake_ports.dart';
import 'support.dart';

/// Телефон, който не отговаря за разрешенията.
class _SilentPhone implements PhonePort {
  _SilentPhone(this._phone);

  final PhonePort _phone;

  @override
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]) =>
      method == 'phoneState'
      ? throw StateError('няма отговор за Примерол')
      : _phone.call(method, arguments);
}

/// Телефон, който иска и пускане след рестарт. Дали е включено, не казва.
class _HonorPhone implements PhonePort {
  _HonorPhone(this._phone);

  final PhonePort _phone;
  String state = 'unknown';

  @override
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]) async {
    if (method == 'confirmSetting') {
      expect(arguments, {'kind': 'autoStart'});
      state = 'ok';
      return const {};
    }
    final answer = await _phone.call(method, arguments);
    if (method != 'phoneState') return answer;
    return {
      'permissions': [
        ...answer['permissions']! as List<Object?>,
        {'kind': 'autoStart', 'state': state, 'guide': 'honor'},
      ],
    };
  }
}

Future<void> _openWith(
  WidgetTester tester,
  TestWorld world,
  PhonePort phone,
) async {
  await tester.pumpWidget(
    createKambankaApp(
      AppPorts(
        phone: phone,
        files: world.files,
        clock: world.clock,
        background: world.ports.background,
        ids: world.ports.ids,
        appVersion: world.ports.appVersion,
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tapKey(tester, 'start_button');
}

void main() {
  testWidgets('непознатото не е готово', (tester) async {
    final world = TestWorld(now: nine);
    world.phone.permissions['notifications'] = 'unknown';
    await openApp(tester, world);
    await tapKey(tester, 'start_button');

    expect(
      inside('permission_notifications', 'не са разрешени'),
      findsOneWidget,
    );
    expect(inside('permission_exactAlarm', 'разрешен'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('дадено „на цял екран“ няма ред и не се брои', (tester) async {
    final world = TestWorld(now: nine);
    world.phone.permissions['exactAlarm'] = 'blocked';
    await openApp(tester, world);
    await tapKey(tester, 'start_button');

    expect(byKey('permission_fullScreen'), findsNothing);
    expect(find.text('1 от 2 е готово'), findsOneWidget);
    expect(inside('permission_exactAlarm', 'не е разрешен'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('дали пускането след рестарт е включено, казва човекът', (
    tester,
  ) async {
    final world = TestWorld(now: nine);
    await _openWith(tester, world, _HonorPhone(world.phone));
    expect(find.text('2 от 3 са готови'), findsOneWidget);
    expect(find.textContaining('След последния рестарт'), findsNothing);
    expect(find.textContaining('Намери Камбанка в списъка.'), findsOneWidget);
    expect(byKey('permissions_confirm_button'), findsNothing);
    await tapKey(tester, 'permissions_next_button');
    expect(world.phone.openedSettings, ['autoStart']);

    // Връщането само по себе си не значи, че е включено.
    hide(tester);
    await show(tester);
    expect(find.text('2 от 3 са готови'), findsOneWidget);
    expect(find.textContaining('Включена ли е'), findsOneWidget);
    await tapKey(tester, 'permissions_confirm_button');
    expect(find.text('Всичко е готово.'), findsOneWidget);
    await tapKey(tester, 'permissions_continue_button');
    expect(byKey('name_field'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('пропуснат рестарт се казва и когато вече има име', (
    tester,
  ) async {
    final world = TestWorld(now: nine, firstRing: savedRecord());
    world.phone.permissions['autoStart'] = 'blocked';
    await openApp(tester, world);
    expect(
      find.textContaining('След последния рестарт телефонът не пусна'),
      findsOneWidget,
    );
    await closeApp(tester);
  });

  testWidgets('пропуснат рестарт се казва и докато приложението е отворено', (
    tester,
  ) async {
    final missed = find.textContaining('След последния рестарт телефонът');
    final world = TestWorld(now: nine, firstRing: savedRecord());
    await openApp(tester, world);
    expect(missed, findsNothing);

    world.phone.permissions['autoStart'] = 'blocked';
    world.clock.moment = nine + minute;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(missed, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('след връщане се казва дали е станало', (tester) async {
    final world = TestWorld(now: nine);
    world.phone.permissions['exactAlarm'] = 'blocked';
    await openApp(tester, world);
    await tapKey(tester, 'start_button');
    await tapKey(tester, 'permissions_next_button');
    expect(world.phone.openedSettings, ['exactAlarm']);

    hide(tester);
    await show(tester);
    expect(find.textContaining('Още не е разрешено.'), findsOneWidget);
    await tapKey(tester, 'permissions_next_button');

    hide(tester);
    world.phone.permissions['exactAlarm'] = 'ok';
    await show(tester);
    expect(find.text('Всичко е готово.'), findsOneWidget);
    expect(byKey('permissions_later_button'), findsNothing);
    await tapKey(tester, 'permissions_continue_button');
    expect(byKey('name_field'), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('без точен час редът с името казва, че може да закъснее', (
    tester,
  ) async {
    const late = 'Може да закъснее, защото точният час не е разрешен.';
    final world = TestWorld(now: nine, firstRing: savedRecord());
    world.phone.permissions['exactAlarm'] = 'blocked';
    await openApp(tester, world);
    await tapKey(tester, 'permissions_later_button');
    expect(inside('name_row_medicine-1', late), findsOneWidget);

    hide(tester);
    world.phone.permissions['exactAlarm'] = 'ok';
    await show(tester);
    expect(find.text(late), findsNothing);
    await closeApp(tester);
  });

  testWidgets('без отговор от телефона нищо не е готово, а грешката остава', (
    tester,
  ) async {
    final world = TestWorld(now: nine);
    await _openWith(tester, world, _SilentPhone(world.phone));

    expect(find.text('0 от 3 са готови'), findsOneWidget);
    final log = world.files.contents['diagnostics.jsonl']!;
    expect(log, contains('StateError@screens'));
    expect(log, isNot(contains('Примерол')));
    await closeApp(tester);
  });
}
