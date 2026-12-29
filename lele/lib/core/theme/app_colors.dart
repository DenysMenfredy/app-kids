import 'package:flutter/material.dart';

/// Design tokens extracted from the Lelê design handoff.
abstract final class AppColors {
  // Backgrounds
  static const cream = Color(0xFFFDF6EC);
  static const creamDark = Color(0xFFF0E8DB);
  static const panel = Color(0xFFF3EADB);
  static const surface = Color(0xFFFFFFFF);
  static const mascotCream = Color(0xFFFFF3E6);

  // Borders
  static const border = Color(0xFFEBDCC8);
  static const borderDark = Color(0xFFE5D8C2);
  static const borderMuted = Color(0xFFD9CBB4);

  // Text
  //
  // Every text colour below reaches 4.5:1 (WCAG AA) on cream, panel and
  // white. `contrast_test.dart` holds them to it.
  static const textDark = Color(0xFF43302B);
  static const textMuted = Color(0xFF75664F);
  static const textFaint = Color(0xFF85603F);

  /// Decoration for disabled controls only; too light to carry information.
  static const textDisabled = Color(0xFFC9B99F);

  /// Orange that can be read: links, text buttons, highlighted words. The
  /// brand [orange] is a fill and falls to 2.4:1 as text on cream.
  static const textAccent = Color(0xFFB8400E);
  static const textSuccess = Color(0xFF2B7A3B);
  static const textReward = Color(0xFF8A6200);

  /// Text and icons on the brand orange.
  static const onPrimary = textDark;

  /// Text or icon colour for a solid [fill]: white where it reaches 3:1 (the
  /// AA floor for large text and icons), [textDark] otherwise. For smaller
  /// text on purple use [purpleStrong].
  static Color onFill(Color fill) =>
      1.05 / (fill.computeLuminance() + 0.05) >= 3 ? surface : textDark;

  // Brand orange
  static const orange = Color(0xFFFF7A45);
  static const orangeBright = Color(0xFFFF8A50);
  static const orangeDark = Color(0xFFE0561F);
  static const orangeDeep = Color(0xFFC64812);
  static const orangeSoft = Color(0xFFFF9A62);
  static const orangePale = Color(0xFFFFE3CE);
  static const mouthBrown = Color(0xFFB65325);

  // Teal
  static const teal = Color(0xFF2FB6A8);
  static const tealBright = Color(0xFF4DD4C4);
  static const tealDark = Color(0xFF1D7A70);
  static const tealPale = Color(0xFFF0FBF9);

  // Purple
  static const purple = Color(0xFF7C6FDD);
  static const purpleBright = Color(0xFF9C8FF0);

  /// Purple fill for white text below large size.
  static const purpleStrong = Color(0xFF6C5FD0);
  static const purpleDark = Color(0xFF5A4EC0);
  static const purplePale = Color(0xFFEFECFC);
  static const purpleBorder = Color(0xFFC9C0F5);
  static const purpleText = Color(0xFFDDD7FB);

  // Yellow
  static const yellow = Color(0xFFFFC93C);
  static const yellowBright = Color(0xFFFFD96E);
  static const yellowDark = Color(0xFFE0A312);

  // Feedback
  static const green = Color(0xFF4CB963);
  static const greenDark = Color(0xFF3A9A4E);
  static const greenPale = Color(0xFFE7F7EC);
  static const greenBorder = Color(0xFFBEE5C8);
  static const greenMuted = Color(0xFF8FCB9D);
  static const red = Color(0xFFF05B5B);
  static const redBright = Color(0xFFF58A8A);
  static const redDark = Color(0xFFC63A3A);
  static const redPale = Color(0xFFF0B5B5);

  /// Thrown out by a burst when a child gets something right. The five
  /// brand hues in turn, so the flecks read as this app rather than as
  /// generic confetti.
  static const celebration = [orange, teal, purple, yellow, green];

  // Misc
  static const brownDeep = Color(0xFF6B5248);
  static const brownDarkest = Color(0xFF2C1F1B);
  static const selectedFill = Color(0xFFFFF3E6);
}
