import 'package:material_ui/material_ui.dart';

import 'package:revoked_app/core/design/motion.dart';

/// How one page gives way to a page above it.
///
/// An installed app on a phone moves pages the way that phone does, with its
/// swipe back. Everywhere else the new page fades in over the old one: a
/// browser animates its own back gesture, and beside a sidebar a page that
/// slides past reads as a jump.
class AppPageTransitions extends PageTransitionsBuilder {
  /// The platform's own transition, where it has one.
  final PageTransitionsBuilder? platform;

  const AppPageTransitions(this.platform);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.reduced(context)) return child;
    if (platform case final platform? when AppMotion.movesPages(context)) {
      return platform.buildTransitions(
        route,
        context,
        animation,
        secondaryAnimation,
        child,
      );
    }
    return FadeTransition(
      opacity: CurvedAnimation(
        parent: animation,
        curve: AppMotion.curve,
        reverseCurve: AppMotion.exitCurve,
      ),
      child: child,
    );
  }
}
