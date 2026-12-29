import 'emulator/builds.dart';
import 'emulator/phone.dart';
import 'emulator/sdk.dart';

/// Най-късното събуждане след спрян процес: резервното е 10 минути след
/// началото, а то е до минута след часа (NFR1.1, NFR2.3).
const latestNextMs = 11 * 60 * 1000;

/// Стъпките от `reliability-design.md`, след които процесът може да спре.
const wakeSteps = 8;
const pressSteps = 5;

/// От тази стъпка на събуждането нататък следата вече е записана.
const _tracedFrom = 5;

/// Кога Android ще събуди приложението: всички моменти от `dumpsys alarm`.
List<int> alarmTimes(String dump, String package) => {
  for (final match in RegExp(
    'Alarm\\{[^}\n]*\\borigWhen (\\d+) [^}\n]* ${RegExp.escape(package)}\\}',
  ).allMatches(dump))
    int.parse(match[1]!),
}.toList()..sort();

Future<int?> nextAlarm(Phone phone) async {
  final now = await phone.now();
  return alarmTimes(
    await phone.shell('dumpsys alarm'),
    probePackage,
  ).where((moment) => moment > now).firstOrNull;
}

/// Пропуските след процес, спрян след [step] от събуждането за [plannedAt].
List<String> wakeStopProblems({
  required int step,
  required int plannedAt,
  required int? next,
  required List<Map<String, Object?>> traces,
}) => [
  if (next == null)
    'Няма насрочено събуждане.'
  else if (next > plannedAt + latestNextMs)
    'Следващото събуждане е ${(next - plannedAt) ~/ 1000} секунди след часа.',
  if (step >= _tracedFrom &&
      !traces.any(
        (row) => row['plannedAt'] == plannedAt && row['actualAt'] != null,
      ))
    'Следата от звъненето липсва.',
];

/// Оставя приложението на заден план. Бутонът за начало не стига: на заключен
/// екран приложението остава отпред и `am kill` не го спира.
Future<void> leaveApp(Phone phone) => phone.shell(
  'am start -a android.intent.action.MAIN -c android.intent.category.HOME',
);

/// Спира процеса като Android при липса на памет: насроченото остава.
Future<void> killInBackground(Phone phone) =>
    waitFor('спиране на процеса', const Duration(seconds: 60), () async {
      await phone.shell('am kill $probePackage');
      return await phone.pidOf(probePackage) == null ? true : null;
    });

/// Чака Android да запише, че процесът е свършил. Дневникът се чисти преди
/// командата, която го спира: нов процес може да тръгне веднага след него.
Future<void> waitForDeath(Phone phone, Duration timeout) =>
    waitFor('спиране на процеса след стъпката', timeout, () async {
      final events = await phone.adb([
        'logcat', '-b', 'events', '-d', '-s', 'am_proc_died', //
      ]);
      return events.contains(',$probePackage,') ? true : null;
    });

/// Измерените времена от дневника на Android: `PRESS_SAVED 35`.
List<int> measured(String log, String name) => [
  for (final match in RegExp('Kambanka\\s*: $name (\\d+)\\b').allMatches(log))
    int.parse(match[1]!),
];

/// Времето [name] е измерено и всяко е в границата; връща ги за показване.
String checkTimes(String log, String name, int limitMs) {
  final times = measured(log, name);
  if (times.isEmpty) throw Failure('$name не е измерено нито веднъж.');
  final slow = times.where((time) => time > limitMs);
  if (slow.isNotEmpty) {
    throw Failure('$name: ${slow.join(', ')} ms, а границата е $limitMs ms.');
  }
  return '$name: ${times.join(', ')} ms от $limitMs ms';
}
