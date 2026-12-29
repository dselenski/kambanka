import 'dart:convert';

import '../app_ports.dart';

/// Следите от пробите. Само в пробната версия (NFR15.1).
///
/// Логиката маха прочетените следи от Ringer. Тук те първо се копират в отделен
/// файл, за да може компютърът да направи таблицата от цялата проба.
class TestTraces implements PhonePort {
  const TestTraces(this._phone, this._files);

  static const fileName = 'test-traces.jsonl';

  /// Толкова реда пази файлът; най-старите отпадат.
  static const maxRows = 1000;

  final PhonePort _phone;
  final DataFiles _files;

  @override
  Future<JsonMap> call(String method, [JsonMap arguments = const {}]) async {
    if (method == 'dropTraces') await _keep(arguments['upTo']! as int);
    return _phone.call(method, arguments);
  }

  /// Копираните и още непрочетените следи, по ред и без повторения.
  Future<List<JsonMap>> all() async => _merged(await _kept(), await _unread());

  Future<void> clear() => _files.replace(fileName, '');

  /// При провал хвърля и следите остават при Ringer.
  Future<void> _keep(int upTo) async {
    final read = (await _unread()).where((trace) => _id(trace) <= upTo);
    final rows = _merged(await _kept(), read);
    final last = rows.skip(rows.length > maxRows ? rows.length - maxRows : 0);
    await _files.replace(
      fileName,
      last.map((row) => '${jsonEncode(row)}\n').join(),
    );
  }

  Future<List<JsonMap>> _kept() async => [
    for (final line in const LineSplitter().convert(
      await _files.read(fileName) ?? '',
    ))
      jsonDecode(line) as JsonMap,
  ];

  Future<List<JsonMap>> _unread() async {
    final answer = await _phone.call('readTraces', const {'after': 0});
    return (answer['traces']! as List<Object?>).cast<JsonMap>();
  }

  List<JsonMap> _merged(Iterable<JsonMap> first, Iterable<JsonMap> second) {
    final rows = {
      for (final row in [...first, ...second]) _id(row): row,
    };
    return [for (final id in rows.keys.toList()..sort()) rows[id]!];
  }

  int _id(JsonMap trace) => trace['ringTraceId']! as int;
}
