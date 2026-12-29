import 'dart:convert';
import 'dart:io';

import 'checks/files.dart';
import 'checks/libraries.dart';

const _policy = 'tool/libraries_policy.json';
const _locks = [
  'android/app/gradle.lockfile',
  'android/driver/gradle.lockfile',
  'android/stranger/gradle.lockfile',
];

/// Описанията на библиотеките на Android, веднъж свалени.
const _pomFolder = 'build/libraries/pom';
const _repositories = [
  'https://dl.google.com/dl/android/maven2',
  'https://repo1.maven.org/maven2',
];

/// Стари версии с известна уязвимост: ако базата не ги познава, на отговора ѝ
/// за другите не може да се вярва.
const List<Library> _known = [
  (ecosystem: 'Pub', name: 'http', version: '0.13.2', use: Use.app),
  (ecosystem: 'Maven', name: 'junit:junit', version: '4.12', use: Use.app),
];

/// Точни версии, лицензи и известни уязвимости (NFR7.7):
///
///     dart tool/check_libraries.dart
///
/// Иска `flutter pub get` преди това, `JAVA_HOME` и връзка с интернет. Към
/// OSV.dev отиват само имената и версиите на публичните библиотеки. Уязвимост в
/// инструментите за сглобяване също спира; лицензът им не се гледа, защото не
/// влизат в приложението.
Future<void> main() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    exitCode = await _check(client);
  } on Exception catch (error) {
    stderr.writeln('Проверката не можа да приключи: $error');
    exitCode = 1;
  } finally {
    client.close();
  }
}

Future<int> _check(HttpClient client) async {
  final policy = Policy(File(_policy).readAsStringSync());
  final dart = readPubspecLock(File('pubspec.lock').readAsStringSync());
  final android = {
    for (final path in _locks) ...readGradleLock(File(path).readAsStringSync()),
  };
  final gradle = await _gradleTools();
  final all = {...dart, ...android, ...gradle}.toList();
  final problems = [
    if (dart.isEmpty) 'pubspec.lock е празен.',
    ...checkSources(File('pubspec.lock').readAsStringSync()),
    if (!android.any((library) => library.use == Use.app))
      'В заключващия файл на Gradle няма библиотеки на приложението.',
    // Без приставката на Android списъкът не е пълен и не доказва нищо.
    if (!gradle.any((l) => l.name == 'com.android.tools.build:gradle'))
      'Gradle не каза с кои библиотеки работи.',
    for (final path in ['pubspec.yaml', 'packages/schedule/pubspec.yaml'])
      ...checkExactVersions(File(path).readAsStringSync()),
    ...policy.exceptionProblems(),
  ];

  final folders = _dartFolders();
  for (final library in dart) {
    final license = _dartLicense(folders[library.name]);
    final problem = policy.licenseProblem(library, [?license]);
    if (problem != null) problems.add(problem);
  }
  for (final library in android.where((l) => l.use != Use.tool)) {
    final licenses = await _androidLicenses(client, library);
    final problem = policy.licenseProblem(library, licenses);
    if (problem != null) problems.add(problem);
  }

  final found = await _vulnerabilities(client, [..._known, ...all]);
  for (final library in _known) {
    if (found[library]?.isEmpty ?? true) {
      problems.add('Базата не познава уязвимостта в ${library.name}.');
    }
  }
  final today = DateTime.now().toUtc();
  for (final library in all) {
    for (final id in found[library] ?? const <String>[]) {
      final row = '${library.name} ${library.version}: уязвимост $id.';
      if (!policy.isExcepted(library, id, today)) problems.add(row);
    }
  }
  int count(Use use) =>
      all.where((l) => l.ecosystem == 'Maven' && l.use == use).length;
  return report(
    'Библиотеки: ${dart.length} на Dart, ${count(Use.app)} на Android в '
    'приложението, ${count(Use.test)} само за тестове, ${count(Use.tool)} на '
    'инструментите. Лицензи и уязвимости: наред.',
    problems,
  );
}

