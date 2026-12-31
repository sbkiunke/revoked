import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// How things move. One curve at three speeds, so everything on screen feels
/// like the same material: it answers at once and settles softly.
abstract final class AppMotion {
  static const curve = Cubic(0.22, 1, 0.36, 1);

  /// On the way out nothing has to be read any more, so it leaves faster.
  static const exitCurve = Curves.easeInCubic;

  /// Colours, presses and small marks.
  static const quick = Duration(milliseconds: 150);

  /// Things that appear, move or change their size.
  static const duration = Duration(milliseconds: 260);

  /// What slides in from an edge of the screen.
  static const slide = Duration(milliseconds: 360);

  /// [value], or none at all when the system or the app's own setting asks
  /// for reduced motion. Views animate with this rather than the constants,
  /// so the setting reaches every fade and slide.
  static Duration of(BuildContext context, [Duration value = duration]) =>
      reduced(context) ? Duration.zero : value;

  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Whether pages move the way the phone's own do. Only in an installed app
  /// on a phone: a browser already animates its own back gesture, and beside
  /// a sidebar a whole page sliding past reads as a jump.
  static bool movesPages(BuildContext context) =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android) &&
      MediaQuery.sizeOf(context).shortestSide < 600;
}

/// Small taps for the finger, in the installed phone and tablet apps. A
/// browser would buzz the whole phone instead, so there it stays quiet.
abstract final class AppHaptics {
  static bool get _on =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  /// Another tab, a switch, a choice.
  static void select() {
    if (_on) HapticFeedback.selectionClick();
  }

  /// Something ended for good, such as a revoked link.
  static void done() {
    if (_on) HapticFeedback.mediumImpact();
  }
}
