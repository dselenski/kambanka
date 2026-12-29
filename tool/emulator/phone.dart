import 'dart:convert';
import 'dart:io';

import 'sdk.dart';

/// Нещо, което се вижда на екрана.
class Seen {
  Seen(Map<String, Object?> node)
    : package = node['package']! as String,
      text = node['text']! as String,
      editable = node['editable']! as bool,
      clickable = node['clickable']! as bool,
      enabled = node['enabled']! as bool,
      x = node['x']! as int,
      y = node['y']! as int;

  final String package;
  final String text;
  final bool editable;
  final bool clickable;
  final bool enabled;
  final int x;
  final int y;
}

/// Телефонът в емулатора, управляван отвън. Нищо тук не иска root, защото
/// образът на Android 17 не го дава.
class Phone {
  Phone(this.sdk, this.serial, this.api);

  static const driver = 'io.github.dselenski.driver';
  static const pin = '1357';

  final Sdk sdk;
  final String serial;
  final int api;

  Future<String> adb(
    List<String> arguments, {
    Duration timeout = const Duration(minutes: 2),
    bool allowFailure = false,
  }) async {
    Future<String> once() => run(
      sdk,
      sdk.adb,
      ['-s', serial, ...arguments],
      timeout: timeout,
      allowFailure: allowFailure,
    );
    try {
      return await once();
    } on Failure catch (failure) {
      // Друг процес на компютъра е пуснал услугата на adb наново: командата
      // не е стигнала до телефона и се праща още веднъж.
      if (!failure.message.contains('cannot connect to daemon')) rethrow;
      return once();
    }
  }

  /// Изпълнява ред в обвивката на телефона.
  Future<String> shell(
    String line, {
    bool allowFailure = false,
    Duration timeout = const Duration(minutes: 2),
  }) => adb(['shell', line], allowFailure: allowFailure, timeout: timeout);

  // Приложения

  Future<void> install(String apk) async {
    await adb(['install', '-r', apk], timeout: const Duration(minutes: 5));
  }

  /// Android 17 разрешава звук на ново приложение едва когато системата за звук
  /// научи за него, понякога половин минута след слагането. Помощникът се слага
  /// последен: щом той може да свири, могат и сложените преди него.
  Future<void> installDriver(String apk) async {
    await uninstall(driver);
    await install(apk);
    await waitFor(
      'звук от ново приложение',
      const Duration(minutes: 3),
      () async {
        try {
          await testAlarm(1);
          return true;
        } on Failure {
          return null;
        }
      },
    );
  }

  Future<void> uninstall(String package) =>
      adb(['uninstall', package], allowFailure: true);

  Future<int?> pidOf(String package) async =>
      int.tryParse((await shell('pidof $package', allowFailure: true)).trim());

  // Екранът

  /// Всичко видимо, отгоре надолу по прозорци.
  Future<List<Seen>> screen() async => [
    for (final node in jsonDecode(await _drive({'action': 'dump'})) as List)
      Seen(node as Map<String, Object?>),
  ];

  Future<String> _drive(Map<String, String> arguments) async {
    final output = await shell(
      'am instrument -w '
      '${arguments.entries.map((e) => '-e ${e.key} ${e.value}').join(' ')} '
      '$driver/.Driver',
      timeout: const Duration(minutes: 3),
    );
    String? value(String name) =>
        RegExp('INSTRUMENTATION_RESULT: $name=(.*)').firstMatch(output)?[1];
    String decode(String text) => utf8.decode(base64.decode(text.trim()));
    if (value('error') case final error?) throw Failure(decode(error));
    if (value('out') case final out?) return decode(out);
    throw Failure('Помощникът за проби не отговори:\n$output');
  }

  static String _encoded(String text) => base64.encode(utf8.encode(text));

