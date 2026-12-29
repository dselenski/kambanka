import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_ports.dart';
import '../reminders/reminders.dart';
import 'home_rows.dart';

/// Връзките с телефона и логиката. Дава ги `createKambankaApp`.
final portsProvider = Provider<AppPorts>(
  (ref) => throw StateError('Връзките се дават при пускане.'),
);
final remindersProvider = Provider<Reminders>(
  (ref) => throw StateError('Логиката се дава при пускане.'),
);

/// Какво знае логиката в момента.
final remindersStateProvider =
    NotifierProvider<RemindersStateNotifier, RemindersState>(
      RemindersStateNotifier.new,
    );

class RemindersStateNotifier extends Notifier<RemindersState> {
  @override
  RemindersState build() {
    final reminders = ref.watch(remindersProvider);
    final changes = reminders.changes.listen((next) => state = next);
    ref.onDispose(changes.cancel);
    return reminders.state;
  }
}

/// Сегашният момент за екраните.
/// Сменя се всяка минута, при опит и при промяна в записа, докато приложението
/// се вижда.
final nowProvider = NotifierProvider<NowNotifier, int>(NowNotifier.new);

class NowNotifier extends Notifier<int> {
  static const _minute = 60 * 1000;

  Timer? _next;

  @override
  int build() {
    ref.onDispose(stop);
    ref.listen(remindersStateProvider, (_, _) {
      if (_next != null) start();
    });
    return ref.watch(portsProvider).clock.now();
  }

  void start() {
    stop();
    final now = ref.read(portsProvider).clock.now();
    state = now;
    _next = Timer(Duration(milliseconds: _nextChange(now) - now), start);
  }

  /// Новата минута или опит преди нея: след „Спри звука“ опитите може да са по
  /// средата на минутата.
  int _nextChange(int now) {
    final nextMinute = now - now % _minute + _minute;
    final record = ref.read(remindersStateProvider).record;
    if (record == null) return nextMinute;
    final offsetAt = ref.read(portsProvider).clock.offsetSecondsAt;
    return [
      nextMinute,
      for (final row in HomeRows(record, now, offsetAt).waiting) ?row.at,
    ].reduce(min);
  }

  void stop() {
    _next?.cancel();
    _next = null;
  }
}

/// Трите разрешения, без които не звъни или не се вижда (BR7.1), по реда на
/// стъпките. Имената им са от К4.
enum PermissionKind { notifications, exactAlarm, fullScreen, autoStart }

/// Какво знае телефонът за пускането след рестарт. Дали настройката е включена,
/// Android не казва.
typedef AutoStart = ({bool isReady, bool isMissed, bool isHonor});

/// Дадените разрешения. Непознатото не е дадено (BR7.3).
final class Permissions {
  const Permissions(this._granted, {this.autoStart, this.returnedFrom});

  final Set<PermissionKind> _granted;

  /// null, когато няма какво да се иска от човека.
  final AutoStart? autoStart;

  /// Настройката, от която човекът току-що се връща.
  final PermissionKind? returnedFrom;

  bool has(PermissionKind kind) => kind == PermissionKind.autoStart
      ? autoStart?.isReady ?? true
      : _granted.contains(kind);

  PermissionKind? get firstMissing =>
      PermissionKind.values.where((kind) => !has(kind)).firstOrNull;

  /// Редовете на екран 4: „Напомняне на цял екран“ само когато не е дадено, а
  /// „Работа на заден план“ само когато телефонът има такава настройка.
  List<PermissionKind> get shown => [
    for (final kind in PermissionKind.values)
      if (switch (kind) {
        PermissionKind.fullScreen => !has(kind),
        PermissionKind.autoStart => autoStart != null,
        _ => true,
      })
        kind,
  ];
}

/// null, докато телефонът още не е отговорил.
final permissionsProvider = NotifierProvider<PermissionsNotifier, Permissions?>(
  PermissionsNotifier.new,
);

class PermissionsNotifier extends Notifier<Permissions?> {
  PermissionKind? _opened;

  @override
  Permissions? build() => null;

