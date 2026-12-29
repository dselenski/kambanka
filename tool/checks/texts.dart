import 'files.dart';
import 'literals.dart';

/// Забраненият термин; разделен е, за да не се намира сам.
final _term = RegExp('ал${'арм'}', caseSensitive: false);

/// Папки, в които терминът се споменава като правило или са на рамката.
const _notOurs = ['aidlc/', '.claude/', 'CLAUDE.md'];

/// Терминът е „напомняне“ (правило на проекта).
List<String> checkTerm(Iterable<RepoFile> files) => [
  for (final file in files)
    if (!_notOurs.any(file.path.startsWith))
      for (final match in _term.allMatches(file.text))
        '${file.path}:${lineAt(file.text, match.start)}: '
            'забранен термин; пише се „напомняне“.',
];

final _cyrillic = RegExp('[А-Яа-я]');
final _letter = RegExp(r'\p{L}', unicode: true);

/// Съобщение на грешка не стига до екрана (BR8.2), затова остава в кода.
final _error = RegExp(r'(Exception|Error|UnreadableDocument)$');

/// Извиквания, чийто текст се вижда или го казва екранният четец.
const _shown = {'Text', 'TextSpan', 'Semantics', 'Tooltip'};

/// Имената на пробните напомняния идват от договора К14 (BR9.2).
const _contract = {('lib/probe/test_rings.dart', 'проба ')};

final _layoutText = RegExp(
  r'android:(?:text|contentDescription|hint|title|label|tooltipText)="([^"]*)"',
);

bool _isCode(String path) =>
    (path.endsWith('.dart') &&
        (path.startsWith('lib/') || path.startsWith('packages/')) &&
        !path.startsWith('lib/l10n/')) ||
    (path.endsWith('.kt') &&
        RegExp('^android/app/src/(main|probe|store)/').hasMatch(path));

/// Текстовете на екраните са извън кода (BR6.7, NFR12.1).
List<String> checkTextInCode(Iterable<RepoFile> files) {
  final problems = <String>[];
  for (final (:path, :text) in files) {
    if (_isCode(path)) {
      for (final literal in findLiterals(text)) {
        if (_contract.contains((path, literal.text))) continue;
        if (literal.calls.any(_error.hasMatch)) continue;
        final isShown =
            _cyrillic.hasMatch(literal.text) ||
            (literal.calls.isNotEmpty &&
                _shown.contains(literal.calls.last) &&
                _letter.hasMatch(literal.text));
        if (isShown) {
          problems.add(
            '$path:${literal.line}: текст в кода „${literal.text}“.',
          );
        }
      }
    } else if (RegExp(
      r'^android/app/src/[^/]+/(res/layout.*|AndroidManifest)\.xml$',
    ).hasMatch(path)) {
      for (final match in _layoutText.allMatches(text)) {
        if (match[1]!.startsWith(RegExp('[@?]')) || match[1]!.isEmpty) continue;
        problems.add(
          '$path:${lineAt(text, match.start)}: текст в кода „${match[1]}“.',
        );
      }
    }
  }
  return problems;
}
