/// Номерът на пробната версия: `v2027.01.15.2` и `27011502` за Android.
class ProbeVersion {
  ProbeVersion(this.year, this.month, this.day, this.number) {
    if (number < 0 || number > 99) {
      throw ArgumentError('За един ден има до 99 версии.');
    }
  }

  /// Следващата за деня: с едно повече от най-голямата между [codes], номерата
  /// на телефона и на пазените файлове.
  ///
  /// Когато на телефона е версия от по-късен ден, Android не би приел нова с
  /// днешна дата; по-добре да се каже, отколкото да се трият данни.
  factory ProbeVersion.next(DateTime today, Iterable<int> codes) {
    final first = ProbeVersion(today.year, today.month, today.day, 0).code;
    final newest = codes.fold(0, (max, code) => code > max ? code : max);
    if (newest >= first + 100) {
      throw StateError(
        'Има версия $newest от по-късна дата. Провери датата на лаптопа.',
      );
    }
    final number = newest < first ? 1 : newest - first + 1;
    return ProbeVersion(today.year, today.month, today.day, number);
  }

  final int year;
  final int month;
  final int day;
  final int number;

  static String _two(int value) => '$value'.padLeft(2, '0');

  String get name => 'v$year.${_two(month)}.${_two(day)}.$number';

  int get code => ((year % 100 * 100 + month) * 100 + day) * 100 + number;
}

/// Кои от пазените файлове са в повече: остават последните [keep].
List<int> outdated(Iterable<int> codes, {int keep = 3}) {
  final sorted = codes.toList()..sort((a, b) => b.compareTo(a));
  return sorted.skip(keep).toList();
}
