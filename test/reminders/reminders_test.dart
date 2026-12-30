@Tags(['u1'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/first_ring/first_ring.dart';
import 'package:kambanka/l10n/app_localizations.dart';
import 'package:kambanka/reminders/missed_notice.dart';
import 'package:kambanka/reminders/reminders.dart';
import 'package:kambanka/reminders/ring_map.dart';
import 'package:schedule/schedule.dart';

import '../acceptance/support/fake_ports.dart';

/// Моментът на час от януари 2027 г. в София.
int _at(int hour, [int minute = 0, int second = 0, int day = 12]) =>
    DateTime.utc(2027, 1, day, hour - 2, minute, second).millisecondsSinceEpoch;

/// Измисленият телефон със следи и с провали по желание.
class _Phone implements PhonePort {
  _Phone(this._world);

  final TestWorld _world;
  final List<JsonMap> traces = [];
  final List<String> calls = [];

  /// Извикването, което се проваля в канала; null, когато няма.
  String? broken;

  /// Кодовете за следващите карти и натискания, преди обичайния отговор.
  final List<String> mapAnswers = [];
  final List<String> pressAnswers = [];

  /// Стари натискания, които Ringer дава пак, макар да са прочетени.
  List<JsonMap>? repeated;

  /// Колко време преди всяко натискане е пуснат телефонът; null, когато Ringer
  /// не го казва. Обикновено е пуснат от предния ден.
  Duration? uptime = const Duration(days: 1);

  @override
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]) async {
    final answer = await _answer(method, arguments);
    if (method != 'readPresses') return answer;
    return {
      'presses': [
        for (final press in answer['presses']! as List<Object?>)
          {...press! as JsonMap}
            ..remove('elapsedMs')
            ..addAll({'elapsedMs': ?uptime?.inMilliseconds}),
      ],
    };
  }

  Future<JsonMap> _answer(String method, JsonMap arguments) async {
    calls.add(method);
    if (method == broken) throw StateError('Каналът не отговаря: Примерол');
    switch (method) {
      case 'applyMap' when mapAnswers.isNotEmpty:
        return {'result': mapAnswers.removeAt(0), 'acceptedMapVersion': 0};
      case 'addPress' when pressAnswers.isNotEmpty:
        return {'result': pressAnswers.removeAt(0)};
      case 'readPresses' when repeated != null:
        return {'presses': repeated};
      case 'readTraces':
        return {'traces': traces};
      case 'dropTraces':
        traces.removeWhere(
          (trace) =>
              trace['ringTraceId']! as int <= (arguments['upTo']! as int),
        );
    }
    return _world.phone.call(method, arguments);
  }
}

/// Файлове, от които само дневникът може да не се записва.
class _Files implements DataFiles {
  _Files(this._world);

  final TestWorld _world;
  bool refusesDiagnostics = false;

  @override
  Future<String?> read(String name) => _world.files.read(name);

  @override
  Future<void> replace(String name, String content) {
    if (refusesDiagnostics && name == _diagnostics) {
      throw const DataWriteException(WriteProblem.failed);
    }
    return _world.files.replace(name, content);
  }
}

const _diagnostics = 'diagnostics.jsonl';

/// Истинска друга нишка, каквато ползва приложението.
class _OtherThread implements BackgroundWork {
  int runs = 0;

  @override
  Future<R> run<R>(FutureOr<R> Function() work) {
    runs++;
    return Isolate.run(work);
  }
}

/// Телефон с приложението в 8:00 на 12 януари.
class _App {
  _App({BackgroundWork? background}) : world = TestWorld(now: _at(8)) {
    phone = _Phone(world);
    files = _Files(world);
    _ports = AppPorts(
      phone: phone,
      files: files,
      clock: world.clock,
      background: background ?? world.ports.background,
      ids: world.ports.ids,
      appVersion: world.ports.appVersion,
    );
    restart();
  }

  final TestWorld world;
  late final _Phone phone;
  late final _Files files;
  late final AppPorts _ports;
  late Reminders reminders;

  /// Процесът е спрян и е тръгнал наново: остава само записаното.
  void restart() => reminders = createReminders(_ports);

  FirstRing get record => FirstRing.fromJson(world.files.firstRing);
  Iterable<String> get states =>
      record.entries.map((entry) => entry.state.name);

