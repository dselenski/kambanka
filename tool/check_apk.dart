import 'dart:io';

import 'checks/apk.dart';
import 'checks/files.dart';
import 'checks/xml_tree.dart';
import 'checks/zip.dart';
import 'emulator/sdk.dart';

const _usage = '''
Употреба: dart tool/check_apk.dart store|probe|tests <файл.apk>

  store   изданието
  probe   пробната версия за телефона
  tests   компилацията за тестове: доказва, че същите търсения намират
          INTERNET, пробните команди, JUnit и JaCoCo
''';

/// Проверките на готовия файл от `security-design.md`.
Future<void> main(List<String> arguments) async {
  final kind = ApkKind.values
      .where((kind) => kind.name == arguments.firstOrNull)
      .firstOrNull;
  if (arguments.length != 2 || kind == null) {
    stderr.write(_usage);
    exit(2);
  }
  try {
    final problems = await checkApk(Sdk.find(), arguments[1], kind);
    exitCode = report('${arguments[1]}: наред (${kind.name}).', problems);
  } on Failure catch (failure) {
    stderr.writeln(failure.message);
    exitCode = 1;
  }
}

/// Манифестът от готовия файл.
Future<XmlNode> readManifest(Sdk sdk, String apk) =>
    _tree(sdk, apk, 'AndroidManifest.xml');

/// Всички пропуски във файла [apk].
Future<List<String>> checkApk(Sdk sdk, String apk, ApkKind kind) async {
  if (!File(apk).existsSync()) throw Failure('Липсва $apk.');
  final manifest = await readManifest(sdk, apk);
  final content = checkContent(readZip(File(apk).readAsBytesSync()), kind);
  if (kind == ApkKind.tests) {
    return [
      if (!permissionsOf(manifest).contains(internet))
        'Търсенето не намира INTERNET, а трябва.',
      ...content,
    ];
  }
  final rules = await _extractionRules(sdk, apk);
  return [
    ...checkManifest(manifest, kind),
    ...checkExtractionRules(rules),
    ...content,
  ];
}

Future<XmlNode> _tree(Sdk sdk, String apk, String file) async => parseXmlTree(
  await run(sdk, sdk.aapt2, ['dump', 'xmltree', '--file', file, apk]),
);

/// Името на файла в изданието е скъсено, затова се търси по ресурса.
Future<XmlNode?> _extractionRules(Sdk sdk, String apk) async {
  final resources = await run(sdk, sdk.aapt2, ['dump', 'resources', apk]);
  final file = RegExp(r'xml/data_extraction_rules\s+\(\) \(file\) (\S+)')
      .firstMatch(resources)?[1];
  return file == null ? null : _tree(sdk, apk, file);
}
