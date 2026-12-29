@Tags(['u1'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kambanka/app_ports.dart';
import 'package:kambanka/first_ring/first_ring.dart';
import 'package:kambanka/first_ring/first_ring_store.dart';

import '../acceptance/support/fake_ports.dart';

/// Диск, който не може да се прочете.
class _BrokenDisk extends FakeFiles {
  @override
  Future<String?> read(String name) async =>
      throw const FileSystemException('отказан достъп');
}

void main() {
  const folder = 'k8-first-ring';
  String contract(String name) =>
      File('contracts/$folder/$name.json').readAsStringSync();

  late FakeFiles files;
  late FirstRingStore store;
  setUp(() {
    files = FakeFiles();
    store = FirstRingStore(files);
  });

  Future<FirstRing> readRecord() async =>
      (await store.read() as FirstRingFound).record;

  /// Примерът от договора с едно сменено поле.
  void putChanged(void Function(JsonMap record) change) {
    final record = readContract('$folder/first-ring.json');
    change(record);
    files.contents[firstRingFile] = jsonEncode(record);
  }

  test('записаният пример от К8 се чете с всичките си полета', () async {
    files.contents[firstRingFile] = contract('first-ring');
    final record = await readRecord();

    expect(record.dataSetId, 'data-set-1');
    expect((record.lastMapVersion, record.lastPressNumber), (3, 2));
    expect(record.ownName!.name, 'Примерол');
    expect('${record.ownName!.versions.single.time.localTime}', '09:00');
    expect(record.waits.single.attemptsFrom, 1799738100000);
    expect(record.entries.map((entry) => entry.state), [
      IntakeState.taken,
      IntakeState.waiting,
    ]);
    expect(record.entries.last.takenAt, isNull);
  });

  test('прочетеното и пак записано е същият документ', () async {
    files.contents[firstRingFile] = contract('first-ring');
    await store.write(await readRecord());
    expect(files.firstRing, readContract('$folder/first-ring.json'));
  });

  test('липсващ файл не е грешка', () async {
    expect(await store.read(), isA<FirstRingAbsent>());
  });

  test('скъсан и по-нов файл не се четат и остават същите', () async {
    for (final (name, error) in [
      ('first-ring-corrupted', isFormatException),
      ('first-ring-newer', isA<NewerFormatException>()),
    ]) {
      files.contents[firstRingFile] = contract(name);
      final result = await store.read();
      expect((result as FirstRingUnreadable).error, error, reason: name);
      expect(files.contents[firstRingFile], contract(name));
    }
  });

  test('сгрешено поле прави файла нечетим, без да издава стойността', () async {
    final changes = <String, void Function(JsonMap)>{
      'липсва номерът на базата': (record) => record.remove('dataSetId'),
      'моментът е текст': (record) => record['checkedUntil'] = 'Примерол',
      'невъзможен час': (record) =>
          _first(_first(record, 'names'), 'versions')['localTime'] = '25:00',
      'име без час': (record) => _first(record, 'names')['versions'] = [],
      'празно име': (record) => _first(record, 'names')['name'] = '',
      'непознато състояние': (record) =>
          _first(record, 'entries')['state'] = 'Примерол',
      'редът не е обект': (record) => record['waits'] = [1],
    };
    for (final MapEntry(key: name, value: change) in changes.entries) {
      putChanged(change);
      final result = await store.read();
      expect(result, isA<FirstRingUnreadable>(), reason: name);
      final error = (result as FirstRingUnreadable).error;
      expect(error, isFormatException, reason: name);
      expect('$error', isNot(contains('Примерол')), reason: name);
    }
  });

  test('непознато поле се прескача', () async {
    putChanged((record) => record['новоПоле'] = 1);
    expect((await readRecord()).names, hasLength(1));
  });

  test('отказан запис се вижда и старият файл остава', () async {
    files.contents[firstRingFile] = contract('first-ring');
    final record = await readRecord();
    for (final problem in WriteProblem.values) {
      files.failWith = problem;
      await expectLater(
        store.write(record.copyWith(names: [])),
        throwsA(
          isA<DataWriteException>().having((e) => e.problem, 'вид', problem),
        ),
      );
      expect(files.contents[firstRingFile], contract('first-ring'));
    }
  });

  test('диск, който не се чете, не се приема за нов запис', () async {
    final result = await FirstRingStore(_BrokenDisk()).read();
    expect((result as FirstRingUnreadable).error, isA<FileSystemException>());
  });
}

JsonMap _first(JsonMap node, String list) =>
    (node[list]! as List<Object?>).first! as JsonMap;
