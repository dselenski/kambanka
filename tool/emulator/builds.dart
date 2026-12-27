import 'dart:io';

import 'sdk.dart';

const storePackage = 'io.github.dselenski.kambanka';
const probePackage = '$storePackage.probe';
const strangerPackage = 'io.github.dselenski.stranger';

/// Готовите файлове за пробите. Всички са в `build/emulator/apk/`.
class Builds {
  Builds(this.sdk);

  final Sdk sdk;

  /// Пробната версия, както отива на телефона, но с ключа за разработка.
  late final String probe = _apk('probe');

  /// Същата с по-висок номер, за обновяването.
  late final String probeNext = _apk('probe-next');

  /// Изданието, също с ключа за разработка.
  late final String store = _apk('store');

  /// Пробната за разработка: в нея `run-as` дава да се прочетат файловете.
  late final String probeDebug = _apk('probe-debug');

  late final String stranger = _apk('stranger');
  late final String driver = _apk('driver');

  Directory get _folder => Directory('${sdk.work.path}/apk');

  String _apk(String name) => '${_folder.path}/$name.apk';

  Future<void> make({required bool reuse}) async {
    _folder.createSync(recursive: true);
    final all = [probe, probeNext, store, probeDebug, stranger, driver];
    if (reuse && all.every((apk) => File(apk).existsSync())) return;

    await _flutter(probe, flavor: 'probe', number: 1000);
    await _flutter(probeNext, flavor: 'probe', number: 1001);
    await _flutter(store, flavor: 'store', number: 1000);
    await _flutter(probeDebug, flavor: 'probe', number: 1000, debug: true);
    await _helpers();
  }

  Future<void> _flutter(
    String target, {
    required String flavor,
    required int number,
    bool debug = false,
  }) async {
    final mode = debug ? 'debug' : 'release';
    await run(sdk, sdk.flutter, [
      'build', 'apk', '--$mode', //
      '--flavor', flavor, '-t', 'lib/main_$flavor.dart', //
      '--target-platform', 'android-x64', //
      '--build-number', '$number', '--build-name', '0.0.$number',
      '-Pkambanka.emulatorSigning=true',
    ], timeout: const Duration(minutes: 15));
    File('build/app/outputs/flutter-apk/app-$flavor-$mode.apk')
        .copySync(target);
  }

  /// Чуждото приложение е с друг ключ, направен сега и само за тук.
  Future<void> _helpers() async {
    final key = File('${sdk.work.path}/stranger.jks');
    const password = 'only-for-this-run';
    if (key.existsSync()) key.deleteSync();
    await run(sdk, sdk.keytool, [
      '-genkeypair', '-keystore', key.path, '-storepass', password, //
      '-keypass', password, '-alias', 'stranger', '-keyalg', 'RSA', //
      '-keysize', '2048', '-validity', '30', '-dname', 'CN=Stranger',
    ]);
    await run(sdk, 'sh', [
      'android/gradlew', '-p', 'android', '-q', //
      ':stranger:assembleDebug', ':driver:assembleDebug', //
      '-Pkambanka.strangerKeyFile=${key.absolute.path.replaceAll(r'\', '/')}',
      '-Pkambanka.strangerKeyPassword=$password',
    ], timeout: const Duration(minutes: 15));
    for (final (name, target) in [('stranger', stranger), ('driver', driver)]) {
      File('build/$name/outputs/apk/debug/$name-debug.apk').copySync(target);
    }
  }
}
