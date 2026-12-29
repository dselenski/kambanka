@Tags(['u1'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/probe/probe_reminders.dart';
import 'package:kambanka/probe/test_traces.dart';
import 'package:kambanka/reminders/reminders.dart';

import '../acceptance/support/fake_ports.dart';
import '../app_ui/support.dart';

/// Измисленият телефон със следи и с една заявка от компютъра.
class _Phone implements PhonePort {
  _Phone(this._phone);

  final PhonePort _phone;
  List<JsonMap> traces = [];
  JsonMap request = const {};
  final List<JsonMap> answers = [];

  @override
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]) async {
    switch (method) {
      case 'takeTestRequest':
        return request;
      case 'finishTestRequest':
        request = const {};
        answers.add(arguments);
        return const {};
      case 'readTraces':
        return {'traces': traces};
      case 'dropTraces':
        final upTo = arguments['upTo']! as int;
        traces = [
          for (final trace in traces)
            if (trace['ringTraceId']! as int > upTo) trace,
        ];
        return const {};
    }
    return _phone.call(method, arguments);
  }
}

class _Probe {
  _Probe({JsonMap? firstRing, int now = nine + 20 * 1000})
    : world = TestWorld(now: now, firstRing: firstRing) {
    phone = _Phone(world.phone);
    reminders = createProbeReminders(
      AppPorts(
        phone: phone,
        files: world.files,
        clock: world.clock,
        background: world.ports.background,
        ids: world.ports.ids,
        appVersion: world.ports.appVersion,
      ),
    );
  }

  final TestWorld world;
  late final _Phone phone;
  late final Reminders reminders;
  int _number = 0;

  Future<void> wake() =>
      reminders.wake(const {'formatVersion': 1, 'wakeId': 1, 'reasons': []});

  /// Праща заявката и връща резултата ѝ.
  Future<JsonMap> run(String command, [JsonMap input = const {}]) async {
    phone.request = {
      'requestNumber': ++_number,
      'command': command,
      'input': input,
    };
    await wake();
    final answer = phone.answers.last;
    expect(answer['requestNumber'], _number);
    return answer;
  }

  Future<List<JsonMap>> rows(
    String command, [
    JsonMap input = const {},
  ]) async => (await run(command, input))['rows']! as List<JsonMap>;

  List<String> get names => [
    for (final name in world.files.firstRing['names']! as List<Object?>)
      (name! as JsonMap)['name']! as String,
  ];

  List<Object?> get kept => [
    for (final line in const LineSplitter().convert(
      world.files.contents[TestTraces.fileName] ?? '',
    ))
      (jsonDecode(line) as JsonMap)['ringTraceId'],
  ];
}

JsonMap _input({int count = 2, int every = 5, int first = 1}) => {
  'count': count,
  'everyMinutes': every,
  'firstAfterMinutes': first,
  'people': 1,
  'kind': 'daily',
};

JsonMap _trace(int id, {String? intakeKey, String code = 'rang'}) => {
  'formatVersion': 1,
  'ringTraceId': id,
  'occurredAt': nine,
  'intakeKey': intakeKey,
  'attempt': 1,
  'plannedAt': nine,
  'actualAt': nine + 500,
  'code': code,
};

