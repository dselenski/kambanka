import 'dart:convert';

import 'builds.dart';
import 'phone.dart';
import 'sdk.dart';

/// Очакван пробен прием.
typedef Planned = ({String intakeKey, int plannedAt});

/// Трите команди от К14, както са описани в `contracts/README.md`.
class ProbeCommands {
  ProbeCommands(this.phone);

  final Phone phone;

  /// Създава пробни приеми. [stopAfter] спира процеса след точна стъпка:
  /// `path` е `wake` или `press`, а `step` е номерът ѝ. [seconds] скъсява
  /// звъненето, повторението и тишината; без него са обичайните.
  Future<List<Planned>> testRings({
    int count = 1,
    int everyMinutes = 1,
    int firstAfterMinutes = 1,
    ({String path, int step})? stopAfter,
    ({int attempt, int retry, int silence})? seconds,
  }) async {
    final rows = await _run('testRings', {
      'count': count,
      'everyMinutes': everyMinutes,
      'firstAfterMinutes': firstAfterMinutes,
      'people': 1,
      'kind': 'daily',
      if (stopAfter != null)
        'stopAfter': {'path': stopAfter.path, 'step': stopAfter.step},
      if (seconds != null)
        'times': {
          'attemptSeconds': seconds.attempt,
          'retrySeconds': seconds.retry,
          'silenceSeconds': seconds.silence,
        },
    });
    final planned = [
      for (final row in rows)
        (
          intakeKey: row['intakeKey']! as String,
          plannedAt: row['plannedAt']! as int,
        ),
    ];
    expectThat(
      planned.length == count,
      'testRings върна ${planned.length} приема вместо $count.',
    );
    return planned;
  }

  Future<List<Map<String, Object?>>> readTestTraces() =>
      _run('readTestTraces', const {});

  /// Праща командата и пита за резултата през 2 секунди, най-много 90.
  Future<List<Map<String, Object?>>> _run(
    String command,
    Map<String, Object?> input,
  ) async {
    final accepted = await _send(command, "--es input '${jsonEncode(input)}'");
    final number = accepted['requestNumber'];
    if (number is! int) throw Failure('$command не върна номер на заявката.');
    final rows = <Map<String, Object?>>[];
    final end = DateTime.now().add(const Duration(seconds: 90));
    var part = 1;
    while (true) {
      final answer = await _send(
        command,
        '--ei request $number --ei part $part',
      );
      if (answer['state'] == 'done') {
        rows.addAll(
          (answer['rows']! as List<Object?>).cast<Map<String, Object?>>(),
        );
        if (part >= (answer['parts']! as int)) return rows;
        part++;
      } else if (DateTime.now().isAfter(end)) {
        throw Failure('$command не даде резултат за 90 секунди.');
      } else {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  Future<Map<String, Object?>> _send(String command, String extras) async {
    final output = await phone.shell(
      'am broadcast --include-stopped-packages '
      '-n $probePackage/$storePackage.probe.ProbeCommandReceiver '
      '-a $storePackage.probe.COMMAND --es command $command $extras',
    );
    final data = RegExp(
      r'Broadcast completed: result=-?\d+, data="(.*)"',
      dotAll: true,
    ).firstMatch(output)?[1];
    if (data == null) {
      throw Failure('Командата $command няма кой да я приеме.');
    }
    final answer = jsonDecode(data) as Map<String, Object?>;
    if (answer['error'] case final code?) {
      throw Failure('Командата $command е отказана с код $code.');
    }
    return answer;
  }
}
