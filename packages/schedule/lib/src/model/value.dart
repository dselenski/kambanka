/// Основата на типовете с данни: равенство по стойност и текст без данни.
///
/// Остава вътре в пакета. Списъците и множествата в типовете са непроменяеми
/// копия. Тип с число от графика или с колекция няма `const` конструктор:
/// проверките от „Какво е дефект“ стават при създаването му.
abstract base class Value {
  const Value();

  /// Всички полета на типа. По тях се сравнява.
  List<Object?> get props;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Value &&
          other.runtimeType == runtimeType &&
          _areSame(props, other.props);

  @override
  int get hashCode => Object.hash(runtimeType, _hash(props));

  /// Само името на типа: доза, човек или час не бива да излязат в чужд
  /// дневник (NFR8.6).
  @override
  String toString() => '$runtimeType';
}

bool _areSame(Object? first, Object? second) => switch ((first, second)) {
  (final List<Object?> a, final List<Object?> b) =>
    a.length == b.length &&
        a.indexed.every((item) => _areSame(item.$2, b[item.$1])),
  (final Set<Object?> a, final Set<Object?> b) =>
    a.length == b.length && a.containsAll(b),
  _ => first == second,
};

int _hash(Object? value) => switch (value) {
  final List<Object?> items => Object.hashAll(items.map(_hash)),
  final Set<Object?> items => Object.hashAllUnordered(items),
  _ => value.hashCode,
};
