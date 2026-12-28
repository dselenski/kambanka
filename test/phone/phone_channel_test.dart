@Tags(['u1'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/phone/phone_channel.dart';
import 'package:kambanka/phone/phone_files.dart';
import 'package:kambanka/phone/phone_ports.dart';
import 'package:kambanka/reminders/reminders.dart';

const _channel = MethodChannel('io.github.dselenski.kambanka/phone');

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  void answer(Future<Object?> Function(MethodCall)? handler) =>
      messenger.setMockMethodCallHandler(_channel, handler);

  tearDown(() => answer(null));

  group('извикванията към Kotlin', () {
    test('името и аргументите минават като JSON', () async {
      final calls = <MethodCall>[];
      answer((call) async {
        calls.add(call);
        return '{"presses":[]}';
      });
      final result = await const PhoneChannel().call('readPresses', {
        'after': 3,
      });
      expect(result, {'presses': <Object?>[]});
      expect(calls.single.method, 'readPresses');
      expect(jsonDecode(calls.single.arguments as String), {'after': 3});
    });

    test('отказът и сгрешеният отговор се виждат', () async {
      answer((call) async => throw PlatformException(code: 'BadCall'));
      await expectLater(
        const PhoneChannel().call('непознато'),
        throwsA(isA<PlatformException>()),
      );
      for (final wrong in [null, '[]', 'повреден']) {
        answer((call) async => wrong);
        await expectLater(
          const PhoneChannel().call('currentZone'),
          throwsFormatException,
        );
      }
    });
  });

  group('събуждането от Ringer', () {
    Future<Object?> wake(String method, String message) async {
      const codec = StandardMethodCodec();
      final reply = await messenger.handlePlatformMessage(
        _channel.name,
        codec.encodeMethodCall(MethodCall(method, message)),
        null,
      );
      return reply == null ? null : codec.decodeEnvelope(reply);
    }

    test('стига до логиката и отговорът ѝ се връща', () async {
      final reminders = _Reminders();
      answerWakes(reminders);
      final reply = await wake('wake', '{"wakeId":41,"reasons":["ring"]}');
      expect(reminders.messages.single['reasons'], ['ring']);
      expect(jsonDecode(reply! as String), {'wakeId': 41, 'result': 'done'});
    });

    test('грешка в логиката не минава за готово', () async {
      answerWakes(_Reminders(fails: true));
      await expectLater(
        wake('wake', '{"wakeId":41}'),
        throwsA(isA<PlatformException>()),
      );
      expect(await wake('друго', '{}'), isNull);
    });
  });

  group('файловете', () {
    late Directory folder;
    late PhoneFiles files;

    setUp(() async {
      folder = await Directory.systemTemp.createTemp('kambanka');
      files = PhoneFiles(Directory('${folder.path}/files'));
    });
    tearDown(() => folder.delete(recursive: true));

    test('липсващ файл е null, а записът сменя целия', () async {
      expect(await files.read('a.json'), isNull);
      await files.replace('a.json', 'дълго старо съдържание');
      await files.replace('a.json', 'ново');
      expect(await files.read('a.json'), 'ново');
      expect(await Directory('${folder.path}/files').list().length, 1);
    });

    test('провалът оставя старото и казва какъв е', () async {
      await files.replace('a.json', 'старо');
      // Папка на мястото на новия файл: записът настрани отказва.
      await Directory('${folder.path}/files/a.json.new').create();
      await expectLater(
        files.replace('a.json', 'ново'),
        throwsA(
          isA<DataWriteException>().having(
            (failure) => failure.problem,
            'problem',
            WriteProblem.failed,
          ),
        ),
      );
      expect(await files.read('a.json'), 'старо');
    });
  });

  test('часовникът и работата минават в друга нишка', () async {
    const clock = SystemClock();
    final before = clock.now();
    final (now, offset) = await const IsolateWork().run(
      () => (clock.now(), clock.offsetSecondsAt(before)),
    );
    expect(now, greaterThanOrEqualTo(before));
    expect(offset, clock.offsetSecondsAt(before));
  });

  test('номерата са различни и само от букви и цифри', () {
    final ids = RandomIds();
    final all = {for (var i = 0; i < 100; i++) ids.newId()};
    expect(all, hasLength(100));
    expect(all, everyElement(matches(RegExp(r'^[0-9a-f]{32}$'))));
  });
}

class _Reminders implements Reminders {
  _Reminders({this.fails = false});

  final bool fails;
  final messages = <JsonMap>[];

  @override
  Future<JsonMap> wake(JsonMap message) async {
    messages.add(message);
    if (fails) throw StateError('логиката е спряла');
    return {'wakeId': message['wakeId'], 'result': 'done'};
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
