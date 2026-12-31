import 'package:material_ui/material_ui.dart';

/// Every colour the app draws with, per brightness.
///
/// The values are chosen, not derived from a seed, so the contrast they were
/// checked for is the contrast that ships: `test/contrast_test.dart` holds
/// each pair to WCAG AA (4.5:1 for text, 3:1 for borders, focus rings and
/// state indicators). Change a value here and that test says whether it still
/// passes.
///
/// Warm greys, on the sand scale of Radix Colors: ink marks the main action,
/// links, focus and the current destination. Red, amber and green stay
/// reserved for status, so they are the only colour on a screen and always
/// mean something.
///
/// Depth comes from fills, not lines: the navigation stands on the canvas,
/// the page is a lighter panel on it, and cards are canvas-toned again.
abstract final class AppPalette {
  // Light.
  static const lightCanvas = Color(0xFFF1F0EF);
  static const lightPaper = Color(0xFFFDFDFC);
  static const lightWhite = Color(0xFFFFFFFF);
  static const lightCard = Color(0xFFF1F0EF);
  static const lightCardHigh = Color(0xFFE9E8E6);
  static const lightCardHighest = Color(0xFFE2E1DE);
  static const lightInk = Color(0xFF21201C);
  static const lightSecondaryText = Color(0xFF5C5B55);
  static const lightControlBorder = Color(0xFF7C7B74);
  static const lightDivider = Color(0xFFDAD9D6);
  static const lightBrand = Color(0xFF21201C);
  static const lightBrandContainer = Color(0xFFE9E8E6);
  static const lightOnBrandContainer = Color(0xFF21201C);
  static const lightSuccess = Color(0xFF1F5F2E);
  static const lightSuccessContainer = Color(0xFFDCF2DD);
  static const lightWarning = Color(0xFF6B4A00);
  static const lightWarningContainer = Color(0xFFFFEE9C);
  static const lightDanger = Color(0xFFA8280F);
  static const lightDangerContainer = Color(0xFFFEEBE7);
  static const lightDangerFill = Color(0xFFC4320F);

  // Dark: off-black rather than black, and off-white rather than white, so
  // text doesn't glare. What lies higher is lighter: canvas, page, card.
  static const darkCanvas = Color(0xFF111110);
  static const darkPage = Color(0xFF191918);
  static const darkSurface = Color(0xFF191918);
  static const darkCard = Color(0xFF222221);
  static const darkCardHigh = Color(0xFF2A2A28);
  static const darkCardHighest = Color(0xFF31312E);
  static const darkInk = Color(0xFFEEEEEC);
  static const darkOnInk = Color(0xFF191918);
  static const darkSecondaryText = Color(0xFFB5B3AD);
  static const darkControlBorder = Color(0xFF85837B);
  static const darkDivider = Color(0xFF3B3A37);
  static const darkBrand = Color(0xFFEEEEEC);
  static const darkOnBrand = Color(0xFF191918);
  static const darkBrandContainer = Color(0xFF31312E);
  static const darkOnBrandContainer = Color(0xFFEEEEEC);
  static const darkSuccess = Color(0xFF8ED5A0);
  static const darkSuccessContainer = Color(0xFF1B3A22);
  static const darkWarning = Color(0xFFF5D565);
  static const darkWarningContainer = Color(0xFF3A2D00);
  static const darkDanger = Color(0xFFFF977D);
  static const darkDangerContainer = Color(0xFF4A1A10);
  static const darkDangerFill = Color(0xFFC4320F);

  /// White on either theme's [dangerFill].
  static const onDangerFill = Color(0xFFFFFFFF);
}

/// Colour roles Material 3 does not define, flipping with brightness like
/// every built-in role does.
///
/// Nothing in the app names a raw `Colors.*` swatch: a fixed swatch is tuned
/// for one background and goes illegible on the other.
extension AppColorRoles on ColorScheme {
  bool get _light => brightness == Brightness.light;

  /// What the page panel and the navigation stand on.
  Color get canvas => _light ? AppPalette.lightCanvas : AppPalette.darkCanvas;

  /// The marked row of the sidebar: the page's own tone, lifted off the
  /// canvas, so the place and its page read as one surface.
  Color get canvasMarked =>
      _light ? AppPalette.lightPaper : AppPalette.darkCardHigh;

  /// The card a record's value lies on: ink on light, like a bank card on a
  /// table, and only a step above the page on dark, where a pale card this
  /// large would glare.
  Color get valueCard =>
      _light ? AppPalette.lightInk : AppPalette.darkCardHighest;

  /// Text and icons on [valueCard].
  Color get onValueCard => _light ? AppPalette.lightPaper : AppPalette.darkInk;

  /// Secondary text on [valueCard].
  Color get onValueCardMuted => AppPalette.darkSecondaryText;

  /// Good — an active link, a completed request, a verified sender. A status
  /// list reads as a traffic light: green active, amber paused, red danger.
  Color get success =>
      _light ? AppPalette.lightSuccess : AppPalette.darkSuccess;

  /// [success] as a fill behind [success]-coloured text.
  Color get successContainer => _light
      ? AppPalette.lightSuccessContainer
      : AppPalette.darkSuccessContainer;

  /// Caution — paused links, links ending soon. Not a failure, so it must not
  /// reuse [error], and not a success, so it must not reuse [success].
  Color get warning =>
      _light ? AppPalette.lightWarning : AppPalette.darkWarning;

  /// [warning] as a fill behind [warning]-coloured text.
  Color get warningContainer => _light
      ? AppPalette.lightWarningContainer
      : AppPalette.darkWarningContainer;

  /// Security alarm — an unverified or spoofed domain. A phishing warning has
  /// to look like a stop sign. The same value as [error], named for intent.
  Color get danger => _light ? AppPalette.lightDanger : AppPalette.darkDanger;

  /// [danger] as a fill behind [danger]-coloured text.
  Color get dangerContainer =>
      _light ? AppPalette.lightDangerContainer : AppPalette.darkDangerContainer;

  /// [danger] as a solid button — revoke, delete — under [onDangerFill]. A
  /// shade of its own because the text tone of dark mode is too light to
  /// carry white.
  Color get dangerFill =>
      _light ? AppPalette.lightDangerFill : AppPalette.darkDangerFill;

  /// Text and icons drawn on [dangerFill].
  Color get onDangerFill => AppPalette.onDangerFill;

  /// Links and the keyboard focus ring. Inline links are also underlined:
  /// the accent is too close to body text to mark a link by colour alone.
  Color get accent => tertiary;

  /// The error role legible against [inverseSurface]. A surface painted in the
  /// opposite brightness needs the opposite scheme's error, not this one's.
  Color get inverseError =>
      _light ? AppPalette.darkDanger : AppPalette.lightDanger;
}
