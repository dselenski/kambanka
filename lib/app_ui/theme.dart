import 'package:material_ui/material_ui.dart';

/// Размерите от одобрения дизайн (`design-system-mapping.md`).
abstract final class Sizes {
  static const side = 16.0;
  static const gap = 10.0;
  static const cardPadding = EdgeInsets.symmetric(horizontal: 14, vertical: 13);
  static const button = 52.0;
  static const bigButton = 74.0;
  static const touch = 48.0;
  static const cardRadius = BorderRadius.all(Radius.circular(16));
  static const fieldRadius = BorderRadius.all(Radius.circular(13));
}

/// Цветовете поименно. Не се смятат от един начален цвят, защото контрастът на
/// всяка двойка вече е проверен.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors._({
    required this.background,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.edge,
    required this.primary,
    required this.soft,
    required this.onPrimary,
    required this.ok,
    required this.okSoft,
    required this.warn,
    required this.warnSoft,
    required this.bad,
  });

  static const _light = AppColors._(
    background: Color(0xFFF5F7F8),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF14202B),
    muted: Color(0xFF52606C),
    edge: Color(0xFF75838F),
    primary: Color(0xFF0B6663),
    soft: Color(0xFFD8EEEC),
    onPrimary: Color(0xFFFFFFFF),
    ok: Color(0xFF1C6638),
    okSoft: Color(0xFFE0F2E6),
    warn: Color(0xFF7E4500),
    warnSoft: Color(0xFFFFEDD2),
    bad: Color(0xFFA8261C),
  );

  static const _dark = AppColors._(
    background: Color(0xFF10171D),
    surface: Color(0xFF1B252E),
    ink: Color(0xFFE9EFF3),
    muted: Color(0xFFA6B4BF),
    edge: Color(0xFF7F8E9B),
    primary: Color(0xFF7FD3CD),
    soft: Color(0xFF17403E),
    onPrimary: Color(0xFF04302D),
    ok: Color(0xFF8FDBA9),
    okSoft: Color(0xFF173A25),
    warn: Color(0xFFFFC680),
    warnSoft: Color(0xFF46300F),
    bad: Color(0xFFFFB4A9),
  );

  final Color background;
  final Color surface;
  final Color ink;
  final Color muted;

  /// Рамка на поле и избор.
  final Color edge;
  final Color primary;
  final Color soft;
  final Color onPrimary;
  final Color ok;
  final Color okSoft;
  final Color warn;
  final Color warnSoft;
  final Color bad;

  // Светлият и тъмният вид се сменят наведнъж, без преливане.
  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) => t < 0.5 ? this : other ?? this;
}

/// Размерите на текста; растат с настройката на телефона.
class AppText {
  const AppText._(this._colors);

  final AppColors _colors;

  TextStyle get title =>
      TextStyle(fontSize: 25, fontWeight: FontWeight.w700, color: _colors.ink);
  TextStyle get heading =>
      TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: _colors.ink);
  TextStyle get hour => TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    fontFeatures: const [FontFeature.tabularFigures()],
    color: _colors.ink,
  );
  TextStyle get main =>
      TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _colors.ink);
  TextStyle get second => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    color: _colors.muted,
  );
  TextStyle get label => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: _colors.muted,
  );
}

extension AppThemeOf on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
  AppText get text => AppText._(colors);
}

final lightTheme = _theme(Brightness.light, AppColors._light);
final darkTheme = _theme(Brightness.dark, AppColors._dark);

ThemeData _theme(Brightness brightness, AppColors colors) {
  const buttonText = TextStyle(fontSize: 17, fontWeight: FontWeight.w700);
  const buttonSize = Size(Sizes.touch, Sizes.button);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 14, vertical: 8);
  const buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(14)),
  );
  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: colors.primary,
      onPrimary: colors.onPrimary,
      secondary: colors.primary,
      onSecondary: colors.onPrimary,
      error: colors.bad,
      onError: colors.surface,
      surface: colors.surface,
      onSurface: colors.ink,
    ),
    scaffoldBackgroundColor: colors.background,
    extensions: [colors],
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        textStyle: buttonText,
        foregroundColor: colors.primary,
        side: BorderSide(color: colors.primary, width: 2),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.background,
      surfaceTintColor: colors.background,
      dragHandleColor: colors.edge,
      dragHandleSize: const Size(40, 4),
      showDragHandle: true,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      titleTextStyle: AppText._(colors).heading,
      contentTextStyle: AppText._(colors).second,
    ),
  );
}
