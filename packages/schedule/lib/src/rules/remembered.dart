import 'dart:collection';

/// Кои броения на край по брой текат в момента и кои са били питани.
///
/// Броене, питано, докато тече, отговаря „още няма край“. Такъв отговор важи
/// само вътре в него, затова [Remembered] помни и при кои броения е сметнат.
final class RunningCounts {
  final _running = HashSet<Object>.identity();
  var _asked = HashSet<Object>.identity();

  /// Дали [count] тече. Самото питане се помни.
  bool isRunning(Object count) {
    _asked.add(count);
    return _running.contains(count);
  }

  void run(Object count, void Function() walk) {
    _running.add(count);
    try {
      walk();
    } finally {
      _running.remove(count);
    }
  }
}

final class _Known<T> {
  _Known(this.value);

  final T value;

  /// Всички броения, от които зависи, и онези от тях, които са текли.
  final asked = HashSet<Object>.identity();
  final running = HashSet<Object>.identity();

  /// Докато се допълва, вътрешно питане не бива да го вижда наполовина.
  var isInUse = false;
}

/// Запомнен отговор, който не може да промени друг отговор (BR1.3): дава се
/// само когато и новото смятане би минало през същите текущи броения.
final class Remembered<T> {
  final _known = <_Known<T>>[];

  T of(RunningCounts counts, T Function() compute) {
    if (_fitting(counts) case final known?) {
      counts._asked.addAll(known.asked);
      return known.value;
    }
    return use(counts, compute, (value) => value);
  }

  /// Продължава запомненото от [create] чрез [proceed], който може да го
  /// допълва.
  R use<R>(
    RunningCounts counts,
    T Function() create,
    R Function(T value) proceed,
  ) {
    final outer = counts._asked;
    final own = counts._asked = HashSet<Object>.identity();
    _Known<T>? known;
    try {
      known = _fitting(counts);
      if (known == null) {
        known = _Known(create());
        _known.add(known);
      }
      known.isInUse = true;
      return proceed(known.value);
    } finally {
      if (known != null) {
        known
          ..isInUse = false
          ..asked.addAll(own);
        for (final one in own) {
          if (counts._running.contains(one)) known.running.add(one);
        }
        outer.addAll(known.asked);
      } else {
        outer.addAll(own);
      }
      counts._asked = outer;
    }
  }

  _Known<T>? _fitting(RunningCounts counts) {
    for (final one in _known) {
      if (!one.isInUse &&
          one.asked.every(
            (count) =>
                counts._running.contains(count) == one.running.contains(count),
          )) {
        return one;
      }
    }
    return null;
  }
}
