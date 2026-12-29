import 'dart:io';

import '../app_ports.dart';

/// Кодовете на системата за липса на място: `ENOSPC` и `EDQUOT`.
const _noSpaceCodes = {28, 122};

/// Файловете на Dart в една папка на защитената памет.
class PhoneFiles implements DataFiles {
  const PhoneFiles(this._folder);

  final Directory _folder;

  @override
  Future<String?> read(String name) async {
    final file = _file(name);
    return await file.exists() ? file.readAsString() : null;
  }

  @override
  Future<void> replace(String name, String content) async {
    final aside = _file('$name.new');
    try {
      await _folder.create(recursive: true);
      // Съдържанието е на диска, преди новото име да замени старото.
      await aside.writeAsString(content, flush: true);
      await aside.rename(_file(name).path);
    } on FileSystemException catch (failure) {
      throw DataWriteException(
        _noSpaceCodes.contains(failure.osError?.errorCode)
            ? WriteProblem.noSpace
            : WriteProblem.failed,
      );
    }
  }

  File _file(String name) => File('${_folder.path}/$name');
}
