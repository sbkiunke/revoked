import 'package:material_ui/material_ui.dart';

import 'package:revoked_app/core/design/app_colors.dart';
import 'package:revoked_app/core/design/app_icons.dart';
import 'package:revoked_app/core/design/motion.dart';
import 'package:revoked_app/core/design/radius.dart';
import 'package:revoked_app/core/design/spacing.dart';
import 'package:revoked_app/core/design/text_styles.dart';
import 'package:revoked_app/core/widgets/app_pressable.dart';
import 'package:revoked_app/core/widgets/redacted_value.dart';

/// A record's value on a card of its own, the one dark thing on the page:
/// what everything else on it is about.
class RecordValueCard extends StatelessWidget {
  /// Where the record is filed, or what stands in for it.
  final String place;

  /// What the value is: "IBAN", "File".
  final String type;
  final IconData icon;
  final String value;

  /// Null for a value that is never hidden; otherwise whether it is now.
  final bool? hidden;
  final VoidCallback? onToggle;

  const RecordValueCard({
    super.key,
    required this.place,
    required this.type,
    required this.icon,
    required this.value,
    this.hidden,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final masked = hidden ?? false;
    final toggle = onToggle;
    return Material(
      color: scheme.valueCard,
      borderRadius: AppRadius.allLg,
      clipBehavior: Clip.antiAlias,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: scheme.onValueCard),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 184),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Icon(icon, size: 18, color: scheme.onValueCardMuted),
                      AppSpacing.gapSm,
                      Expanded(child: _muted(context, place, maxLines: 1)),
                      if (hidden != null && toggle != null)
                        _ShowButton(hidden: masked, onTap: toggle),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xxl),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedSwitcher(
                      duration: AppMotion.of(context),
                      switchInCurve: AppMotion.curve,
                      switchOutCurve: AppMotion.exitCurve,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: AlignmentDirectional.bottomStart,
                        children: [...previous, ?current],
                      ),
                      child: masked
                          ? Padding(
                              key: const ValueKey('hidden'),
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: RedactionBar(
                                color: scheme.onValueCard,
                                width: (value.length * 9.0).clamp(48.0, 240.0),
                              ),
                            )
                          : _shown(),
                    ),
                    AppSpacing.gapXxs,
                    _muted(context, type),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A short value is what the page is about and is set large; a long one,
  /// such as a note, reads better at the size of text.
  Widget _shown() {
    final text = AppText(
      value,
      key: const ValueKey('shown'),
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
    ).mono;
    return value.length <= 34 ? text.header : text;
  }

  Widget _muted(BuildContext context, String text, {int? maxLines}) =>
      DefaultTextStyle.merge(
        style: TextStyle(color: Theme.of(context).colorScheme.onValueCardMuted),
        child: AppText(
          text,
          maxLines: maxLines,
          overflow: maxLines == null ? null : TextOverflow.ellipsis,
        ).small,
      );
}

class _ShowButton extends StatelessWidget {
  final bool hidden;
  final VoidCallback onTap;

  const _ShowButton({required this.hidden, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: hidden ? 'Hidden value. Show' : 'Hide value',
      excludeSemantics: true,
      onTap: onTap,
      child: AppPressable(
        child: TextButton.icon(
          onPressed: () {
            AppHaptics.select();
            onTap();
          },
          style: TextButton.styleFrom(
            foregroundColor: scheme.onValueCard,
            backgroundColor: scheme.onValueCard.withValues(alpha: 0.14),
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            shape: const StadiumBorder(),
          ),
          icon: Icon(hidden ? AppIcons.eye : AppIcons.eyeSlash, size: 18),
          label: Text(hidden ? 'Show' : 'Hide'),
        ),
      ),
    );
  }
}
