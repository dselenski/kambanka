import '../app_ports.dart';
import 'ring_press.dart';
import 'ring_traces.dart';

/// Какво има при Ringer преди нова карта (К1).
typedef RingerState = ({String? acceptedDataSetId, int acceptedMapVersion});

/// Извикванията към Ringer и телефона с проверени отговори (К1, К2, К4, К5).
///
/// Отговор с друг вид е [FormatException]: спира работата и отива в дневника.
class RingerClient {
  const RingerClient(this._phone);

  final PhonePort _phone;

  Future<RingerState> state() async {
    final answer = await _phone.call('ringerState');
    return (
      acceptedDataSetId: answer['acceptedDataSetId'] as String?,
      acceptedMapVersion: _field<int>(answer, 'acceptedMapVersion'),
    );
  }

  /// Подава картата и текстовете и връща кода от К1.
  Future<String> applyMap(JsonMap documents) async =>
      _field(await _phone.call('applyMap', documents), 'result');

  /// Натисканията след дадения номер, по ред.
  Future<List<RingPress>> presses(
    String dataSetId, {
    required int after,
  }) async {
    final answer = await _phone.call('readPresses', {
      'dataSetId': dataSetId,
      'after': after,
    });
    return _list(answer, 'presses', RingPress.fromJson)
      ..sort((a, b) => a.pressNumber.compareTo(b.pressNumber));
  }

  /// Записва натискане от приложението и връща кода от К2.
  Future<String> addPress(JsonMap press) async =>
      _field(await _phone.call('addPress', press), 'result');

  Future<List<RingTrace>> traces() async => _list(
    await _phone.call('readTraces', const {'after': 0}),
    'traces',
    RingTrace.fromJson,
  )..sort((a, b) => a.id.compareTo(b.id));

  Future<void> dropTraces(int upTo) =>
      _phone.call('dropTraces', {'upTo': upTo});

  Future<String> zone() async =>
      _field(await _phone.call('currentZone'), 'zone');

  Future<void> showMissed({required String title, required String body}) =>
      _phone.call('showQuiet', {
        'target': _missedIntakes,
        'title': title,
        'body': body,
      });

  Future<void> hideMissed() =>
      _phone.call('hideQuiet', const {'target': _missedIntakes});

  static const _missedIntakes = 'missedIntakes';

  static T _field<T extends Object>(JsonMap answer, String name) =>
      switch (answer[name]) {
        final T value => value,
        _ => throw FormatException('Липсва или е сгрешено поле $name.'),
      };

  static List<T> _list<T>(
    JsonMap answer,
    String name,
    T Function(JsonMap) read,
  ) => [
    for (final item in _field<List<Object?>>(answer, name))
      read(
        item is JsonMap ? item : throw FormatException('Сгрешен ред в $name.'),
      ),
  ];
}
