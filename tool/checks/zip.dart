import 'dart:io';
import 'dart:typed_data';

/// Съдържанието на архив (APK) по имена, без разопаковане на диска: на Windows
/// `res/4j.xml` и `res/4J.xml` биха се презаписали.
Map<String, Uint8List> readZip(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int short(int at) => data.getUint16(at, Endian.little);
  int long(int at) => data.getUint32(at, Endian.little);

  var end = bytes.length - 22;
  while (end >= 0 && long(end) != 0x06054b50) {
    end--;
  }
  if (end < 0) throw const FormatException('Файлът не е архив.');

  final files = <String, Uint8List>{};
  var at = long(end + 16);
  for (var left = short(end + 10); left > 0; left--) {
    if (long(at) != 0x02014b50) {
      throw const FormatException('Архивът е повреден.');
    }
    final name = String.fromCharCodes(bytes, at + 46, at + 46 + short(at + 28));
    final local = long(at + 42);
    final start = local + 30 + short(local + 26) + short(local + 28);
    final packed = Uint8List.sublistView(bytes, start, start + long(at + 20));
    files[name] = switch (short(at + 10)) {
      0 => packed,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(packed)),
      final method => throw FormatException('Непознато свиване $method.'),
    };
    at += 46 + short(at + 28) + short(at + 30) + short(at + 32);
  }
  return files;
}
