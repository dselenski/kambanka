import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../../acceptance/schedule/support/zones.dart';
import 'life.dart';
import 'wall_clock.dart';

/// Една редица свършва за секунди. Над тези граници смятането се е зациклило.
const _longest = Duration(seconds: 60);
const _mostMemory = 2 * 1024 * 1024 * 1024;

/// Повече провали от този вид не казват нищо ново, а бавят всички.
const _mostHangs = 3;
const _mostErrors = 20;

typedef _Work = ({int first, int end, ScheduleMaker create, SendPort answers});

/// Прави [count] редици с начала от [first] нататък.
///
/// Работят отделно от теста: зациклила редица не може да се прекъсне отвътре.
/// Спира се отвън и се записва като провал с началото си. След бавна се
/// продължава със следващата, а след такава, която пълни паметта, не.
Future<Report> watchLives(
  int first,
  int count, {
  required ScheduleMaker create,
}) async {
  final report = Report();
  final end = first + count;
  var next = first;
  for (var hangs = 0; next < end && hangs < _mostHangs; hangs++) {
    final (:done, :problem) = await _watch(next, end, create, report);
    next = done;
    if (problem == null) break;
    report.fail(Check.noError, 'Начало $next: $problem');
    // Паметта не се връща веднага, а машината е и на друг: не се продължава.
    if (ProcessInfo.currentRss > _mostMemory) break;
    next++;
  }
  return report;
}

/// Чака отговорите; връща първото начало без отговор и какво го е спряло.
Future<({int done, String? problem})> _watch(
  int first,
  int end,
  ScheduleMaker create,
  Report report,
) async {
  final answers = ReceivePort();
  final finished = Completer<String?>();
  var done = first;
  final sinceLast = Stopwatch()..start();
  final worker = await Isolate.spawn(_work, (
    first: first,
    end: end,
    create: create,
    answers: answers.sendPort,
  ), onError: answers.sendPort);
  void finish(String? problem) {
    if (!finished.isCompleted) finished.complete(problem);
  }

  answers.listen((answer) {
    if (answer is! Report) return finish('спря с $answer');
    report.add(answer);
    done++;
    sinceLast.reset();
    if (done == end || report.lost >= _mostErrors) finish(null);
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
  return (done: done, problem: problem);
}

void _work(_Work work) {
  final zones = KnownZones(const TestZones());
  for (var seed = work.first; seed < work.end; seed++) {
    final report = Report();
    Life(seed, create: work.create, zones: zones, report: report).run();
    work.answers.send(report);
  }
}