  Future<void> refresh() async {
    var granted = const <PermissionKind>{};
    AutoStart? autoStart;
    await callPhone(ref, 'phoneState', const {}, (answer) {
      final items = answer['permissions']! as List<Object?>;
      for (final item in items) {
        if (item case {'kind': 'autoStart', 'state': final String state}) {
          autoStart = (
            isReady: state == 'ok',
            isMissed: state == 'blocked',
            isHonor: (item as JsonMap)['guide'] == 'honor',
          );
        }
      }
      final states = {
        for (final item in items)
          if (item case {
            'kind': final String kind,
            'state': final String state,
          })
            kind: state,
      };
      granted = {
        for (final kind in PermissionKind.values)
          if (states[kind.name] == 'ok') kind,
      };
    });
    if (!ref.mounted) return;
    state = Permissions(granted, autoStart: autoStart, returnedFrom: _opened);
  }

  /// Отваря настройката на разрешението. Когато телефонът я няма, Kotlin сам
  /// отваря общите настройки на приложението.
  Future<void> openSetting(PermissionKind kind) =>
      callPhone(ref, 'openSetting', {'kind': kind.name}, (answer) {
        if (answer['result'] != 'opened') {
          throw StateError('Настройката не се отвори.');
        }
        _opened = kind;
        ref.read(openingProvider.notifier).stayOnPermissions();
      });

  /// Човекът казва, че е включил пускането след рестарт: телефонът не го
  /// показва на приложението.
  Future<void> confirmAutoStart() async {
    await callPhone(ref, 'confirmSetting', {
      'kind': PermissionKind.autoStart.name,
    }, (_) {});
    await refresh();
  }
}

/// Дали вече се знае кой екран да се отвори.
final isReadyProvider = Provider<bool>((ref) {
  final state = ref.watch(remindersStateProvider);
  // Провал преди първото четене също има какво да покаже.
  if (state.isUnreadable || !state.isLoaded) {
    return state.isUnreadable || state.mapProblem != null;
  }
  return ref.watch(permissionsProvider) != null;
});

/// Извикване от екран. Провалът остава в дневника за грешки, а екранът показва
/// каквото знае и може да опита пак.
Future<void> callPhone(
  Ref ref,
  String method,
  JsonMap arguments,
  void Function(JsonMap answer) read,
) async {
  final reminders = ref.read(remindersProvider);
  try {
    read(await ref.read(portsProvider).phone.call(method, arguments));
  } catch (error) {
    await reminders.reportError(error, place: 'screens');
  }
}

/// Отваря напомнянето на чакащ прием (К4).
final reminderOpenerProvider = Provider(ReminderOpener.new);

class ReminderOpener {
  const ReminderOpener(this._ref);

  final Ref _ref;

  Future<void> open(String intakeKey) async {
    var isOpened = false;
    await callPhone(_ref, 'openReminder', {
      'intakeKey': intakeKey,
    }, (answer) => isOpened = answer['result'] == 'opened');
    // Приемът вече не чака: редът се оправя от новите натискания.
    if (!isOpened) await _ref.read(remindersProvider).open();
  }
}

/// Докъде е стигнал човекът при това отваряне на приложението.
typedef Opening = ({
  bool hasStarted,
  bool skipsPermissions,

  /// Минал е през настройка и първо вижда, че всичко е готово.
  bool staysOnPermissions,
});

final openingProvider = NotifierProvider<OpeningNotifier, Opening>(
  OpeningNotifier.new,
);

class OpeningNotifier extends Notifier<Opening> {
  static const Opening _fresh = (
    hasStarted: false,
    skipsPermissions: false,
    staysOnPermissions: false,
  );

  @override
  Opening build() => _fresh;

  /// „Започни“ на екран 3.
  void start() => state = (
    hasStarted: true,
    skipsPermissions: false,
    staysOnPermissions: false,
  );

  void stayOnPermissions() => state = (
    hasStarted: state.hasStarted,
    skipsPermissions: state.skipsPermissions,
    staysOnPermissions: true,
  );

  /// „По-късно“ или „Продължи“ на екран 4; важи до следващото отваряне (BR7.2).
  void skipPermissions() => state = (
    hasStarted: state.hasStarted,
    skipsPermissions: true,
    staysOnPermissions: false,
  );

  /// Ново отваряне или „Назад“ към екран 3.
  void reset() => state = _fresh;
}
