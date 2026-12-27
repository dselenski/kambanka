import 'dart:convert';
import 'dart:io';

/// Провал на проба или на подготовката ѝ, с изречение за човек.
class Failure implements Exception {
  Failure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Инструментите на Android и на Flutter и папките на проекта.
class Sdk {
  Sdk._(this.android, this.javaHome);

  /// Намира Android SDK и Java. Стойностите идват от средата или, за Android,
  /// от мястото, което Flutter е записал в `android/local.properties`.
  factory Sdk.find() {
    final environment = Platform.environment;
    var android =
        environment['ANDROID_HOME'] ?? environment['ANDROID_SDK_ROOT'];
    final local = File('android/local.properties');
    if (android == null && local.existsSync()) {
      final line = local.readAsLinesSync().where(
        (l) => l.startsWith('sdk.dir'),
      );
      if (line.isNotEmpty) {
        android = line.first
            .substring(line.first.indexOf('=') + 1)
            .replaceAll(r'\:', ':')
            .replaceAll(r'\\', '/');
      }
    }
    if (android == null) throw Failure('Липсва ANDROID_HOME.');
    final java = environment['JAVA_HOME'];
    if (java == null) throw Failure('Липсва JAVA_HOME.');
    return Sdk._(android.replaceAll(r'\', '/'), java.replaceAll(r'\', '/'));
  }

  final String android;
  final String javaHome;

  static final String _exe = Platform.isWindows ? '.exe' : '';
  static final String _bat = Platform.isWindows ? '.bat' : '';

  /// Папката за всичко, което скриптът прави. Git я прескача.
  final Directory work = Directory('build/emulator')
    ..createSync(recursive: true);

  String get adb => '$android/platform-tools/adb$_exe';
  String get emulator => '$android/emulator/emulator$_exe';
  String get aapt2 => '$android/build-tools/36.0.0/aapt2$_exe';
  String get jar => '$javaHome/bin/jar$_exe';
  String get keytool => '$javaHome/bin/keytool$_exe';
  String get flutter => 'flutter$_bat';

  Map<String, String> get environment => {
    'ANDROID_HOME': android,
    'JAVA_HOME': javaHome,
    // Емулаторите на скрипта стоят в build/, а не при тези на човека.
    'ANDROID_AVD_HOME': avdHome.absolute.path,
  };

  Directory get avdHome => Directory('build/emulator/avd');
}

/// Пуска програма и връща изхода ѝ. Код, различен от 0, е провал.
Future<String> run(
  Sdk sdk,
  String program,
  List<String> arguments, {
  Duration timeout = const Duration(minutes: 2),
  Map<String, String> environment = const {},
  String? input,
  String? directory,
  bool allowFailure = false,
}) async {
  final process = await Process.start(
    program,
    arguments,
    workingDirectory: directory,
    environment: {...sdk.environment, ...environment},
    // .bat не тръгва без обвивка.
    runInShell: program.endsWith('.bat'),
  );
  final output = StringBuffer();
  final out = process.stdout
      .transform(const Utf8Decoder(allowMalformed: true))
      .forEach(output.write);
  final err = process.stderr
      .transform(const Utf8Decoder(allowMalformed: true))
      .forEach(output.write);
  if (input != null) process.stdin.write(input);
  await process.stdin.close();
  var late = false;
  final code = await process.exitCode.timeout(
    timeout,
    onTimeout: () {
      late = true;
      process.kill();
      return -1;
    },
  );
  if (late) {
    throw Failure(
      '${_short(program)} ${arguments.take(4).join(' ')} не приключи за '
      '${timeout.inSeconds} секунди.',
    );
  }
  await Future.wait([out, err]);
  if (code != 0 && !allowFailure) {
    final text = '$output'.trimRight();
    final tail = text.length > 3000 ? text.substring(text.length - 3000) : text;
    throw Failure(
      '${_short(program)} ${arguments.take(4).join(' ')} върна $code:\n$tail',
    );
  }
  return '$output';
}

String _short(String program) => program.split('/').last;

/// Пита през половин секунда, докато [probe] даде стойност.
Future<T> waitFor<T extends Object>(
  String what,
  Duration timeout,
  Future<T?> Function() probe,
) async {
  final end = DateTime.now().add(timeout);
  while (true) {
    if (await probe() case final value?) return value;
    if (DateTime.now().isAfter(end)) {
      throw Failure('$what: не се случи за ${timeout.inSeconds} секунди.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

void expectThat(bool condition, String otherwise) {
  if (!condition) throw Failure(otherwise);
}
