import 'phone.dart';
import 'sdk.dart';

/// Проба на самите средства: ако скриптът не различава звук от тишина или
/// заключен от отключен телефон, приемните проби не значат нищо.
Future<void> probeTools(Phone phone) async {
  expectThat(!await phone.alarmSounds(), 'Чува се звук, преди да е пуснат.');
  expectThat(!await phone.vibrates(), 'Вибрира, преди да е пусната вибрация.');
  final alarm = phone.testAlarm(12);
  await waitFor(
    'пробният звук',
    const Duration(seconds: 10),
    () async => await phone.alarmSounds() ? true : null,
  );
  expectThat(await phone.vibrates(), 'Вибрацията не се разпознава.');
  await alarm;
  await waitFor(
    'тишина след пробния звук',
    const Duration(seconds: 5),
    () async =>
        await phone.alarmSounds() || await phone.vibrates() ? null : true,
  );

  await phone.startCall();
  await phone.endCall();

  await phone.lock();
  await phone.reboot();
  expectThat(await phone.isLocked(), 'След рестарт телефонът не е заключен.');
  expectThat(
    !await phone.unlockedSinceBoot(),
    'Телефонът се брои за отключен, преди да е отключен.',
  );
  await phone.unlock();
  expectThat(
    await phone.unlockedSinceBoot(),
    'Отключването след рестарт не се разпознава.',
  );
  await phone.removePin();

  await phone.shell('am start -a android.settings.SETTINGS');
  await waitFor(
    'екранът с настройките',
    const Duration(seconds: 20),
    () async =>
        (await phone.screen()).any((node) => node.package.contains('settings'))
        ? true
        : null,
  );
  await phone.home();

  await phone.deepSleep(Phone.driver);
  expectThat(await phone.isInDeepSleep(), 'Дълбокият сън не се разпознава.');
  await phone.endDeepSleep();
  await phone.unlock();
}