  /// Чака текст да се появи. Flutter слива редовете на един бутон, затова се
  /// търси част от текста; [package] ограничава чие е.
  Future<Seen> see(
    String text, {
    String? package,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    var last = const <Seen>[];
    try {
      return await waitFor('„$text“ на екрана', timeout, () async {
        last = await screen();
        return find(last, text, package: package);
      });
    } on Failure catch (failure) {
      throw Failure('${failure.message}\nВижда се: ${describe(last)}');
    }
  }

  static Seen? find(List<Seen> screen, String text, {String? package}) {
    for (final node in screen) {
      if (node.text.contains(text) &&
          (package == null || node.package == package)) {
        return node;
      }
    }
    return null;
  }

  static String describe(List<Seen> screen) {
    final texts = {
      for (final node in screen)
        if (node.text.trim().isNotEmpty) node.text.replaceAll('\n', ' / '),
    };
    return texts.isEmpty ? 'нищо' : texts.take(25).join(' | ');
  }

  /// Чака бутон с точно това име и го докосва.
  Future<void> tap(
    String text, {
    String? package,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    var last = const <Seen>[];
    late final Seen button;
    try {
      button = await waitFor('бутон „$text“', timeout, () async {
        last = await screen();
        final named = last.where(
          (node) =>
              node.text.split('\n').contains(text) &&
              (package == null || node.package == package),
        );
        return named.where((node) => node.clickable).firstOrNull ??
            named.firstOrNull;
      });
    } on Failure catch (failure) {
      throw Failure('${failure.message}\nВижда се: ${describe(last)}');
    }
    await _untilTouchable(timeout);
    await tapAt(button.x, button.y);
  }

  /// Текстът се чете още преди прозорецът да приема докосвания. По-ранно
  /// докосване Android изхвърля, без командата да върне грешка.
  Future<void> _untilTouchable(Duration timeout) =>
      waitFor('прозорец, който приема докосвания', timeout, () async {
        return hasFocus(await shell('dumpsys input')) ? true : null;
      });

  /// Дали в отговора на `dumpsys input` има прозорец на преден план.
  static bool hasFocus(String input) =>
      RegExp(r"FocusedWindows:\s*displayId=0, name='").hasMatch(input);

  Future<void> tapAt(int x, int y) => shell('input tap $x $y');

  /// Пише в първото поле. `input text` не знае кирилица.
  Future<void> write(String text) async {
    // Flutter приема текста само в поле, което е избрано.
    final field = (await screen()).where((node) => node.editable).firstOrNull;
    if (field == null) throw Failure('Няма поле за писане.');
    await tapAt(field.x, field.y);
    await _drive({'action': 'setText', 'text': _encoded(text)});
  }

  /// Сменя барабан с действието за екранен четец „увеличи“ или „намали“.
  Future<void> adjust(String label, int times) async {
    if (times == 0) return;
    await _drive({
      'action': 'adjust',
      'label': _encoded(label),
      'times': '$times',
    });
  }

  /// Пробният звук и вибрация на помощника, за проверка на самите проби.
  Future<void> testAlarm(int seconds) =>
      _drive({'action': 'alarm', 'seconds': '$seconds'});

  Future<void> home() => shell('input keyevent KEYCODE_HOME');

  // Заключване

  /// Слага ПИН и изгася екрана.
  Future<void> lock() async {
    await _setPin();
    // Бутонът за захранване заключва веднага, а заспиването след време.
    await shell('input keyevent KEYCODE_WAKEUP');
    await shell('input keyevent KEYCODE_POWER');
    await waitFor(
      'заключване на телефона',
      const Duration(seconds: 20),
      () async => await isLocked() ? true : null,
    );
  }

  Future<void> _setPin() async {
    if (_hasPin) return;
    final answer = await shell('locksettings set-pin $pin', allowFailure: true);
    expectThat(
      answer.contains('set to'),
      'Телефонът не прие ПИН: ${answer.trim()}',
    );
    _hasPin = true;
  }

  bool _hasPin = false;

  Future<bool> isLocked() async {
    final policy = await shell('dumpsys window policy');
    final found = RegExp(r'(?:showing|isStatusBarKeyguard|mIsShowing)=(\w+)')
        .firstMatch(policy);
    if (found == null) throw Failure('Не се разбира дали е заключен.');
    return found[1] == 'true';
  }

  /// Дали телефонът е отключван след пускането си.
  Future<bool> unlockedSinceBoot() async =>
      (await shell('dumpsys user'))
          .contains(RegExp(r'State: RUNNING_UNLOCKED'));

  /// След рестарт екранът за ПИН идва бавно, затова се опитва до три пъти.
  Future<void> unlock() async {
    for (final seconds in const [2, 5, 9]) {
      await shell('input keyevent KEYCODE_WAKEUP');
      if (!await isLocked()) return;
      await shell('wm dismiss-keyguard', allowFailure: true);
      if (_hasPin) {
        await Future<void>.delayed(Duration(seconds: seconds));
        await enterPin();
      }
      try {
        await _waitUnlocked();
        // Защитената памет се отваря малко след екрана.
        await waitFor(
          'отваряне на защитената памет',
          const Duration(seconds: 60),
          () async => await unlockedSinceBoot() ? true : null,
        );
        return;
      } on Failure {
        if (seconds == 9) rethrow;
      }
    }
  }

  Future<void> _waitUnlocked() => waitFor(
    'отключване на телефона',
    const Duration(seconds: 10),
    () async => await isLocked() ? null : true,
  );

  Future<void> enterPin() async {
    await shell('input text $pin');
    await shell('input keyevent KEYCODE_ENTER');
  }

  /// Маха ПИН кода. Иска отключен телефон.
  Future<void> removePin() async {
    if (!_hasPin) return;
    await unlock();
    await shell('locksettings clear --old $pin');
    _hasPin = false;
  }

  // Рестарт и сън

  /// [beforeZone] е за каквото трябва да е вярно само от рестарта: връщането
  /// на зоната след него също буди приложенията.
  Future<void> reboot({Future<void> Function()? beforeZone}) async {
    final before = await _bootId();
    final zone = await _zone();
    await adb(['reboot']);
    await waitFor('рестарт', const Duration(minutes: 6), () async {
      final now = await _bootId();
      return now.isNotEmpty && now != before && await _booted() ? true : null;
    });
    await beforeZone?.call();
    // Емулаторът тръгва всеки път със зоната на компютъра, а телефонът пази своята.
    if (await _zone() != zone) await setZone(zone);
  }

  Future<String> _zone() async =>
      (await shell('getprop persist.sys.timezone')).trim();

  Future<String> _bootId() async {
    final id = await shell(
      'cat /proc/sys/kernel/random/boot_id',
      allowFailure: true,
    );
    return RegExp(r'^[0-9a-f-]{36}').stringMatch(id.trim()) ?? '';
  }

  Future<bool> _booted() async =>
      (await shell('getprop sys.boot_completed', allowFailure: true)).trim() ==
      '1';

  /// Колко преди насрочен час Android вече не заспива дълбоко.
  static const _sleepLimit = 'device_idle min_time_to_alarm';

  /// Стойността му преди пробата; „null“, когато не е била сменяна.
  String? _sleepLimitBefore;

  Future<void> deepSleep(String package) async {
    // Иначе в половината час преди напомняне дълбок сън няма, и насила.
    _sleepLimitBefore ??= (await shell('device_config get $_sleepLimit'))
        .trim();
    // Android 17 отказва смяната; там до час преди напомняне няма дълбок сън.
    await shell('device_config put $_sleepLimit 1000', allowFailure: true);
    await _prepareSleep(package);
    final answer = await shell('dumpsys deviceidle force-idle');
    expectThat(
      answer.contains('Now forced in to deep idle mode'),
      'Телефонът не влезе в дълбок сън: ${answer.trim()}',
    );
  }

  Future<bool> isInDeepSleep() async =>
      (await shell('dumpsys deviceidle get deep')).trim() == 'IDLE';

  /// Лекият сън остава и когато скоро има точно насрочено събуждане.
  Future<void> lightSleep(String package) async {
    await _prepareSleep(package);
    final answer = await shell('dumpsys deviceidle force-idle light');
    expectThat(
      answer.contains('Now forced in to light idle mode'),
      'Телефонът не влезе в лек сън: ${answer.trim()}',
    );
  }

  Future<bool> isInLightSleep() async =>
      (await shell('dumpsys deviceidle get light')).trim() == 'IDLE';

  /// Без зарядно, с угасен екран и отдавна неползвано приложение.
  Future<void> _prepareSleep(String package) async {
    await shell('dumpsys battery unplug');
    await shell('am set-inactive $package true');
    await shell('am set-standby-bucket $package rare');
    await shell('input keyevent KEYCODE_SLEEP');
    // Образът на Android 12 идва с изключен дълбок сън.
    await shell('dumpsys deviceidle enable all');
  }

  /// Край и на дълбокия, и на лекия сън.
  Future<void> endDeepSleep() async {
    await shell('dumpsys deviceidle unforce', allowFailure: true);
    await shell('dumpsys battery reset', allowFailure: true);
    final before = _sleepLimitBefore;
    if (before == null) return;
    await shell(
      before == 'null'
          ? 'device_config delete $_sleepLimit'
          : 'device_config put $_sleepLimit $before',
      allowFailure: true,
    );
    _sleepLimitBefore = null;
  }

  // Звук, вибрация, разговор

  /// Дали свири нещо със звука за будилник. Без име: при отнет точен час го
  /// пуска системата, а не приложението.
  Future<bool> alarmSounds() async {
    final audio = await shell('dumpsys audio');
    return audio
        .split('\n')
        .where((line) => line.contains('AudioPlaybackConfiguration'))
        .any(
          (line) =>
              line.contains('USAGE_ALARM') && line.contains('state:started'),
        );
  }

  Future<bool> vibrates() async {
    final state = await shell('dumpsys vibrator_manager');
    // „mCurrentVibration:“ до Android 12L, после „CurrentVibration:“; под него
    // е null или описанието на вибрацията.
    final lines = state.split('\n');
    final start = lines.indexWhere(
      (line) => RegExp(r'^\s*m?CurrentVibration:').hasMatch(line),
    );
    if (start < 0) throw Failure('Не се разбира дали вибрира.');
    final below = lines.skip(start + 1).take(12);
    return below.first.trim() != 'null' &&
        below.any((line) => line.contains('ALARM'));
  }

  Future<void> startCall() async {
    await adb(['emu', 'gsm', 'call', '5550100']);
    // Вдигнато, преди телефонът да е започнал да звъни, остава завинаги „звъни“
    // и звукът не минава в режим „разговор“.
    await waitFor('позвъняване', const Duration(seconds: 20), () async {
      return await _callState() == 1 && await _audioMode() == 'RINGTONE'
          ? true
          : null;
    });
    await adb(['emu', 'gsm', 'accept', '5550100']);
    await waitFor('начало на разговора', const Duration(seconds: 20), () async {
      return await _callState() == 2 && await _audioMode() == 'IN_CALL'
          ? true
          : null;
    });
  }

  Future<void> endCall() async {
    await adb(['emu', 'gsm', 'cancel', '5550100']);
    await waitFor('край на разговора', const Duration(seconds: 20), () async {
      return await _callState() == 0 ? true : null;
    });
  }

  Future<String?> _audioMode() async =>
      RegExp(r'Actual mode = MODE_(\w+)')
          .firstMatch(await shell('dumpsys audio'))?[1];

  Future<int?> _callState() async {
    final state = await shell('dumpsys telephony.registry');
    return int.tryParse(RegExp(r'mCallState=(\d)').firstMatch(state)?[1] ?? '');
  }

  // Известия, часове, дневник

  /// Текстовете на известията от едно приложение.
  Future<String> notifications(String package) async {
    final all = await shell('dumpsys notification --noredact');
    return all
        .split(RegExp(r'\n(?=\s*NotificationRecord\()'))
        .where((record) => record.contains('pkg=$package '))
        .join('\n');
  }

  /// Моментът на телефона, в милисекунди. Деленето е тук, защото обвивката на
  /// Android смята с 32 бита.
  Future<int> now() async =>
      int.parse((await shell('date +%s%N')).trim()) ~/ 1000000;

  /// Дали приложението има насрочено събуждане в Android.
  Future<bool> hasAlarm(String package) async =>
      RegExp('Alarm\\{[^}\n]* ${RegExp.escape(package)}\\}')
          .hasMatch(await shell('dumpsys alarm'));

  Future<void> setZone(String zone) => shell('cmd alarm set-timezone $zone');

  Future<void> clearLog() => adb(['logcat', '-b', 'all', '-c']);

  Future<String> log() => adb(['logcat', '-b', 'all', '-d']);

  /// Всичко, по което се търси причината за провал, без ново пускане.
  Future<void> saveState(Directory folder) async {
    folder.createSync(recursive: true);
    Future<void> save(String name, Future<String> Function() read) async {
      try {
        File('${folder.path}/$name.txt').writeAsStringSync(await read());
      } on Failure catch (failure) {
        File('${folder.path}/$name.txt').writeAsStringSync(failure.message);
      }
    }

    await save('log', log);
    await save('screen', () async => describe(await screen()));
    for (final service in [
      'audio', 'alarm', 'notification', 'activity', 'power', //
      'vibrator_manager', 'telephony.registry', 'deviceidle',
    ]) {
      await save(service, () => shell('dumpsys $service'));
    }
  }
}

/// Кодът, с който е спрял емулаторът, и какво казва за това ядрото на Linux.
/// Отрицателният код е номерът на сигнала, който го е спрял.
String describeDeath(int code, String kernel) {
  final lines = kernel
      .split('\n')
      .where(
        (line) => line.contains(
          RegExp('out of memory|oom-kill|segfault|qemu', caseSensitive: false),
        ),
      )
      .toList();
  final last = lines.skip(lines.length > 10 ? lines.length - 10 : 0);
  return [
    'Емулаторът спря сам с код $code; останалите проби не са пускани.',
    if (last.isEmpty) 'Ядрото не казва нищо за него.' else ...last,
  ].join('\n    ');
}

/// Емулаторът, пуснат от скрипта.
class Emulator {
  Emulator._(this.phone, this._process);

  final Phone phone;
  final Process _process;

  static final _isGitHub = Platform.environment['GITHUB_ACTIONS'] == 'true';

  static const _images = {
    31: 'system-images;android-31;default;x86_64',
    37: 'system-images;android-37.0;google_apis_playstore;x86_64',
  };

  /// Чист емулатор: без снимка и с изтрити данни.
  static Future<Emulator> start(Sdk sdk, int api, {bool window = false}) async {
    final name = 'kambanka-api$api';
    final image = _images[api];
    if (image == null) throw Failure('Няма образ за Android API $api.');
    final folder = '${sdk.android}/${image.replaceAll(';', '/')}';
    if (!Directory(folder).existsSync()) {
      throw Failure('Липсва образът $image. Слага се с sdkmanager.');
    }
    _describe(sdk, name, image);
    final port = 5600 + 2 * (api - 31);
    final serial = 'emulator-$port';
    if ((await run(sdk, sdk.adb, ['devices'])).contains('$serial\t')) {
      throw Failure('Порт $port е зает от друг емулатор.');
    }
    await _freeMemory(sdk);
    final process = await Process.start(sdk.emulator, [
      '-avd', name, '-port', '$port', //
      '-no-snapshot', '-wipe-data', '-no-boot-anim', '-no-metrics',
      '-memory', '3072',
      if (!window) '-no-window',
      // Сам избира SwANGLE в GitHub, а там емулаторът изчезва, щом се рисува.
      if (_isGitHub) ...['-gpu', 'swiftshader'],
    ], environment: sdk.environment);
    // Групата може да пусне втори емулатор, а дневникът на първия трябва.
    final log = File('${sdk.work.path}/$name.log')
        .openWrite(mode: FileMode.append);
    process.stdout.listen(log.add);
    process.stderr.listen(log.add);
    final emulator = Emulator._(Phone(sdk, serial, api), process);
    try {
      await emulator._prepare();
    } on Object {
      await emulator.stop();
      rethrow;
    }
    return emulator;
  }

  /// Описанието на емулатора. Пише се направо, защото `avdmanager` на Windows
  /// не приема име на образ с „;“ през обвивката.
  static void _describe(Sdk sdk, String name, String image) {
    final folder = Directory('${sdk.avdHome.path}/$name.avd')
      ..createSync(recursive: true);
    final config = File('${folder.path}/config.ini');
    if (config.existsSync()) return;
    final [_, _, tag, abi] = image.split(';');
    File('${sdk.avdHome.path}/$name.ini').writeAsStringSync(
      'avd.ini.encoding=UTF-8\npath=${folder.absolute.path}\n',
    );
    config.writeAsStringSync(
      {
        'avd.ini.encoding': 'UTF-8',
        'AvdId': name,
        'PlayStore.enabled': '${tag.contains('playstore')}',
        'abi.type': abi,
        'tag.id': tag,
        'hw.cpu.arch': 'x86_64',
        'hw.cpu.ncore': '4',
        'image.sysdir.1': '${image.replaceAll(';', '/')}/',
        'disk.dataPartition.size': '6G',
        'hw.lcd.width': '1080',
        'hw.lcd.height': '2400',
        'hw.lcd.density': '420',
        'hw.keyboard': 'yes',
        'hw.gsmModem': 'yes',
        'hw.audioOutput': 'yes',
        'hw.battery': 'yes',
      }.entries.map((e) => '${e.key}=${e.value}\n').join(),
    );
  }

  /// Gradle държи паметта си и след сглобяването, а в GitHub може да не стигне за
  /// емулатора. На лаптопа остава: там може да работи и за друг.
  static Future<void> _freeMemory(Sdk sdk) async {
    if (!_isGitHub) return;
    await run(sdk, 'sh', ['android/gradlew', '-p', 'android', '--stop']);
  }

  /// Защо емулаторът е спрял сам; null, докато работи.
  Future<String?> death() async {
    final code = await _process.exitCode
        .then<int?>((code) => code)
        .timeout(const Duration(seconds: 3), onTimeout: () => null);
    if (code == null) return null;
    var kernel = '';
    if (Platform.isLinux) {
      final result = await Process.run('sudo', ['-n', 'dmesg']);
      kernel = '${result.stdout}${result.stderr}';
    }
    return describeDeath(code, kernel);
  }

  Future<void> _prepare() async {
    // Веднага след пускането връзката с adb може да се скъса за малко.
    var inRow = 0;
    await waitFor('пускане на емулатора', const Duration(minutes: 8), () async {
      inRow = await phone._booted() ? inRow + 1 : 0;
      return inRow >= 6 ? true : null;
    });
    // Първите минути Android довършва пускането и новите приложения чакат.
    await phone.shell(
      'am wait-for-broadcast-idle',
      allowFailure: true,
      timeout: const Duration(minutes: 5),
    );
    await phone.shell('settings put system time_12_24 24');
    await phone.shell('settings put global window_animation_scale 0');
    await phone.shell('settings put global transition_animation_scale 0');
    await phone.shell('settings put global animator_duration_scale 0');
    await phone.shell('settings put system screen_off_timeout 1800000');
    await phone.shell(
      'cmd time_zone_detector set_auto_detection_enabled false',
      allowFailure: true,
    );
    await phone.setZone('Europe/Sofia');
    // Чисто нов Android мълчи за всички известия до края на първоначалната
    // настройка, а емулаторът няма такава. Само смяна на забраната го включва.
    await phone.shell('cmd statusbar send-disable-flag notification-alerts');
    await phone.shell('cmd statusbar send-disable-flag');
    await phone.unlock();
  }

  Future<void> stop() async {
    await phone.adb(['emu', 'kill'], allowFailure: true);
    await _process.exitCode.timeout(
      const Duration(seconds: 40),
      onTimeout: () {
        _process.kill();
        return -1;
      },
    );
  }
}
