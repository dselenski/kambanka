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

  @override
  String weekdayAndDay(String weekday, String day) {
    String _temp0 = intl.Intl.selectLogic(weekday, {
      'w1': 'понеделник',
      'w2': 'вторник',
      'w3': 'сряда',
      'w4': 'четвъртък',
      'w5': 'петък',
      'w6': 'събота',
      'other': 'неделя',
    });
    return '$_temp0, $day';
  }

  @override
  String get appName => 'Камбанка';

  @override
  String get back => 'Назад';

  @override
  String get retry => 'Опитай пак';

  @override
  String get notSaved => 'Не се записа.';

  @override
  String get notSavedNoSpace => 'Не се записа. Освободи място в телефона.';

  @override
  String get startTitle => 'Камбанка звъни, когато е време за лекарство';

  @override
  String get startText => 'Данните остават на този телефон. Без регистрация.';

  @override
  String get startButton => 'Започни';

  @override
  String get permissionsTitle => 'За да звъни винаги';

  @override
  String permissionsReady(int ready, int all) {
    String _temp0 = intl.Intl.pluralLogic(
      ready,
      locale: localeName,
      other: 'са готови',
      one: 'е готово',
    );
    return '$ready от $all $_temp0';
  }

  @override
  String get permissionNotifications => 'Известия';

  @override
  String get permissionNotificationsOk => 'разрешени';

  @override
  String get permissionNotificationsMissing => 'не са разрешени';

  @override
  String get permissionExactAlarm => 'Точен час';

  @override
  String get permissionExactAlarmOk => 'разрешен';

  @override
  String get permissionExactAlarmMissing => 'не е разрешен';

  @override
  String get permissionFullScreen => 'Напомняне на цял екран';

  @override
  String get permissionFullScreenMissing =>
      'не е разрешено; ще звъни, но като известие';

  @override
  String get permissionAutoStart => 'Работа на заден план';

  @override
  String get permissionAutoStartOk =>
      'готово; ако след рестарт не проработи, ще пише тук';

  @override
  String get permissionAutoStartMissing =>
      'провери дали е включена; Камбанка не може да види';

  @override
  String get permissionAutoStartMissed =>
      'След последния рестарт телефонът не пусна Камбанка.';

  @override
  String get permissionNotificationsWhy =>
      'Без тях Камбанка звъни, но не показва бутоните „Взех“ и „Спри звука“. Ще отговаряш от приложението.';

  @override
  String get permissionNotificationsHow => 'Включи известията за Камбанка.';

  @override
  String get permissionExactAlarmWhy =>
      'Без него напомнянето може да закъснее.';

  @override
  String get permissionExactAlarmHow => 'Включи ключа за Камбанка.';

  @override
  String get permissionFullScreenWhy =>
      'С него напомнянето се вижда веднага, дори телефонът да е заключен.';

  @override
  String get permissionFullScreenHow => 'Включи ключа за Камбанка.';

  @override
  String get permissionAutoStartWhy =>
      'Без нея след рестарт телефонът може да не пусне Камбанка. Тогава няма да звъни, докато не я отвориш.';

  @override
  String get permissionAutoStartHonorHow =>
      'Намери Камбанка в списъка.\nАко ключът до нея е включен, изключи го. Ако е изключен, докосни името.\nПоявяват се три ключа. Трябва и трите да са включени. Натисни „OK“.';

  @override
  String get permissionAutoStartOtherHow =>
      'Отвори настройката за батерията или за автоматично пускане.\nРазреши на Камбанка да се пуска сама и да работи на заден план.';

  @override
  String get permissionsWillOpen => 'Натисни „Отвори настройките“ долу. После:';

  @override
  String get permissionsDone => 'Готово, разрешено е.';

  @override
  String get permissionsNotYet =>
      'Още не е разрешено. Можеш да опиташ пак или да продължиш така.';

  @override
  String get permissionAutoStartAsk =>
      'Включена ли е работата на заден план? Камбанка не може да види, затова отговори ти.';

  @override
  String get permissionAutoStartYes => 'Да, включена е';

  @override
  String get permissionsAllDone => 'Всичко е готово.';

  @override
  String get permissionsOpen => 'Отвори настройките';

  @override
  String get permissionsOpenAgain => 'Отвори настройките пак';

  @override
  String get permissionsContinue => 'Продължи';

  @override
  String get permissionsLater => 'По-късно';

  @override
  String get newMedicine => 'Ново лекарство';

  @override
  String get changeMedicine => 'Промени';

  @override
  String get nameLabel => 'Име';

  @override
  String get nameMissing => 'Напиши името на лекарството.';

  @override
  String get timeLabel => 'Час';

  @override
  String get timeEmpty => '–';

  @override
  String get timeEmptySpoken => 'не е избран';

  @override
  String get timeMissing => 'Избери час.';

  @override
  String get timeHours => 'Часове';

  @override
  String get timeMinutes => 'Минути';

  @override
  String get timeDone => 'Готово';

  @override
  String get ringsEveryDay => 'Ще звъни всеки ден.';

  @override
  String get save => 'Запази';

  @override
  String get leaveTitle => 'Да изляза ли без запис?';

  @override
  String get leaveText => 'Въведеното няма да се запази.';

  @override
  String get leaveStay => 'Остани';

  @override
  String get leaveGo => 'Излез';

  @override
  String get addMedicine => 'Добави лекарство';

  @override
  String get today => 'Днес';

  @override
  String yesterdayAndDay(String day) {
    return 'Вчера, $day';
  }

  @override
  String nextToday(String time) {
    return 'Ще звънне днес в $time.';
  }

  @override
  String nextTomorrow(String time) {
    return 'Ще звънне утре в $time.';
  }

  @override
  String nextOnDay(String day, String time) {
    return 'Ще звънне на $day в $time.';
  }

  @override
  String get mayBeLate => 'Може да закъснее, защото точният час не е разрешен.';

  @override
  String get stateNow => 'Сега';

  @override
  String get stateUpcoming => 'Предстои';

  @override
  String get stateTaken => 'Взето';

  @override
  String get stateNoAnswer => 'Няма отговор';

  @override
  String ringsAgain(String time) {
    return 'Ще звънне пак в $time.';
  }

  @override
  String ringsNoMore(String time) {
    return 'Няма да звънне пак, чака до $time.';
  }

  @override
  String ringsAt(String time) {
    return 'Ще звънне в $time.';
  }

  @override
  String takenAt(String time) {
    return 'взето в $time';
  }

  @override
  String get seeEntries => 'Виж записаното';

  @override
  String get noEntries => 'Още няма записи';

  @override
  String get recordsUnreadable =>
      'Записите не могат да се прочетат. Напомнянията звънят по стария график.';

  @override
  String get mapNotUpdated =>
      'Напомнянията не са обновени и звънят по стария график.';

  @override
  String get mapNotUpdatedNoSpace =>
      'Напомнянията не са обновени и звънят по стария график. Освободи място в телефона.';

  @override
  String intakeTitle(String name, String time) {
    return '$name, $time';
  }

  @override
  String entryTaken(String time) {
    return 'Взето в $time';
  }

  @override
  String entryNotTaken(String time) {
    return 'Не е взето, записано в $time';
  }

  @override
  String entryNoAnswer(String time) {
    return 'Няма отговор, записано в $time';
  }

  @override
  String get notTaken => 'Не е взето';

  @override
  String get notTakenWaits => 'Приемът пак ще чака отговор.';

  @override
  String get notTakenLate => 'Приемът ще се запише като „няма отговор“.';
}
