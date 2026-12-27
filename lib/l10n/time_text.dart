import 'package:schedule/schedule.dart';

import 'app_localizations.dart';

/// Час за екран: „9:00“, винаги 24-часов, каквото и да е избрано в телефона.
String timeText(LocalTime time) =>
    '${time.hour}:${'${time.minute}'.padLeft(2, '0')}';

/// Дата без година: „24 декември“.
String dayText(LocalDate date, AppLocalizations texts) =>
    texts.dayAndMonth(date.day, 'm${date.month}');
