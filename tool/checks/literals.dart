/// Текст в кавички от кода на Dart или Kotlin.
class Literal {
  Literal(this.line, this.text, this.calls);

  final int line;

  /// Без вмъкнатите стойности: от „проба $number“ остава „проба “.
  final String text;

  /// Извикванията, в чиито скоби стои, от външното към вътрешното.
  final List<String> calls;
}

/// Намира текстовете в кавички, без тези в коментарите.
List<Literal> findLiterals(String source) => _Scanner(source).scan();

class _Scanner {
  _Scanner(this._source);

  final String _source;
  final _found = <Literal>[];
  final _calls = <String>[];
  var _at = 0;
  var _line = 1;

  static final _word = RegExp(r'\w');
  static final _name = RegExp(r'([\w.]+)\s*$');

  List<Literal> scan() {
    _code(until: null);
    return _found;
  }

  bool _sees(String text) => _source.startsWith(text, _at);

  void _step([int count = 1]) {
    for (var i = 0; i < count && _at < _source.length; i++) {
      if (_source[_at++] == '\n') _line++;
    }
  }

  void _skipTo(String end) {
    while (_at < _source.length && !_sees(end)) {
      _step();
    }
    _step(end.length);
  }

  /// Чете код до края или до скобата, която затваря вмъкната стойност.
  void _code({required String? until}) {
    var depth = 0;
    while (_at < _source.length) {
      final char = _source[_at];
      if (_sees('//')) {
        _skipTo('\n');
      } else if (_sees('/*')) {
        _skipTo('*/');
      } else if (char == '"' || char == "'") {
        _literal(isRaw: _isRaw());
      } else {
        if (char == until && depth == 0) return;
        if (char == '{') depth++;
        if (char == '}') depth--;
        if (char == '(') _calls.add(_callBefore());
        if (char == ')' && _calls.isNotEmpty) _calls.removeLast();
        _step();
      }
    }
  }

  String _callBefore() {
    final from = _at > 80 ? _at - 80 : 0;
    return _name.firstMatch(_source.substring(from, _at))?[1] ?? '';
  }

  bool _isRaw() =>
      _at > 0 &&
      _source[_at - 1] == 'r' &&
      (_at < 2 || !_word.hasMatch(_source[_at - 2]));

  void _literal({required bool isRaw}) {
    final line = _line;
    final quote = _source[_at];
    final end = _sees(quote * 3) ? quote * 3 : quote;
    final text = StringBuffer();
    _step(end.length);
    while (_at < _source.length && !_sees(end)) {
      final char = _source[_at];
      if (!isRaw && char == r'\') {
        _step(2);
      } else if (!isRaw && _sees(r'${')) {
        _step(2);
        _code(until: '}');
        _step();
      } else if (!isRaw && char == r'$') {
        _step();
        while (_at < _source.length && _word.hasMatch(_source[_at])) {
          _step();
        }
      } else {
        text.write(char);
        _step();
      }
    }
    _step(end.length);
    _found.add(Literal(line, '$text', List.of(_calls)));
  }
}
