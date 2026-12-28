import 'dart:typed_data';

import 'xml_tree.dart';

/// Коя компилация е файлът (`cicd-pipeline.md`).
enum ApkKind {
  /// Изданието.
  store('io.github.dselenski.kambanka'),

  /// Пробната версия, както отива на телефона.
  probe('io.github.dselenski.kambanka.probe'),

  /// Тази за тестове; за нея се вижда, че същото търсене намира забраненото.
  tests('io.github.dselenski.kambanka.probe');

  const ApkKind(this.package);

  final String package;
}

const _permissions = {
  'android.permission.POST_NOTIFICATIONS',
  'android.permission.USE_EXACT_ALARM',
  'android.permission.SCHEDULE_EXACT_ALARM',
  'android.permission.USE_FULL_SCREEN_INTENT',
  'android.permission.FOREGROUND_SERVICE',
  'android.permission.FOREGROUND_SERVICE_SYSTEM_EXEMPTED',
  'android.permission.RECEIVE_BOOT_COMPLETED',
  'android.permission.VIBRATE',
  'android.permission.WAKE_LOCK',
};

const internet = 'android.permission.INTERNET';
const _code = 'io.github.dselenski.kambanka';
const _probeReceiver = '$_code.probe.ProbeCommandReceiver';
const _systemReceiver = '$_code.ringer.SystemReceiver';
const _jobService = '$_code.ringer.DartJobService';
const _parts = {
  'activity', 'activity-alias', 'service', 'receiver', 'provider', //
};

/// Съобщенията, които Android пази за себе си: само те може да отварят
/// приемника за системата.
const _systemActions = {
  'android.intent.action.LOCKED_BOOT_COMPLETED',
  'android.intent.action.BOOT_COMPLETED',
  'android.intent.action.MY_PACKAGE_REPLACED',
  'android.intent.action.TIME_SET',
  'android.intent.action.TIMEZONE_CHANGED',
  'android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED',
};

/// Всички разрешения, които файлът иска.
Set<String> permissionsOf(XmlNode manifest) => {
  for (final node in manifest.children)
    if (node.name.startsWith('uses-permission')) node['name'] ?? '',
};

/// Разрешения, отворени части и копиране в крайния манифест (NFR6.1, NFR7.2,
/// NFR7.4, NFR7.6).
List<String> checkManifest(XmlNode manifest, ApkKind kind) {
  final application = manifest.children
      .where((node) => node.name == 'application')
      .firstOrNull;
  if (application == null) return ['В манифеста няма приложение.'];
  final package = manifest['package'];
  final asked = permissionsOf(manifest);
  final allowed = {
    ..._permissions,
    '${kind.package}.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
  };
  return [
    if (package != kind.package) 'Номерът е $package, а не ${kind.package}.',
    for (final name in asked.difference(allowed))
      'Непозволено разрешение $name.',
    for (final name in _permissions.difference(asked))
      'Липсва разрешение $name.',
    for (final node in manifest.children)
      if (node['name'] == 'android.permission.SCHEDULE_EXACT_ALARM' &&
          node['maxSdkVersion'] != '32')
        'SCHEDULE_EXACT_ALARM е само за Android 12 и 12L.',
    if (application['debuggable'] == 'true') 'Файлът е за разработка.',
    if (application['testOnly'] == 'true') 'Файлът е само за тестове.',
    if (application['allowBackup'] != 'false') 'Копирането не е изключено.',
    if (application['dataExtractionRules'] == null)
      'Липсват правилата за копиране.',
    for (final part in application.children)
      if (_parts.contains(part.name)) ..._checkPart(part, kind),
  ];
}