Future<List<Library>> _gradleTools() async {
  // Gradle търси пътя от android/, затова е пълен.
  final script = File('tool/gradle_tools.gradle').absolute.path;
  final result = await Process.run(
    'sh',
    [
      'android/gradlew', '-p', 'android', '-q', //
      '-I', script, 'help',
    ],
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (result.exitCode != 0) {
    throw ProcessException('gradlew', const [], '${result.stderr}');
  }
  return readGradleTools(result.stdout as String);
}

/// Къде е всяка библиотека на Dart, според `flutter pub get`.
Map<String, String> _dartFolders() {
  final config = File('.dart_tool/package_config.json').absolute;
  final json = jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
  return {
    for (final package
        in (json['packages'] as List).cast<Map<String, dynamic>>())
      package['name'] as String: config.uri
          .resolve(package['rootUri'] as String)
          .toFilePath(),
  };
}

String? _dartLicense(String? folder) {
  if (folder == null) return null;
  for (final name in const ['LICENSE', 'LICENSE.md', 'LICENSE.txt']) {
    final file = File('$folder/$name');
    if (file.existsSync()) return licenseOf(file.readAsStringSync());
  }
  return null;
}

/// Лицензът от описанието или от родителското му описание.
Future<List<String>> _androidLicenses(HttpClient client, Library of) async {
  ({String name, String version})? next = (name: of.name, version: of.version);
  for (var step = 0; next != null && step < 6; step++) {
    final pom = await _pom(client, next.name, next.version);
    if (pom == null) return const [];
    final licenses = licensesOfPom(pom);
    if (licenses.isNotEmpty) return licenses;
    next = parentOf(pom);
  }
  return const [];
}

Future<String?> _pom(HttpClient client, String name, String version) async {
  final [group, artifact] = name.split(':');
  final path =
      '${group.replaceAll('.', '/')}/$artifact/$version/'
      '$artifact-$version.pom';
  final saved = File('$_pomFolder/$path');
  if (saved.existsSync()) return saved.readAsStringSync();
  for (final repository in _repositories) {
    final (status, text) = await askPatiently(() async {
      final request = await client.getUrl(Uri.parse('$repository/$path'));
      final response = await request.close();
      return (
        response.statusCode,
        await response.transform(utf8.decoder).join(),
      );
    });
    if (status == HttpStatus.ok) {
      saved
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      return text;
    }
    if (status != HttpStatus.notFound) {
      throw HttpException('$repository отговори с $status');
    }
  }
  return null;
}

/// Номерата на известните уязвимости от OSV.dev за всяка библиотека.
Future<Map<Library, List<String>>> _vulnerabilities(
  HttpClient client,
  List<Library> libraries,
) async {
  final found = {for (final library in libraries) library: <String>[]};
  var asked = [for (final library in libraries) (library, null as String?)];
  while (asked.isNotEmpty) {
    final request = await client.postUrl(
      Uri.parse('https://api.osv.dev/v1/querybatch'),
    );
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'queries': [
          for (final (library, page) in asked)
            {
              'package': {'name': library.name, 'ecosystem': library.ecosystem},
              'version': library.version,
              'page_token': ?page,
            },
        ],
      }),
    );
    final response = await request.close();
    final text = await response.transform(utf8.decoder).join();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('OSV.dev отговори с ${response.statusCode}');
    }
    final results = ((jsonDecode(text) as Map)['results'] as List)
        .cast<Map<String, dynamic>>();
    if (results.length != asked.length) {
      throw const HttpException('OSV.dev не отговори за всички библиотеки');
    }
    final more = <(Library, String?)>[];
    for (final (index, result) in results.indexed) {
      final library = asked[index].$1;
      for (final row in (result['vulns'] as List?) ?? const <Object?>[]) {
        found[library]!.add((row as Map)['id'] as String);
      }
      if (result['next_page_token'] case final String page) {
        more.add((library, page));
      }
    }
    asked = more;
  }
  return found;
}
