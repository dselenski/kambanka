import 'dart:convert';

/// Библиотека с точна версия. [use] казва къде влиза.
typedef Library = ({String ecosystem, String name, String version, Use use});

enum Use {
  /// Влиза в някоя от компилациите за телефона.
  app,

  /// Само в тестовете и в компилацията за разработка.
  test,

  /// Инструмент за сглобяването: не влиза в приложението, но работи на лаптопа
  /// и в GitHub. Поправените версии са в `android/fixed-tools.txt`.
  tool,
}

/// Библиотеките на Dart от `pubspec.lock`, без идващите със самия Flutter.
///
/// `flutter_lints` и другите от `dev_dependencies` също се броят: лицензът им
/// важи, макар да не влизат в приложението.
List<Library> readPubspecLock(String text) => [
  for (final (:name, :source, :version) in _lockedPackages(text))
    if (source == 'hosted')
      (ecosystem: 'Pub', name: name, version: version!, use: Use.app),
];

/// Библиотека от друго място, например от git, няма познат лиценз и версия,
/// затова е пропуск (NFR7.7). `sdk` идва с Flutter.
List<String> checkSources(String text) => [
  for (final (:name, :source, version: _) in _lockedPackages(text))
    if (source != 'hosted' && source != 'sdk')
      '$name: източникът „${source ?? 'няма'}“ не е позволен.',
];

Iterable<({String name, String? source, String? version})> _lockedPackages(
  String text,
) sync* {
  final entry = RegExp(r'^  (\S+):\n((?:    .*\n?)+)', multiLine: true);
  final packages = text.substring(text.indexOf('packages:'));
  for (final match in entry.allMatches(packages)) {
    final body = match[2]!;
    String? value(String key) => RegExp(
      '^    $key: "?([^"\n]+)"?',
      multiLine: true,
    ).firstMatch(body)?[1];
    yield (name: match[1]!, source: value('source'), version: value('version'));
  }
}

/// Преките зависимости в `pubspec.yaml` са с точна версия (NFR7.7).
List<String> checkExactVersions(String pubspec) {
  final problems = <String>[];
  var inside = false;
  var package = '';
  for (final line in pubspec.split('\n')) {
    if (RegExp(r'^\S').hasMatch(line)) {
      inside = RegExp(r'^(dev_dependencies|dependencies|dependency_overrides):')
          .hasMatch(line);
    }
    package = RegExp(r'^  (\w+):').firstMatch(line)?[1] ?? package;
    final match = RegExp(r'^(?:  (\w+)|    version):\s*(\S.*)$')
        .firstMatch(line.trimRight());
    if (!inside || match == null) continue;
    if (!RegExp(r'^"?\d+\.\d+\.\d+\S*?"?$').hasMatch(match[2]!)) {
      problems.add('$package: версията „${match[2]}“ не е точна.');
    }
  }
  return problems;
}

/// Библиотеките на Android от заключващия файл на Gradle.
List<Library> readGradleLock(String text) {
  final libraries = <Library>[];
  for (final line in text.split('\n')) {
    final match = RegExp(r'^([^#:=]+:[^:=]+):([^:=]+)=(.+)$')
        .firstMatch(line.trim());
    if (match == null) continue;
    // „profile“ идва с Flutter, но такава компилация не се прави.
    final places = match[3]!
        .split(',')
        .where((place) => !place.toLowerCase().contains('profile'));
    if (places.isEmpty) continue;
    libraries.add((
      ecosystem: 'Maven',
      name: match[1]!,
      version: match[2]!,
      use: places.any(_isApp.hasMatch)
          ? Use.app
          : places.every(_isTool.hasMatch)
          ? Use.tool
          : Use.test,
    ));
  }
  return libraries;
}

/// Дали Gradle е изброил и общите си приставки, а не само тези на някоя част.
/// Без тях списъкът не е пълен и не доказва нищо.
bool hasAllGradleTools(String output) => RegExp(
  r'^KAMBANKA_TOOL com\.android\.tools\.build:gradle:\S+ settings\s*$',
  multiLine: true,
).hasMatch(output);

/// Библиотеките, с които работи самият Gradle, от `tool/gradle_tools.gradle`.
List<Library> readGradleTools(String output) => {
  for (final match in RegExp(
    r'^KAMBANKA_TOOL ([^:\s]+:[^:\s]+):(\S+)',
    multiLine: true,
  ).allMatches(output))
    (ecosystem: 'Maven', name: match[1]!, version: match[2]!, use: Use.tool),
}.toList();

final _isApp = RegExp(r'(^|[a-z])[Rr]elease(Compile|Runtime)Classpath$');
final _isTool = RegExp(
  '^(androidLintTool|unified-test-platform|kotlinCompiler|kotlinBuildTools|'
  'kotlinAbiValidation|kotlinKlib|.*AnnotationProcessor)',
);

