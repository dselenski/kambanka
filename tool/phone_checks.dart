import 'dart:convert';
import 'dart:io';

import 'emulator/builds.dart';
import 'emulator/commands.dart';
import 'emulator/phone.dart';
import 'emulator/sdk.dart';
import 'phone_app.dart';
import 'phone_connection.dart';
import 'process_stops.dart';

const _usage = '''
Употреба: dart tool/phone_checks.dart <какво> [настройки]

  auto           без човек, около 4 часа и 40 минути; накрая едно звънене с теб
  with-me        с човек до телефона, около 55 минути, с кабел
  battery-end    край на измерването без зарядно, 23 часа след with-me
  off            телефонът е изключен 3 часа; човек само го изключва и включва

  --only <проби>     само тези, например ПТ1.10 или ПТ1.8,ПТ1.9
  --serial <...>     кой телефон, когато има няколко
  --next <apk>       готова нова версия вместо сглобяване
  --allow-emulator   репетиция в емулатор; не се брои за проба

Пробната версия вече е на телефона, а той има ПИН. „auto“ и „off“ започват с
празно пробно приложение. Скриптът не пита за ПИН кода и не го сменя. Нищо друго
на телефона не се пипа; помощникът за четене на екрана се маха накрая.
''';

const _presses = 20;
const _openings = 10;
const _time = 'Време е за лекарство';
final _saved = Directory('build/phone-probe');

Future<void> main(List<String> arguments) async {
  final options = PhoneOptions.parse(arguments);
  if (options == null) {
    stderr.write(_usage);
    exit(2);
  }
  try {
    final phone = await connectPhone(
      Sdk.find(),
      options.serial,
      allowEmulator: options.isEmulatorAllowed,
    );
    final version = await phone.shell('dumpsys package $probePackage');
    stdout.writeln(
      'Версия ${RegExp(r'versionName=(\S+)').firstMatch(version)?[1] ?? '–'}',
    );
    final session = _Session(ProbeApp(phone), options);
    exit(await session.run() ? 0 : 1);
  } on Failure catch (failure) {
    stderr.writeln('Провал: ${failure.message}');
    exit(1);
  }
}

class PhoneOptions {
  const PhoneOptions._(
    this.what,
    this.only,
    this.serial,
    this.next, {
    required this.isEmulatorAllowed,
  });

  static PhoneOptions? parse(List<String> arguments) {
    if (arguments.isEmpty ||
        !const {
          'auto',
          'with-me',
          'battery-end',
          'off',
        }.contains(arguments.first)) {
      return null;
    }
    final values = <String, String>{};
    var isEmulatorAllowed = false;
    for (var i = 1; i < arguments.length; i++) {
      if (arguments[i] == '--allow-emulator') {
        isEmulatorAllowed = true;
      } else if (const {
            '--only',
            '--serial',
            '--next',
          }.contains(arguments[i]) &&
          i + 1 < arguments.length) {
        values[arguments[i]] = arguments[++i];
      } else {
        return null;
      }
    }
    return PhoneOptions._(
      arguments.first,
      {...?values['--only']?.split(',').map((id) => id.trim())},
      values['--serial'],
      values['--next'],
      isEmulatorAllowed: isEmulatorAllowed,
    );
  }

  final String what;
  final Set<String> only;
  final String? serial;
  final String? next;
  final bool isEmulatorAllowed;
}

class _Session {
  _Session(this.app, this.options) : phone = app.phone;

  final ProbeApp app;
  final Phone phone;
  final PhoneOptions options;

  /// Резултатът по проба; провалена веднъж, остава провалена.
  final _results = <String, String>{};

  /// Какво трябва да се види в приложението, щом човек отключи телефона.
  final _expected = <Expected>[];

  /// Поредният номер на пробното име: „проба 7“.
  var _names = 0;

  Future<bool> run() async {
    if (options.what == 'battery-end') return _endBattery();
    await app.installHelper();
    try {
      switch (options.what) {
        case 'auto':
          await _auto();
        case 'with-me':
          await _withMe();
        default:
          await _check('ПТ1.5', _off);
      }
    } finally {
      try {
        await app.removeHelper();
      } on Failure catch (failure) {
        stderr.writeln(
          'Помощникът не се махна: ${failure.message} Изтрий от телефона '
          'приложението ${Phone.driver}.',
        );
      }
    }
    stdout.writeln('\nРезултати:');
    _results.forEach((id, result) => stdout.writeln('  $id: $result'));
    return _results.isNotEmpty &&
        _results.values.every((result) => !result.startsWith('провалена'));
  }

