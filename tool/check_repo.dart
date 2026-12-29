import 'dart:io';

import 'checks/files.dart';
import 'checks/secrets.dart';
import 'checks/shared_words.dart';
import 'checks/texts.dart';
import 'checks/workflows.dart';

/// Бързите проверки на файловете в репото:
///
///     dart tool/check_repo.dart
///
/// термин, текст в кода, еднакви думи и цветове на Dart и Android, тайни и
/// закачени стъпки на GitHub. Гледа следените от Git файлове и новите.
void main() {
  final paths = repoPaths();
  final files = readTexts(paths);
  String text(String path) => File(path).readAsStringSync();
  const res = 'android/app/src/main/res';
  final problems = [
    ...checkTerm(files),
    ...checkTextInCode(files),
    ...checkSharedWords(
      arb: text('lib/l10n/app_bg.arb'),
      strings: text('$res/values/strings.xml'),
      theme: text('lib/app_ui/theme.dart'),
      lightColors: text('$res/values/colors.xml'),
      darkColors: text('$res/values-night/colors.xml'),
    ),
    ...checkSecrets(paths, files),
    ...checkWorkflows(files),
  ];
  exitCode = report(
    'Термин, текстове, думи, цветове, тайни и стъпки на GitHub: наред. '
    'Прегледани са ${files.length} файла.',
    problems,
  );
}
