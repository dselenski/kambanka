import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'check_apk.dart';
import 'checks/apk.dart';
import 'checks/probe_version.dart';
import 'emulator/builds.dart';
import 'emulator/phone.dart';
import 'emulator/sdk.dart';
import 'phone_connection.dart';

const _usage = '''
Употреба: dart tool/install_probe.dart [настройки]

  без настройки    сглобява пробната версия и я слага на свързания телефон
  --build-only     само сглобява, подписва и проверява
  --file <apk>     слага готов файл, например пазен от предишен път
  --fresh          първо маха приложението заедно с данните му
  --serial <...>   кой телефон, когато има няколко
  --number <N>     номерът за деня; GitHub ползва 0

Последните три файла са в build/phone-apk/. Ключът се прави при първото
сглобяване в .kambanka/ в папката на потребителя, извън репото; друга папка се
избира с KAMBANKA_KEY_DIR. Ако се загуби, прави се нов, а приложението се слага
с --fresh.
''';

final _saved = Directory('build/phone-apk');

/// Сглобява, подписва, проверява и слага пробната версия на телефона. Файл с
/// `INTERNET` не стига до телефона (NFR6.2).
Future<void> main(List<String> arguments) async {
  final options = InstallOptions.parse(arguments);
  if (options == null) {
    stderr.write(_usage);
    exit(2);
  }
  try {
    final sdk = Sdk.find();
    // Готовият файл се проверява, преди да се потърси телефон.
    if (options.file case final file?) await _requireRight(sdk, file);
    final phone = options.isBuildOnly
        ? null
        : await connectPhone(sdk, options.serial);
    final apk = options.file ?? await _build(sdk, phone, options.number);
    if (phone != null) await _install(phone, apk, isFresh: options.isFresh);
  } on Failure catch (failure) {
    stderr.writeln(failure.message);
    exitCode = 1;
  }
}

Future<void> _requireRight(Sdk sdk, String apk) async {
  final problems = await checkApk(sdk, apk, ApkKind.probe);
  if (problems.isEmpty) return;
  throw Failure('$apk няма да се сложи:\n${problems.join('\n')}');
}

/// Сглобява от сегашния запис и връща подписания и проверен файл.
Future<String> _build(Sdk sdk, Phone? phone, int? number) async {
  final commit = await _commit(sdk);
  final now = DateTime.now();
  final version = number != null
      ? ProbeVersion(now.year, now.month, now.day, number)
      : ProbeVersion.next(now, [
          ..._savedFiles().keys,
          if (phone != null) ?await _codeOn(phone),
        ]);
  stdout.writeln('Сглобяване на ${version.name}, запис $commit...');
  await run(sdk, sdk.flutter, [
    'build', 'apk', '--release', '--flavor', 'probe', //
    '-t', 'lib/main_probe.dart', '--target-platform', 'android-arm64', //
    '--build-name', version.name, '--build-number', '${version.code}',
    '-Pkambanka.commit=git-$commit',
  ], timeout: const Duration(minutes: 15));

  _saved.createSync(recursive: true);
  final apk = '${_saved.path}/${version.code}-$commit.apk';
  await _sign(sdk, 'build/app/outputs/flutter-apk/app-probe-release.apk', apk);
  try {
    await _requireRight(sdk, apk);
  } on Failure {
    File(apk).deleteSync();
    rethrow;
  }
  final files = _savedFiles();
  for (final code in outdated(files.keys)) {
    files[code]!.deleteSync();
  }
  stdout.writeln('Готово: $apk');
  if (commit.endsWith('dirty')) {
    stdout.writeln(
      'Има незаписани промени: такава проба не се брои за одобрение.',
    );
  }
  return apk;
}

/// Кратък номер на записа; с „-dirty“, когато има незаписани промени.
Future<String> _commit(Sdk sdk) async {
  final commit = await run(sdk, 'git', ['rev-parse', '--short=7', 'HEAD']);
  final changes = await run(sdk, 'git', ['status', '--porcelain']);
  return '${commit.trim()}${changes.trim().isEmpty ? '' : '-dirty'}';
}

/// Пазените файлове по номера им за Android.
Map<int, File> _savedFiles() => {
  if (_saved.existsSync())
    for (final file in _saved.listSync().whereType<File>())
      if (RegExp(r'^(\d{8})-.*\.apk$').firstMatch(file.uri.pathSegments.last)
          case final match?)
        int.parse(match[1]!): file,
};

Future<int?> _codeOn(Phone phone) async {
  final package = await phone.shell('dumpsys package $probePackage');
  return int.tryParse(
    RegExp(r'versionCode=(\d+)').firstMatch(package)?[1] ?? '',
  );
}