  Future<void> _check(String id, Future<void> Function() check) async {
    if (options.only.isNotEmpty && !options.only.contains(id)) return;
    stdout.writeln('\n$id');
    try {
      await check();
      _results.putIfAbsent(id, () => 'мина');
    } on Failure catch (failure) {
      _fail(id, failure.message);
    }
  }

  void _fail(String id, String why) {
    _results[id] = 'провалена: $why';
    stdout.writeln('  провал: $why');
  }

  /// Пробни имена със запомнени номера.
  Future<List<({String name, String intakeKey, int plannedAt})>> _rings({
    int count = 1,
    int every = 1,
    int first = 2,
    ({String path, int step})? stopAfter,
  }) async {
    Future<List<Planned>> send() => app.commands.testRings(
      count: count,
      everyMinutes: every,
      firstAfterMinutes: first,
      stopAfter: stopAfter,
    );
    late final List<Planned> planned;
    try {
      planned = await send();
    } on Failure catch (failure) {
      if (!failure.message.contains('testRingsWaiting')) rethrow;
      // Провалена проба е оставила чакащо напомняне. Махането му трие и
      // записите преди него, затова те не минават, вместо да се премълчат.
      for (final test in {for (final row in _expected) row.test}) {
        _fail(
          '$test, запис',
          'изтрит е след провалена проба; пусни пак с --only $test',
        );
      }
      await _removeRings();
      planned = await send();
    }
    return [
      for (final intake in planned)
        (
          name: 'проба ${++_names}',
          intakeKey: intake.intakeKey,
          plannedAt: intake.plannedAt,
        ),
    ];
  }

  Future<void> _removeRings() async {
    await removeTestRings(phone);
    _names = 0;
    _expected.clear();
  }

  Future<void> _expectTaken(String test, String name, int pressedAt) async =>
      _expected.add((
        test: test,
        name: name,
        times: [
          await app.localTime(pressedAt),
          await app.localTime(pressedAt + minuteMs),
        ],
      ));

  // Без човек

  Future<void> _auto() async {
    final wants = options.only;
    if (wants.isEmpty || wants.contains('ПТ1.1')) await _requireSilentMode();
    if (wants.isEmpty) await _requireBefore(18);
    if (wants.isEmpty || wants.contains('ПТ1.2')) await _requireShortScreen();
    if (wants.isEmpty || wants.contains('U1-времена')) {
      if (await phone.isLocked()) throw Failure('Отключи телефона.');
    }
    await app.reset();
    await _check('U1-времена', _times);
    await _check('ПТ1.7', _series);
    // Оттук нататък имената остават: записите им се гледат при отключване.
    await _removeRings();
    await _check('ПТ1.16', _update);
    await _check('ПТ1.2', _silence);
    for (var step = 1; step <= pressSteps; step++) {
      await _check('ПТ1.8', () => _stop(step));
    }
    await _check('ПТ1.12', _locked);
    await _check('ПТ1.9', _press);
    await _check('ПТ1.10', _noAnswer);
    _saveExpected();
    await _check('ПТ1.1', _silentMode);
    _saveExpected();
    stdout.writeln('\nЗаписаното се проверява в началото на „with-me“.');
  }

  /// Имената са всекидневни и „Днес“ показва само деня: след полунощ старите
  /// биха звънели пак, а записите им не биха се виждали.
  Future<void> _requireBefore(int hour) async {
    final time = await app.localTime(await phone.now());
    if (int.parse(time.split(':').first) >= hour) {
      throw Failure('Пусни го преди $hour часа, за да свърши преди полунощ.');
    }
  }

  Future<void> _requireSilentMode() async {
    final ringer = await phone.shell('settings get global mode_ringer');
    final zen = await phone.shell('settings get global zen_mode');
    if (ringer.trim() == '2' && zen.trim() == '0') {
      throw Failure('Включи тих режим и пусни пак.');
    }
  }

  /// ПТ1.2 чака екранът да изгасне сам.
  Future<void> _requireShortScreen() async {
    final time = await phone.shell('settings get system screen_off_timeout');
    if ((int.tryParse(time.trim()) ?? 0) > minuteMs) {
      throw Failure('Настрой екрана да изгасва до 1 минута и пусни пак.');
    }
  }

