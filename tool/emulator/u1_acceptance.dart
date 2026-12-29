import 'dart:io';

import 'builds.dart';
import 'commands.dart';
import 'phone.dart';
import 'sdk.dart';

/// Една приемна проба на цялото приложение.
class Acceptance {
  const Acceptance(this.id, this.name, this.check, {this.onlyApi});

  final String id;
  final String name;
  final Future<void> Function(Stage) check;
  final int? onlyApi;
}

/// Приемни проби П26 до П33 и П35. П34 е в `SilentDartTest.kt`.
///
/// Времето е истинско, защото преместен часовник би изпитал друго поведение
/// (BR4.6). Затова приемът е след около минута, а всяко чакане свършва, щом
/// условието е изпълнено.
final u1Acceptance = [
  Acceptance('П26', 'заключен телефон: звъни, „Взех“, остава заключен', _p26),
  Acceptance('П27', 'рестарт без отключване: общ текст', _p27),
  Acceptance('П28', 'спрян процес веднага след записа на „Взех“', _p28),
  Acceptance('П30а', 'разговорът свършва след 1 минута', _p30(1)),
  Acceptance('П30б', 'разговорът свършва след 5 минути', _p30(5)),
  Acceptance('П31', 'дълбок сън и отдавна неползвано приложение', _p31),
  Acceptance('П32', 'отнет точен час', _p32, onlyApi: 31),
  Acceptance('П35', 'името не излиза от защитената памет', _p35),
  // Последни: П29 слага по-нова версия, а П33 маха приложението.
  Acceptance('П29', 'обновяване, без да се отваря', _p29),
  Acceptance('П33', 'готови файлове, копиране и чуждо приложение', _p33),
];

const _minute = 60 * 1000;
const _time = 'Време е за лекарство';
const _taken = 'Взех';

/// Телефонът и помощните действия за една проба.
class Stage {
  Stage(this.phone, this.builds) : commands = ProbeCommands(phone);

  final Phone phone;
  final Builds builds;
  final ProbeCommands commands;

  /// Чисто приложение: без данни, с дадени разрешения, отключен телефон.
  Future<void> fresh({String? apk}) async {
    await phone.endDeepSleep();
    await phone.unlock();
    await phone.removePin();
    await phone.home();
    // Android не слага по-стара версия върху по-нова: след П29 се започва наново.
    final newer = (await phone.shell('dumpsys package $probePackage'))
        .contains('versionCode=1001');
    if (newer) await phone.uninstall(probePackage);
    await phone.install(apk ?? builds.probe);
    if (newer) await phone.installDriver(builds.driver);
    await phone.shell('pm clear $probePackage');
    await _awayFromMidnight();
    await allow(probePackage);
    await phone.clearLog();
    await waitFor(
      'тишина преди пробата',
      const Duration(seconds: 15),
      () async => await phone.alarmSounds() ? null : true,
    );
  }

  Future<void> allow(String package) async {
    if (phone.api >= 33) {
      await phone.shell(
        'pm grant $package android.permission.POST_NOTIFICATIONS',
      );
    }
    if (phone.api >= 34) {
      await phone.shell('appops set $package USE_FULL_SCREEN_INTENT allow');
    }
    if (phone.api < 33) {
      await phone.shell('appops set $package SCHEDULE_EXACT_ALARM allow');
    }
  }

  Future<void> open([String package = probePackage]) =>
      phone.shell('am start -n $package/$storePackage.MainActivity');

  Future<Seen> see(String text, {Duration? timeout}) => phone.see(
    text,
    package: probePackage,
    timeout: timeout ?? const Duration(seconds: 20),
  );

  Future<void> tap(String text) => phone.tap(text, package: probePackage);

