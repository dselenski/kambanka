import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../app_ports.dart';
import '../l10n/app_localizations.dart';
import '../reminders/reminders.dart';
import 'home_screen.dart';
import 'name_time_screen.dart';
import 'permissions_screen.dart';
import 'providers.dart';
import 'start_screen.dart';
import 'theme.dart';

/// Цялото приложение с екрани 1, 3, 4 и 10. Ключовете на бутоните и редовете са
/// в `contracts/README.md`, раздел „Ключове в екраните“.
///
/// [reminders] е логиката, която вече отговаря на Ringer; без нея се прави нова.
Widget createKambankaApp(AppPorts ports, {Reminders? reminders}) =>
    ProviderScope(
      overrides: [
        portsProvider.overrideWithValue(ports),
        remindersProvider.overrideWithValue(
          reminders ?? createReminders(ports),
        ),
      ],
      child: const _KambankaApp(),
    );

/// Следи кога приложението се вижда. Ringer пуска същия код и без екран, а
/// тогава отваряне няма.
class _KambankaApp extends ConsumerStatefulWidget {
  const _KambankaApp();

  @override
  ConsumerState<_KambankaApp> createState() => _KambankaAppState();
}

class _KambankaAppState extends ConsumerState<_KambankaApp>
    with WidgetsBindingObserver {
  bool _isVisible = false;

  /// Номерът на отварянето: с нов номер екраните започват отначало.
  int _opening = 0;

  /// Докато се чете, стои началният екран на Android, а не празен.
  bool _isDeferred = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.deferFirstFrame();
    binding.addObserver(this);
    binding.addPostFrameCallback((_) => _checkVisibility());
    ref.listenManual(isReadyProvider, (_, isReady) {
      if (isReady) _allowFrames();
    }, fireImmediately: true);
    // Дали телефонът е пуснал приложението след рестарт, се разбира чак след
    // две минути, а дотогава то може вече да е отворено.
    ref.listenManual(nowProvider, (_, _) {
      ref.read(permissionsProvider.notifier).refresh();
    });
  }

  void _allowFrames() {
    if (!_isDeferred) return;
    _isDeferred = false;
    WidgetsBinding.instance.allowFirstFrame();
  }

  @override
  void dispose() {
    _allowFrames();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() => _checkVisibility();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      // Екранът е затворен: следващото показване е ново отваряне.
      ref.read(openingProvider.notifier).reset();
      setState(() => _opening++);
    }
    _checkVisibility();
  }

  void _checkVisibility() {
    if (!mounted) return;
    final isVisible =
        !View.of(context).physicalSize.isEmpty &&
        switch (WidgetsBinding.instance.lifecycleState) {
          null ||
          AppLifecycleState.resumed ||
          AppLifecycleState.inactive => true,
          _ => false,
        };
    if (isVisible == _isVisible) return;
    _isVisible = isVisible;
    if (isVisible) {
      ref.read(remindersProvider).open();
      ref.read(permissionsProvider.notifier).refresh();
      ref.read(nowProvider.notifier).start();
    } else {
      ref.read(nowProvider.notifier).stop();
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    key: ValueKey(_opening),
    onGenerateTitle: (context) => AppLocalizations.of(context).appName,
    debugShowCheckedModeBanner: false,
    theme: lightTheme,
    darkTheme: darkTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (_, child) =>
        MediaQuery.withClampedTextScaling(maxScaleFactor: 2, child: child!),
    home: const _FirstScreen(),
  );
}

/// Кой екран се отваря, по таблицата от `frontend-components.md`.
class _FirstScreen extends ConsumerWidget {
  const _FirstScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(isReadyProvider)) return const Scaffold();
    final state = ref.watch(remindersStateProvider);
    final permissions = ref.watch(permissionsProvider);
    final opening = ref.watch(openingProvider);
    final hasNames = state.record?.names.isNotEmpty ?? false;

    // Записът не се чете: първо това, а не въвеждане.
    if (!state.isLoaded || state.isUnreadable || permissions == null) {
      return const HomeScreen();
    }
    if (!hasNames && !opening.hasStarted) {
      return StartScreen(onStart: ref.read(openingProvider.notifier).start);
    }
    final backToStart = ref.read(openingProvider.notifier).reset;
    final asksPermissions =
        permissions.firstMissing != null || opening.staysOnPermissions;
    if (asksPermissions && !opening.skipsPermissions) {
      return PopScope<Object?>(
        canPop: hasNames,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) backToStart();
        },
        child: PermissionsScreen(
          permissions: permissions,
          onBack: hasNames ? null : backToStart,
        ),
      );
    }
    return hasNames ? const HomeScreen() : NameTimeScreen(onLeave: backToStart);
  }
}