  /// Първият екран е до 3 секунди, с едно и със 100 имена (NFR3.1).
  Future<void> _times() async {
    for (final names in [1, 100]) {
      await _removeRings();
      // Далеч напред: нищо не звъни, докато се мери.
      await _rings(count: names, every: 5, first: 600);
      final times = <int>[];
      for (var i = 0; i < _openings; i++) {
        await leaveApp(phone);
        await killInBackground(phone);
        final since = await phone.now();
        await app.open();
        times.add(
          await waitFor('първият екран', const Duration(seconds: 20), () async {
            return measured(
              await app.logSince(since),
              'FIRST_SCREEN',
            ).firstOrNull;
          }),
        );
      }
      await leaveApp(phone);
      stdout.writeln('  имена $names: ${times.join(', ')} ms');
      final slow = times.where((time) => time > 3000).length;
      if (slow > 0) throw Failure('$slow от $_openings са над 3000 ms.');
    }
    await _mapRead();
  }

  /// Картата с 3000 приема се чете от нов процес, когато дойде часът. Времето
  /// се записва в `docs/phone-tests.md` (NFR4.4).
  Future<void> _mapRead() async {
    await _removeRings();
    final planned = await _rings(count: 100, every: 5, first: 3);
    await leaveApp(phone);
    await killInBackground(phone);
    final since = await phone.now();
    await app.ringsAt(planned.first.plannedAt);
    await app.take();
    await app.quiet();
    stdout.writeln(
      '  карта с 3000 приема: '
      '${checkTimes(await app.logSince(since), 'MAP_READ', 2000)}',
    );
    await _removeRings();
  }

  Future<void> _series() => _dart([
    'tool/phone_probe.dart', '--count', '12', '--every', '5', //
    '--serial', phone.serial,
  ], 'Серията');

  Future<void> _dart(List<String> arguments, String what) async {
    final process = await Process.start(
      Platform.resolvedExecutable,
      arguments,
      mode: ProcessStartMode.inheritStdio,
    );
    if (await process.exitCode != 0) throw Failure('$what не мина.');
  }

  Future<String> _nextVersion() async {
    if (options.next case final next?) return next;
    await _dart(['tool/install_probe.dart', '--build-only'], 'Сглобяването');
    return _newestApk();
  }

