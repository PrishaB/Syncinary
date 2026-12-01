import 'package:flutter/material.dart';

/// Syncinary's Midnight Voyage palette and its daylight counterpart.
/// Resolve through the widget context so existing routes rebuild on a change.
class AppColors {
  const AppColors._(this.brightness);

  final Brightness brightness;
  bool get _dark => brightness == Brightness.dark;

  static const dark = AppColors._(Brightness.dark);
  static const light = AppColors._(Brightness.light);

  static AppColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  Color get background =>
      _dark ? const Color(0xFF101622) : const Color(0xFFF4F6FC);
  Color get surface =>
      _dark ? const Color(0xFF192231) : const Color(0xFFFFFFFF);
  Color get surfaceLight =>
      _dark ? const Color(0xFF222E40) : const Color(0xFFEAF0FA);
  Color get border => _dark ? const Color(0xFF354359) : const Color(0xFFCDD3E6);

  Color get accentStart =>
      _dark ? const Color(0xFF95B1FF) : const Color(0xFF574BD8);
  Color get accentEnd =>
      _dark ? const Color(0xFFACC5FF) : const Color(0xFF00738E);
  Color get accentMid =>
      _dark ? const Color(0xFF95B1FF) : const Color(0xFF7040C5);

  Color get success =>
      _dark ? const Color(0xFF75D6AE) : const Color(0xFF16713A);
  Color get warning =>
      _dark ? const Color(0xFFEFC475) : const Color(0xFF8A5A00);
  Color get error => _dark ? const Color(0xFFFF949B) : const Color(0xFFB42332);

  Color get textPrimary =>
      _dark ? const Color(0xFFF2F5FA) : const Color(0xFF18213D);
  Color get textSecondary =>
      _dark ? const Color(0xFFB9C5D6) : const Color(0xFF4E5875);
  Color get textMuted =>
      _dark ? const Color(0xFF9CAEC5) : const Color(0xFF5C6484);
  Color get shimmer =>
      _dark ? const Color(0x1AFFFFFF) : const Color(0x0D18213D);
  Color get shadow => _dark ? const Color(0x40000000) : const Color(0x1418213D);

  LinearGradient get brandGradient => LinearGradient(
    colors: _dark
        ? [const Color(0xFF4059B5), const Color(0xFF315B96)]
        : [accentStart, accentEnd],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  LinearGradient get backgroundGradient => LinearGradient(
    colors: [
      background,
      _dark ? const Color(0xFF151E2D) : const Color(0xFFE8EEFA),
    ],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );
}

// ─────────────────────────────────────────────────────────
// Text styles
// ─────────────────────────────────────────────────────────
class AppTextStyles {
  const AppTextStyles._(this._colors);

  final AppColors _colors;

  static AppTextStyles of(BuildContext context) =>
      AppTextStyles._(AppColors.of(context));

  static const String _fontFamily = 'Roboto'; // ships with Flutter

  TextStyle get headline => TextStyle(
    fontFamily: _fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    color: _colors.textPrimary,
    letterSpacing: -0.5,
  );

  TextStyle get title => TextStyle(
    fontFamily: _fontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: _colors.textPrimary,
  );

  TextStyle get subtitle => TextStyle(
    fontFamily: _fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    color: _colors.textSecondary,
  );

  TextStyle get body => TextStyle(
    fontFamily: _fontFamily,
    fontSize: 14,
    height: 1.5,
    fontWeight: FontWeight.w400,
    color: _colors.textPrimary,
  );

  TextStyle get caption => TextStyle(
    fontFamily: _fontFamily,
    fontSize: 12,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: _colors.textMuted,
  );

  TextStyle get button => TextStyle(
    fontFamily: _fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    color: _colors.textPrimary,
    letterSpacing: 0.5,
  );

  TextStyle get navLabel => TextStyle(
    fontFamily: _fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: _colors.textSecondary,
  );
}

// ─────────────────────────────────────────────────────────
// Reusable decorations / shapes
// ─────────────────────────────────────────────────────────
class AppDecorations {
  AppDecorations._();

  /// Solid card surface with a subtle border.
  static BoxDecoration glassCard(BuildContext context, {double radius = 16}) =>
      BoxDecoration(
        color: AppColors.of(context).surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: AppColors.of(context).border, width: 1),
      );

  /// Field states and spacing come from the shared Material theme.
  static InputDecoration inputDecoration(
    BuildContext context, {
    required String label,
    IconData? prefixIcon,
    IconData? suffixIcon,
  }) => InputDecoration(
    labelText: label,
    prefixIcon: prefixIcon == null ? null : Icon(prefixIcon, size: 20),
    suffixIcon: suffixIcon == null ? null : Icon(suffixIcon, size: 20),
  );
}

