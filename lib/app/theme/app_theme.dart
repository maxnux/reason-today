import 'package:flutter/material.dart';

/// Ink on paper by day, lamplight by night. One accent, no decoration.
abstract final class AppTheme {
  static const _light = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF1F5A4E),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFD5E8E1),
    onPrimaryContainer: Color(0xFF0C352D),
    secondary: Color(0xFF4B5F59),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFDDE7E3),
    onSecondaryContainer: Color(0xFF1D2E29),
    error: Color(0xFFA3322A),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFF7DDD9),
    onErrorContainer: Color(0xFF5C1510),
    surface: Color(0xFFF7F9F7),
    onSurface: Color(0xFF17211E),
    onSurfaceVariant: Color(0xFF52605B),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF1F5F2),
    surfaceContainer: Color(0xFFEBF0ED),
    surfaceContainerHigh: Color(0xFFE5EBE8),
    surfaceContainerHighest: Color(0xFFDFE6E2),
    outline: Color(0xFF75837D),
    outlineVariant: Color(0xFFCBD5D0),
  );

  static const _dark = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF8FCDBB),
    onPrimary: Color(0xFF07372D),
    primaryContainer: Color(0xFF1D4A3F),
    onPrimaryContainer: Color(0xFFC6EBDF),
    secondary: Color(0xFFB4C7C0),
    onSecondary: Color(0xFF20332D),
    secondaryContainer: Color(0xFF2C3E38),
    onSecondaryContainer: Color(0xFFD6E5DF),
    error: Color(0xFFF2B3AB),
    onError: Color(0xFF5C1510),
    errorContainer: Color(0xFF7A251D),
    onErrorContainer: Color(0xFFFBDCD7),
    surface: Color(0xFF111816),
    onSurface: Color(0xFFE3EAE6),
    onSurfaceVariant: Color(0xFFA9B7B1),
    surfaceContainerLowest: Color(0xFF0C1210),
    surfaceContainerLow: Color(0xFF17201D),
    surfaceContainer: Color(0xFF1C2622),
    surfaceContainerHigh: Color(0xFF25302C),
    surfaceContainerHighest: Color(0xFF2F3B36),
    outline: Color(0xFF7F8E88),
    outlineVariant: Color(0xFF3A4843),
  );

  static ThemeData get light => _build(_light);
  static ThemeData get dark => _build(_dark);

  static ThemeData _build(ColorScheme colors) => ThemeData(
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
      indicatorColor: colors.primaryContainer,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 52)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(64, 52)),
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant, space: 1),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );

  /// The user's words and the daily question are set in a serif. Android falls
  /// back to its Devanagari face for Hindi.
  static TextStyle words(BuildContext context, {double size = 20}) => TextStyle(
    fontFamily: 'serif',
    fontSize: size,
    height: 1.5,
    color: Theme.of(context).colorScheme.onSurface,
  );
}