  String _newestApk() {
    final files = [
      for (final file in Directory('build/phone-apk').listSync())
        if (file.path.endsWith('.apk')) file.path.replaceAll(r'\', '/'),
    ];
    if (files.isEmpty) throw Failure('Няма пазен файл в build/phone-apk/.');
    files.sort(
      (a, b) =>
          File(a).lastModifiedSync().compareTo(File(b).lastModifiedSync()),
    );
    return files.last;
  }

  /// Звъни след обновяване 10 минути по-рано, без отваряне; старият запис се
  /// сравнява, щом човек отключи.
  Future<void> _update() async {
    final before = (await _rings()).single;
    await app.turnOff();
    await app.ringsAt(before.plannedAt);
    await _expectTaken('ПТ1.16', before.name, await app.take());
    await app.quiet();

    final next = await _nextVersion();
    Future<String?> code() async =>
        RegExp(r'versionCode=(\d+)')
            .firstMatch(await phone.shell('dumpsys package $probePackage'))?[1];
    final old = await code();
    final after = (await _rings(first: 10)).single;
    await phone.install(next);
    expectThat(await code() != old, 'Новата версия не е сложена.');
    await app.turnOff();
    await app.ringsAt(after.plannedAt);
    await _expectTaken('ПТ1.16', after.name, await app.take());
    await app.quiet();
  }

  /// „Спри звука“: прозорецът и екранът изгасват, а след 5 минути звъни пак.
  Future<void> _silence() async {
    final planned = (await _rings()).single;
    await app.turnOff();
    await app.ringsAt(planned.plannedAt);
    await app.see('Спри звука');
    final silencedAt = await phone.now();
    await app.tap('Спри звука');
    await app.quiet();
    await waitFor(
      'затваряне на прозореца и изгасване на екрана',
      const Duration(seconds: 120),
      () async => await app.isScreenOn() ? null : true,
    );
    final again = await app.ringsAt(silencedAt + 5 * minuteMs - 2000);
    stdout.writeln('  пак след ${(again - silencedAt) ~/ 1000} секунди');
    await waitFor(
      'светване на екрана',
      const Duration(seconds: 10),
      () async => await app.isScreenOn() ? true : null,
    );
    for (final text in [_time, planned.name, 'Взех', 'Спри звука']) {
      await app.see(text);
    }
    await _expectTaken('ПТ1.2', planned.name, await app.take());
    await app.quiet();
  }

  Future<void> _stop(int step) async {
    final planned = (await _rings(stopAfter: (path: 'press', step: step)))
        .single;
    await app.turnOff();
    await app.ringsAt(planned.plannedAt);
    final pressedAt = await app.take();
    await app.waitForDeathSince(pressedAt);
    await app.quiet();
    expectThat(await nextAlarm(phone) != null, 'Няма насрочено събуждане.');
    await _expectTaken('ПТ1.8', planned.name, pressedAt);
    stdout.writeln('  стъпка $step: процесът спря, събуждането е насрочено');
  }

  /// „Взех“ на заключен телефон, после опит да се отвори приложението.
  Future<void> _locked() async {
    final planned = (await _rings()).single;
    await app.turnOff();
    await app.ringsAt(planned.plannedAt);
    final pressedAt = await app.take();
    await app.see('Взето', timeout: const Duration(seconds: 8));
    await app.see('Телефонът остава заключен');
    await _expectTaken('ПТ1.12', planned.name, pressedAt);
    await Future<void>.delayed(const Duration(seconds: 12));
    await phone.shell('input keyevent KEYCODE_WAKEUP');
    await app.open();
    await Future<void>.delayed(const Duration(seconds: 3));
    expectThat(
      await phone.isLocked(),
      'Приложението се отвори без отключване.',
    );
    final screen = await app.screen();
    for (final text in ['проба', 'взето в', 'Днес']) {
      expectThat(
        Phone.find(screen, text) == null,
        'На заключен телефон се вижда „$text“.',
      );
    }
  }

  Future<void> _press() async {
    final all = await _rings(count: _presses, every: 2, first: 2);
    final times = <int>[];
    for (final planned in all) {
      await app.turnOff();
      await killInBackground(phone);
      await app.ringsAt(planned.plannedAt);
      final pressedAt = await app.take();
      times.add(
        await waitFor(
          'запис на „Взех“',
          const Duration(seconds: 20),
          () async => measured(
            await app.logSince(pressedAt),
            'PRESS_SAVED',
          ).firstOrNull,
        ),
      );
      await app.quiet();
      await _expectTaken('ПТ1.9', planned.name, pressedAt);
      await Future<void>.delayed(const Duration(seconds: 12));
    }
    stdout.writeln('  ${times.join(', ')} ms');
    final slow = times.where((time) => time > 2000).length;
    if (slow > 0) throw Failure('$slow от $_presses са над 2000 ms.');
  }

  Future<void> _noAnswer() async {
    final planned = (await _rings()).single;
    await app.turnOff();
    final spans = await app.listenUntil(
      planned.plannedAt + limitMs + 3 * minuteMs,
    );
    for (final span in spans) {
      final to = span.to;
      stdout.writeln(
        '  ${await app.localTime(span.from)}, '
        '${to == null ? 'не спря' : '${(to - span.from) ~/ 1000} секунди'}',
      );
    }
    final problems = attemptProblems(spans, planned.plannedAt);
    if (problems.isNotEmpty) throw Failure(problems.join(' '));
    _expected.add((test: 'ПТ1.10', name: planned.name, times: const []));
  }

  /// Цял час без нито една команда към телефона, после звънене с човек.
  Future<void> _silentMode() async {
    await _requireSilentMode();
    final planned = (await _rings(first: 61)).single;
    await app.turnOff();
    final time = await app.localTime(planned.plannedAt);
    sayNow(
      'Бъди до телефона в $time. Не го пипай дотогава. Гледай екрана и '
      'слушай, без да натискаш нищо.',
    );
    await app.ringsAt(planned.plannedAt);
    expectThat(await phone.vibrates(), 'Не вибрира.');
    expectThat(await phone.isLocked(), 'Телефонът е отключен.');
    await app.see(_time);
    await app.see(planned.name);
    await _requireSilentMode();
    // Човекът има време да чуе и да види; въпросът идва след „Взех“, за да не
    // свърши звъненето, докато се чака отговор.
    await Future<void>.delayed(const Duration(seconds: 15));
    await _expectTaken('ПТ1.1', planned.name, await app.take());
    await app.quiet();
    _confirm(
      'ПТ1.1',
      'Чу ли звука, усети ли вибрацията и видя ли на заключения екран часа и '
          '„${planned.name}“?',
    );
  }

  /// Това, което само човек може да каже. Без терминал пита агентът.
  void _confirm(String id, String question) {
    if (!stdin.hasTerminal) {
      _results[id] = 'чака отговор от човек: $question';
      return;
    }
    sayNow('$question (д/н)');
    final answer = stdin.readLineSync(encoding: utf8)?.trim().toLowerCase();
    if (answer != 'д' && answer != 'да') throw Failure('Човекът каза „не“.');
  }

  File get _expectedFile => File('${_saved.path}/expected.json');

  void _saveExpected() => _expectedFile
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode([
        for (final row in _expected)
          {'test': row.test, 'name': row.name, 'times': row.times},
      ]),
    );

