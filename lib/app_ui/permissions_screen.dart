import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'providers.dart';
import 'theme.dart';
import 'widgets.dart';

/// Екран 4: разрешенията, без които не звъни или не се вижда (BR7.1).
///
/// Обяснява се само първото липсващо: защо е нужно, какво ще се отвори и какво
/// да се направи там. След връщането се казва дали е станало.
class PermissionsScreen extends ConsumerWidget {
  const PermissionsScreen({required this.permissions, this.onBack, super.key});

  final Permissions permissions;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = AppLocalizations.of(context);
    final shown = permissions.shown;
    final next = permissions.firstMissing;
    return ScreenFrame(
      title: texts.permissionsTitle,
      subtitle: texts.permissionsReady(
        shown.where(permissions.has).length,
        shown.length,
      ),
      onBack: onBack,
      bottom: _buttons(ref, texts, next),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Sizes.side, 4, Sizes.side, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Sizes.gap,
          children: [
            if (_news(texts, next) case final news?) _News(news),
            // Текущото е най-отгоре, за да се виждат указанията му.
            for (final kind in [?next, ...shown.where((kind) => kind != next)])
              _PermissionRow(
                key: ValueKey('permission_${kind.name}'),
                kind: kind,
                isGranted: permissions.has(kind),
                isNext: kind == next,
                autoStart: permissions.autoStart,
              ),
          ],
        ),
      ),
    );
  }

  /// Какво е станало в настройката, от която човекът се връща.
  ({String text, bool isGood})? _news(
    AppLocalizations texts,
    PermissionKind? next,
  ) {
    if (next == null) return (text: texts.permissionsAllDone, isGood: true);
    final from = permissions.returnedFrom;
    if (from == null) return null;
    if (permissions.has(from)) {
      return (text: texts.permissionsDone, isGood: true);
    }
    return (
      text: from == PermissionKind.autoStart
          ? texts.permissionAutoStartAsk
          : texts.permissionsNotYet,
      isGood: false,
    );
  }

  List<Widget> _buttons(
    WidgetRef ref,
    AppLocalizations texts,
    PermissionKind? next,
  ) {
    final goOn = ref.read(openingProvider.notifier).skipPermissions;
    if (next == null) {
      return [
        FilledButton(
          key: const ValueKey('permissions_continue_button'),
          onPressed: goOn,
          child: Text(texts.permissionsContinue),
        ),
      ];
    }
    final phone = ref.read(permissionsProvider.notifier);
    final isAgain = permissions.returnedFrom == next;
    final open = Text(
      isAgain ? texts.permissionsOpenAgain : texts.permissionsOpen,
      textAlign: TextAlign.center,
    );
    const openKey = ValueKey('permissions_next_button');
    void openNext() => phone.openSetting(next);
    return [
      if (isAgain && next == PermissionKind.autoStart) ...[
        FilledButton(
          key: const ValueKey('permissions_confirm_button'),
          onPressed: phone.confirmAutoStart,
          child: Text(texts.permissionAutoStartYes),
        ),
        OutlinedButton(key: openKey, onPressed: openNext, child: open),
      ] else
        FilledButton(key: openKey, onPressed: openNext, child: open),
      TextButton(
        key: const ValueKey('permissions_later_button'),
        onPressed: goOn,
        style: TextButton.styleFrom(
          minimumSize: const Size(Sizes.touch, Sizes.touch),
        ),
        child: Text(texts.permissionsLater),
      ),
    ];
  }
}

/// Лента отгоре: „готово“ в зелено, а неготовото като предупреждение.
class _News extends StatelessWidget {
  const _News(this.news);

  final ({String text, bool isGood}) news;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = news.isGood ? colors.ok : colors.warn;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: news.isGood ? colors.okSoft : colors.warnSoft,
          borderRadius: Sizes.cardRadius,
        ),
        child: Padding(
          padding: Sizes.cardPadding,
          child: Row(
            spacing: 12,
            children: [
              Icon(
                news.isGood ? Icons.check_circle : Icons.info_outline,
                color: color,
              ),
              Expanded(
                child: Text(
                  news.text,
                  style: context.text.main.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  const _PermissionRow({
    required this.kind,
    required this.isGranted,
    required this.isNext,
    required this.autoStart,
    super.key,
  });

  final PermissionKind kind;
  final bool isGranted;

  /// Сега е неговият ред: показва се защо и как.
  final bool isNext;
  final AutoStart? autoStart;

  ({String title, String state, String why, String how}) _texts(
    AppLocalizations texts,
  ) => switch (kind) {
    PermissionKind.notifications => (
      title: texts.permissionNotifications,
      state: isGranted
          ? texts.permissionNotificationsOk
          : texts.permissionNotificationsMissing,
      why: texts.permissionNotificationsWhy,
      how: texts.permissionNotificationsHow,
    ),
    PermissionKind.exactAlarm => (
      title: texts.permissionExactAlarm,
      state: isGranted
          ? texts.permissionExactAlarmOk
          : texts.permissionExactAlarmMissing,
      why: texts.permissionExactAlarmWhy,
      how: texts.permissionExactAlarmHow,
    ),
    // Дадено няма ред (Permissions.shown).
    PermissionKind.fullScreen => (
      title: texts.permissionFullScreen,
      state: texts.permissionFullScreenMissing,
      why: texts.permissionFullScreenWhy,
      how: texts.permissionFullScreenHow,
    ),
    PermissionKind.autoStart => (
      title: texts.permissionAutoStart,
      state: switch (autoStart) {
        _ when isGranted => texts.permissionAutoStartOk,
        (isReady: _, isMissed: true, isHonor: _) =>
          texts.permissionAutoStartMissed,
        _ => texts.permissionAutoStartMissing,
      },
      why: texts.permissionAutoStartWhy,
      how: autoStart?.isHonor ?? false
          ? texts.permissionAutoStartHonorHow
          : texts.permissionAutoStartOtherHow,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (:title, :state, :why, :how) = _texts(AppLocalizations.of(context));
    final row = Row(
      spacing: 12,
      children: [
        _Mark(isGranted: isGranted, isNext: isNext),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.text.main),
              Text(state, style: context.text.second),
            ],
          ),
        ),
      ],
    );
    if (!isNext) return AppCard(child: row);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: context.colors.primary, width: 2),
        borderRadius: Sizes.cardRadius,
      ),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            row,
            Text(why, style: _body(context)),
            _How(how.split('\n')),
          ],
        ),
      ),
    );
  }
}

TextStyle _body(BuildContext context) =>
    context.text.main.copyWith(fontWeight: FontWeight.w400);

/// Какво да се направи в настройките, по ред.
class _How extends StatelessWidget {
  const _How(this.steps);

  final List<String> steps;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.soft,
      borderRadius: Sizes.fieldRadius,
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(
            AppLocalizations.of(context).permissionsWillOpen,
            style: context.text.main,
          ),
          for (final (index, step) in steps.indexed)
            Text(
              steps.length == 1 ? step : '${index + 1}. $step',
              style: _body(context),
            ),
        ],
      ),
    ),
  );
}

/// Отметка има само готовото. Думата под заглавието казва същото, затова
/// екранният четец не го чете.
class _Mark extends StatelessWidget {
  const _Mark({required this.isGranted, required this.isNext});

  final bool isGranted;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Icon(
      isGranted
          ? Icons.check_circle
          : isNext
          ? Icons.arrow_circle_right
          : Icons.radio_button_unchecked,
      size: 32,
      color: isGranted
          ? colors.ok
          : isNext
          ? colors.primary
          : colors.muted,
    );
  }
}