/// Лицензът по текста на файла или null, когато не се познава.
String? licenseOf(String text) {
  final plain = text.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (RegExp(r'gnu (affero|lesser|library)? ?general public|\b[al]?gpl')
      .hasMatch(plain)) {
    return 'GPL';
  }
  if (plain.contains('apache license') && plain.contains('2.0')) {
    return 'Apache-2.0';
  }
  if (plain.contains('permission is hereby granted, free of charge')) {
    return 'MIT';
  }
  if (plain.contains('redistribution and use in source and binary forms')) {
    return plain.contains('neither the name') ? 'BSD-3-Clause' : 'BSD-2-Clause';
  }
  return null;
}

/// Лицензите от описанието на библиотека (POM); празно, когато ги няма.
///
/// Библиотека с няколко лиценза се ползва под който и да е от тях.
List<String> licensesOfPom(String pom) => [
  for (final match in RegExp(
    r'<license>(.*?)</license>',
    dotAll: true,
  ).allMatches(pom))
    _licenseByName(match[1]!),
];

String _licenseByName(String text) {
  final name = RegExp(
    r'<name>(.*?)</name>',
    dotAll: true,
  ).firstMatch(text)?[1]?.trim();
  final all = '$name ${RegExp('<url>(.*?)</url>').firstMatch(text)?[1]}'
      .toLowerCase();
  return switch (all) {
    _ when all.contains('gpl') || all.contains('general public') => 'GPL',
    _ when all.contains('apache') => 'Apache-2.0',
    _ when all.contains('eclipse') || all.contains('epl') =>
      all.contains('2.0') ? 'EPL-2.0' : 'EPL-1.0',
    _ when all.contains('bsd') =>
      all.contains('2-clause') ? 'BSD-2-Clause' : 'BSD-3-Clause',
    _ when RegExp(r'\bmit\b').hasMatch(all) => 'MIT',
    _ => name ?? 'неизвестен',
  };
}

/// Описанието, от което библиотеката наследява лиценза си.
({String name, String version})? parentOf(String pom) {
  final parent = RegExp(
    r'<parent>(.*?)</parent>',
    dotAll: true,
  ).firstMatch(pom)?[1];
  String? value(String tag) =>
      RegExp('<$tag>\\s*(.*?)\\s*</$tag>').firstMatch(parent ?? '')?[1];
  final group = value('groupId'), artifact = value('artifactId');
  final version = value('version');
  if (group == null || artifact == null || version == null) return null;
  return (name: '$group:$artifact', version: version);
}

/// Решенията на архитекта от `tool/libraries_policy.json`.
class Policy {
  Policy(String json) : _json = jsonDecode(json) as Map<String, dynamic>;

  final Map<String, dynamic> _json;

  List<Map<String, dynamic>> _rows(String name) =>
      (_json[name] as List).cast<Map<String, dynamic>>();

  /// Защо лицензът не е позволен, или null.
  String? licenseProblem(Library library, List<String> licenses) {
    final allowed = (_json['licenses'] as List).cast<String>();
    if (licenses.any(allowed.contains)) return null;
    final exception = _rows('testOnly')
        .where((row) => _matches(row['library'] as String, library.name))
        .firstOrNull;
    final label = '${library.name} ${library.version}';
    if (exception != null && licenses.contains(exception['license'])) {
      if (library.use != Use.app) return null;
      return '$label: лиценз ${licenses.join(', ')} е позволен само за тестове.';
    }
    return licenses.isEmpty
        ? '$label: неизвестен лиценз.'
        : '$label: непозволен лиценз ${licenses.join(', ')}.';
  }

  static bool _matches(String pattern, String name) => pattern.endsWith('*')
      ? name.startsWith(pattern.substring(0, pattern.length - 1))
      : name == pattern;

  /// Грешно записани изключения за уязвимости: без причина или над 30 дни.
  List<String> exceptionProblems() => [
    for (final row in _rows('vulnerabilities'))
      if (row case {
        'id': final String id,
        'library': String _,
        'version': String _,
        'reason': final String reason,
        'approvedOn': final String from,
        'until': final String until,
      })
        if (reason.trim().isEmpty)
          '$id: изключението е без причина.'
        else if (DateTime.parse(until).difference(DateTime.parse(from)).inDays >
            30)
          '$id: изключението е за повече от 30 дни.'
        else
          ...const <String>[]
      else
        'Непълно изключение за уязвимост: ${row['id']}.',
  ];

  /// Дали има изключение за [id], което на [today] още важи.
  bool isExcepted(Library library, String id, DateTime today) =>
      _rows('vulnerabilities').any(
        (row) =>
            row['id'] == id &&
            row['library'] == library.name &&
            row['version'] == library.version &&
            !today.isAfter(
              DateTime.parse('${row['until']}').add(const Duration(days: 1)),
            ),
      );
}

/// Пита [ask] наново, когато сървърът временно отказва: твърде много заявки
/// (429) или негова грешка (5xx). Връща последния отговор, какъвто и да е.
Future<(int, String)> askPatiently(
  Future<(int, String)> Function() ask, {
  List<Duration> waits = const [
    Duration(seconds: 5),
    Duration(seconds: 20),
    Duration(seconds: 60),
  ],
}) async {
  for (final wait in waits) {
    final answer = await ask();
    if (answer.$1 != 429 && answer.$1 < 500) return answer;
    await Future<void>.delayed(wait);
  }
  return ask();
}
