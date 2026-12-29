import 'dart:convert';

/// Еднаквите думи: ключ от `lib/l10n/app_bg.arb` и от `strings.xml`.
const _words = {
  'appName': 'app_name',
  'retry': 'retry',
  'notSaved': 'not_saved',
  'ringsAgain': 'next_ring',
  'ringsNoMore': 'no_next_ring',
  'stateTaken': 'taken_title',
};

/// Цвят на Android и името му в `AppColors`, в светлия и в тъмния вид.
const _colors = {
  'ring_accent': ('primary', 'primary'),
  'ring_text': ('onPrimary', 'ink'),
  'ring_background': ('primary', 'soft'),
  'ring_button': ('onPrimary', 'primary'),
  'ring_button_text': ('primary', 'onPrimary'),
};

/// Цветове само на общия екран (8): в приложението такъв екран няма.
const _onlyOnAndroid = {
  'general_background',
  'general_button',
  'general_button_text',
};

/// Думите и цветовете на напомнянето и на приложението са еднакви (BR6.7).
List<String> checkSharedWords({
  required String arb,
  required String strings,
  required String theme,
  required String lightColors,
  required String darkColors,
}) {
  final dart = {
    for (final MapEntry(:key, :value)
        in (jsonDecode(arb) as Map<String, dynamic>).entries)
      if (!key.startsWith('@')) key: _plain(value as String),
  };
  final kotlin = {
    for (final MapEntry(:key, :value) in _resources(strings, 'string').entries)
      key: _plain(value),
  };
  return [
    ..._compareWords(dart, kotlin),
    ..._almostSame(dart, kotlin),
    ..._compareColors('светлия', _palette(theme, '_light'), lightColors, 0),
    ..._compareColors('тъмния', _palette(theme, '_dark'), darkColors, 1),
  ];
}

List<String> _compareWords(Map<String, String> dart, Map<String, String> kt) =>
    [
      for (final MapEntry(key: ours, value: theirs) in _words.entries)
        if (dart[ours] == null || kt[theirs] == null)
          'Липсва дума за сравнение: $ours и $theirs.'
        else if (dart[ours] != kt[theirs])
          'Различни думи: $ours „${dart[ours]}“, $theirs „${kt[theirs]}“.',
    ];

/// Същите думи с друга буква или точка са пропуск и без ред в [_words].
Iterable<String> _almostSame(
  Map<String, String> dart,
  Map<String, String> kotlin,
) sync* {
  String letters(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^\p{L}{}]', unicode: true), '');
  for (final MapEntry(key: ours, value: text) in dart.entries) {
    for (final MapEntry(key: theirs, value: other) in kotlin.entries) {
      if (_words[ours] == theirs) continue;
      if (text != other && letters(text) == letters(other)) {
        yield 'Почти еднакви думи: $ours „$text“, $theirs „$other“.';
      }
    }
  }
}

Iterable<String> _compareColors(
  String view,
  Map<String, String> palette,
  String xml,
  int index,
) sync* {
  final colors = _resources(xml, 'color');
  for (final MapEntry(key: name, value: pair) in _colors.entries) {
    final ours = index == 0 ? pair.$1 : pair.$2;
    final expected = palette[ours];
    final actual = colors[name]?.replaceFirst('#', '').toUpperCase();
    if (expected == null || actual == null) {
      yield 'Липсва цвят за сравнение в $view вид: $ours и $name.';
    } else if (expected != actual) {
      yield 'Различни цветове в $view вид: $ours $expected, $name $actual.';
    }
  }
  for (final name in colors.keys) {
    if (!_colors.containsKey(name) && !_onlyOnAndroid.contains(name)) {
      yield 'Цветът $name не се сравнява; добави го в shared_words.dart.';
    }
  }
}

/// `{time}` и `%1$s` са едно и също място за стойност.
String _plain(String text) => text
    .replaceAll(RegExp(r'\{\w+\}'), '{}')
    .replaceAll(RegExp(r'%\d+\$[sd]'), '{}');

Map<String, String> _resources(String xml, String tag) => {
  for (final match in RegExp(
    '<$tag name="([^"]+)"[^>]*>(.*?)</$tag>',
    dotAll: true,
  ).allMatches(xml))
    match[1]!: match[2]!
        .replaceAll(r"\'", "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&'),
};

Map<String, String> _palette(String theme, String name) {
  final body = RegExp(
    '$name = AppColors\\._\\((.*?)\\);',
    dotAll: true,
  ).firstMatch(theme)?[1];
  return {
    for (final match in RegExp(
      r'(\w+): Color\(0xFF([0-9A-Fa-f]{6})\)',
    ).allMatches(body ?? ''))
      match[1]!: match[2]!.toUpperCase(),
  };
}
