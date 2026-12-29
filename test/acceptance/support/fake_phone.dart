import 'dart:async';
import 'dart:convert';

import 'package:kambanka/app_ports.dart';

/// Измислен Ringer и телефон: пази картата, натисканията и следите в паметта и
/// отговаря по К1, К2, К4 и К5 от `contracts/README.md`.
class FakePhone implements PhonePort {
  FakePhone(this._now, {this.map, List<JsonMap> presses = const []})
    : presses = [...presses],
      _lastPressNumber = presses.isEmpty
          ? (map?['lastPressNumber'] as int? ?? 0)
          : presses.last['pressNumber']! as int;

  final int Function() _now;

  /// Приетата карта; null, докато няма.
  JsonMap? map;
  JsonMap? texts;

  /// Натисканията, които приета карта още не е погълнала.
  final List<JsonMap> presses;
  int _lastPressNumber;

  /// Името на зоната на телефона.
  String zone = 'Europe/Sofia';

  /// Състоянието на трите разрешения.
  final Map<String, String> permissions = {
    'notifications': 'ok',
    'exactAlarm': 'ok',
    'fullScreen': 'ok',
  };

  /// Отворените настройки, по ред.
  final List<String> openedSettings = [];

  /// Приемите, чието напомняне е отворено от екран 1, по ред.
  final List<String> openedReminders = [];

  /// Показаните тихи известия, по ред.
  final List<JsonMap> quiet = [];

  /// Кодовете, с които са върнати подадените карти, по ред.
  final List<String> mapResults = [];

  /// Натискане, което идва след като Dart е започнал да смята картата, но
  /// преди да я подаде.
  JsonMap? pressWhileComputing;

  /// Код от К1, с който се отказва всяка карта; null значи обичайната проверка.
  String? refuseMapsWith;

  /// Записва натискане, както го прави напомнянето.
  void press(JsonMap press) {
    presses.add(press);
    _lastPressNumber = press['pressNumber']! as int;
  }

  @override
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]) async {
    // Минава през JSON, за да се види, че през границата минава само той.
    final input = jsonDecode(jsonEncode(arguments)) as JsonMap;
    final output = _answer(method, input);
    return jsonDecode(jsonEncode(output)) as JsonMap;
  }

  JsonMap _answer(String method, JsonMap input) => switch (method) {
    'ringerState' => {
      'acceptedDataSetId': map?['dataSetId'],
      'acceptedMapVersion': map?['mapVersion'] ?? 0,
      'lastPressNumber': _lastPressNumber,
      'bootCount': 7,
    },
    'applyMap' => _applyMap(input),
    'readPresses' => {
      'presses': [
        for (final press in presses)
          if (press['pressNumber']! as int > (input['after']! as int)) press,
      ],
    },
    'addPress' => _addPress(input),
    'readTraces' => {'traces': <JsonMap>[]},
    'dropTraces' => const {},
    'currentZone' => {'zone': zone},
    'phoneState' => {
      'permissions': [
        for (final MapEntry(:key, :value) in permissions.entries)
          {'kind': key, 'state': value},
      ],
    },
    'openSetting' => _openSetting(input),
    'openReminder' => _openReminder(input),
    'showQuiet' => _showQuiet(input),
    'hideQuiet' => const {},
    _ => throw UnsupportedError('Непознато извикване: $method'),
  };

  JsonMap _openReminder(JsonMap input) {
    openedReminders.add(input['intakeKey']! as String);
    return const {'result': 'opened'};
  }

  JsonMap _applyMap(JsonMap input) {
    final late = pressWhileComputing;
    if (late != null) {
      pressWhileComputing = null;
      press(late);
    }
    final next = input['ringMap']! as JsonMap;
    final result = refuseMapsWith ?? _check(next);
    mapResults.add(result);
    if (result == 'accepted') {
      map = next;
      texts = input['ringTexts']! as JsonMap;
      presses.removeWhere(
        (press) =>
            press['pressNumber']! as int <= (next['lastPressNumber']! as int),
      );
    }
    return {
      'result': result,
      'acceptedMapVersion': map?['mapVersion'] ?? 0,
      'acceptedDataSetId': map?['dataSetId'],
    };
  }

  String _check(JsonMap next) {
    final accepted = map;
    if (accepted != null) {
      if (accepted['dataSetId'] != next['dataSetId'] &&
          accepted['dataSetId'] != next['replacesDataSetId']) {
        return 'otherDataSet';
      }
      if (next['mapVersion']! as int <= (accepted['mapVersion']! as int)) {
        return 'olderVersion';
      }
    }
    if (next['lastPressNumber']! as int < _lastPressNumber) {
      return 'missingPresses';
    }
    return 'accepted';
  }

  JsonMap _addPress(JsonMap input) {
    final number = _record(input);
    if (input['action'] == 'undo') _missAfterUndo(input);
    return {'result': 'ok', 'pressNumber': number};
  }

  int _record(JsonMap input) {
    final number = _lastPressNumber + 1;
    press({...input, 'pressNumber': number, 'bootCount': 7, 'elapsedMs': 1});
    return number;
  }

  /// К2: когато границата вече е минала, Ringer веднага записва и `noAnswer`.
  void _missAfterUndo(JsonMap undo) {
    for (final row in undo['restoredRings']! as List<Object?>) {
      final ring = row! as JsonMap;
      final hour = ring['windowStart']! as int;
      final limit = hour + 60 * 60 * 1000;
      final next = ring['nextIntakeAt'] as int? ?? limit;
      if (_now() < (next < limit ? next : limit)) continue;
      _record({
        'formatVersion': 1,
        'dataSetId': undo['dataSetId'],
        'source': 'system',
        'action': 'noAnswer',
        'intakes': [
          {
            'intakeKey': ring['intakeKey'],
            'planVersionId': ring['planVersionId'],
            'plannedAt': ring['plannedAt'],
          },
        ],
        'mapVersion': undo['mapVersion'],
        'pressedAt': _now(),
      });
    }
  }

  JsonMap _openSetting(JsonMap input) {
    openedSettings.add(input['kind']! as String);
    return {'result': 'opened'};
  }

  JsonMap _showQuiet(JsonMap input) {
    quiet.add(input);
    return const {};
  }
}
