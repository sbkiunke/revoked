import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:revoked_app/core/design/motion.dart';

/// Two panes a phone shows one at a time: [child] slides in over [below],
/// and on an iPhone it can be pulled back from the screen's edge.
///
/// For a list and its detail that are one route on a wide window, so the
/// phone's own page transition has nothing to work with. In a browser, and
/// with reduced motion, the panes simply change places.
class AppSwipeBack extends StatefulWidget {
  /// Whether [child] is the pane in view.
  final bool open;

  /// Called once [child] has been pulled away.
  final VoidCallback onBack;
  final Widget below;
  final Widget child;

  const AppSwipeBack({
    super.key,
    required this.open,
    required this.onBack,
    required this.below,
    required this.child,
  });

  @override
  State<AppSwipeBack> createState() => _AppSwipeBackState();
}

class _AppSwipeBackState extends State<AppSwipeBack>
    with SingleTickerProviderStateMixin {
  /// How far from the edge a pull may start, and how fast a flick counts.
  static const double _edge = 24;
  static const double _flick = 700;

  /// 1 while [AppSwipeBack.child] covers the list, 0 while it is away.
  late final AnimationController _in = AnimationController(
    vsync: this,
    duration: AppMotion.slide,
    value: widget.open ? 1 : 0,
  );

  @override
  void didUpdateWidget(AppSwipeBack old) {
    super.didUpdateWidget(old);
    if (widget.open == old.open) return;
    if (!widget.open) {
      // The route has already let go of the link: nothing is left to slide.
      _in.value = 0;
    } else if (AppMotion.movesPages(context) && !AppMotion.reduced(context)) {
      _in.animateTo(1, curve: AppMotion.curve);
    } else {
      _in.value = 1;
    }
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  void _pull(DragUpdateDetails details) =>
      _in.value -= details.primaryDelta! / context.size!.width;

  Future<void> _release(DragEndDetails details) async {
    final speed = details.primaryVelocity ?? 0;
    final leaves = speed > _flick || (_in.value < 0.5 && speed > -_flick);
    if (!leaves) {
      await _in.animateTo(1, curve: AppMotion.curve);
      return;
    }
    await _in.animateTo(
      0,
      duration: AppMotion.duration,
      curve: AppMotion.curve,
    );
    if (mounted) widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    final pulls =
        widget.open &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        AppMotion.movesPages(context);
    return AnimatedBuilder(
      animation: _in,
      builder: (context, _) {
        final at = _in.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: at == 1,
              child: FractionalTranslation(
                // The list follows at a third of the way, as pages do there.
                translation: Offset(widget.open ? -0.3 * at : 0, 0),
                child: widget.below,
              ),
            ),
            Offstage(
              offstage: !widget.open,
              child: FractionalTranslation(
                translation: Offset(widget.open ? 1 - at : 0, 0),
                child: DecoratedBox(
                  // Lifts the page's edge off the list while it moves.
                  decoration: BoxDecoration(
                    boxShadow: [
                      if (at > 0 && at < 1)
                        BoxShadow(
                          color: Theme.of(context).colorScheme.shadow
                              .withValues(alpha: 0.12),
                          blurRadius: 24,
                        ),
                    ],
                  ),
                  child: Material(
                    color: Theme.of(context).colorScheme.surface,
                    child: widget.child,
                  ),
                ),
              ),
            ),
            if (pulls)
              PositionedDirectional(
                start: 0,
                top: 0,
                bottom: 0,
                width: _edge,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: _pull,
                  onHorizontalDragEnd: _release,
                  onHorizontalDragCancel: () => _in.animateTo(1),
                ),
              ),
          ],
        );
      },
    );
  }
}