void main() {
  test('без заявка събуждането е обичайното', () async {
    final probe = _Probe(firstRing: savedRecord());
    await probe.wake();
    expect(probe.phone.answers, isEmpty);
    expect(probe.world.phone.mapResults, ['accepted']);
  });

  test(
    'пробните имена са с час, закръглен нагоре, и влизат в картата',
    () async {
      final probe = _Probe();
      final rows = await probe.rows('testRings', _input());
      // 9:00:20 става 9:01, първото е минута по-късно.
      expect(rows.map((row) => row['plannedAt']), [
        nine + 2 * minute,
        nine + 7 * minute,
      ]);
      expect(probe.names, ['проба 1', 'проба 2']);
      final rings = probe.world.phone.map!['rings']! as List<Object?>;
      expect(
        rings.take(2).map((ring) => (ring! as JsonMap)['intakeKey']),
        rows.map((row) => row['intakeKey']),
      );
    },
  );

  test('кратките времена важат за картата само до края на пробата', () async {
    final probe = _Probe();
    JsonMap timing() => probe.world.phone.map!['timing']! as JsonMap;
    const times = {
      'attemptSeconds': 10,
      'retrySeconds': 30,
      'silenceSeconds': 15,
    };
    await probe.rows('testRings', {..._input(), 'times': times});
    expect(probe.world.files.firstRing['times'], times);
    expect(timing(), containsPair('attemptSeconds', 10));
    expect(timing(), containsPair('retrySeconds', 30));
    expect(timing(), containsPair('afterSilenceSeconds', 15));

    await probe.rows('removeTestRings');
    expect(probe.world.files.firstRing.containsKey('times'), isFalse);

    await probe.rows('testRings', _input());
    expect(timing(), containsPair('attemptSeconds', 120));
    expect(timing(), containsPair('retrySeconds', 600));
    expect(timing(), containsPair('afterSilenceSeconds', 300));
  });

  test('минават и през полунощ', () async {
    final probe = _Probe(now: nine + 15 * 60 * minute - 90 * 1000);
    final rows = await probe.rows('testRings', _input());
    expect(rows.map((row) => row['plannedAt']), [
      nine + 15 * 60 * minute,
      nine + 15 * 60 * minute + 5 * minute,
    ]);
    expect('${rows.first['intakeKey']}', contains('2027-01-13'));
  });

  test('докато предишно пробно име чака, нови няма', () async {
    final probe = _Probe();
    final rows = await probe.rows('testRings', _input(count: 1));
    expect(await probe.run('testRings', _input()), {
      'requestNumber': 2,
      'error': 'testRingsWaiting',
    });
    probe.world.clock.moment = nine + 10 * minute;
    expect((await probe.run('testRings', _input()))['error'], isNotNull);
    expect(probe.names, ['проба 1']);

    // Отговорено е: номерата продължават.
    final name =
        (probe.world.files.firstRing['names']! as List<Object?>).single!
            as JsonMap;
    final version = (name['versions']! as List<Object?>).single! as JsonMap;
    probe.world.phone.press({
      'formatVersion': 1,
      'dataSetId': probe.world.files.firstRing['dataSetId'],
      'pressNumber': 1,
      'source': 'reminder',
      'action': 'taken',
      'intakes': [
        {...rows.single, 'planVersionId': version['planVersionId']},
      ],
      'mapVersion': 1,
      'pressedAt': probe.world.clock.moment,
      'takenAt': probe.world.clock.moment,
      'bootCount': 7,
      'elapsedMs': 1,
    });
    expect(await probe.rows('testRings', _input()), hasLength(2));
    expect(probe.names, ['проба 1', 'проба 2', 'проба 3']);
  });

  test('махат се само пробните, а своето име и историята му остават', () async {
    final own = entry('taken', nine - day + minute, daysAgo: 1);
    final probe = _Probe(firstRing: savedRecord(entries: [own]));
    await probe.rows('testRings', _input());
    probe.world.clock.moment = nine + 3 * minute;
    await probe.wake();
    expect(probe.world.files.firstRing['waits'], hasLength(2));

    expect(await probe.rows('removeTestRings'), [
      {'removed': 2},
    ]);
    expect(probe.names, ['Примерол']);
    expect(probe.world.files.firstRing['entries'], [own]);
    expect(probe.world.files.firstRing['waits'], hasLength(1));
    final rings = probe.world.phone.map!['rings']! as List<Object?>;
    expect(
      rings.every(
        (ring) => '${(ring! as JsonMap)['intakeKey']}'.contains('plan-1|'),
      ),
      isTrue,
    );
  });

  test('без нито едно име няма какво да се маха', () async {
    final probe = _Probe();
    expect(await probe.rows('removeTestRings'), [
      {'removed': 0},
    ]);
    expect(probe.world.files.contents, isEmpty);
  });

  test('прочетените следи отиват в пробния файл, без повторения', () async {
    final probe = _Probe(firstRing: savedRecord());
    probe.phone.traces = [
      _trace(1, intakeKey: intakeKey('2027-01-12')),
      _trace(2, code: 'wakeTimeout'),
    ];
    await probe.wake();
    expect(probe.phone.traces, isEmpty);
    expect(probe.kept, [1, 2]);

    // Следа, която още е и на двете места, е един ред.
    final traces = TestTraces(probe.phone, probe.world.files);
    probe.phone.traces = [_trace(2), _trace(3)];
    expect((await traces.all()).map((row) => row['ringTraceId']), [1, 2, 3]);
    expect(
      (await probe.rows('readTestTraces')).map((row) => row['ringTraceId']),
      [1, 2, 3],
    );

    // Нова проба започва с празен файл.
    await probe.rows('testRings', _input());
    expect(probe.kept, isEmpty);
  });

  test('пробният файл е до 1000 реда, а при провал следите остават', () async {
    final world = TestWorld(now: nine);
    final phone = _Phone(world.phone);
    final traces = TestTraces(phone, world.files);
    phone.traces = [for (var id = 1; id <= 900; id++) _trace(id)];
    await traces.call('dropTraces', {'upTo': 900});
    phone.traces = [for (var id = 901; id <= 1100; id++) _trace(id)];
    await traces.call('dropTraces', {'upTo': 1050});
    expect(phone.traces, hasLength(50));
    final all = await traces.all();
    expect(all.first['ringTraceId'], 51);
    expect(all, hasLength(1050));

    world.files.failWith = WriteProblem.noSpace;
    await expectLater(
      traces.call('dropTraces', {'upTo': 1100}),
      throwsA(isA<DataWriteException>()),
    );
    expect(phone.traces, hasLength(50));
  });

  test('провалът стига до компютъра като код', () async {
    final probe = _Probe(firstRing: savedRecord());
    probe.world.phone.refuseMapsWith = 'noSpace';
    expect((await probe.run('testRings', _input()))['error'], 'noSpace');
    probe.world.phone.refuseMapsWith = 'writeFailed';
    expect((await probe.run('removeTestRings'))['error'], 'writeFailed');
    expect((await probe.run('друга'))['error'], 'badInput');
    probe.phone.traces = [
      {'ringTraceId': 'не е число'},
    ];
    expect((await probe.run('readTestTraces'))['error'], 'unhandledError');
  });
}