class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.icon,
    this.isLoading = false,
  });

  final VoidCallback? onPressed;
  final String label;
  final IconData? icon;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !isLoading;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: enabled || isLoading
            ? AppColors.of(context).brandGradient
            : null,
        color: enabled || isLoading ? null : AppColors.of(context).surfaceLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          disabledForegroundColor: AppColors.of(context).textMuted,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        child: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                  semanticsLabel: 'Loading',
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20),
                    const SizedBox(width: 10),
                  ],
                  Flexible(child: Text(label, textAlign: TextAlign.center)),
                ],
              ),
      ),
    );
  }
}

ThemeData buildAppTheme({Brightness brightness = Brightness.dark}) {
  final colors = brightness == Brightness.dark
      ? AppColors.dark
      : AppColors.light;
  final textStyles = AppTextStyles._(colors);
  final onAccent = brightness == Brightness.dark
      ? colors.background
      : Colors.white;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  OutlineInputBorder inputBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  final scheme = ColorScheme.fromSeed(
    seedColor: colors.accentStart,
    brightness: brightness,
    primary: colors.accentStart,
    onPrimary: onAccent,
    primaryContainer: colors.surfaceLight,
    onPrimaryContainer: colors.textPrimary,
    secondary: colors.accentEnd,
    onSecondary: onAccent,
    secondaryContainer: colors.surfaceLight,
    onSecondaryContainer: colors.textPrimary,
    surface: colors.surface,
    onSurface: colors.textPrimary,
    onSurfaceVariant: colors.textSecondary,
    surfaceContainerHighest: colors.surfaceLight,
    outline: colors.border,
    outlineVariant: colors.border,
    error: colors.error,
    onError: onAccent,
  );
  final buttonStyle = ElevatedButton.styleFrom(
    minimumSize: const Size(48, 48),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    shape: shape,
    elevation: 0,
    textStyle: textStyles.button,
    foregroundColor: onAccent,
    backgroundColor: colors.accentStart,
    disabledBackgroundColor: colors.surfaceLight,
    disabledForegroundColor: colors.textMuted,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: colors.background,
    colorScheme: scheme,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.background,
      foregroundColor: colors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textStyles.title,
      iconTheme: IconThemeData(color: colors.textSecondary),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceLight,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: TextStyle(color: colors.textSecondary, fontSize: 14),
      hintStyle: TextStyle(color: colors.textMuted, fontSize: 14),
      floatingLabelStyle: TextStyle(color: colors.accentEnd),
      prefixIconColor: colors.textSecondary,
      suffixIconColor: colors.textSecondary,
      errorMaxLines: 3,
      border: inputBorder(colors.border),
      enabledBorder: inputBorder(colors.border),
      disabledBorder: inputBorder(colors.border),
      focusedBorder: inputBorder(colors.accentStart, 2),
      errorBorder: inputBorder(colors.error),
      focusedErrorBorder: inputBorder(colors.error, 2),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(style: buttonStyle),
    filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        foregroundColor: colors.textPrimary,
        side: BorderSide(color: colors.border),
        shape: shape,
        textStyle: textStyles.button,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: colors.accentEnd,
        shape: shape,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 520),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titleTextStyle: textStyles.title,
      contentTextStyle: textStyles.body,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      constraints: BoxConstraints(maxWidth: 640),
      showDragHandle: true,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.surfaceLight,
      contentTextStyle: textStyles.body,
      actionTextColor: colors.accentEnd,
      shape: shape,
    ),
    dividerTheme: DividerThemeData(color: colors.border, thickness: 1),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surfaceLight,
      selectedColor: colors.accentStart.withValues(alpha: 0.18),
      labelStyle: textStyles.body,
      side: BorderSide(color: colors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: colors.surfaceLight,
      headerForegroundColor: colors.textPrimary,
      todayForegroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colors.textPrimary.withValues(alpha: 0.38);
        }
        return states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : colors.accentEnd;
      }),
      todayBorder: BorderSide(color: colors.accentEnd),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    textTheme: ThemeData(brightness: brightness).textTheme
        .apply(bodyColor: colors.textPrimary, displayColor: colors.textPrimary)
        .copyWith(
          headlineLarge: textStyles.headline,
          titleLarge: textStyles.title,
          titleMedium: textStyles.subtitle,
          bodyMedium: textStyles.body,
          bodySmall: textStyles.caption,
          labelSmall: textStyles.caption,
        ),
  );
}
