import 'package:material_ui/material_ui.dart';
import 'package:revoked_app/core/design/app_icons.dart';
import 'package:revoked_app/core/design/motion.dart';

/// The app's only switch. Exists so the toggle inside a settings row and the
/// toggle sitting inline in a table are the same control at the same density.
class AppSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool showCheckIcon;

  /// The track while on, for a switch that stands for a status, such as a
  /// link that can be read. Ink otherwise.
  final Color? activeColor;

  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.showCheckIcon = false,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Switch.adaptive(
      value: value,
      onChanged: onChanged == null
          ? null
          : (value) {
              AppHaptics.select();
              onChanged!(value);
            },
      activeTrackColor: activeColor,
      // Off has to be seen too: a grey that stands clear of page and card.
      inactiveTrackColor: onChanged == null ? null : scheme.outline,
      inactiveThumbColor: onChanged == null ? null : scheme.surface,
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbIcon: showCheckIcon
          ? WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? const Icon(AppIcons.check, size: 16)
                  : null,
            )
          : null,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }
}
