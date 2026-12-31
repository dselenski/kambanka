import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'model_lives.dart';

/// Едно начало за повторение: `--dart-define=seed=17`.
const _seed = int.fromEnvironment('seed', defaultValue: -1);

/// Колко поредни начала: с `seed` от него нататък, без него от 0. Така се
/// прави и дългото пускане: `--dart-define=count=5000`.
const _count = int.fromEnvironment('count', defaultValue: -1);

/// Показва и по един пример за всеки пропуск: `--dart-define=examples=true`.
const _showsExamples = bool.fromEnvironment('examples');

/// Място, на което правилата мълчат: какво е, кое правило и колко пъти на
/// хиляда редици може отговорът на пакета да е друг.
typedef SilentCase = ({String label, String silence, int mostPerThousand});

/// Пуска [life] и сравнява пакета с модела.
///
/// Краткото пускане е [short] редици. [expected] са видовете, които то трябва
/// да е проверило поне веднъж. [found] са начала, при които дълго пускане е
/// намерило разлика: без избрано начало се пускат и те.
void checkWithModel(
  ModelLife life, {
  required String name,
  required int short,
  required List<SilentCase> silent,
  required List<String> expected,
  List<int> found = const [],
}) => group(name, () {
  const isRepeated = _seed >= 0;
  const first = isRepeated ? _seed : 0;
  final lives = _count > 0
      ? _count
      : isRepeated
      ? 1
      : short;
  late final ModelReport report;

  setUpAll(() async {
    report = await watchModel(life, first, lives, create: createSchedule);
    if (!isRepeated) {
      for (final seed in found) {
        report.add(await watchModel(life, seed, 1, create: createSchedule));
      }
    }
    stdout.writeln(
      '$name, $lives редици от начало $first. Проверено:\n'
      '${ModelReport.table(report.counts)}\n'
      'Правилата мълчат и отговорът е друг:\n'
      '${ModelReport.table(report.gaps)}',
    );
    if (_showsExamples) {
      report.examples.forEach(
        (what, life) => stdout.writeln('\n[$what]\n$life'),
      );
    }
  });

  test('пакетът отговаря като модела', () {
    expect(
      report.differences.length,
      0,
      reason: [
        '${report.differences.length} разлики. Едно начало се повтаря с '
            '--dart-define=seed=<начало>.',
        ...(report.differences..sort((a, b) => a.length.compareTo(b.length)))
            .take(5),
      ].join('\n\n'),
    );
  });

  test('пропуснатото е само там, където правилата мълчат, и не '
      'расте', () {
    final known = {for (final one in silent) one.label: one};
    expect(report.gaps.keys.toSet().difference(known.keys.toSet()), isEmpty);
    for (final MapEntry(key: label, value: count) in report.gaps.entries) {
      final (:silence, :mostPerThousand, label: _) = known[label]!;
      // Две повече, за да не решава случайността при малко редици.
      final most = (mostPerThousand * lives / 1000).ceil() + 2;
      expect(count, lessThanOrEqualTo(most), reason: '$label ($silence)');
    }
  }, skip: isRepeated ? 'за едно начало броят не казва нищо' : null);

  test('проверен е всеки вид', () {
    expect([
      for (final one in expected)
        if (!report.counts.containsKey(one)) one,
    ], isEmpty);
  }, skip: lives < short ? 'за малко начала броят не казва нищо' : null);
});