  String get today => _key('2027-01-12');
  String _key(String date) {
    final name = record.names.single;
    return '${name.planId}|$date|${name.slotId}';
  }

  Future<ChangeResult> save({String name = 'Примерол', int hour = 9}) =>
      reminders.save(name: name, hour: hour, minute: 0);

  Future<JsonMap> wakeAt(int moment) {
    world.clock.moment = moment;
    return reminders.wake(const {'formatVersion': 1, 'wakeId': 5});
  }

  /// Ringer записва натискане за приема в 9:00 на 12 януари.
  Future<void> press(String action, int at, {String? key}) async {
    final state = await world.phone.call('ringerState');
    world.phone.press({
      'formatVersion': 1,
      'pressNumber': (state['lastPressNumber']! as int) + 1,
      'dataSetId': record.dataSetId,
      'source': action == 'noAnswer' ? 'system' : 'window',
      'action': action,
      'intakes': [
        {
          'intakeKey': key ?? today,
          'planVersionId':
              record.names.single.versions.first.time.planVersionId,
          'plannedAt': _at(9),
        },
      ],
      'mapVersion': record.lastMapVersion,
      'pressedAt': at,
    });
  }

  /// Ringer оставя следа за приема в 9:00 на 12 януари.
  void trace(String code, int at, {int attempt = 1, bool hasRung = false}) =>
      phone.traces.add({
        'formatVersion': 1,
        'ringTraceId': ++_traces,
        'occurredAt': at,
        'intakeKey': today,
        'attempt': attempt,
        'plannedAt': _at(9),
        'actualAt': hasRung ? at : null,
        'code': code,
      });

  /// Ringer оставя следа без прием: картата не се е четяла.
  void generalTrace(String code, int at, {required bool hasRung}) =>
      phone.traces.add({
        'formatVersion': 1,
        'ringTraceId': ++_traces,
        'occurredAt': at,
        'intakeKey': null,
        'attempt': null,
        'plannedAt': null,
        'actualAt': hasRung ? at : null,
        'code': code,
      });
  int _traces = 0;

  /// Видът и кодът на всяко събитие в дневника.
  List<(Object?, Object?)> get events => [
    for (final line in const LineSplitter().convert(
      world.files.contents[_diagnostics] ?? '',
    ))
      if (jsonDecode(line) case final JsonMap row)
        (row['kind'], row['technicalCode']),
  ];
}