  /// Чака звук за приема: не по-рано от часа и до 60 секунди след него.
  Future<void> rings(
    int plannedAt, {
    int within = _minute,
    Duration alarmWithin = const Duration(seconds: 5),
  }) async {
    final left = plannedAt - await phone.now();
    expectThat(left > 0, 'Часът мина, преди да започне чакането.');
    // Без насрочено събуждане няма смисъл да се чака часът.
    await waitFor(
      'насрочено събуждане в Android',
      alarmWithin,
      () async => await phone.hasAlarm(probePackage) ? true : null,
    );
    await waitFor(
      'звук до ${within ~/ 1000} секунди след часа',
      Duration(milliseconds: left + within),
      () async => await phone.alarmSounds() ? true : null,
    );
    final now = await phone.now();
    expectThat(now >= plannedAt, 'Звъни преди часа.');
    expectThat(now <= plannedAt + within + 2000, 'Звукът закъсня.');
  }

  Future<void> quiet({Duration within = const Duration(seconds: 5)}) => waitFor(
    'тишина',
    within,
    () async => await phone.alarmSounds() ? null : true,
  );

  /// Чака звук след обновяване, което спира процеса и звука му.
  Future<void> ringsAfterUpdate() => waitFor(
    'звук веднага след обновяване',
    const Duration(seconds: 30),
    () async => await phone.alarmSounds() ? true : null,
  );