  // С човек

  Future<void> _withMe() async {
    if (options.only.isEmpty) {
      await _requireBefore(22);
      await _recorded();
    }
    await _restart();
    await _check('ПТ1.14', _dayAhead);
    await _check('ПТ1.11', _clockMoved);
    await _firstInstall();
  }

  /// Записите от „auto“: всеки отговор точно веднъж и в своя час.
  Future<void> _recorded() async {
    if (!_expectedFile.existsSync() ||
        DateTime.now().day != _expectedFile.lastModifiedSync().day) {
      throw Failure('Първо пусни „auto“ същия ден.');
    }
    final expected = <Expected>[
      for (final row in (jsonDecode(
        _expectedFile.readAsStringSync(),
      ) as List).cast<Map<String, dynamic>>())
        (
          test: row['test'] as String,
          name: row['name'] as String,
          times: (row['times'] as List).cast<String>(),
        ),
    ];
    if (expected.isEmpty) throw Failure('„auto“ не е оставил записи.');
    final tests = {for (final row in expected) row.test};
    stdout.writeln('\nЗаписаното от ${tests.join(', ')}');
    try {
      final found = await app.entries({for (final row in expected) row.name});
      final problems = entryProblems(expected, found);
      for (final test in tests) {
        final own = problems.where((text) => text.startsWith('$test, '));
        if (own.isEmpty) {
          _results['$test, запис'] = 'мина';
        } else {
          _fail('$test, запис', own.join(' '));
        }
      }
    } on Failure catch (failure) {
      _fail('записаното от „auto“', failure.message);
    }
  }

  /// Един рестарт за три напомняния: преди отключване, 10 минути след рестарта
  /// и по време на разговор.
  Future<void> _restart() async {
    const tests = {'ПТ1.3', 'ПТ1.4', 'ПТ1.6'};
    if (options.only.isNotEmpty && options.only.intersection(tests).isEmpty) {
      return;
    }
    late final List<({String name, String intakeKey, int plannedAt})> all;
    try {
      await _removeRings();
      all = await _rings(count: 3, every: 5, first: 6);
      sayNow('Не пипай телефона: рестартира се. Ще ти кажа кога да отключиш.');
      await phone.reboot();
    } on Failure catch (failure) {
      for (final id in tests) {
        _fail(id, 'рестартът не стана: ${failure.message}');
      }
      return;
    }
    final [early, late, inCall] = all;
    await _check('ПТ1.4', () => _beforeUnlock(early.plannedAt));
    // Отключването е нужно за следващите две, и когато тази се провали.
    try {
      await app.waitUnlocked();
      await app.take();
      await app.quiet();
    } on Failure catch (failure) {
      _fail('ПТ1.4', 'след отключването: ${failure.message}');
    }
    await _check('ПТ1.3', () async {
      sayNow('Не отваряй приложението. Имаш около 3 минути почивка.');
      await app.ringsAt(late.plannedAt);
      await app.take();
      await app.quiet();
    });
    await _check('ПТ1.6', () => _call(inCall.plannedAt, inCall.name));
  }

  Future<void> _beforeUnlock(int plannedAt) async {
    final hour = await app.localTime(plannedAt);
    await app.ringsAt(plannedAt);
    expectThat(
      !await phone.unlockedSinceBoot(),
      'Телефонът е отключен преди звъненето.',
    );
    await app.see(hour);
    for (final text in [_time, 'Отключи, за да видиш и да отговориш.']) {
      await app.see(text);
    }
    final shown = Phone.describe(await app.screen());
    final notice = await phone.notifications(probePackage);
    for (final text in ['Взех', 'проба']) {
      expectThat(
        !shown.contains(text) && !notice.contains(text),
        'Преди отключване се вижда „$text“.',
      );
    }
  }