void main() {
  late _App app;
  setUp(() => app = _App());

  group('натискания', () {
    test('прочетено пак след спрян процес не прави втори ред', () async {
      await app.save();
      await app.press('taken', _at(9, 1));
      final old = [...app.world.phone.presses];
      await app.wakeAt(_at(9, 1));
      await app.reminders.notTaken(app.today);
      app.phone.repeated = old;
      app.restart();
      await app.wakeAt(_at(9, 2));

      expect(app.states, ['taken', 'waiting']);
      expect(app.record.entries.first.takenAt, _at(9, 1));
      expect(app.record.lastPressNumber, 2);
    });

    test('„Взех“ след „няма отговор“ добавя ред, а повторното не', () async {
      await app.save();
      await app.press('noAnswer', _at(10));
      await app.press('taken', _at(10, 0, 5));
      await app.press('taken', _at(10, 0, 6));
      await app.wakeAt(_at(10, 1));

      expect(app.states, ['noAnswer', 'taken']);
      expect(app.record.lastPressNumber, 3);
    });

    test('за непознато име остава събитие, а не ред', () async {
      await app.save();
      await app.press('taken', _at(9), key: 'plan-x|2027-01-12|slot-x');
      final done = await app.wakeAt(_at(9));

      expect(done['result'], 'done');
      expect(app.record.entries, isEmpty);
      expect(app.record.lastPressNumber, 1);
      expect(app.events, [('pressFailed', 'unknownIntake')]);
    });

    test('прием извън карта, който не се запише, се проверява пак', () async {
      await app.save();
      app.phone.pressAnswers.add('noSpace');
      await app.wakeAt(_at(10, 30));
      expect(app.record.entries, isEmpty);
      expect(app.record.checkedUntil, _at(8));

      await app.wakeAt(_at(10, 40));
      expect(app.states, ['noAnswer']);
      expect(app.record.checkedUntil, _at(10, 40));
      expect(app.world.phone.map!['lastPressNumber'], 1);
    });
  });

  group('провал при запис', () {
    test('първото име не остава наполовина', () async {
      for (final (problem, expected) in [
        (WriteProblem.noSpace, ChangeResult.noSpace),
        (WriteProblem.failed, ChangeResult.failed),
      ]) {
        app.world.files.failWith = problem;
        expect(await app.save(), expected);
        expect(app.world.files.contents, isEmpty);
        expect(app.world.phone.map, isNull);
        expect(app.reminders.state.record, isNull);
      }
    });

    test('натискането чака при Ringer, докато има място', () async {
      await app.save();
      await app.press('taken', _at(9, 1));
      app.world.files.failWith = WriteProblem.noSpace;
      final failed = await app.wakeAt(_at(9, 1));
      expect((failed['result'], failed['code']), ('failed', 'noSpace'));
      expect(app.world.phone.presses, hasLength(1));
      expect(app.reminders.state.record!.entries, isEmpty);

      app.world.files.failWith = null;
      expect((await app.wakeAt(_at(9, 2)))['result'], 'done');
      expect(app.states, ['taken']);
      expect(app.reminders.state.mapProblem, isNull);
    });
  });

  group('карта', () {
    test('по-стар номер се смята пак точно веднъж', () async {
      app.phone.mapAnswers.add('olderVersion');
      expect(await app.save(), ChangeResult.saved);
      expect(app.phone.calls.where((call) => call == 'applyMap'), hasLength(2));
      expect(app.reminders.state.mapProblem, isNull);

      app.phone.calls.clear();
      app.phone.mapAnswers.addAll(['olderVersion', 'olderVersion']);
      final done = await app.wakeAt(_at(8, 5));
      expect((done['result'], done['code']), ('failed', 'olderVersion'));
      expect(app.phone.calls.where((call) => call == 'applyMap'), hasLength(2));
    });

    test('отказаната карта се вижда, а записаното остава', () async {
      for (final (code, problem) in [
        ('noSpace', WriteProblem.noSpace),
        ('writeFailed', WriteProblem.failed),
      ]) {
        app = _App();
        app.world.phone.refuseMapsWith = code;
        expect(await app.save(), ChangeResult.saved);
        expect(app.record.names.single.name, 'Примерол');
        expect(app.reminders.state.mapProblem, problem);
        expect(app.events, [('mapRejected', code)]);

        app.world.phone.refuseMapsWith = null;
        await app.reminders.open();
        expect(app.reminders.state.mapProblem, isNull);
        expect(app.world.phone.map!['mapVersion'], app.record.lastMapVersion);
      }
    });

    test('смята се в друга нишка', () async {
      final background = _OtherThread();
      app = _App(background: background);
      await app.save();
      expect(background.runs, 1);
      expect(app.world.phone.map!['rings'], hasLength(30));
    });

    test('при равен час редът е по името', () {
      MedicineName named(String id, String name) => MedicineName(
        medicineId: 'medicine-$id',
        planId: 'plan-$id',
        slotId: 'slot-$id',
        name: name,
        createdAt: _at(8),
        versions: [
          NameTime(
            time: TimeVersion(
              planVersionId: 'version-$id',
              localTime: LocalTime(9, 0),
              fromDate: LocalDate.parse('2027-01-12'),
            ),
            zone: 'Europe/Sofia',
            createdAt: _at(8),
          ),
        ],
      );
      final documents = buildRingDocuments(
        record: FirstRing(
          dataSetId: 'data-set-1',
          personId: 'person-1',
          checkedUntil: _at(8),
          names: [named('1', 'Тествин'), named('2', 'Образцин')],
        ),
        mapVersion: 1,
        now: _at(8),
        offsetAt: (_) => 2 * 60 * 60,
      );
      final rings = (documents['ringMap']! as JsonMap)['rings']! as List;
      expect(rings.take(3).map((ring) => (ring as JsonMap)['medicineId']), [
        'medicine-2',
        'medicine-1',
        'medicine-2',
      ]);
    });

    test('смяна само на името не прави нова версия на часа', () async {
      await app.save();
      await app.save(name: 'Измислин');
      final name = app.record.names.single;
      expect((name.name, name.versions.length), ('Измислин', 1));
      final medicines = app.world.phone.texts!['medicines']! as List;
      expect((medicines.single as JsonMap)['name'], 'Измислин');
    });
  });

  group('временният запис не се чете', () {
    test('повреденият файл остава същият и нищо не се записва', () async {
      const torn = '{"names":[{"name":"Примерол"';
      app.world.files.contents[firstRingFile] = torn;
      final done = await app.wakeAt(_at(8));

      expect((done['result'], done['code']), ('failed', 'unreadable'));
      expect(app.reminders.state.isUnreadable, isTrue);
      expect(await app.save(), ChangeResult.failed);
      expect(app.world.files.contents[firstRingFile], torn);
      expect(app.world.phone.map, isNull);
      expect(app.events.toSet(), {
        ('unhandledError', 'FormatException@firstRing'),
      });
      expect(
        app.world.files.contents[_diagnostics],
        isNot(contains('Примерол')),
      );
    });

    test('липсващ файл при приета карта не е „няма име“', () async {
      await app.save();
      final content = app.world.files.contents.remove(firstRingFile)!;
      app.restart();
      await app.reminders.open();
      expect(app.reminders.state.isUnreadable, isTrue);
      expect(await app.save(), ChangeResult.failed);
      expect(app.events.toSet(), {
        ('unhandledError', 'MissingRecordException@firstRing'),
      });

      app.world.files.contents[firstRingFile] = content;
      await app.reminders.open();
      expect(app.reminders.state.isUnreadable, isFalse);
      expect(app.reminders.state.record!.names, hasLength(1));
    });
  });

  group('следи', () {
    setUp(() => app.save());

    test('само закъсняло звънене влиза в дневника', () async {
      app.trace('rang', _at(9, 0, 30), hasRung: true);
      await app.wakeAt(_at(9, 1));
      expect(app.events, isEmpty);
      expect(app.phone.traces, isEmpty);

      app = _App();
      await app.save();
      app.trace('rang', _at(9, 3), hasRung: true);
      await app.wakeAt(_at(9, 4));
      expect(app.events, [('ringLate', null)]);
      expect(app.phone.traces, isEmpty);
    });

    test('недошлото звънене се познава чак на границата', () async {
      app.trace('soundFailed', _at(9));
      await app.wakeAt(_at(9, 5));
      expect(app.events, isEmpty);
      expect(app.phone.traces, hasLength(1));

      await app.press('noAnswer', _at(10));
      await app.wakeAt(_at(10));
      expect(app.events, [('ringMissing', 'soundFailed')]);
      expect(app.phone.traces, isEmpty);
    });

    test(
      'без нито една следа недошлото звънене пак влиза в дневника',
      () async {
        await app.wakeAt(_at(12));
        expect(app.states, ['noAnswer']);
        expect(app.events, [('ringMissing', null)]);
        await app.wakeAt(_at(12, 5));
        expect(app.events, hasLength(1));
      },
    );

    test('недошлото звънене се вижда и когато го намери промяна', () async {
      app.world.clock.moment = _at(12);
      expect(await app.save(hour: 14), ChangeResult.saved);
      expect(app.states, ['noAnswer']);
      expect(app.events, [('ringMissing', null)]);
      await app.wakeAt(_at(12, 5));
      expect(app.events, hasLength(1));
    });

    test('звъннал прием без отговор не е недошло звънене', () async {
      app.trace('rang', _at(9), hasRung: true);
      await app.press('noAnswer', _at(10));
      await app.wakeAt(_at(12));
      expect(app.states, ['noAnswer']);
      expect(app.events, isEmpty);
    });

    test('неуспешен опит след звъннал прием не е недошло звънене', () async {
      app.trace('rang', _at(9), hasRung: true);
      await app.wakeAt(_at(9, 1));
      app.trace('soundFailed', _at(9, 20), attempt: 3);
      await app.press('noAnswer', _at(10));
      await app.wakeAt(_at(10));
      expect(app.events, isEmpty);
      expect(app.phone.traces, isEmpty);
    });

    test('грешките на Ringer стават събития от своя вид', () async {
      for (final code in ['wakeTimeout', 'wakeFailed', 'pressFailed']) {
        app.trace(code, _at(8, 5));
      }
      await app.wakeAt(_at(8, 6));
      expect(app.events, [
        ('wakeTimeout', null),
        ('wakeFailed', null),
        ('pressFailed', null),
      ]);
    });

    test('незаписан дневник не губи следите и не спира картата', () async {
      app.trace('wakeTimeout', _at(8, 5));
      app.files.refusesDiagnostics = true;
      expect((await app.wakeAt(_at(8, 6)))['result'], 'done');
      expect(app.phone.traces, hasLength(1));

      app.files.refusesDiagnostics = false;
      await app.wakeAt(_at(8, 7));
      expect(app.events, [('wakeTimeout', null)]);
      expect(app.phone.traces, isEmpty);
    });
  });

  group('прием без нито една своя следа', () {
    setUp(() => app.save());

    test('телефон, пуснат след часа, дава код afterBoot', () async {
      app.phone.uptime = const Duration(minutes: 30);
      await app.wakeAt(_at(12));
      expect(app.states, ['noAnswer']);
      expect(app.events, [('ringMissing', 'afterBoot')]);
    }, tags: 'u2');

    test('телефон, пуснат преди часа, не дава код', () async {
      // Третият случай е без време от пускането: тогава не се знае.
      for (final uptime in [
        const Duration(hours: 4),
        const Duration(hours: 3),
        null,
      ]) {
        app = _App();
        await app.save();
        app.phone.uptime = uptime;
        await app.wakeAt(_at(12));
        expect(app.events, [('ringMissing', null)], reason: '$uptime');
      }
    }, tags: 'u2');

    test('звъннал общ екран до границата не е недошло звънене', () async {
      for (final at in [_at(9), _at(9, 59, 59)]) {
        app = _App();
        await app.save();
        app.generalTrace('rang', at, hasRung: true);
        await app.wakeAt(_at(12));
        expect(app.states, ['noAnswer']);
        expect(app.events, isEmpty);
        expect(app.phone.traces, isEmpty);
      }
      // Преди часа и от границата нататък е звънял за друго.
      for (final at in [_at(8, 59, 59), _at(10)]) {
        app = _App();
        await app.save();
        app.generalTrace('rang', at, hasRung: true);
        await app.wakeAt(_at(12));
        expect(app.events, [('ringMissing', null)]);
      }
    }, tags: 'u2');

    test('общият екран се помни, докато „няма отговор“ се запише', () async {
      app.generalTrace('rang', _at(9, 5), hasRung: true);
      // Ringer още няма четима карта и отказва натискането.
      app.phone.pressAnswers.add('otherDataSet');
      await app.wakeAt(_at(12));
      expect(app.states, isEmpty);
      expect(app.phone.traces, hasLength(1));

      await app.wakeAt(_at(12, 5));
      expect(app.states, ['noAnswer']);
      expect(app.events, isEmpty);
      expect(app.phone.traces, isEmpty);
    }, tags: 'u2');

    test('резервно събуждане без звук не скрива недошлото', () async {
      app.generalTrace('backupUsed', _at(9, 5), hasRung: false);
      await app.wakeAt(_at(12));
      expect(app.events, [('ringMissing', null)]);
      expect(app.phone.traces, isEmpty);
    }, tags: 'u2');
  });

  group('тихо известие', () {
    final texts = lookupAppLocalizations(const Locale('bg'));
    ({String title, String body}) notice(List<int> plannedAt) => missedNotice(
      plannedAt,
      now: _at(12),
      offsetAt: (_) => 2 * 60 * 60,
      texts: texts,
    );

    test('казва кога са били приемите', () {
      final cases = {
        [_at(9)]: ('1 прием', 'Приемът беше в 9:00.'),
        [_at(9), _at(9)]: ('2 приема', 'Приемите бяха в 9:00.'),
        [_at(11), _at(9), _at(10)]: (
          '3 приема',
          'Приемите бяха в 9:00, 10:00 и 11:00.',
        ),
        [_at(8), _at(9), _at(10), _at(11)]: (
          '4 приема',
          'Последният беше в 11:00.',
        ),
        [_at(9, 0, 0, 11)]: ('1 прием', 'Последният беше вчера в 9:00.'),
        [_at(9, 0, 0, 9), _at(9, 0, 0, 10)]: (
          '2 приема',
          'Последният беше на 10 януари в 9:00.',
        ),
      };
      for (final MapEntry(key: moments, value: (count, body))
          in cases.entries) {
        expect(notice(moments), (title: 'Няма отговор за $count', body: body));
      }
    });

    test('идва след изключен телефон, а при отваряне се маха', () async {
      await app.save();
      await app.wakeAt(_at(12));
      expect(app.world.phone.quiet.single['body'], 'Приемът беше в 9:00.');

      app.phone.calls.clear();
      app.world.clock.moment = _at(12, 0, 0, 13);
      await app.reminders.open();
      expect(app.states, ['noAnswer', 'noAnswer']);
      expect(app.phone.calls, contains('hideQuiet'));
      expect(app.world.phone.quiet, hasLength(1));
    });

    test('не идва за граница, минала при включен телефон', () async {
      await app.save();
      await app.press('noAnswer', _at(10));
      await app.wakeAt(_at(10));
      expect(app.states, ['noAnswer']);
      expect(app.world.phone.quiet, isEmpty);
    });

    test('не идва за късно „Не е взето“', () async {
      await app.save();
      await app.press('taken', _at(9, 1));
      await app.wakeAt(_at(9, 1));
      app.world.clock.moment = _at(11);
      await app.reminders.notTaken(app.today);
      expect(app.states, ['taken', 'waiting', 'noAnswer']);
      expect(app.world.phone.quiet, isEmpty);
    });
  });

  group('„Не е взето“', () {
    setUp(() async {
      await app.save();
      await app.press('taken', _at(9, 1));
      await app.wakeAt(_at(9, 2));
    });

    test('второто докосване не прави нов ред', () async {
      expect(await app.reminders.notTaken(app.today), ChangeResult.saved);
      expect(await app.reminders.notTaken(app.today), ChangeResult.saved);
      expect(app.states, ['taken', 'waiting']);
      expect(app.record.waits.single.attemptsFrom, _at(9, 7));
    });

    test('без място взетото остава взето', () async {
      app.phone.pressAnswers.add('noSpace');
      expect(await app.reminders.notTaken(app.today), ChangeResult.noSpace);
      app.phone.pressAnswers.add('writeFailed');
      expect(await app.reminders.notTaken(app.today), ChangeResult.failed);
      expect(app.states, ['taken']);
    });

    test('за прием без ред е провал', () async {
      const unknown = 'plan-x|2027-01-12|slot-x';
      expect(await app.reminders.notTaken(unknown), ChangeResult.failed);
      expect(app.states, ['taken']);
    });
  });

  group('едно копие', () {
    test('събуждания в опашката стават едно, а следващото чака', () async {
      await app.save();
      app.phone.calls.clear();
      final answers = await Future.wait([
        for (final id in [1, 2, 3]) app.reminders.wake({'wakeId': id}),
      ]);
      expect(answers.map((answer) => answer['wakeId']), [1, 2, 3]);
      expect(app.phone.calls.where((call) => call == 'applyMap'), hasLength(1));

      // Второто идва, когато първото вече работи: то може да е пропуснало
      // новото натискане, затова има още една проверка.
      app.phone.calls.clear();
      final first = app.reminders.wake(const {'wakeId': 4});
      while (app.phone.calls.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      await Future.wait([
        first,
        app.reminders.wake(const {'wakeId': 5}),
      ]);
      expect(app.phone.calls.where((call) => call == 'applyMap'), hasLength(2));
    });

    test('грешка в канала се вижда и не спира следващото', () async {
      await app.save();
      app.phone.broken = 'applyMap';
      final done = await app.wakeAt(_at(8, 5));
      expect((done['result'], done['code']), ('failed', 'unhandledError'));
      expect(app.reminders.state.mapProblem, WriteProblem.failed);
      expect(app.events, [('unhandledError', 'StateError@reminders')]);
      expect(
        app.world.files.contents[_diagnostics],
        isNot(contains('Примерол')),
      );

      app.phone.broken = null;
      expect((await app.wakeAt(_at(8, 6)))['result'], 'done');
    });

    test('известие, което не се маха, не спира картата', () async {
      await app.save();
      final version = app.record.lastMapVersion;
      app.phone.broken = 'hideQuiet';
      await app.reminders.open();
      expect(app.record.lastMapVersion, version + 1);
      expect(app.events, [('unhandledError', 'StateError@ringer')]);
    });

    test('всяка промяна стига до екраните', () async {
      final names = <String?>[];
      final sub = app.reminders.changes.listen(
        (state) => names.add(state.record?.ownName?.name),
      );
      await app.save();
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(names.first, isNull);
      expect(names.last, 'Примерол');
    });
  });
}
