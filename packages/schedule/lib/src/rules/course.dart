import 'dart:math';

import '../model/keys.dart';
import '../model/timetable.dart';
import '../time/dates.dart';
import 'remembered.dart';

/// Една фаза от деня [start] до [end], включително. Без [end] краят още не е
/// известен или го няма.
final class PhaseSpan {
  PhaseSpan({
    required this.phaseIndex,
    required this.phase,
    required this.start,
  });

  final int phaseIndex;
  final Phase phase;
  final int start;
  int? end;

  CountEnd? get countEnd => switch (phase) {
    IntakePhase(end: final CountEnd end) => end,
    _ => null,
  };
}

/// Намерените дотук фази; [isWhole], когато след последната няма друга.
final class _Spans {
  _Spans(PhaseSpan first) : found = [first];

  final List<PhaseSpan> found;
  var isWhole = false;
}

/// Дните на графика: коя фаза върви в даден ден (BR4.1 до BR4.6).
final class Course {
  Course(this.timetable, this._counts, this._countedIn);

  final Timetable timetable;
  final RunningCounts _counts;
  final CountedIntakes Function(PhaseSpan span) _countedIn;

  late final int start = dayNumber(timetable.startDate);

  /// Дължината на цикъла, когато всяка фаза е в дни; тогава се дели, а не се
  /// обхожда.
  late final int? _cycle = _cycleDays();

  final _spans = Remembered<_Spans>();
  final _counted = <(int, int), CountedIntakes>{};

  int? _cycleDays() {
    if (!timetable.repeats) return null;
    var sum = 0;
    for (final phase in timetable.phases) {
      switch (phase) {
        case IntakePhase(end: DaysEnd(:final days, lastDate: null)):
        case RestPhase(end: DaysEnd(:final days, lastDate: null)):
          sum += days;
        default:
          return null;
      }
    }
    return sum;
  }

  /// Фазата в този ден; null преди началото и след края на курса.
  PhaseSpan? spanAt(int day) {
    if (timetable.phases.isEmpty || day < start) return null;
    if (_cycle case final cycle?) return _inCycle(day, cycle);
    return _extended(day, (spans) {
      for (final span in spans.found.reversed) {
        if (day >= span.start) {
          final end = span.end;
          if (end == null || day <= end) return span;
        }
      }
      return null;
    });
  }

  PhaseSpan _inCycle(int day, int cycle) {
    var from = day - (day - start) % cycle;
    for (var index = 0; ; index++) {
      final phase = timetable.phases[index];
      final end = switch (phase) {
        IntakePhase(end: final DayEnd end) || RestPhase(:final end) => end,
        IntakePhase() => throw StateError('Цикълът е само от дни.'),
      };
      final last = _lastDay(end, from);
      if (day <= last) {
        return PhaseSpan(phaseIndex: index, phase: phase, start: from)
          ..end = last;
      }
      from = last + 1;
    }
  }

  /// Последният ден на курса, доколкото е известен към [day].
  int? endBy(int day) {
    if (timetable.phases.isEmpty) return start - 1;
    if (_cycle != null) return null;
    return _extended(day, (spans) {
      if (!spans.isWhole) return null;
      // Краят може да е намерен и при питане за по-късен ден.
      final [...before, last] = spans.found;
      final end = last.end!;
      final isKnown =
          (before.isEmpty || before.last.end! < day) &&
          (last.countEnd == null || end <= day);
      return isKnown ? end : null;
    });
  }

  R _extended<R>(int day, R Function(_Spans spans) read) =>
      _spans.use(_counts, () => _Spans(_spanAfter(null, start)), (spans) {
        _extendTo(spans, day);
        return read(spans);
      });

  PhaseSpan _spanAfter(PhaseSpan? before, int day) {
    final index = before == null
        ? 0
        : (before.phaseIndex + 1) % timetable.phases.length;
    return PhaseSpan(
      phaseIndex: index,
      phase: timetable.phases[index],
      start: day,
    );
  }

  /// Намира краищата на фазите, които свършват до [day].
  void _extendTo(_Spans spans, int day) {
    while (!spans.isWhole) {
      final last = spans.found.last;
      final end = last.end ??= _endOf(last, day);
      if (end == null || end >= day && !_isLast(last)) return;
      final next = end < last.start ? last.start : end + 1;
      if (_isLast(last) || !_advances(spans.found, next)) {
        spans.isWhole = true;
      } else {
        spans.found.add(_spanAfter(last, next));
      }
    }
  }

