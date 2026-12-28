import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'theme.dart';

/// Разположението на екраните: заглавие, част, която се превърта, и бутони,
/// които остават долу и над клавиатурата.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({
    required this.title,
    required this.child,
    this.subtitle,
    this.onBack,
    this.bottom = const [],
    super.key,
  });

  final String title;
  final String? subtitle;

  /// „Назад“ до заглавието; null, когато няма накъде.
  final VoidCallback? onBack;
  final Widget child;
  final List<Widget> bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(title: title, subtitle: subtitle, onBack: onBack),
          Expanded(
            child: LayoutBuilder(
              builder: (_, space) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: child),
                  if (bottom.isNotEmpty)
                    // На малък екран с едър текст и клавиатура се превъртат и
                    // бутоните, за да остане място за полетата.
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: space.maxHeight * 0.7,
                      ),
                      child: _Bottom(bottom),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Bottom extends StatelessWidget {
  const _Bottom(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(
      Sizes.side,
      Sizes.gap,
      Sizes.side,
      Sizes.side,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Sizes.gap,
      children: children,
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.title, this.subtitle, this.onBack});

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(onBack == null ? 18 : 6, 12, 18, 10),
    child: Row(
      children: [
        if (onBack != null)
          IconButton(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back),
            tooltip: AppLocalizations.of(context).back,
            color: context.colors.ink,
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: context.text.title),
              ),
              if (subtitle case final subtitle?)
                Text(subtitle, style: context.text.second),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Най-едрият бутон: „Започни“ и „Добави лекарство“.
class BigButton extends StatelessWidget {
  const BigButton({
    required this.label,
    required this.onPressed,
    this.icon,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: icon == null ? null : Icon(icon, size: 26),
    label: Text(label, textAlign: TextAlign.center),
    style: FilledButton.styleFrom(
      minimumSize: const Size(Sizes.touch, Sizes.bigButton),
      textStyle: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
  );
}

/// Карта. С [onTap] е бутон и екранният четец я чете наведнъж.
class AppCard extends StatelessWidget {
  const AppCard({
    required this.child,
    this.onTap,
    this.color,
    this.below,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color? color;

  /// Отделен бутон в същата карта.
  final Widget? below;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    elevation: 1,
    color: color ?? context.colors.surface,
    surfaceTintColor: Colors.transparent,
    shape: const RoundedRectangleBorder(borderRadius: Sizes.cardRadius),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: onTap != null,
            child: InkWell(
              onTap: onTap,
              child: Padding(padding: Sizes.cardPadding, child: child),
            ),
          ),
        ),
        if (below case final below?)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 13),
            child: below,
          ),
      ],
    ),
  );
}

/// Поле с рамка, етикет вътре и грешка отдолу: рамка, знак и текст.
class FieldFrame extends StatelessWidget {
  const FieldFrame({
    required this.label,
    required this.child,
    required this.onTap,
    this.error,
    this.isFocused = false,
    this.isButton = false,
    super.key,
  });

  final String label;
  final Widget child;
  final VoidCallback onTap;
  final String? error;
  final bool isFocused;

  /// Докосването отваря избор, а не клавиатурата.
  final bool isButton;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (color, width) = switch ((error, isFocused)) {
      (_?, _) => (colors.bad, 2.0),
      (null, true) => (colors.primary, 2.0),
      (null, false) => (colors.edge, 1.5),
    };
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 7,
        children: [
          Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: Sizes.fieldRadius,
              side: BorderSide(color: color, width: width),
            ),
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              button: isButton,
              child: InkWell(
                onTap: onTap,
                excludeFromSemantics: !isButton,
                canRequestFocus: isButton,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: context.text.label),
                            child,
                          ],
                        ),
                      ),
                      if (isButton)
                        Icon(Icons.chevron_right, color: colors.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (error case final error?) ProblemText(error),
        ],
      ),
    );
  }
}

/// Грешка със знак и текст.
class ProblemText extends StatelessWidget {
  const ProblemText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 7,
      children: [
        Icon(Icons.error_outline, size: 18, color: context.colors.bad),
        Expanded(
          child: Text(
            text,
            style: context.text.second.copyWith(
              color: context.colors.bad,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}