Iterable<String> _checkPart(XmlNode part, ApkKind kind) sync* {
  final name = part['name'] ?? '';
  if (name == _jobService &&
      part['permission'] != 'android.permission.BIND_JOB_SERVICE') {
    yield 'Задачата за Dart не иска BIND_JOB_SERVICE.';
  }
  final filters = part.children.where((node) => node.name == 'intent-filter');
  // Част с филтър и без „exported“ Android не приема, но не разчитаме на това.
  final isOpen = part['exported'] == null
      ? filters.isNotEmpty
      : part['exported'] != 'false';
  if (!isOpen) return;
  final actions = {
    for (final filter in filters)
      for (final node in filter.children)
        if (node.name == 'action') node['name'],
  };
  switch (name) {
    case '$_code.MainActivity':
      if (actions.difference({'android.intent.action.MAIN'}).isNotEmpty) {
        yield 'Главният екран приема и друго освен отваряне: $actions.';
      }
    case _systemReceiver:
      for (final action in actions.difference(_systemActions)) {
        yield 'Приемникът за системата приема и $action.';
      }
    case _probeReceiver when kind == ApkKind.probe:
      if (part['permission'] != 'android.permission.DUMP') {
        yield 'Приемникът за пробните команди не иска DUMP.';
      }
    default:
      yield 'Непозволена отворена част $name.';
  }
}

const _domains = {
  'root', 'file', 'database', 'sharedpref', 'external', //
  'device_root', 'device_file', 'device_database', 'device_sharedpref',
};

/// Липсващ раздел или място значи „разрешено“, затова се иска всяко.
List<String> checkExtractionRules(XmlNode? rules) => [
  for (final section in const ['cloud-backup', 'device-transfer'])
    ...switch (rules?.children.where((node) => node.name == section).toList()) {
      null || [] => ['В правилата за копиране липсва раздел $section.'],
      final found => [
        for (final domain in _domains)
          if (!found.single.children.any(
            (node) =>
                node.name == 'exclude' &&
                node['domain'] == domain &&
                node['path'] == null,
          ))
            'В $section не е изключено $domain.',
        for (final node in found.single.children)
          if (node.name == 'include') 'В $section има разрешено място.',
      ],
    },
];

/// Командите от К14 и извикванията зад тях; в изданието ги няма (NFR7.5).
const probeWords = [
  'testRings', 'removeTestRings', 'readTestTraces', //
  'stopAfter', 'takeTestRequest', 'finishTestRequest',
];

/// Чужд код само за тестове: имената на класовете в DEX.
const _testCode = {
  'JUnit': ['Lorg/junit/', 'Ljunit/framework/'],
  'JaCoCo': ['Lorg/jacoco/'],
  // Идва с integration_test. ListenableFuture от AndroidX е в същия пакет, но
  // не е самата Guava, затова се търси по другите ѝ части.
  'Guava': ['Lcom/google/common/base/', 'Lcom/google/common/collect/'],
};

/// Търси пробните команди и класовете за тестове в целия файл.
List<String> checkContent(Map<String, Uint8List> files, ApkKind kind) {
  final contents = {
    for (final MapEntry(:key, :value) in files.entries)
      key: String.fromCharCodes(value),
  };
  String? placeOf(String word) {
    // Ресурсите на Android може да са и в UTF-16.
    final wide = word.split('').join('\x00');
    for (final MapEntry(:key, :value) in contents.entries) {
      if (key.contains(word) || value.contains(word) || value.contains(wide)) {
        return key;
      }
    }
    return null;
  }

  return [
    if (!contents.keys.any((name) => name.endsWith('.dex'))) 'Няма код.',
    if (kind != ApkKind.tests &&
        !contents.keys.any((name) => name.endsWith('/libapp.so')))
      'Няма код на Dart.',
    for (final word in probeWords)
      if (placeOf(word) case final place)
        if (kind == ApkKind.store && place != null)
          'В изданието има $word ($place).'
        else if (kind != ApkKind.store && place == null)
          'Търсенето не намира $word, а трябва.',
    for (final MapEntry(key: name, value: words) in _testCode.entries)
      if (words.map(placeOf).nonNulls.firstOrNull case final place)
        if (kind != ApkKind.tests && place != null)
          'Има класове на $name ($place).'
        else if (kind == ApkKind.tests && place == null)
          'Търсенето не намира класовете на $name, а трябва.',
  ];
}
