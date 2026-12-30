import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:schedule/schedule.dart';

/// Прави пакета за подадените зони и номера.
typedef ScheduleMaker = Schedule Function({
  required ZoneSource zones,
  required IdSource ids,
});

/// Една случайна редица от действия: моделът и пакетът вървят заедно. Подава
/// се на отделен изолат, затова е функция от най-горно ниво.
typedef ModelLife = void Function(
  int seed,
  ScheduleMaker create,
  ModelReport report,
);

/// Какво са проверили редиците.
final class ModelReport {
  /// Разликите. Всяка носи началото си и дневника на действията.
  final differences = <String>[];

  /// Колко пъти е проверен всеки вид.
  final counts = <String, int>{};

  /// Колко пъти редица е спряла там, където правилата мълчат.
  final gaps = <String, int>{};

  /// Най-краткият дневник за всеки пропуск.
  final examples = <String, String>{};

  /// Поредните номера на редиците, които не са свършили.
  int lost = 0;

  void seen(String what) => _add(counts, what, 1);

  void gap(String what, String example) {
    _add(gaps, what, 1);
    _keepShorter(what, example);
  }

  void _keepShorter(String what, String example) {
    final known = examples[what];
    if (known == null || example.length < known.length) {
      examples[what] = example;
    }
  }

  void add(ModelReport other) {
    differences.addAll(other.differences);
    lost += other.lost;
    other.counts.forEach((what, count) => _add(counts, what, count));
    other.gaps.forEach((what, count) => _add(gaps, what, count));
    other.examples.forEach(_keepShorter);
  }

  static void _add(Map<String, int> all, String what, int count) =>
      all.update(what, (known) => known + count, ifAbsent: () => count);

  static String table(Map<String, int> all) => [
    for (final what in all.keys.toList()..sort())
      '${'${all[what]}'.padLeft(8)}  $what',
  ].join('\n');
}

/// Моделът и пакетът са отговорили различно.
final class Difference implements Exception {
  const Difference(this.text);

  final String text;

  @override
  String toString() => text;
}

/// Разликата е там, където правилата мълчат: редицата спира без провал.
final class SilentRule implements Exception {
  const SilentRule(this.label, this.difference);

  final String label;
  final String difference;
}

/// Една редица свършва за под секунда. Над тези граници смятането се е
/// зациклило.
const _longest = Duration(seconds: 60);
const _mostMemory = 2 * 1024 * 1024 * 1024;

/// Повече разлики не казват нищо ново, а бавят всички.
const _mostDifferences = 200;

typedef _Work = ({
  int first,
  int end,
  ModelLife life,
  ScheduleMaker create,
  SendPort answers,
});

/// Прави [count] редици с начала от [first] нататък.
///
/// Работят отделно от теста: зациклила редица не може да се прекъсне отвътре.
/// Спира се отвън и се записва като разлика с началото си.
Future<ModelReport> watchModel(
  ModelLife life,
  int first,
  int count, {
  required ScheduleMaker create,
}) async {
  final report = ModelReport();
  final answers = ReceivePort();
  final finished = Completer<String?>();
  final sinceLast = Stopwatch()..start();
  var next = first;
  final end = first + count;
  final worker = await Isolate.spawn(_work, (
    first: first,
    end: end,
    life: life,
    create: create,
    answers: answers.sendPort,
  ), onError: answers.sendPort);
  void finish(String? problem) {
    if (!finished.isCompleted) finished.complete(problem);
  }

  answers.listen((answer) {
    if (answer is! ModelReport) return finish('спря с $answer');
    report.add(answer);
    next++;
    sinceLast.reset();
    if (next == end || report.differences.length >= _mostDifferences) {
      finish(null);
    }
  });
  final guard = Timer.periodic(const Duration(milliseconds: 200), (_) {
    if (sinceLast.elapsed > _longest) {
      finish('не свърши за ${_longest.inSeconds} секунди');
    } else if (ProcessInfo.currentRss > _mostMemory) {
      finish('паметта мина ${_mostMemory ~/ (1024 * 1024)} MB');
    }
  });
  final problem = await finished.future;
  guard.cancel();
  answers.close();
  worker.kill(priority: Isolate.immediate);
  if (problem != null) {
    report.differences.add('Начало $next: $problem');
    report.lost++;
  }
  return report;
}

void _work(_Work work) {
  for (var seed = work.first; seed < work.end; seed++) {
    final report = ModelReport();
    work.life(seed, work.create, report);
    work.answers.send(report);
  }
}