  /// Нищо не звъни до [moment].
  Future<void> staysQuietUntil(int moment) async {
    while (await phone.now() < moment) {
      expectThat(!await phone.alarmSounds(), 'Звъни, а не трябва.');
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }

  /// Човек въвежда име и най-близкия час, който няма да мине, докато се
  /// въвежда. Връща планирания момент.
  Future<int> enter(String name) async {
    await open();
    await tap('Започни');
    await see('Запази');
    await phone.write(name);
    // Един прочит на екрана мери колко бърз е телефонът в момента: от избора
    // на часа до заключването има около девет такива.
    final watch = Stopwatch()..start();
    await see(name);
    final needed = 5000 + 9 * watch.elapsedMilliseconds;

    // Барабанът започва от сегашния час. В последните секунди на минутата не
    // се знае коя минута е взел, затова се изчакват.
    var now = await phone.now();
    if (now % _minute > 54000) {
      await Future<void>.delayed(
        Duration(milliseconds: _minute - now % _minute),
      );
      now = await phone.now();
    }
    final minute = now - now % _minute;
    final ahead = (now % _minute + needed) ~/ _minute + 1;
    final plannedAt = minute + ahead * _minute;
    final [fromHour, fromMinute] = await _clock(minute);
    final [toHour, toMinute] = await _clock(plannedAt);
    expectThat(toHour >= fromHour, 'Полунощ е твърде близо.');
    await tap('Час');
    await phone.adjust('Часове', toHour - fromHour);
    await phone.adjust('Минути', toMinute - fromMinute);
    await tap('Готово');
    final time = await localTime(plannedAt);
    await see(time);
    await tap('Запази');
    await see('Ще звънне днес в $time.');
    await see(name);
    expectThat(await phone.now() < plannedAt, 'Часът мина при въвеждането.');
    return plannedAt;
  }

  Future<List<int>> _clock(int moment) async =>
      (await localTime(moment)).split(':').map(int.parse).toList();

  /// Полунощ би направила „днес“ на „утре“. Близо до нея телефонът минава в
  /// друга зона, преди приложението да има данни, вместо да се чака.
  Future<void> _awayFromMidnight() async {
    await phone.setZone('Europe/Sofia');
    final [hour, _] = await _clock(await phone.now());
    if (hour == 23 || hour == 0) await phone.setZone('Asia/Tokyo');
  }

  /// Часът на телефона в този момент, както се пише на екраните: „9:04“.
  Future<String> localTime(int moment) async {
    final zone = (await phone.shell('date +%z')).trim();
    final offset = RegExp(r'^([+-])(\d\d)(\d\d)$').firstMatch(zone);
    if (offset == null) throw Failure('Не се чете зоната: $zone');
    final minutes = int.parse(offset[2]!) * 60 + int.parse(offset[3]!);
    final local = DateTime.fromMillisecondsSinceEpoch(
      moment + (offset[1] == '-' ? -minutes : minutes) * _minute,
      isUtc: true,
    );
    return '${local.hour}:${'${local.minute}'.padLeft(2, '0')}';
  }

  Future<void> noText(List<String> texts) async {
    final screen = await phone.screen();
    for (final text in texts) {
      expectThat(
        Phone.find(screen, text, package: probePackage) == null,
        'Вижда се „$text“, а не трябва: ${Phone.describe(screen)}',
      );
    }
  }
}

Future<void> _p26(Stage stage) async {
  await stage.fresh();
  final plannedAt = await stage.enter('Примерол');
  await stage.phone.lock();

  await stage.rings(plannedAt);
  final hour = await stage.localTime(plannedAt);
  for (final text in [_time, hour, 'Примерол', _taken, 'Спри звука']) {
    await stage.see(text);
  }
  expectThat(await stage.phone.isLocked(), 'Напомнянето отключи телефона.');

  final pressedAt = await stage.phone.now();
  await stage.tap(_taken);
  await stage.quiet();
  await stage.see('Взето', timeout: const Duration(seconds: 8));
  await stage.see(
    'Телефонът остава заключен',
    timeout: const Duration(seconds: 5),
  );

  // След 10 секунди остава само заключеният екран.
  await waitFor(
    'край на потвърждението',
    const Duration(seconds: 20),
    () async {
      final screen = await stage.phone.screen();
      return screen.any((node) => node.package == probePackage) ? null : true;
    },
  );
  expectThat(await stage.phone.isLocked(), 'Телефонът не остана заключен.');

  await stage.phone.shell('input keyevent KEYCODE_WAKEUP');
  await stage.open();
  await Future<void>.delayed(const Duration(seconds: 3));
  expectThat(await stage.phone.isLocked(), 'Екран 1 се отвори без отключване.');
  await stage.noText(['Примерол', 'взето в']);

  await stage.phone.unlock();
  await stage.open();
  final taken = await stage.see('взето в ');
  final around = [
    await stage.localTime(pressedAt),
    await stage.localTime(pressedAt + _minute),
  ];
  expectThat(
    around.any((time) => taken.text.contains('взето в $time')),
    'Записаният час е друг: ${taken.text}',
  );
}

Future<void> _p27(Stage stage) async {
  await stage.fresh();
  // Измерено: заключването и рестартът са 37 до 45 секунди. С 1 минута остават
  // под 10 секунди запас, затова тук са 2.
  final planned = (await stage.commands.testRings(firstAfterMinutes: 2)).single;
  await stage.phone.lock();
  // Android съобщава за рестарта на приложенията едно по едно и понякога бавно.
  await stage.phone.reboot(
    beforeZone: () => waitFor(
      'насрочено само от рестарта',
      const Duration(seconds: 60),
      () async => await stage.phone.hasAlarm(probePackage) ? true : null,
    ),
  );
  expectThat(
    !await stage.phone.unlockedSinceBoot(),
    'Телефонът е отключен след рестарта.',
  );

  await stage.rings(
    planned.plannedAt,
    alarmWithin: const Duration(seconds: 60),
  );
  expectThat(
    !await stage.phone.unlockedSinceBoot(),
    'Телефонът е отключен по време на пробата.',
  );
  await stage.see(await stage.localTime(planned.plannedAt));
  for (final text in [
    _time,
    'Отключи, за да видиш и да отговориш.',
    'Отключи',
    'Спри звука',
  ]) {
    await stage.see(text);
  }
  await stage.noText([_taken, 'проба']);
  final notice = await stage.phone.notifications(probePackage);
  for (final text in [_taken, 'проба']) {
    expectThat(!notice.contains(text), 'В известието има „$text“.');
  }

  await stage.phone.unlock();
  // На отключен телефон напомнянето може да е прозорец или известие.
  await waitFor('името след отключване', const Duration(seconds: 30), () async {
    final notice = await stage.phone.notifications(probePackage);
    final screen = await stage.phone.screen();
    return notice.contains('проба 1') ||
            Phone.find(screen, 'проба 1', package: probePackage) != null
        ? true
        : null;
  });
}

Future<void> _p28(Stage stage) async {
  await stage.fresh();
  final planned = (await stage.commands.testRings(
    stopAfter: (path: 'press', step: 1),
  )).single;
  await stage.phone.lock();
  await stage.rings(planned.plannedAt);

  // Вместо да се чака опитът на десетата минута: след обновяване чакащ прием
  // звъни веднага (BR4.6). Първо се вижда, че наистина е така.
  await stage.phone.install(stage.builds.probe);
  await stage.ringsAfterUpdate();

  final before = await stage.phone.pidOf(probePackage);
  expectThat(before != null, 'Процесът го няма, докато звъни.');
  await stage.tap(_taken);
  await waitFor('спиране на процеса', const Duration(seconds: 10), () async {
    return await stage.phone.pidOf(probePackage) != before ? true : null;
  });
  await stage.quiet();

  // Същото обновяване след „Взех“: забравен отговор пак би звъннал веднага.
  await stage.phone.install(stage.builds.probe);
  await stage.staysQuietUntil(await stage.phone.now() + _minute);

  await stage.phone.unlock();
  await stage.open();
  await stage.see('взето в ', timeout: const Duration(seconds: 40));
}

Future<void> _p29(Stage stage) async {
  await stage.fresh();
  final [first, second] = await stage.commands.testRings(
    count: 2,
    // Първото звънене, „Взех“ и обновяването се събират в две минути.
    everyMinutes: 2,
  );
  await stage.phone.lock();
  await stage.rings(first.plannedAt);
  await stage.tap(_taken);
  await stage.quiet();
  await stage.phone.unlock();
  await stage.open();
  final before = (await stage.see('взето в ')).text;
  await stage.phone.home();

  await stage.phone.install(stage.builds.probeNext);
  final version = await stage.phone.shell('dumpsys package $probePackage');
  expectThat(
    version.contains('versionCode=1001'),
    'Новата версия не е сложена.',
  );

  await stage.rings(second.plannedAt);
  await stage.open();
  final after = (await stage.see('взето в ')).text;
  expectThat(after == before, 'Записът е друг: „$after“ вместо „$before“.');
}

Future<void> Function(Stage) _p30(int minutes) => (stage) async {
  await stage.fresh();
  final planned = (await stage.commands.testRings()).single;
  await stage.phone.startCall();
  try {
    final left = planned.plannedAt - await stage.phone.now();
    expectThat(left > 0, 'Часът мина, преди да започне разговорът.');
    await waitFor(
      'вибрация по време на разговор',
      Duration(milliseconds: left + _minute),
      () async {
        expectThat(
          !await stage.phone.alarmSounds(),
          'Звукът тръгна по време на разговор.',
        );
        return await stage.phone.vibrates() ? true : null;
      },
    );
    // На отключен телефон напомнянето може да е прозорец или известие.
    await waitFor(
      'напомнянето в разговора',
      const Duration(seconds: 20),
      () async {
        final notice = await stage.phone.notifications(probePackage);
        final screen = await stage.phone.screen();
        return notice.contains(_time) ||
                Phone.find(screen, _time, package: probePackage) != null
            ? true
            : null;
      },
    );
    await stage.staysQuietUntil(planned.plannedAt + minutes * _minute);
  } finally {
    await stage.phone.endCall();
  }
  await waitFor(
    'звук до 60 секунди след разговора',
    const Duration(seconds: 60),
    () async => await stage.phone.alarmSounds() ? true : null,
  );
};

/// Спира процеса като Android при липса на памет: насроченото остава.
Future<void> _killProcess(Phone phone) =>
    waitFor('спиране на процеса', const Duration(seconds: 30), () async {
      await phone.shell('am kill $probePackage');
      return await phone.pidOf(probePackage) == null ? true : null;
    });

Future<void> _p31(Stage stage) async {
  await stage.fresh();
  final planned = (await stage.commands.testRings()).single;
  await stage.phone.lock();
  try {
    if (stage.phone.api < 37) {
      await stage.phone.deepSleep(probePackage);
      expectThat(
        await stage.phone.isInDeepSleep(),
        'Телефонът не спи дълбоко.',
      );
    } else {
      // Android 17 сам излиза от дълбокия сън, щом до час напред има точно
      // насрочено събуждане. Затова тук сънят е лек, а процесът е спрян.
      await _killProcess(stage.phone);
      await stage.phone.lightSleep(probePackage);
      expectThat(await stage.phone.isInLightSleep(), 'Телефонът не спи леко.');
      expectThat(
        await stage.phone.pidOf(probePackage) == null,
        'Процесът се върна преди часа.',
      );
    }
    await stage.rings(planned.plannedAt);
  } finally {
    await stage.phone.endDeepSleep();
  }
}

Future<void> _p32(Stage stage) async {
  await stage.fresh();
  final planned = (await stage.commands.testRings()).single;
  await stage.phone.home();
  await stage.phone.shell('appops set $probePackage SCHEDULE_EXACT_ALARM deny');
  await waitFor('спиране от системата', const Duration(seconds: 10), () async {
    return await stage.phone.pidOf(probePackage) == null ? true : null;
  });

  // Android сам решава кога; чакането свършва, щом звънне.
  await stage.rings(planned.plannedAt, within: 15 * _minute);
  expectThat(
    (await stage.phone.notifications(probePackage)).contains(_time),
    'Няма известие „$_time“.',
  );

  await stage.open();
  await stage.tap('По-късно');
  await stage.see('Може да закъснее, защото точният час не е разрешен.');
}

Future<void> _p33(Stage stage) async {
  const commands = ['testRings', 'removeTestRings', 'readTestTraces'];
  final sdk = stage.builds.sdk;
  for (final (apk, isProbe) in [
    (stage.builds.probe, true),
    (stage.builds.store, false),
  ]) {
    final name = isProbe ? 'пробната версия' : 'изданието';
    final permissions = await run(sdk, sdk.aapt2, ['dump', 'permissions', apk]);
    expectThat(permissions.contains('package:'), 'aapt2 не прочете $name.');
    expectThat(
      !permissions.contains('android.permission.INTERNET'),
      'Има INTERNET в $name.',
    );
    final content = await _content(sdk, apk);
    for (final command in commands) {
      expectThat(
        content.contains(command) == isProbe,
        isProbe ? 'Няма $command в $name.' : 'Има $command в $name.',
      );
    }
  }
  await _stranger(stage);
  await _backup(stage);
}

/// Кодът от готовия файл като текст: класовете на Kotlin и библиотеката на Dart.
Future<String> _content(Sdk sdk, String apk) async {
  final folder = Directory('${sdk.work.path}/unpacked');
  if (folder.existsSync()) folder.deleteSync(recursive: true);
  folder.createSync(recursive: true);
  await run(sdk, sdk.jar, [
    'xf',
    File(apk).absolute.path,
  ], directory: folder.path);
  final code = StringBuffer();
  for (final file in folder.listSync(recursive: true).whereType<File>()) {
    if (file.path.endsWith('.dex') || file.path.endsWith('libapp.so')) {
      code.write(String.fromCharCodes(file.readAsBytesSync()));
    }
  }
  folder.deleteSync(recursive: true);
  expectThat(code.isNotEmpty, 'В $apk няма код.');
  return '$code';
}

Future<void> _stranger(Stage stage) async {
  const parts = [
    'window',
    'service',
    'taken',
    'wake',
    'testRings',
    'removeTestRings',
    'readTestTraces',
  ];
  await stage.fresh();
  await stage.phone.install(stage.builds.store);
  await stage.phone.install(stage.builds.stranger);
  try {
    final planned = (await stage.commands.testRings()).single;
    await stage.rings(planned.plannedAt);
    for (final target in [probePackage, storePackage]) {
      await stage.phone.shell(
        'am start -S -n $strangerPackage/.StrangerActivity '
        "--es target $target --es intakeKey '${planned.intakeKey}'",
      );
      final answers = await waitFor(
        'отговорите за чуждото приложение',
        const Duration(seconds: 30),
        () async {
          final seen = Phone.find(
            await stage.phone.screen(),
            'window: ',
            package: strangerPackage,
          );
          return seen == null || seen.text.contains('waiting')
              ? null
              : seen.text.split('\n').toSet();
        },
      );
      for (final part in parts) {
        expectThat(
          answers.contains('$part: refused'),
          'Чуждото приложение към $target: ${answers.join(', ')}',
        );
      }
    }
    expectThat(
      await stage.phone.alarmSounds(),
      'Чуждото приложение спря звука.',
    );
    await stage.open();
    await stage.see('Сега');
    await stage.noText(['взето в']);
  } finally {
    await stage.phone.uninstall(strangerPackage);
    await stage.phone.uninstall(storePackage);
  }
}

Future<void> _backup(Stage stage) async {
  const transport = 'com.android.localtransport/.LocalTransport';
  final phone = stage.phone;
  await stage.fresh();
  // Не се чака: приемът само трябва да не звъни по време на пробата.
  await stage.commands.testRings(firstAfterMinutes: 60);
  await stage.open();
  await stage.see('проба 1');
  await phone.home();

  await phone.shell('bmgr enable true');
  await phone.shell('bmgr transport $transport');
  final chosen = await phone.shell('bmgr list transports');
  expectThat(
    chosen.contains('* $transport'),
    'Местното копиране не е избрано: $chosen',
  );
  await phone.shell('bmgr backupnow $probePackage');
  await phone.uninstall(probePackage);
  await phone.install(stage.builds.probe);
  await stage.allow(probePackage);
  await phone.shell('bmgr restore 1 $probePackage', allowFailure: true);

  await stage.open();
  await stage.see('Започни');
  await stage.noText(['проба 1']);
}

Future<void> _p35(Stage stage) async {
  const name = 'Измислин';
  final phone = stage.phone;
  await stage.fresh(apk: stage.builds.probeDebug);
  final plannedAt = await stage.enter(name);
  await phone.lock();
  await stage.rings(plannedAt);
  await stage.see(name);
  await stage.tap(_taken);
  await stage.quiet();
  await phone.unlock();
  await stage.open();
  await stage.see('взето в ', timeout: const Duration(seconds: 40));

  // Обратна проверка: търсенето намира името там, където му е мястото.
  Future<List<String>> holding(String folder) async {
    final found = await phone.shell(
      // JSON може да пише кирилицата и като \u0418.
      "run-as $probePackage grep -rlF -e '$name' "
      r"-e '\u0418\u0437\u043c\u0438\u0441\u043b\u0438\u043d' "
      '$folder; true',
    );
    expectThat(!found.contains('run-as:'), 'Файловете не се четат: $found');
    return [
      for (final line in found.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
  }

  const protected = '/data/user/0/$probePackage';
  const beforeUnlock = '/data/user_de/0/$probePackage';
  final record = (await holding(protected))
      .where((path) => path.endsWith('/first-ring.json'))
      .toList();
  expectThat(record.length == 1, 'Името не е във временния запис: $record');

  // Скъсан запис: съобщението на грешката обикновено цитира съдържанието.
  await phone.shell('am force-stop $probePackage');
  await phone.shell(
    'run-as $probePackage sh -c '
    "'head -c 400 ${record.single} > ${record.single}.cut "
    "&& mv ${record.single}.cut ${record.single}'",
  );
  await stage.open();
  await stage.see('Записите не могат да се прочетат.');

  final diagnostics = await waitFor(
    'unhandledError в дневника за грешки',
    const Duration(seconds: 20),
    () async {
      final text = await phone.shell(
        "run-as $probePackage sh -c 'find . -name diagnostics.jsonl "
        "-exec cat {} +'",
      );
      return text.contains('unhandledError') ? text : null;
    },
  );
  expectThat(!diagnostics.contains(name), 'Името е в дневника за грешки.');

  final traces = await stage.commands.readTestTraces();
  expectThat(traces.isNotEmpty, 'Няма следи.');
  expectThat(!'$traces'.contains(name), 'Името е в следите.');

  final early = await holding(beforeUnlock);
  expectThat(early.isEmpty, 'Името е в паметта преди отключване: $early');
  final leaked = (await holding(protected)).where(
    (path) =>
        path.endsWith('/diagnostics.jsonl') ||
        path.endsWith('/test-traces.jsonl'),
  );
  expectThat(leaked.isEmpty, 'Името е в $leaked.');

  final log = await phone.log();
  expectThat(log.contains(probePackage), 'Системният дневник е празен.');
  // Самите команди на скрипта също минават през дневника, от името на adbd.
  final line = log
      .split('\n')
      .where((line) => line.contains(name) && !line.contains('adbd'))
      .firstOrNull;
  expectThat(line == null, 'Името е в системния дневник: $line');
}
