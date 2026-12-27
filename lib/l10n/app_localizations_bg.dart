// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Bulgarian (`bg`).
class AppLocalizationsBg extends AppLocalizations {
  AppLocalizationsBg([String locale = 'bg']) : super(locale);

  @override
  String missedTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count приема',
      one: '1 прием',
    );
    return 'Няма отговор за $_temp0';
  }

  @override
  String missedOneToday(String time) {
    return 'Приемът беше в $time.';
  }

  @override
  String missedManyToday(String times) {
    return 'Приемите бяха в $times.';
  }

  @override
  String missedLastToday(String time) {
    return 'Последният беше в $time.';
  }

  @override
  String missedLastYesterday(String time) {
    return 'Последният беше вчера в $time.';
  }

  @override
  String missedLastOnDay(String day, String time) {
    return 'Последният беше на $day в $time.';
  }

  @override
  String listAnd(String first, String last) {
    return '$first и $last';
  }

  @override
  String dayAndMonth(int day, String month) {
    String _temp0 = intl.Intl.selectLogic(month, {
      'm1': 'януари',
      'm2': 'февруари',
      'm3': 'март',
      'm4': 'април',
      'm5': 'май',
      'm6': 'юни',
      'm7': 'юли',
      'm8': 'август',
      'm9': 'септември',
      'm10': 'октомври',
      'm11': 'ноември',
      'other': 'декември',
    });
    return '$day $_temp0';
  }
}
