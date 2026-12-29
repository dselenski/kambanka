@Tags(['u1'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/reminders/reminders.dart';
import 'package:kambanka/unhandled_errors.dart';

import '../acceptance/support/fake_ports.dart';
import 'support.dart';

void main() {
  test('необработена грешка остава в дневника без съобщението си', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final before = (FlutterError.onError, PlatformDispatcher.instance.onError);
    addTearDown(() {
      FlutterError.onError = before.$1;
      PlatformDispatcher.instance.onError = before.$2;
    });
    final world = TestWorld(now: nine);
    recordUnhandledErrors(createReminders(world.ports));

    const error = FormatException('Примерол');
    PlatformDispatcher.instance.onError!(error, StackTrace.empty);
    await pumpEventQueue();

    final log = world.files.contents['diagnostics.jsonl']!;
    expect(log, contains('FormatException@app'));
    expect(log, isNot(contains('Примерол')));
  });
}