  Future<bool> _isInCall() async =>
      RegExp(r'Actual mode = MODE_(IN_CALL|IN_COMMUNICATION)')
          .hasMatch(await phone.shell('dumpsys audio'));

  Future<void> _call(int plannedAt, String name) async {
    final time = await app.localTime(plannedAt);
    sayNow('Обади се от друг телефон и вдигни преди $time. Не затваряй.');
    final left = plannedAt - await phone.now();
    expectThat(left > 0, 'Часът мина, преди обаждането.');
    await waitFor(
      'разговор преди часа',
      Duration(milliseconds: left),
      () async => await _isInCall() ? true : null,
    );
    final rest = plannedAt + minuteMs - await phone.now();
    await waitFor(
      'вибрация в разговора',
      Duration(milliseconds: rest),
      () async {
        expectThat(!await phone.alarmSounds(), 'Звукът тръгна в разговора.');
        return await phone.vibrates() ? true : null;
      },
    );
    await waitFor(
      'напомнянето в разговора',
      const Duration(seconds: 20),
      () async {
        final notice = await phone.notifications(probePackage);
        return notice.contains(_time) ||
                Phone.find(await app.screen(), _time) != null
            ? true
            : null;
      },
    );
    expectThat(await _isInCall(), 'Разговорът свърши твърде рано.');
    sayNow('Затвори разговора.');
    await waitFor('край на разговора', const Duration(minutes: 5), () async {
      final isOver = !await _isInCall();
      if (!isOver) {
        expectThat(!await phone.alarmSounds(), 'Звукът тръгна в разговора.');
      }
      return isOver ? true : null;
    });
    await waitFor(
      'звук до 60 секунди след разговора',
      const Duration(seconds: 60),
      () async => await phone.alarmSounds() ? true : null,
    );
    await app.take();
    await app.quiet();
  }

  /// С колко часовникът на телефона е напред спрямо лаптопа.
  Future<int> _ahead() async =>
      await phone.now() - DateTime.now().millisecondsSinceEpoch;

  /// Датата е с ден напред, границата минава и датата се връща (ПТ1.14).
  Future<void> _dayAhead() async {
    await app.waitUnlocked();
    // Иначе утрешните приеми на старите имена биха звъннали при смяната.
    await _removeRings();
    final usual = await _ahead();
    final planned = (await _rings(first: 10)).single;
    sayNow('Изключи автоматичния час и сложи утрешната дата.');
    await waitFor(
      'дата с ден напред',
      const Duration(minutes: 4),
      () async => await _ahead() - usual > 20 * limitMs ? true : null,
    );
    await waitFor(
      '„Няма отговор“ за изтеклия прием',
      const Duration(seconds: 90),
      () async =>
          (await phone.notifications(probePackage)).contains('Няма отговор')
          ? true
          : null,
    );
    sayNow('Върни днешната дата. Автоматичния час остави изключен.');
    await waitFor(
      'днешната дата',
      const Duration(minutes: 4),
      () async => (await _ahead() - usual).abs() < 5 * minuteMs ? true : null,
    );
    await app.ringsAt(planned.plannedAt);
    await app.take();
    await app.quiet();
    final entries =
        (await app.entries({planned.name}))[planned.name] ?? const [];
    expectThat(
      entries.where((text) => text.startsWith('Няма отговор')).length == 1 &&
          entries.where((text) => text.startsWith('Взето')).length == 1,
      'Записано е: ${entries.join(', ')}.',
    );
  }

