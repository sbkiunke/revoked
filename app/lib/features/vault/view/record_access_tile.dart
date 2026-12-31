import 'package:material_ui/material_ui.dart';

import 'package:revoked_app/core/design/app_colors.dart';
import 'package:revoked_app/core/design/app_icons.dart';
import 'package:revoked_app/core/design/motion.dart';
import 'package:revoked_app/core/design/radius.dart';
import 'package:revoked_app/core/design/spacing.dart';
import 'package:revoked_app/core/design/text_styles.dart';
import 'package:revoked_app/core/utils/dates.dart';
import 'package:revoked_app/core/widgets/app_button.dart';
import 'package:revoked_app/core/widgets/app_focus_ring.dart';
import 'package:revoked_app/core/widgets/app_status_badge.dart';
import 'package:revoked_app/core/widgets/app_switch.dart';
import 'package:revoked_app/features/shares/utils/record_access.dart';

/// One way a record is read from outside, with the two things to be done
/// about it: the switch pauses the link and takes it up again, Revoke ends
/// it for good.
class RecordAccessTile extends StatelessWidget {
  final RecordAccess access;

  /// While the link is being changed, so nothing is pressed twice.
  final bool busy;
  final VoidCallback onOpen;
  final ValueChanged<bool> onActive;
  final VoidCallback onRevoke;

  const RecordAccessTile({
    super.key,
    required this.access,
    required this.onOpen,
    required this.onActive,
    required this.onRevoke,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final link = access.link;
    final status = link.status;
    final live = status == 'active' || status == 'paused';
    final name = link.label.trim().isEmpty ? 'Unnamed link' : link.label;
    final ends = live ? dayOf(link.expiresAt) : null;
    final withdraws = access.kind == AccessKind.requestAnswer;

    return AppFocusRing(
      borderRadius: AppRadius.allLg,
      child: Material(
        color: live ? scheme.surfaceContainer : scheme.surface,
        animationDuration: AppMotion.of(context),
        clipBehavior: Clip.antiAlias,
        // A closed link steps back: the outline of a card, without the card.
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.allLg,
          side: BorderSide(
            color: live ? Colors.transparent : scheme.outlineVariant,
          ),
        ),
        child: InkWell(
          onTap: onOpen,
          borderRadius: AppRadius.allLg,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: scheme.surfaceContainerHighest,
                      foregroundColor: scheme.onSurface,
                      child: Icon(switch (access.kind) {
                        AccessKind.link => AppIcons.link,
                        AccessKind.requestAnswer => AppIcons.inboxFill,
                        AccessKind.tool => AppIcons.plug,
                      }, size: 20),
                    ),
                    AppSpacing.gapMd,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppText(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ).bold,
                          AppText(
                            // Shared directly is the usual way and goes
                            // without saying.
                            access.viaAlias == null && access.viaSection == null
                                ? access.audience
                                : '${access.audience} · ${access.route}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ).small.muted,
                        ],
                      ),
                    ),
                    if (live) ...[
                      AppSpacing.gapSm,
                      Semantics(
                        label: 'Access through $name',
                        child: AppSwitch(
                          value: status == 'active',
                          activeColor: scheme.success,
                          onChanged: busy ? null : onActive,
                        ),
                      ),
                    ],
                  ],
                ),
                AppSpacing.gapLg,
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppButton.smallExtent,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xxs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            AnimatedSwitcher(
                              duration: AppMotion.of(context, AppMotion.quick),
                              child: StatusLabel(status, key: ValueKey(status)),
                            ),
                            if (ends != null) AppText('Ends $ends').small.muted,
                          ],
                        ),
                      ),
                      if (live)
                        AppButton(
                          icon: AppIcons.shieldSlash,
                          label: withdraws ? 'Withdraw' : 'Revoke',
                          style: AppButtonStyle.danger,
                          size: AppButtonSize.small,
                          onTap: busy ? null : onRevoke,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tiles in one column on a phone and two where there is room, each pair as
/// high as its taller half.
class TileGrid extends StatelessWidget {
  final List<Widget> children;

  const TileGrid({super.key, required this.children});

  static const double _twoColumns = 620;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= _twoColumns ? 2 : 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i += columns) ...[
              if (i > 0) AppSpacing.gapMd,
              if (columns == 1)
                children[i]
              else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: children[i]),
                      AppSpacing.gapMd,
                      Expanded(
                        child: i + 1 < children.length
                            ? children[i + 1]
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}
