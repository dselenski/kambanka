import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_bg.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('bg')];

  /// Заглавие на тихото известие 8а.
  ///
  /// In bg, this message translates to:
  /// **'Няма отговор за {count, plural, one{1 прием} other{{count} приема}}'**
  String missedTitle(int count);

  /// No description provided for @missedOneToday.
  ///
  /// In bg, this message translates to:
  /// **'Приемът беше в {time}.'**
  String missedOneToday(String time);

  /// No description provided for @missedManyToday.
  ///
  /// In bg, this message translates to:
  /// **'Приемите бяха в {times}.'**
  String missedManyToday(String times);

  /// No description provided for @missedLastToday.
  ///
  /// In bg, this message translates to:
  /// **'Последният беше в {time}.'**
  String missedLastToday(String time);

  /// No description provided for @missedLastYesterday.
  ///
  /// In bg, this message translates to:
  /// **'Последният беше вчера в {time}.'**
  String missedLastYesterday(String time);

  /// No description provided for @missedLastOnDay.
  ///
  /// In bg, this message translates to:
  /// **'Последният беше на {day} в {time}.'**
  String missedLastOnDay(String day, String time);

  /// Последните две от изброяване: „9:00, 10:00 и 11:00“.
  ///
  /// In bg, this message translates to:
  /// **'{first} и {last}'**
  String listAnd(String first, String last);

  /// Дата без година, например „24 декември“. Месецът е m1 до m12.
  ///
  /// In bg, this message translates to:
  /// **'{day} {month, select, m1{януари} m2{февруари} m3{март} m4{април} m5{май} m6{юни} m7{юли} m8{август} m9{септември} m10{октомври} m11{ноември} other{декември}}'**
  String dayAndMonth(int day, String month);

  /// Денят под заглавието на екран 1: „събота, 26 декември“. Дните са w1 до w7.
  ///
  /// In bg, this message translates to:
  /// **'{weekday, select, w1{понеделник} w2{вторник} w3{сряда} w4{четвъртък} w5{петък} w6{събота} other{неделя}}, {day}'**
  String weekdayAndDay(String weekday, String day);

  /// No description provided for @appName.
  ///
  /// In bg, this message translates to:
  /// **'Камбанка'**
  String get appName;

  /// No description provided for @back.
  ///
  /// In bg, this message translates to:
  /// **'Назад'**
  String get back;

  /// No description provided for @retry.
  ///
  /// In bg, this message translates to:
  /// **'Опитай пак'**
  String get retry;

  /// No description provided for @notSaved.
  ///
  /// In bg, this message translates to:
  /// **'Не се записа.'**
  String get notSaved;

  /// No description provided for @notSavedNoSpace.
  ///
  /// In bg, this message translates to:
  /// **'Не се записа. Освободи място в телефона.'**
  String get notSavedNoSpace;

  /// No description provided for @startTitle.
  ///
  /// In bg, this message translates to:
  /// **'Камбанка звъни, когато е време за лекарство'**
  String get startTitle;

  /// No description provided for @startText.
  ///
  /// In bg, this message translates to:
  /// **'Данните остават на този телефон. Без регистрация.'**
  String get startText;

  /// No description provided for @startButton.
  ///
  /// In bg, this message translates to:
  /// **'Започни'**
  String get startButton;

  /// No description provided for @permissionsTitle.
  ///
  /// In bg, this message translates to:
  /// **'За да звъни винаги'**
  String get permissionsTitle;

  /// No description provided for @permissionsReady.
  ///
  /// In bg, this message translates to:
  /// **'{ready} от {all} {ready, plural, one{е готово} other{са готови}}'**
  String permissionsReady(int ready, int all);

  /// No description provided for @permissionNotifications.
  ///
  /// In bg, this message translates to:
  /// **'Известия'**
  String get permissionNotifications;

  /// No description provided for @permissionNotificationsOk.
  ///
  /// In bg, this message translates to:
  /// **'разрешени'**
  String get permissionNotificationsOk;

  /// No description provided for @permissionNotificationsMissing.
  ///
  /// In bg, this message translates to:
  /// **'не са разрешени'**
  String get permissionNotificationsMissing;

  /// No description provided for @permissionExactAlarm.
  ///
  /// In bg, this message translates to:
  /// **'Точен час'**
  String get permissionExactAlarm;

  /// No description provided for @permissionExactAlarmOk.
  ///
  /// In bg, this message translates to:
  /// **'разрешен'**
  String get permissionExactAlarmOk;

  /// No description provided for @permissionExactAlarmMissing.
  ///
  /// In bg, this message translates to:
  /// **'не е разрешен'**
  String get permissionExactAlarmMissing;

  /// No description provided for @permissionFullScreen.
  ///
  /// In bg, this message translates to:
  /// **'Напомняне на цял екран'**
  String get permissionFullScreen;

  /// No description provided for @permissionFullScreenMissing.
  ///
  /// In bg, this message translates to:
  /// **'не е разрешено; ще звъни, но като известие'**
  String get permissionFullScreenMissing;

  /// No description provided for @permissionAutoStart.
  ///
  /// In bg, this message translates to:
  /// **'Работа на заден план'**
  String get permissionAutoStart;

  /// No description provided for @permissionAutoStartOk.
  ///
  /// In bg, this message translates to:
  /// **'готово; ако след рестарт не проработи, ще пише тук'**
  String get permissionAutoStartOk;

  /// No description provided for @permissionAutoStartMissing.
  ///
  /// In bg, this message translates to:
  /// **'провери дали е включена; Камбанка не може да види'**
  String get permissionAutoStartMissing;

  /// No description provided for @permissionAutoStartMissed.
  ///
  /// In bg, this message translates to:
  /// **'След последния рестарт телефонът не пусна Камбанка.'**
  String get permissionAutoStartMissed;

  /// No description provided for @permissionNotificationsWhy.
  ///
  /// In bg, this message translates to:
  /// **'Без тях Камбанка звъни, но не показва бутоните „Взех“ и „Спри звука“. Ще отговаряш от приложението.'**
  String get permissionNotificationsWhy;

  /// No description provided for @permissionNotificationsHow.
  ///
  /// In bg, this message translates to:
  /// **'Включи известията за Камбанка.'**
  String get permissionNotificationsHow;

  /// No description provided for @permissionExactAlarmWhy.
  ///
  /// In bg, this message translates to:
  /// **'Без него напомнянето може да закъснее.'**
  String get permissionExactAlarmWhy;

  /// No description provided for @permissionExactAlarmHow.
  ///
  /// In bg, this message translates to:
  /// **'Включи ключа за Камбанка.'**
  String get permissionExactAlarmHow;

  /// No description provided for @permissionFullScreenWhy.
  ///
  /// In bg, this message translates to:
  /// **'С него напомнянето се вижда веднага, дори телефонът да е заключен.'**
  String get permissionFullScreenWhy;

  /// No description provided for @permissionFullScreenHow.
  ///
  /// In bg, this message translates to:
  /// **'Включи ключа за Камбанка.'**
  String get permissionFullScreenHow;

  /// No description provided for @permissionAutoStartWhy.
  ///
  /// In bg, this message translates to:
  /// **'Без нея след рестарт телефонът може да не пусне Камбанка. Тогава няма да звъни, докато не я отвориш.'**
  String get permissionAutoStartWhy;

  /// No description provided for @permissionAutoStartHonorHow.
  ///
  /// In bg, this message translates to:
  /// **'Намери Камбанка в списъка.\nАко ключът до нея е включен, изключи го. Ако е изключен, докосни името.\nПоявяват се три ключа. Трябва и трите да са включени. Натисни „OK“.'**
  String get permissionAutoStartHonorHow;

  /// No description provided for @permissionAutoStartOtherHow.
  ///
  /// In bg, this message translates to:
  /// **'Отвори настройката за батерията или за автоматично пускане.\nРазреши на Камбанка да се пуска сама и да работи на заден план.'**
  String get permissionAutoStartOtherHow;

  /// No description provided for @permissionsWillOpen.
  ///
  /// In bg, this message translates to:
  /// **'Натисни „Отвори настройките“ долу. После:'**
  String get permissionsWillOpen;

  /// No description provided for @permissionsDone.
  ///
  /// In bg, this message translates to:
  /// **'Готово, разрешено е.'**
  String get permissionsDone;

  /// No description provided for @permissionsNotYet.
  ///
  /// In bg, this message translates to:
  /// **'Още не е разрешено. Можеш да опиташ пак или да продължиш така.'**
  String get permissionsNotYet;

  /// No description provided for @permissionAutoStartAsk.
  ///
  /// In bg, this message translates to:
  /// **'Включена ли е работата на заден план? Камбанка не може да види, затова отговори ти.'**
  String get permissionAutoStartAsk;

  /// No description provided for @permissionAutoStartYes.
  ///
  /// In bg, this message translates to:
  /// **'Да, включена е'**
  String get permissionAutoStartYes;

  /// No description provided for @permissionsAllDone.
  ///
  /// In bg, this message translates to:
  /// **'Всичко е готово.'**
  String get permissionsAllDone;

  /// No description provided for @permissionsOpen.
  ///
  /// In bg, this message translates to:
  /// **'Отвори настройките'**
  String get permissionsOpen;

  /// No description provided for @permissionsOpenAgain.
  ///
  /// In bg, this message translates to:
  /// **'Отвори настройките пак'**
  String get permissionsOpenAgain;

  /// No description provided for @permissionsContinue.
  ///
  /// In bg, this message translates to:
  /// **'Продължи'**
  String get permissionsContinue;

  /// No description provided for @permissionsLater.
  ///
  /// In bg, this message translates to:
  /// **'По-късно'**
  String get permissionsLater;

  /// No description provided for @newMedicine.
  ///
  /// In bg, this message translates to:
  /// **'Ново лекарство'**
  String get newMedicine;

  /// No description provided for @changeMedicine.
  ///
  /// In bg, this message translates to:
  /// **'Промени'**
  String get changeMedicine;

  /// No description provided for @nameLabel.
  ///
  /// In bg, this message translates to:
  /// **'Име'**
  String get nameLabel;

  /// No description provided for @nameMissing.
  ///
  /// In bg, this message translates to:
  /// **'Напиши името на лекарството.'**
  String get nameMissing;

  /// No description provided for @timeLabel.
  ///
  /// In bg, this message translates to:
  /// **'Час'**
  String get timeLabel;

  /// No description provided for @timeEmpty.
  ///
  /// In bg, this message translates to:
  /// **'–'**
  String get timeEmpty;

  /// Казва го екранният четец вместо чертата.
  ///
  /// In bg, this message translates to:
  /// **'не е избран'**
  String get timeEmptySpoken;

  /// No description provided for @timeMissing.
  ///
  /// In bg, this message translates to:
  /// **'Избери час.'**
  String get timeMissing;

  /// No description provided for @timeHours.
  ///
  /// In bg, this message translates to:
  /// **'Часове'**
  String get timeHours;

  /// No description provided for @timeMinutes.
  ///
  /// In bg, this message translates to:
  /// **'Минути'**
  String get timeMinutes;

  /// No description provided for @timeDone.
  ///
  /// In bg, this message translates to:
  /// **'Готово'**
  String get timeDone;

  /// No description provided for @ringsEveryDay.
  ///
  /// In bg, this message translates to:
  /// **'Ще звъни всеки ден.'**
  String get ringsEveryDay;

  /// No description provided for @save.
  ///
  /// In bg, this message translates to:
  /// **'Запази'**
  String get save;

  /// No description provided for @leaveTitle.
  ///
  /// In bg, this message translates to:
  /// **'Да изляза ли без запис?'**
  String get leaveTitle;

  /// No description provided for @leaveText.
  ///
  /// In bg, this message translates to:
  /// **'Въведеното няма да се запази.'**
  String get leaveText;

  /// No description provided for @leaveStay.
  ///
  /// In bg, this message translates to:
  /// **'Остани'**
  String get leaveStay;

  /// No description provided for @leaveGo.
  ///
  /// In bg, this message translates to:
  /// **'Излез'**
  String get leaveGo;

  /// No description provided for @addMedicine.
  ///
  /// In bg, this message translates to:
  /// **'Добави лекарство'**
  String get addMedicine;

  /// No description provided for @today.
  ///
  /// In bg, this message translates to:
  /// **'Днес'**
  String get today;

  /// No description provided for @yesterdayAndDay.
  ///
  /// In bg, this message translates to:
  /// **'Вчера, {day}'**
  String yesterdayAndDay(String day);

  /// No description provided for @nextToday.
  ///
  /// In bg, this message translates to:
  /// **'Ще звънне днес в {time}.'**
  String nextToday(String time);

  /// No description provided for @nextTomorrow.
  ///
  /// In bg, this message translates to:
  /// **'Ще звънне утре в {time}.'**
  String nextTomorrow(String time);

  /// Само когато часовникът е върнат и началото е след повече от ден.
  ///
  /// In bg, this message translates to:
  /// **'Ще звънне на {day} в {time}.'**
  String nextOnDay(String day, String time);

  /// No description provided for @mayBeLate.
  ///
  /// In bg, this message translates to:
  /// **'Може да закъснее, защото точният час не е разрешен.'**
  String get mayBeLate;

  /// No description provided for @stateNow.
  ///
  /// In bg, this message translates to:
  /// **'Сега'**
  String get stateNow;

  /// No description provided for @stateUpcoming.
  ///
  /// In bg, this message translates to:
  /// **'Предстои'**
  String get stateUpcoming;

  /// No description provided for @stateTaken.
  ///
  /// In bg, this message translates to:
  /// **'Взето'**
  String get stateTaken;

  /// No description provided for @stateNoAnswer.
  ///
  /// In bg, this message translates to:
  /// **'Няма отговор'**
  String get stateNoAnswer;

  /// No description provided for @ringsAgain.
  ///
  /// In bg, this message translates to:
  /// **'Ще звънне пак в {time}.'**
  String ringsAgain(String time);

  /// No description provided for @ringsNoMore.
  ///
  /// In bg, this message translates to:
  /// **'Няма да звънне пак, чака до {time}.'**
  String ringsNoMore(String time);

  /// No description provided for @ringsAt.
  ///
  /// In bg, this message translates to:
  /// **'Ще звънне в {time}.'**
  String ringsAt(String time);

  /// No description provided for @takenAt.
  ///
  /// In bg, this message translates to:
  /// **'взето в {time}'**
  String takenAt(String time);

  /// No description provided for @seeEntries.
  ///
  /// In bg, this message translates to:
  /// **'Виж записаното'**
  String get seeEntries;

  /// No description provided for @noEntries.
  ///
  /// In bg, this message translates to:
  /// **'Още няма записи'**
  String get noEntries;

  /// No description provided for @recordsUnreadable.
  ///
  /// In bg, this message translates to:
  /// **'Записите не могат да се прочетат. Напомнянията звънят по стария график.'**
  String get recordsUnreadable;

  /// No description provided for @mapNotUpdated.
  ///
  /// In bg, this message translates to:
  /// **'Напомнянията не са обновени и звънят по стария график.'**
  String get mapNotUpdated;

  /// No description provided for @mapNotUpdatedNoSpace.
  ///
  /// In bg, this message translates to:
  /// **'Напомнянията не са обновени и звънят по стария график. Освободи място в телефона.'**
  String get mapNotUpdatedNoSpace;

  /// No description provided for @intakeTitle.
  ///
  /// In bg, this message translates to:
  /// **'{name}, {time}'**
  String intakeTitle(String name, String time);

  /// No description provided for @entryTaken.
  ///
  /// In bg, this message translates to:
  /// **'Взето в {time}'**
  String entryTaken(String time);

  /// No description provided for @entryNotTaken.
  ///
  /// In bg, this message translates to:
  /// **'Не е взето, записано в {time}'**
  String entryNotTaken(String time);

  /// No description provided for @entryNoAnswer.
  ///
  /// In bg, this message translates to:
  /// **'Няма отговор, записано в {time}'**
  String entryNoAnswer(String time);

  /// No description provided for @notTaken.
  ///
  /// In bg, this message translates to:
  /// **'Не е взето'**
  String get notTaken;

  /// No description provided for @notTakenWaits.
  ///
  /// In bg, this message translates to:
  /// **'Приемът пак ще чака отговор.'**
  String get notTakenWaits;

  /// No description provided for @notTakenLate.
  ///
  /// In bg, this message translates to:
  /// **'Приемът ще се запише като „няма отговор“.'**
  String get notTakenLate;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['bg'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'bg':
      return AppLocalizationsBg();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
