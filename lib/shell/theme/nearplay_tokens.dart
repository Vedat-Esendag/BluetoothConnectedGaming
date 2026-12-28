import 'package:flutter/widgets.dart';

/// NearPlay's design tokens — the single source of truth for colour, spacing,
/// radius, and type across the shell and every mini-game (ADR-0014).
///
/// **The shell is quiet and the games are real.** Menus look like the iPhone
/// they run on: the system font, a white background and one blue for whatever
/// can be tapped. All the colour on a screen comes from the game's own objects,
/// which are drawn to look like the real thing.
abstract final class NearPlayColors {
  /// The background of every menu.
  static const Color canvas = Color(0xFFFFFFFF);

  /// Fields and quiet fills on [canvas].
  static const Color fill = Color(0xFFEEEEF0);

  /// A sheet over a picture; mostly opaque, so the picture tints it.
  static const Color sheet = Color(0xDBFAFAFC);

  /// Controls floating over a game.
  static const Color glass = Color(0x9EFFFFFF);

  /// The hairline round anything floating.
  static const Color glassEdge = Color(0xB3FFFFFF);

  /// Behind text laid over a game.
  static const Color scrim = Color(0x8C000000);

  /// Text on [scrim].
  static const Color onScrim = Color(0xFFFFFFFF);

  /// Dividers.
  static const Color border = Color(0xFFC6C6C8);

  static const Color textPrimary = Color(0xFF0B0B0C);

  /// Supporting text: subtitles, helper copy.
  static const Color textSecondary = Color(0xFF5F6066);

  /// Whatever can be tapped.
  static const Color accent = Color(0xFF0A6CCE);

  /// Text and icons on [accent].
  static const Color onAccent = Color(0xFFFFFFFF);

  /// The background of a secondary button.
  static const Color accentTint = Color(0xFFD9E8F8);

  /// Text and icons on [accentTint].
  static const Color onAccentTint = Color(0xFF075AAD);

  /// Disconnected, failed.
  static const Color alert = Color(0xFFC9252D);
}

/// The 4-point spacing scale. Every gap in the app is one of these.
abstract final class NearPlaySpacing {
  /// 4 — hairline gaps inside a control.
  static const double xs = 4;

  /// 8 — between tightly related elements.
  static const double sm = 8;

  /// 12 — inside compact controls.
  static const double md = 12;

  /// 16 — the default gap.
  static const double lg = 16;

  /// 20 — between a menu and the edges of the screen.
  static const double margin = 20;

  /// 24 — between groups.
  static const double xl = 24;

  /// 32 — between major sections.
  static const double xxl = 32;
}

/// Corner radii. Each one follows the corner it sits inside.
abstract final class NearPlayRadius {
  /// 26 — a group of rows, inside a sheet.
  static const Radius group = Radius.circular(26);

  /// 46 — a sheet, following the corners of the phone.
  static const Radius sheet = Radius.circular(46);

  static const BorderRadius groupBorder = BorderRadius.all(group);
  static const BorderRadius sheetBorder = BorderRadius.all(sheet);
}

/// The type ramp: the iPhone's own text styles, in its own font.
///
/// No family is named, so Flutter picks San Francisco on an iPhone.
abstract final class NearPlayText {
  /// The one thing a screen is about: the app's name, a winner, a score.
  static const TextStyle display = TextStyle(
    fontSize: 34,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: NearPlayColors.textPrimary,
  );

  /// Screen and sheet titles.
  static const TextStyle title = TextStyle(
    fontSize: 28,
    height: 1.2,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: NearPlayColors.textPrimary,
  );

  /// The title of a large row.
  static const TextStyle subtitle = TextStyle(
    fontSize: 20,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.4,
    color: NearPlayColors.textPrimary,
  );

  /// Running text.
  static const TextStyle body = TextStyle(
    fontSize: 17,
    height: 1.3,
    letterSpacing: -0.4,
    color: NearPlayColors.textSecondary,
  );

  /// Buttons and the titles of small rows.
  static const TextStyle label = TextStyle(
    fontSize: 17,
    height: 1.3,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.4,
    color: NearPlayColors.textPrimary,
  );

  /// The second line of a row.
  static const TextStyle detail = TextStyle(
    fontSize: 15,
    height: 1.33,
    letterSpacing: -0.2,
    color: NearPlayColors.textSecondary,
  );

  /// The smallest text, for labels inside a control.
  static const TextStyle caption = TextStyle(
    fontSize: 13,
    height: 1.25,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    color: NearPlayColors.textPrimary,
  );
}
