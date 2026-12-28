import 'package:bluetooth_connected_gaming/shell/theme/nearplay_tokens.dart';
import 'package:flutter/material.dart';

/// Builds the app's [ThemeData] from NearPlay's tokens.
///
/// Every Material default that would otherwise show through — the seed palette,
/// ink splashes, square-ish corners — is replaced here, so a widget that does
/// not style itself still looks at home on an iPhone.
ThemeData buildNearPlayTheme() {
  const scheme = ColorScheme.light(
    primary: NearPlayColors.accent,
    secondary: NearPlayColors.accentTint,
    onSecondary: NearPlayColors.onAccentTint,
    onSurface: NearPlayColors.textPrimary,
    onSurfaceVariant: NearPlayColors.textSecondary,
    outline: NearPlayColors.border,
    error: NearPlayColors.alert,
  );
  const buttonSize = Size(64, 50);

  final base = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: NearPlayColors.canvas,
    splashFactory: NoSplash.splashFactory,
    highlightColor: const Color(0x14000000),
    textTheme: const TextTheme(
      displaySmall: NearPlayText.display,
      headlineMedium: NearPlayText.title,
      titleLarge: NearPlayText.subtitle,
      titleMedium: NearPlayText.label,
      bodyLarge: NearPlayText.body,
      bodyMedium: NearPlayText.body,
      bodySmall: NearPlayText.detail,
      labelLarge: NearPlayText.label,
    ),
  );
  // Styles given to a component replace the text theme instead of adding to it,
  // so they have to come from the theme to keep the system font.
  final label = base.textTheme.labelLarge;

  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: NearPlayColors.canvas,
      foregroundColor: NearPlayColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: label,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: NearPlayColors.accent,
        foregroundColor: NearPlayColors.onAccent,
        disabledBackgroundColor: NearPlayColors.fill,
        disabledForegroundColor: NearPlayColors.textSecondary,
        textStyle: label,
        minimumSize: buttonSize,
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        backgroundColor: NearPlayColors.accentTint,
        foregroundColor: NearPlayColors.onAccentTint,
        textStyle: label,
        minimumSize: buttonSize,
        padding: const EdgeInsets.symmetric(horizontal: NearPlaySpacing.xl),
        shape: const StadiumBorder(),
      ),
    ),
  );
}
