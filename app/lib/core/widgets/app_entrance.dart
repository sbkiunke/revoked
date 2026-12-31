import 'package:material_ui/material_ui.dart';

import 'package:revoked_app/core/design/motion.dart';
import 'package:revoked_app/core/design/spacing.dart';

/// Lets a page come up a little as it opens: once, and not again when
/// something on it changes. On a phone it only fades, as tabs there do.
class AppEntrance extends StatefulWidget {
  final Widget child;

  const AppEntrance({super.key, required this.child});

  @override
  State<AppEntrance> createState() => _AppEntranceState();
}

class _AppEntranceState extends State<AppEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  late final CurvedAnimation _at = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.curve,
  );
  bool _started = false;
  bool _rises = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AppMotion.reduced(context)) {
      _controller.value = 1;
      return;
    }
    _rises = !AppSpacing.isNarrow(context);
    _controller.duration = _rises ? AppMotion.duration : AppMotion.quick;
    _controller.forward();
  }

  @override
  void dispose() {
    _at.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _at,
    child: AnimatedBuilder(
      animation: _at,
      builder: (_, child) => Transform.translate(
        offset: Offset(0, _rises ? 8 * (1 - _at.value) : 0),
        child: child,
      ),
      child: widget.child,
    ),
  );
}
