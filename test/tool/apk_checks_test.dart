@Tags(['u1'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/checks/apk.dart';
import '../../tool/checks/xml_tree.dart';
import '../../tool/checks/zip.dart';

const _permissions = [
  'POST_NOTIFICATIONS',
  'USE_EXACT_ALARM',
  'USE_FULL_SCREEN_INTENT',
  'FOREGROUND_SERVICE',
  'FOREGROUND_SERVICE_SYSTEM_EXEMPTED',
  'RECEIVE_BOOT_COMPLETED',
  'VIBRATE',
  'WAKE_LOCK',
];

/// Манифест на издание, както го показва `aapt2`; [permission], [part] и
/// [application] добавят нарочна грешка.
XmlNode _manifest({
  String permission = '',
  String part = '',
  String backup = 'false',
  String limit = '\n        A: http://x/android:maxSdkVersion(0x01010271)=32',
}) => parseXmlTree('''
N: android=http://x/android (line=2)
  E: manifest (line=2)
    A: package="io.github.dselenski.kambanka" (Raw: "io.github.dselenski.kambanka")
${[for (final name in _permissions) _permission(name)].join('\n')}
${_permission('SCHEDULE_EXACT_ALARM')}$limit
$permission
      E: application (line=20)
        A: http://x/android:allowBackup(0x01010280)=$backup
        A: http://x/android:dataExtractionRules(0x0101063e)=@0x7f0f0000
          E: activity (line=30)
            A: http://x/android:name(0x01010003)="io.github.dselenski.kambanka.MainActivity" (Raw: "x")
            A: http://x/android:exported(0x01010010)=true
              E: intent-filter (line=31)
                  E: action (line=32)
                    A: http://x/android:name(0x01010003)="android.intent.action.MAIN" (Raw: "x")
$part
''');

String _permission(String name) =>
    '      E: uses-permission (line=3)\n'
    '        A: http://x/android:name(0x01010003)='
    '"android.permission.$name" (Raw: "x")';

Uint8List _bytes(String text) => Uint8List.fromList(latin1.encode(text));

Map<String, Uint8List> _files(String dart, {String dex = 'Lio/github/;'}) => {
  'classes.dex': _bytes(dex),
  'lib/arm64-v8a/libapp.so': _bytes(dart),
};

/// Архив с един файл, свит или не.
Uint8List _zip(String name, String text, {required bool isPacked}) {
  final content = utf8.encode(text);
  final packed = isPacked ? ZLibEncoder(raw: true).convert(content) : content;
  final title = ascii.encode(name);
  List<int> short(int value) => [value & 255, value >> 8 & 255];
  List<int> long(int value) => [...short(value), ...short(value >> 16)];
  final shared = [
    ...short(20), ...short(0), ...short(isPacked ? 8 : 0), //
    ...long(0), ...long(0), //
    ...long(packed.length), ...long(content.length), //
    ...short(title.length), ...short(0),
  ];
  final local = [...long(0x04034b50), ...shared, ...title, ...packed];
  final central = [
    ...long(0x02014b50), ...short(20), ...shared, //
    ...short(0), ...short(0), ...short(0), ...long(0), ...long(0), ...title,
  ];
  return Uint8List.fromList([
    ...local, ...central, //
    ...long(0x06054b50), ...short(0), ...short(0), ...short(1), ...short(1),
    ...long(central.length), ...long(local.length), ...short(0),
  ]);
}

void main() {
  group('Манифест на готовия файл', () {
    test('правилният минава', () {
      expect(checkManifest(_manifest(), ApkKind.store), isEmpty);
    });

    test('INTERNET се отказва (NFR6.1)', () {
      final wrong = _manifest(permission: _permission('INTERNET'));
      expect(checkManifest(wrong, ApkKind.store), [
        'Непозволено разрешение $internet.',
      ]);
    });

    test('чужда отворена част се отказва (NFR7.4)', () {
      final wrong = _manifest(
        part: '''
          E: service (line=40)
            A: http://x/android:name(0x01010003)="com.example.Open" (Raw: "x")
            A: http://x/android:exported(0x01010010)=true
''',
      );
      expect(checkManifest(wrong, ApkKind.store), [
        'Непозволена отворена част com.example.Open.',
      ]);
    });

    test('приемникът за пробните команди не може да е в изданието', () {
      final wrong = _manifest(
        part: '''
          E: receiver (line=40)
            A: http://x/android:name(0x01010003)="io.github.dselenski.kambanka.probe.ProbeCommandReceiver" (Raw: "x")
            A: http://x/android:permission(0x01010006)="android.permission.DUMP" (Raw: "x")
            A: http://x/android:exported(0x01010010)=true
''',
      );
      expect(checkManifest(wrong, ApkKind.store), hasLength(1));
    });

    test('включено копиране и точен час без граница се отказват', () {
      final wrong = _manifest(backup: 'true', limit: '');
      expect(
        checkManifest(wrong, ApkKind.store),
        unorderedEquals([
          'Копирането не е изключено.',
          'SCHEDULE_EXACT_ALARM е само за Android 12 и 12L.',
        ]),
      );
    });

    test('изданието не минава за пробна версия', () {
      expect(
        checkManifest(_manifest(), ApkKind.probe),
        contains(startsWith('Номерът е io.github.dselenski.kambanka,')),
      );
    });
  });

  group('Правила за копиране (NFR7.2)', () {
    String section(String name, Iterable<String> domains) => [
      '    E: $name (line=3)',
      for (final domain in domains)
        '        E: exclude (line=4)\n          A: domain="$domain" (Raw: "x")',
    ].join('\n');
    const domains = [
      'root', 'file', 'database', 'sharedpref', 'external', //
      'device_root', 'device_file', 'device_database', 'device_sharedpref',
    ];
    XmlNode rules(List<String> sections) => parseXmlTree(
      'E: data-extraction-rules (line=2)\n${sections.join('\n')}',
    );

    test('всичко изключено на двете места минава', () {
      expect(
        checkExtractionRules(
          rules([
            section('cloud-backup', domains),
            section('device-transfer', domains),
          ]),
        ),
        isEmpty,
      );
    });

    test('липсващ раздел и пропуснато място се намират', () {
      expect(
        checkExtractionRules(rules([section('cloud-backup', domains.skip(1))])),
        [
          'В cloud-backup не е изключено root.',
          'В правилата за копиране липсва раздел device-transfer.',
        ],
      );
      expect(checkExtractionRules(null), hasLength(2));
    });
  });

  group('Съдържание на готовия файл (NFR7.5)', () {
    test('чисто издание минава, а с пробна команда не', () {
      expect(
        checkContent(_files('Начало'.length.toString()), ApkKind.store),
        isEmpty,
      );
      expect(checkContent(_files('.. testRings ..'), ApkKind.store), [
        'В изданието има testRings (lib/arm64-v8a/libapp.so).',
      ]);
      expect(
        checkContent(
          _files('s\x00t\x00o\x00p\x00A\x00f\x00t\x00e\x00r'),
          ApkKind.store,
        ),
        hasLength(1),
        reason: 'и в UTF-16',
      );
    });

    test('в пробната версия същото търсене трябва да намира командите', () {
      expect(
        checkContent(_files(probeWords.join(' ')), ApkKind.probe),
        isEmpty,
      );
      expect(
        checkContent(_files(''), ApkKind.probe),
        hasLength(probeWords.length),
      );
    });

    test('класове за тестове не влизат', () {
      expect(checkContent(_files('', dex: 'Lorg/junit/Test;'), ApkKind.store), [
        'Има класове на JUnit (classes.dex).',
      ]);
    });

    test('файл без код се отказва, а не минава празен', () {
      expect(checkContent({}, ApkKind.store), [
        'Няма код.',
        'Няма код на Dart.',
      ]);
    });
  });

  group('Архив', () {
    test('чете свит и несвит файл', () {
      for (final isPacked in [true, false]) {
        final files = readZip(
          _zip('a/b.txt', 'Мира ' * 20, isPacked: isPacked),
        );
        expect(utf8.decode(files['a/b.txt']!), 'Мира ' * 20);
      }
    });

    test('друг файл и повреден архив са грешка', () {
      expect(
        () => readZip(_bytes('не'.length.toString() * 40)),
        throwsFormatException,
      );
      final broken = _zip('a', 'b', isPacked: false);
      broken[broken.length - 6] = 1;
      expect(() => readZip(broken), throwsFormatException);
    });
  });
}
