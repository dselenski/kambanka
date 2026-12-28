import 'files.dart';

final _keyFile = RegExp(
  r'(\.(jks|keystore|p12|pfx|pem|key)|(^|/)(key\.properties|\.env|\.netrc))$',
  caseSensitive: false,
);

/// Познатите видове тайни. Един ред на вид, за да се вижда какво се търси.
final _kinds = {
  'частен ключ': RegExp(
    r'-----BEGIN [A-Z ]*PRIVATE KEY-----\s+[A-Za-z0-9+/=:\- ]{16}',
  ),
  'ключ за AWS': RegExp(r'\b(AKIA|ASIA)[0-9A-Z]{16}\b'),
  'ключ за GitHub': RegExp(
    r'\b(gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{50})',
  ),
  'ключ за Google': RegExp(r'\bAIza[0-9A-Za-z_\-]{35}'),
  'ключ за Slack': RegExp(r'\bxox[abprs]-[0-9A-Za-z\-]{10}'),
  'ключ за услуга за AI': RegExp(r'\bsk-[A-Za-z0-9_\-]{32}'),
  'подписан токен': RegExp(
    r'\beyJ[A-Za-z0-9_\-]{10,}\.eyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10}',
  ),
  'парола в адрес': RegExp(r'\b[a-z]+://[^\s/:@$<{]+:[^\s/@$<{]+@'),
  'записана парола': RegExp(
    r'''(password|passwd|secret|token|api_?key)["']?\s*[:=]\s*["'][^"'\s$<{]{12,}["']''',
    caseSensitive: false,
  ),
};

/// Ключ за един час в build/, с който се подписва само чуждото приложение.
const _known = {("tool/emulator/builds.dart", 'only-for-this-run')};

/// Пътища от нечий компютър в нашите файлове.
final _personal = RegExp(
  r'([A-Za-z]:(\\{1,2}|/)Users(\\{1,2}|/)|/[a-z]/Users/|/Users/|/home/)'
  r'(?!runner\b)[A-Za-z0-9_.\-]+',
);

/// Тайни, ключове и лични пътища не влизат в публичното репо (NFR7.8).
List<String> checkSecrets(Iterable<String> paths, Iterable<RepoFile> files) => [
  for (final path in paths)
    if (_keyFile.hasMatch(path)) '$path: файл с ключ или парола.',
  for (final file in files) ...[
    for (final MapEntry(key: kind, value: pattern) in _kinds.entries)
      for (final match in pattern.allMatches(file.text))
        if (!_known.any(
          (known) => known.$1 == file.path && match[0]!.contains(known.$2),
        ))
          // Самата тайна не се показва: дневникът на GitHub е публичен.
          '${file.path}:${lineAt(file.text, match.start)}: $kind.',
    if (!file.path.startsWith(RegExp(r'aidlc/|\.claude/')))
      for (final match in _personal.allMatches(file.text))
        '${file.path}:${lineAt(file.text, match.start)}: път от личен компютър.',
  ],
];