  bool _isLast(PhaseSpan span) =>
      !timetable.repeats && span.phaseIndex == timetable.phases.length - 1;

  /// Повторение, което не е минало нито ден напред, няма да мине и после.
  bool _advances(List<PhaseSpan> spans, int next) {
    if (spans.last.phaseIndex < timetable.phases.length - 1) return true;
    final first = spans[spans.length - timetable.phases.length];
    return next > first.start;
  }

  int? _endOf(PhaseSpan span, int day) => switch (span.phase) {
    IntakePhase(end: NoEnd() || PackageEmptyEnd()) => null,
    IntakePhase(end: CountEnd()) => countedIn(span).endBy(day),
    IntakePhase(end: final DayEnd end) ||
    RestPhase(:final end) => _lastDay(end, span.start),
  };

  /// Едно броене за фаза и начало, колкото и пъти да е намерена тя.
  CountedIntakes countedIn(PhaseSpan span) =>
      _counted[(span.phaseIndex, span.start)] ??= _countedIn(span);
}

int _lastDay(DayEnd end, int start) => switch (end) {
  DaysEnd(:final lastDate?) || DateEnd(:final lastDate) => dayNumber(lastDate),
  DaysEnd(:final days) => start + days - 1,
};

/// Един преброен прием.
typedef CountedIntake = ({DueKey key, Moment moment, int day});

/// Преброеното дотук: дните преди [next] вече са обходени.
final class _Counted {
  _Counted(this.next);

  final items = <CountedIntake>[];
  final keys = <DueKey>{};
  int next;

  // Приемите само се добавят: при същия брой отговорът е същият.
  var _latestOf = -1;
  var _latestDay = 0;

  /// Най-късният ден на преброен прием. Последният по час може да е от предния
  /// ден: „преди лягане“ след полунощ (BR2.3).
  int? latest(int count) {
    if (items.length < count) return null;
    if (items.length != _latestOf) {
      _latestOf = items.length;
      _latestDay = items.take(count).map((one) => one.day).reduce(max);
    }
    return _latestDay;
  }

  void add(CountedIntake one) {
    if (!keys.add(one.key)) return;
    var index = items.length;
    while (index > 0 && items[index - 1].moment.ms > one.moment.ms) {
      index--;
    }
    items.insert(index, one);
  }
}

/// Приемите, които влизат в край по брой, по реда на часовете им (BR4.3).
///
/// Обхожда дните от началото на броенето само докъдето е питано. Всеки ключ се
/// брои веднъж. Докато се брои, фазата няма край: иначе броенето пита само себе
/// си.
final class CountedIntakes {
  CountedIntakes({
    required this.count,
    required this._firstBucket,
    required this.isFrom,
    required this._counts,
    required this._countedOn,
  });

  final int count;
  final int _firstBucket;

  /// Дали прием с този час и ден влиза в броенето.
  final bool Function(Moment? moment, int day) isFrom;
  final RunningCounts _counts;
  final List<CountedIntake> Function(int bucket) _countedOn;
  final _found = Remembered<_Counted>();

  R _countedTo<R>(int bucket, R Function(_Counted counted) read) =>
      _found.use(_counts, () => _Counted(_firstBucket), (counted) {
        _counts.run(this, () {
          while (counted.next <= bucket && !_isDone(counted)) {
            _countedOn(counted.next).forEach(counted.add);
            counted.next++;
          }
        });
        return read(counted);
      });

  /// Последният е намерен и по-ранен вече не може да дойде.
  bool _isDone(_Counted counted) => switch (counted.latest(count)) {
    null => false,
    final last => last + 3 < counted.next,
  };

  /// Последният ден с преброен прием, когато е до [day].
  int? endBy(int day) {
    if (_counts.isRunning(this)) return null;
    return _countedTo(day + 2, (counted) {
      final last = counted.latest(count);
      return last != null && last <= day ? last : null;
    });
  }

  /// Дали приемът е сред преброените или е отпреди броенето.
  bool includes(DueKey key, Moment moment, int day) {
    if (_counts.isRunning(this) || !isFrom(moment, day)) return true;
    return _countedTo(
      day + 2,
      (counted) => counted.items.length <= count
          ? counted.keys.contains(key)
          : counted.items.take(count).any((one) => one.key == key),
    );
  }

  /// Колко са преброени до [day], без самия [key].
  int countWithout(DueKey? key, int day) => _countedTo(
    day + 2,
    (counted) => counted.items
        .where((one) => one.day <= day + 2 && one.key != key)
        .length,
  );
}