  /// Часовникът отива до 3 минути преди напомнянето и се връща (ПТ1.11).
  Future<void> _clockMoved() async {
    await app.waitUnlocked();
    await _removeRings();
    final usual = await _ahead();
    final planned = (await _rings(first: 120)).single;
    await leaveApp(phone);
    final target = await app.localTime(planned.plannedAt - 3 * minuteMs);
    sayNow('Нагласи часа на $target. Не отваряй приложението.');
    await waitFor('преместен час', const Duration(minutes: 5), () async {
      final left = planned.plannedAt - await phone.now();
      expectThat(left > 0, 'Часът на напомнянето е прескочен.');
      return left <= 5 * minuteMs ? true : null;
    });
    await app.ringsAt(planned.plannedAt);
    await app.take();
    await app.quiet();
    sayNow('Включи пак автоматичния час.');
    await waitFor(
      'върнат час',
      const Duration(minutes: 5),
      () async => (await _ahead() - usual).abs() < 5 * minuteMs ? true : null,
    );
    // Android съобщава за смяната и Dart прави новата карта до минута.
    final spans = await app.listenUntil(await phone.now() + 90 * 1000);
    expectThat(spans.isEmpty, 'След връщането звънна пак.');
    final again = alarmTimes(
      await phone.shell('dumpsys alarm'),
      probePackage,
    ).where((moment) => (moment - planned.plannedAt).abs() < limitMs);
    expectThat(again.isEmpty, 'Насрочено е второ звънене за същия прием.');
  }

  /// Ново инсталиране и целият път с екранен четец; после започва батерията.
  Future<void> _firstInstall() async {
    const tests = {'ПТ1.13', 'U1-четец', 'ПТ1.15'};
    if (options.only.isNotEmpty && options.only.intersection(tests).isEmpty) {
      return;
    }
    try {
      final apk = options.next ?? _newestApk();
      await phone.uninstall(probePackage);
      await phone.install(apk);
    } on Failure catch (failure) {
      for (final id in tests) {
        _fail(id, failure.message);
      }
      return;
    }
    var pressedAt = 0;
    await _check('ПТ1.13', () async {
      sayNow(
        'Отвори „Камбанка“, натисни „Започни“ и дай разрешенията. После включи '
        'екранния четец, въведи „Примерол“ с час след 5 минути, запази и '
        'заключи телефона.',
      );
      // Помощникът спира екранния четец, докато чете, затова тук не се вика.
      final next = await waitFor(
        'насрочено напомняне',
        const Duration(minutes: 12),
        () => nextAlarm(phone),
      );
      await app.ringsAt(next);
      sayNow('Натисни „Взех“ с екранния четец.');
      final since = await phone.now();
      await waitFor(
        'запис на „Взех“',
        const Duration(minutes: 2),
        () async =>
            measured(await app.logSince(since), 'PRESS_SAVED').firstOrNull,
      );
      pressedAt = await phone.now();
      await app.quiet();
      _confirm(
        'ПТ1.13',
        'Искаха ли се само разрешенията от екрана „За да звъни винаги“?',
      );
      _confirm('ПТ1.13', 'Стигат ли се часът и „Запази“ с една ръка?');
    });
    await _check('U1-четец', () async {
      expectThat(pressedAt > 0, 'Пътят не стигна до „Взех“.');
      _confirm(
        'U1-четец',
        'Каза ли четецът името на всеки бутон и поле, и стана ли всичко без гледане?',
      );
    });
    if (pressedAt == 0) {
      return _fail('ПТ1.15', 'измерването не започна, защото няма „Взех“.');
    }
    await _startBattery(pressedAt);
  }

  // Батерия

  Future<void> _startBattery(int pressedAt) async {
    final stats = await phone.shell('dumpsys batterystats $probePackage');
    _file('battery-start').writeAsStringSync(
      jsonEncode({
        'startedAt': await phone.now(),
        'usedMah': batteryUse(stats, await _uid())?.used ?? 0,
        'countedSince': _countedSince(stats),
      }),
    );
    // Десет минути отгоре: измерването започва малко след „Взех“.
    final from = await app.localTime(pressedAt + 23 * limitMs + 10 * minuteMs);
    final to = await app.localTime(pressedAt + 24 * limitMs - 15 * minuteMs);
    _results['ПТ1.15'] = 'започна';
    sayNow(
      'Изключи четеца, извади кабела и изключи безжичното отстраняване на '
      'грешки. Не зареждай телефона. Свържи го утре между $from и $to. Готово '
      'за днес.',
    );
  }

  Future<int> _uid() async {
    final package = await phone.shell('dumpsys package $probePackage');
    final uid = RegExp(r'\b(?:userId|appId)=(\d+)').firstMatch(package)?[1];
    if (uid == null) throw Failure('Пробната версия не е на телефона.');
    return int.parse(uid);
  }

