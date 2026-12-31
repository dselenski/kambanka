@Tags(['u2'])
@Timeout(Duration(minutes: 20))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:schedule/schedule.dart';

import 'support/life.dart';
import 'support/lives.dart';
import 'support/random_drafts.dart';

/// Едно начало за повторение:
/// `flutter test test/schedule/random_test.dart --dart-define=seed=17`.
const _seed = int.fromEnvironment('seed', defaultValue: -1);

/// Колко поредни начала да се повторят, от това нататък.
const _count = int.fromEnvironment('count', defaultValue: 1);
const _sequences = 1000;

/// Начала, при които дълго пускане е намерило грешка в пакета или в самите
/// проверки. Пускат се винаги, след хилядата.
const _found = [901412, 1000112, 1000231, 1001191, 3000593, 3001223, 10000446];

/// Каквото хилядата редици трябва да са проверили поне веднъж.
final _expected = [
  for (final one in Kind.values) 'вид: ${one.label}',
  for (final one in Edit.values) 'смяна: ${one.label}',
  for (final one in Oddity.values) one.label,
  for (final one in [
    'дни',
    'приеми',
    'дни прием',
    'дни почивка',
    'през дни',
    'през седмици',
    'през месеци',
    'дози в редуване',
    'изчакване',
    'отместване',
    'интервал',
    'доза',
    'фази',
    'часове на ден',
    'последна дата',
    'брой на ден',
    'минути между приемите',
  ])
    'граница: $one, най-много',
  'граница: интервал, най-малко',
  'граница: доза, най-малко',
  for (final one in [
    'край по брой',
    'редуване на доза',
    'няколко версии',
    'пауза',
    'смяна на часа',
    'поредица',
    'поредица с край по брой на второто лекарство',
    'цикъл 21/7',
    'цикъл с край по брой',
    'през няколко часа',
    'последен ден при край по брой',
  ])
    'сравнено: $one',
  'празен курс: записано с прием',
  'празен курс: отказ',
  'сгрешено въвеждане',
  'изтрито лекарство',
  'скриване',
  'нови часове за частите от деня',
  'взет преди часа си',
  'поредица: нови дози',
  'поредица: ново лекарство',
  'поредица: излизане',
  '„Пауза“',
  '„Продължи“',
  '„Продължи“ без първи час',
  'смяна само на доза',
  'пауза',
  'план с пауза',
  '30 дни като сбор',
  'следващ прием',
  'цялата история, два пъти',
  'преглед като приемите',
  'преглед при чакащ прием',
  'друг ред на плановете',
  'непозната зона',
  'план до друг в непозната зона',
  'от „според последния прием“ към „през няколко часа“',
  'чакащ прием след нощ при скрит човек',
];

/// Първите провали и как да се повтори всеки.
String _summary(List<String> failures) => [
  '${failures.length} провала. Едно начало се повтаря с '
      '--dart-define=seed=<начало>.',
  ...failures.take(5),
].join('\n\n');

void main() {
  late final Report report;

  setUpAll(() async {
    report = await watchLives(
      _seed < 0 ? 0 : _seed,
      _seed < 0 ? _sequences : _count,
      create: createSchedule,
    );
    if (_seed >= 0) return;
    for (final seed in _found) {
      report.add(await watchLives(seed, 1, create: createSchedule));
    }
  });

  for (final check in Check.values) {
    test('в случайните редици ${check.label}', () {
      final failures = [
        ...?report.failures[check],
        // Без тях редицата не е стигнала до тази проверка.
        if (check != Check.noError) ...?report.failures[Check.noError],
      ];
      expect(failures.length, 0, reason: _summary(failures));
    });
  }

  // При повторение на едно начало броят не казва нищо.
  if (_seed < 0) {
    test('случайните редици проверяват всеки вид', () {
      String table(Map<String, int> counts) => [
        for (final key in counts.keys.toList()..sort())
          '${'${counts[key]}'.padLeft(7)}  $key',
      ].join('\n');
      stdout.writeln(
        'Проверено:\n${table(report.counts)}\n'
        'Пропуснато:\n${table(report.skipped)}',
      );
      final lost = report.failures[Check.noError] ?? const [];
      expect(lost.length, 0, reason: _summary(lost));
      expect([
        for (final one in _expected)
          if (!report.counts.containsKey(one)) one,
      ], isEmpty);
    });
  }
}
