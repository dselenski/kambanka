import 'dart:convert';

import '../app_ports.dart';
import 'first_ring.dart';

/// Какво е намерено на мястото на временния запис.
sealed class FirstRingFile {
  const FirstRingFile();
}

/// Файлът го няма. Дали това е ново приложение, се решава с Ringer (BR5.8).
final class FirstRingAbsent extends FirstRingFile {
  const FirstRingAbsent();
}

final class FirstRingFound extends FirstRingFile {
  const FirstRingFound(this.record);

  final FirstRing record;
}

/// Файлът е повреден, от по-нова версия или не се отваря. Не се заменя.
final class FirstRingUnreadable extends FirstRingFile {
  const FirstRingUnreadable(this.error);

  /// За дневника влиза само видът ѝ: съобщението може да цитира файла.
  final Object error;
}

/// Чете и пише временния запис в `first-ring.json`.
class FirstRingStore {
  const FirstRingStore(this._files);

  static const fileName = 'first-ring.json';

  final DataFiles _files;

  Future<FirstRingFile> read() async {
    try {
      final content = await _files.read(fileName);
      if (content == null) return const FirstRingAbsent();
      return FirstRingFound(FirstRing.fromJson(jsonDecode(content)));
    } on Exception catch (error) {
      return FirstRingUnreadable(error);
    }
  }

  /// Записва всичко наведнъж. При провал хвърля [DataWriteException] и старият
  /// файл остава.
  Future<void> write(FirstRing record) =>
      _files.replace(fileName, jsonEncode(record.toJson()));
}
