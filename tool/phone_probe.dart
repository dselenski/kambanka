import 'dart:convert';
import 'dart:io';

import 'emulator/builds.dart';
import 'emulator/commands.dart';
import 'emulator/phone.dart';
import 'emulator/sdk.dart';
import 'phone_app.dart';
import 'probe_table.dart';
import 'process_stops.dart';

const _usage = '''
Употреба: dart tool/phone_probe.dart [настройки]

  --count 12     колко напомняния, от 1 до 100
  --every 5      през колко минути, поне 4: звъненето трае 2, а сънят иска време
  --first 2      след колко минути е първото
  --serial <...> кой телефон, когато има няколко

Пробната версия вече е на телефона, а той е отключван след пускането си.
Пробните имена от по-ранни проби и записите им се махат в началото; въведеното
от човек остава.
''';

const _minute = 60 * 1000;

/// Звъненето трае 2 минути; толкова след часа процесът вече може да се спре.
const _ringMs = 150 * 1000;

/// Серия напомняния на истинския телефон или в емулатора (ПТ1.7).
///
/// Преди всяко спира процеса и праща телефона в дълбок сън, или в лек, когато
/// Android не допуска дълбок толкова близо до напомняне. Преди всяко
/// второ приложението е и „отдавна неползвано“. Накрая прави таблицата.
/// Списъкът и следите остават в `build/phone-probe/`.
Future<void> main(List<String> arguments) async {
  final options = _Options.parse(arguments);
  if (options == null) {
    stderr.write(_usage);
    exit(2);
  }
  try {
    final table = await _probe(options);
    table.lines.forEach(stdout.writeln);
    table.failures.forEach(stderr.writeln);
    stdout.writeln(table.isPassed ? 'Пробата мина.' : 'Пробата е провалена.');
    exit(table.isPassed ? 0 : 1);
  } on Failure catch (failure) {
    stderr.writeln('Пробата е провалена: ${failure.message}');
    exit(1);
  }
}

Future<ProbeTable> _probe(_Options options) async {
  final phone = await _connect(Sdk.find(), options.serial);
  final commands = ProbeCommands(phone);
  // Чакащо напомняне от по-ранна проба би дало отказ „testRingsWaiting“.
  await removeTestRings(phone);
  stdout.writeln('Пробните имена от по-ранни проби и записите им са махнати.');
  final planned = await commands.testRings(
    count: options.count,
    everyMinutes: options.every,
    firstAfterMinutes: options.first,
  );
  _save('planned', [
    for (final intake in planned)
      {'intakeKey': intake.intakeKey, 'plannedAt': intake.plannedAt},
  ]);
  try {
    for (final (index, intake) in planned.indexed) {
      if (index > 0) {
        await _until(phone, planned[index - 1].plannedAt + _ringMs);
      }
      final sleep = await _sleep(phone, isLongUnused: index.isOdd);
      final left = intake.plannedAt - await phone.now();
      if (left <= 0) {
        throw Failure('Телефонът не заспа преди напомняне ${index + 1}.');
      }
      stdout.writeln('Напомняне ${index + 1} от ${planned.length}: $sleep.');
    }
    await _until(phone, planned.last.plannedAt + _minute + _ringMs);
  } finally {
    await phone.endDeepSleep();
    await _setLongUnused(phone, false);
  }
  final traces = await commands.readTestTraces();
  _save('traces', traces);
  return ProbeTable(expected: options.count, planned: planned, traces: traces);
}

/// Единственият свързан телефон или този с дадения номер.
Future<Phone> _connect(Sdk sdk, String? wanted) async {
  final devices = await run(sdk, sdk.adb, ['devices']);
  final ready = [
    for (final line in const LineSplitter().convert(devices))
      if (line.endsWith('\tdevice')) line.split('\t').first,
  ];
  final chosen = wanted == null
      ? ready
      : ready.where((serial) => serial == wanted).toList();
  if (chosen.length != 1) {
    throw Failure(
      chosen.isEmpty
          ? 'Няма свързан телефон с разрешена връзка.'
          : 'Свързани са няколко телефона. Избери един с --serial.',
    );
  }
  // Версията на Android тук не участва: ползва се само за образа на емулатор.
  return Phone(sdk, chosen.single, 0);
}

/// Приспива телефона и връща с думи в какъв сън е.
Future<String> _sleep(Phone phone, {required bool isLongUnused}) async {
  await leaveApp(phone);
  await phone.shell('input keyevent KEYCODE_SLEEP');
  await waitFor('спиране на процеса', const Duration(seconds: 60), () async {
    if (await phone.pidOf(probePackage) == null) return true;
    // Спира го като Android при липса на памет: насроченото остава.
    await phone.shell('am kill $probePackage');
    return null;
  });
  var isDeep = false;
  try {
    await phone.deepSleep(probePackage);
    isDeep = await phone.isInDeepSleep();
  } on Failure {
    // Android 17 не допуска дълбок сън до час преди точно събуждане.
  }
  if (!isDeep) await phone.lightSleep(probePackage);
  if (!isLongUnused) await _setLongUnused(phone, false);
  if (!isDeep && !await phone.isInLightSleep()) {
    throw Failure('Телефонът не остана в сън.');
  }
  return isDeep ? 'дълбок сън' : 'лек сън';
}

Future<void> _setLongUnused(Phone phone, bool isLongUnused) async {
  await phone.shell('am set-inactive $probePackage $isLongUnused');
  await phone.shell(
    'am set-standby-bucket $probePackage ${isLongUnused ? 'rare' : 'active'}',
  );
}

/// Чака по часовника на телефона.
Future<void> _until(Phone phone, int moment) async {
  final left = moment - await phone.now();
  if (left > 0) await Future<void>.delayed(Duration(milliseconds: left));
}

void _save(String name, List<Map<String, Object?>> rows) =>
    File('build/phone-probe/$name.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(rows));

class _Options {
  const _Options(this.count, this.every, this.first, this.serial);

  static _Options? parse(List<String> arguments) {
    final numbers = {'--count': 12, '--every': 5, '--first': 2};
    String? serial;
    if (arguments.length.isOdd) return null;
    for (var i = 0; i < arguments.length; i += 2) {
      final name = arguments[i], value = arguments[i + 1];
      if (name == '--serial') {
        serial = value;
        continue;
      }
      final number = int.tryParse(value);
      if (!numbers.containsKey(name) || number == null || number < 1) {
        return null;
      }
      numbers[name] = number;
    }
    final every = numbers['--every']!;
    if (every < 4) return null;
    return _Options(numbers['--count']!, every, numbers['--first']!, serial);
  }

  final int count;
  final int every;
  final int first;
  final String? serial;
}