  Future<bool> _endBattery() async {
    final file = _file('battery-start');
    if (!file.existsSync()) throw Failure('Измерването не е започвано.');
    final start = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final hours = (await phone.now() - (start['startedAt'] as int)) / limitMs;
    final stats = await phone.shell('dumpsys batterystats $probePackage');
    _file('battery').writeAsStringSync(stats);
    final use = batteryUse(stats, await _uid());
    if (use == null) {
      throw Failure(
        'Разходът не се чете. Отчетът е в ${_file('battery').path}, а '
        'процентът се вижда и в настройките на батерията.',
      );
    }
    final isSameCount = start['countedSince'] == _countedSince(stats);
    final perDay = batteryPerDay(
      before: isSameCount ? (start['usedMah'] as num).toDouble() : 0,
      after: use.used,
      capacity: use.capacity,
      hours: hours,
    );
    stdout.writeln(
      'ПТ1.15: ${hours.toStringAsFixed(1)} часа, за 24 часа '
      '${perDay.toStringAsFixed(2)}% от батерията.',
    );
    if (hours < 23) throw Failure('Измерването е под 23 часа.');
    return perDay <= 1;
  }

  /// Откога телефонът води сметката си; след зареждане я започва наново.
  static String? _countedSince(String stats) =>
      RegExp(r'[Ss]tart clock time: (\S+)').firstMatch(stats)?[1];

  // Изключен телефон

  /// Едно изключване за двата случая от ПТ1.5: при включването единият прием е
  /// отпреди 3 часа, а другият отпреди 30 минути.
  Future<void> _off() async {
    await _requireBefore(20);
    await app.reset();
    final [old, recent] = await _rings(count: 2, every: 150, first: 5);
    final from = await app.localTime(old.plannedAt + 3 * limitMs);
    final to = await app.localTime(recent.plannedAt + 50 * minuteMs);
    sayNow(
      'Изключи телефона сега, с кабела. Включи го между $from и $to и не го '
      'отключвай, докато не звънне.',
    );
    await waitFor('изключване', const Duration(minutes: 4), () async {
      final now = await _nowOrNull();
      if (now == null) return true;
      expectThat(now < old.plannedAt, 'Телефонът не е изключен навреме.');
      return null;
    });
    final now = await waitFor(
      'включване',
      const Duration(hours: 4),
      _nowOrNull,
    );
    expectThat(
      now >= old.plannedAt + 3 * limitMs &&
          now < recent.plannedAt + 55 * minuteMs,
      'Телефонът е включен извън уговорения час.',
    );
    await waitFor(
      'звук веднага след включването',
      const Duration(minutes: 3),
      () async => await phone.alarmSounds() ? true : null,
    );
    await app.waitUnlocked();
    final pressedAt = await app.take();
    await app.quiet();
    await waitFor(
      'едно тихо известие за пропуснатия прием',
      const Duration(seconds: 90),
      () async =>
          (await phone.notifications(probePackage))
              .contains('Няма отговор за 1 прием')
          ? true
          : null,
    );
    await _expectTaken('ПТ1.5', recent.name, pressedAt);
    _expected.add((test: 'ПТ1.5', name: old.name, times: const []));
    final problems = entryProblems(
      _expected,
      await app.entries({old.name, recent.name}),
    );
    if (problems.isNotEmpty) throw Failure(problems.join(' '));
    await _removeRings();
  }

  /// Часът на телефона или null, докато го няма.
  Future<int?> _nowOrNull() async {
    try {
      return await phone.now();
    } on Failure {
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// Колко е изразходило приложението с този номер и колко събира батерията, в
/// mAh, според `dumpsys batterystats`.
({double used, double capacity})? batteryUse(String stats, int uid) {
  final capacity = RegExp(r'Capacity: ([\d.]+)').firstMatch(stats)?[1];
  final used = RegExp('\\b[Uu][Ii][Dd] u0a${uid - 10000}: ([\\d.]+)')
      .firstMatch(stats)?[1];
  if (capacity == null || used == null) return null;
  return (used: double.parse(used), capacity: double.parse(capacity));
}

/// Процент от батерията за 24 часа. Сметката на телефона не се нулира от нас;
/// когато той сам я е започнал наново след зареждане, важи само новата.
double batteryPerDay({
  required double before,
  required double after,
  required double capacity,
  required double hours,
}) {
  final used = after >= before ? after - before : after;
  return 100 * used / capacity * 24 / hours;
}

File _file(String name) {
  _saved.createSync(recursive: true);
  return File('${_saved.path}/$name.txt');
}
