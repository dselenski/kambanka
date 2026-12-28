import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'theme.dart';
import 'widgets.dart';

/// Екран 3: първо отваряне.
class StartScreen extends StatelessWidget {
  const StartScreen({required this.onStart, super.key});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final texts = AppLocalizations.of(context);
    return ScreenFrame(
      title: texts.appName,
      bottom: [
        BigButton(
          key: const ValueKey('start_button'),
          label: texts.startButton,
          onPressed: onStart,
        ),
      ],
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: Sizes.side),
          child: Column(
            spacing: 8,
            children: [
              Icon(
                Icons.notifications_none,
                size: 48,
                color: context.colors.primary,
              ),
              Text(
                texts.startTitle,
                textAlign: TextAlign.center,
                style: context.text.title.copyWith(fontSize: 32, height: 1.15),
              ),
              Text(
                texts.startText,
                textAlign: TextAlign.center,
                style: context.text.second.copyWith(fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
