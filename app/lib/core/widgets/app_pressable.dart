import 'package:material_ui/material_ui.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

import 'package:revoked_app/core/design/motion.dart';
import 'package:revoked_app/core/state/local.dart';

/// Gives way a little under the finger or the mouse, so a press is felt
/// before anything happens. It only watches: the control inside handles the
/// tap itself.
class AppPressable extends StatefulWidget {
  final bool enabled;
  final Widget child;

  const AppPressable({super.key, this.enabled = true, required this.child});

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  final Local<bool> _down = Local(false);

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.enabled ? (_) => _down.value = true : null,
    onPointerUp: (_) => _down.value = false,
    onPointerCancel: (_) => _down.value = false,
    child: Observer(
      builder: (context) => AnimatedScale(
        scale: _down.value && widget.enabled ? 0.97 : 1,
        duration: AppMotion.of(context, AppMotion.quick),
        curve: AppMotion.curve,
        child: widget.child,
      ),
    ),
  );
}