Future<void> _sign(Sdk sdk, String from, String to) async {
  final folder = Directory(_keyFolder());
  final key = File('${folder.path}/probe.jks');
  final password = File('${folder.path}/probe.password');
  if (!key.existsSync() || !password.existsSync()) {
    await _makeKey(sdk, key, password);
  }
  // Паролата минава през файл: на командния ред би се виждала.
  await run(sdk, '${sdk.javaHome}/bin/java', [
    '-jar', _apksigner(sdk), 'sign', //
    '--ks', key.path, '--ks-key-alias', 'probe', //
    '--ks-pass', 'file:${password.path}', '--out', to, from,
  ]);
  final idsig = File('$to.idsig');
  if (idsig.existsSync()) idsig.deleteSync();
  await run(sdk, '${sdk.javaHome}/bin/java', [
    '-jar', _apksigner(sdk), 'verify', to, //
  ]);
}

/// До `aapt2`, значи от същата версия на инструментите.
String _apksigner(Sdk sdk) =>
    '${File(sdk.aapt2).parent.path}/lib/apksigner.jar';

String _keyFolder() {
  final environment = Platform.environment;
  final chosen = environment['KAMBANKA_KEY_DIR'];
  if (chosen != null && chosen.isNotEmpty) return chosen;
  final home = environment['USERPROFILE'] ?? environment['HOME'];
  if (home == null) throw Failure('Не се знае къде е папката за ключа.');
  return '$home/.kambanka';
}

Future<void> _makeKey(Sdk sdk, File key, File password) async {
  if (key.existsSync() || password.existsSync()) {
    throw Failure('В ${key.parent.path} липсва ключът или паролата му.');
  }
  key.parent.createSync(recursive: true);
  final random = Random.secure();
  password.writeAsStringSync(
    base64Url.encode([for (var i = 0; i < 24; i++) random.nextInt(256)]),
    flush: true,
  );
  await run(sdk, sdk.keytool, [
    '-genkeypair', '-keystore', key.path, //
    '-storepass:file', password.path, '-keypass:file', password.path, //
    '-alias', 'probe', '-keyalg', 'RSA', '-keysize', '4096', //
    '-validity', '10000', '-dname', 'CN=Kambanka probe',
  ]);
  stdout.writeln('Направен е ключ за проби в ${key.parent.path}.');
}

Future<void> _install(Phone phone, String apk, {required bool isFresh}) async {
  if (isFresh) await phone.uninstall(probePackage);
  try {
    // „-r“ слага върху предишната и пази данните ѝ (ПТ1.16).
    await phone.install(apk);
  } on Failure catch (failure) {
    if (failure.message.contains('INSTALL_FAILED_UPDATE_INCOMPATIBLE')) {
      throw Failure(
        'На телефона е версия с друг ключ. Пусни пак с --fresh; измислените '
        'данни в нея се губят.',
      );
    }
    if (failure.message.contains('INSTALL_FAILED_VERSION_DOWNGRADE')) {
      throw Failure(
        'На телефона е по-нова версия. За връщане назад пусни пак с --fresh; '
        'измислените данни в нея се губят.',
      );
    }
    rethrow;
  }
  stdout.writeln('Сложена е версия ${await _codeOn(phone)}.');
}

class InstallOptions {
  const InstallOptions._({
    required this.isBuildOnly,
    required this.isFresh,
    this.file,
    this.serial,
    this.number,
  });

  static InstallOptions? parse(List<String> arguments) {
    var isBuildOnly = false, isFresh = false;
    String? file, serial;
    int? number;
    for (var i = 0; i < arguments.length; i++) {
      final name = arguments[i];
      if (name == '--build-only') {
        isBuildOnly = true;
      } else if (name == '--fresh') {
        isFresh = true;
      } else if (++i >= arguments.length) {
        return null;
      } else if (name == '--file') {
        file = arguments[i];
      } else if (name == '--serial') {
        serial = arguments[i];
      } else if (name == '--number') {
        number = int.tryParse(arguments[i]);
        if (number == null || number < 0 || number > 99) return null;
      } else {
        return null;
      }
    }
    if (isBuildOnly && (file != null || isFresh || serial != null)) return null;
    return InstallOptions._(
      isBuildOnly: isBuildOnly,
      isFresh: isFresh,
      file: file,
      serial: serial,
      number: number,
    );
  }

  final bool isBuildOnly;
  final bool isFresh;
  final String? file;
  final String? serial;
  final int? number;
}
