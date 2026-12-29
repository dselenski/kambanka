import '../app_ports.dart';
import '../first_ring/first_ring.dart';
import '../reminders/reminders.dart';
import '../reminders/reminders_engine.dart';
import 'test_rings.dart';
import 'test_traces.dart';

/// Прави логиката на пробната версия: същата, но след всяко събуждане
/// изпълнява и чакащата заявка от компютъра (К14).
Reminders createProbeReminders(AppPorts ports) {
  final traces = TestTraces(ports.phone, ports.files);
  final probe = AppPorts(
    phone: traces,
    files: ports.files,
    clock: ports.clock,
    background: ports.background,
    ids: ports.ids,
    appVersion: ports.appVersion,
  );
  return _ProbeReminders(probe, traces);
}

/// Заявката не е изпълнена; до компютъра стига само кодът.
class _Refused implements Exception {
  const _Refused(this.code);

  final String code;
}

class _ProbeReminders extends RemindersEngine {
  _ProbeReminders(this._ports, this._traces)
    : _rings = TestRings(
        offsetAt: _ports.clock.offsetSecondsAt,
        ids: _ports.ids,
      ),
      super(_ports);

  final AppPorts _ports;
  final TestTraces _traces;
  final TestRings _rings;

  @override
  Future<JsonMap> wake(JsonMap message) async {
    final done = await super.wake(message);
    await _runRequest();
    return done;
  }

  Future<void> _runRequest() async {
    final request = await _ports.phone.call('takeTestRequest');
    if (request.isEmpty) return;
    JsonMap result;
    try {
      result = {'rows': await _rows(request)};
    } on _Refused catch (refused) {
      result = {'error': refused.code};
    } catch (error) {
      await reportError(error, place: 'probe');
      result = const {'error': 'unhandledError'};
    }
    await _ports.phone.call('finishTestRequest', {
      'requestNumber': request['requestNumber'],
      ...result,
    });
  }

  Future<List<JsonMap>> _rows(JsonMap request) => switch (request['command']) {
    'testRings' => _testRings(request['input']! as JsonMap),
    'removeTestRings' => _removeTestRings(),
    'readTestTraces' => _traces.all(),
    _ => throw const _Refused('badInput'),
  };

  Future<List<JsonMap>> _testRings(JsonMap input) async {
    if (state.record case final record?
        when _rings.isWaiting(record, _ports.clock.now())) {
      throw const _Refused('testRingsWaiting');
    }
    // Следите от предишната проба вече са прочетени или не са нужни.
    await _traces.clear();
    var rows = const <JsonMap>[];
    _check(
      await edit((record, now, zone) {
        final added = _rings.add(
          record,
          count: input['count']! as int,
          everyMinutes: input['everyMinutes']! as int,
          firstAfterMinutes: input['firstAfterMinutes']! as int,
          now: now,
          zone: zone,
          times: switch (input['times']) {
            null => RingTimes.usual,
            final times => RingTimes.fromJson(times),
          },
        );
        rows = [
          for (final intake in added.intakes)
            {'intakeKey': intake.intakeKey, 'plannedAt': intake.plannedAt},
        ];
        return added.record;
      }),
    );
    return rows;
  }

  Future<List<JsonMap>> _removeTestRings() async {
    var removed = 0;
    _check(
      await edit((record, now, zone) {
        if (record == null) return null;
        final left = _rings.remove(record);
        removed = left.removed;
        return left.record;
      }),
    );
    return [
      {'removed': removed},
    ];
  }

  /// Успех е чак когато и картата е приета: без нея няма да звънне.
  void _check(ChangeResult result) {
    if (result == ChangeResult.saved && state.mapProblem == null) return;
    final isNoSpace =
        result == ChangeResult.noSpace ||
        state.mapProblem == WriteProblem.noSpace;
    throw _Refused(isNoSpace ? 'noSpace' : 'writeFailed');
  }
}
