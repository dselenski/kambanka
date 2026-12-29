@Tags(['u1'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Пробен тест за `flutter_test` и за етикета `u1`.
void main() {
  test('Flutter е точно от версията в .flutter-version', () {
    final wanted = File('.flutter-version').readAsStringSync().trim();
    final sdk = Directory(File(Platform.resolvedExecutable).parent.path).uri
        .resolve('../../../../../')
        .toFilePath();
    final version = File('${sdk}bin/cache/flutter.version.json');
    expect(version.existsSync(), isTrue, reason: 'Flutter не е намерен.');
    expect(version.readAsStringSync(), contains('"$wanted"'));
  });
}
