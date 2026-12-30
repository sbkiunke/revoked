import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:revoked_app/core/design/app_colors.dart';
import 'package:revoked_app/core/design/motion.dart';
import 'package:revoked_app/core/design/radius.dart';
import 'package:revoked_app/core/design/spacing.dart';
import 'package:revoked_app/core/design/text_styles.dart';
import 'package:revoked_app/core/widgets/app_focus_ring.dart';

/// One place in the shell's navigation.
typedef ShellNavItem = ({IconData icon, String label});

/// The ink pill behind the current icon, in the bottom bar and on the rail.
const Size _pill = Size(56, 32);

/// A phone's bottom bar. One pill slides between the places, so the eye
/// follows it to where the tap led.
class ShellBottomBar extends StatelessWidget {
  final List<ShellNavItem> items;

  /// Null while the page on screen belongs to none of them.
  final int? selected;
  final ValueChanged<int> onSelected;

  const ShellBottomBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  static const TextStyle _label = TextStyle(
    fontFamily: AppFont.sans,
    fontSize: AppTextSize.small,
    height: 1.2,
    fontWeight: FontWeight.w600,
  );

  /// The longest name still fits its share of the bar in one line: with large
  /// text the names grow only as far as that, together.
  double _maxScale(double itemWidth) {
    var longest = 1.0;
    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: _label),
        textDirection: TextDirection.ltr,
      )..layout();
      longest = math.max(longest, painter.width);
      painter.dispose();
    }
    return math.max(0.8, (itemWidth - AppSpacing.xxs) / longest);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.canvas,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth / items.length;
            return MediaQuery.withClampedTextScaling(
              maxScaleFactor: _maxScale(width),
              child: Stack(
                children: [
                  _SlidingPill(
                    visible: selected != null,
                    left: ((selected ?? 0) + 0.5) * width - _pill.width / 2,
                    top: AppSpacing.sm,
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, item) in items.indexed)
                        Expanded(
                          child: _PillItem(
                            item: item,
                            selected: i == selected,
                            labelStyle: _label,
                            onTap: () {
                              AppHaptics.select();
                              onSelected(i);
                            },
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The navigation of a tablet and of a mid-sized window: every place with its
/// name under the icon, since a finger cannot rest on an icon to learn it.
class ShellRail extends StatelessWidget {
  final Widget leading;
  final List<ShellNavItem> items;
  final int? selected;
  final ValueChanged<int> onSelected;

  const ShellRail({
    super.key,
    required this.leading,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  static const double _width = 92;

  static const TextStyle _label = TextStyle(
    fontFamily: AppFont.sans,
    fontSize: AppTextSize.small,
    height: 1.2,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      right: false,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Builder(builder: _build),
      ),
    );
  }

  Widget _build(BuildContext context) {
    // Every place is as high as a name on two lines ("Works with Revoked"),
    // so the pill always has the same way to go.
    final scaler = MediaQuery.textScalerOf(context);
    final line = (scaler.scale(AppTextSize.small) * 1.2).ceilToDouble();
    final extent = AppSpacing.sm + _pill.height + AppSpacing.xxs + line * 2 + 6;
    return SizedBox(
      width: _width * (scaler.scale(10) / 10).clamp(1, 1.4),
      // A phone on its side is this wide but too short for every place.
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Column(
          children: [
            leading,
            AppSpacing.gapSm,
            LayoutBuilder(
              builder: (context, box) => Stack(
                children: [
                  _SlidingPill(
                    visible: selected != null,
                    left: (box.maxWidth - _pill.width) / 2,
                    top: (selected ?? 0) * extent + AppSpacing.sm,
                  ),
                  Column(
                    children: [
                      for (final (i, item) in items.indexed)
                        SizedBox(
                          height: extent,
                          width: double.infinity,
                          child: _PillItem(
                            item: item,
                            selected: i == selected,
                            labelStyle: _label,
                            labelLines: 2,
                            onTap: () {
                              AppHaptics.select();
                              onSelected(i);
                            },
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stays where it was and fades while no place is current, so it never
/// travels to a place nobody chose.
class _SlidingPill extends StatelessWidget {
  final bool visible;
  final double left;
  final double top;

  const _SlidingPill({
    required this.visible,
    required this.left,
    required this.top,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedPositioned(
      duration: AppMotion.of(context),
      curve: AppMotion.curve,
      left: left,
      top: top,
      width: _pill.width,
      height: _pill.height,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: AppMotion.of(context, AppMotion.quick),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: AppRadius.allPill,
          ),
        ),
      ),
    );
  }
}

class _PillItem extends StatelessWidget {
  final ShellNavItem item;
  final bool selected;
  final TextStyle labelStyle;
  final int labelLines;
  final VoidCallback onTap;

  const _PillItem({
    required this.item,
    required this.selected,
    required this.labelStyle,
    required this.onTap,
    this.labelLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quick = AppMotion.of(context, AppMotion.quick);
    return Semantics(
      button: true,
      selected: selected,
      child: AppFocusRing(
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.allMd,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, AppSpacing.sm, 2, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.fromSize(
                  size: _pill,
                  child: TweenAnimationBuilder<Color?>(
                    duration: quick,
                    tween: ColorTween(
                      end: selected
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                    ),
                    builder: (_, color, _) =>
                        Icon(item.icon, size: 22, color: color),
                  ),
                ),
                AppSpacing.gapXxs,
                AnimatedDefaultTextStyle(
                  duration: quick,
                  style: labelStyle.copyWith(
                    color: selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                  maxLines: labelLines,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  child: Text(item.label),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The places of the sidebar, one under the other. The current one stands on
/// a piece of the page's own tone that slides to wherever the person goes.
class ShellPlaceList extends StatelessWidget {
  final List<ShellNavItem> items;

  /// Null while the page on screen belongs to none of them.
  final int? selected;
  final ValueChanged<int> onSelected;

  const ShellPlaceList({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  static const double _extent = AppSpacing.minTarget + AppSpacing.xxs;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        AnimatedPositioned(
          duration: AppMotion.of(context),
          curve: AppMotion.curve,
          left: 0,
          right: 0,
          top: (selected ?? 0) * _extent,
          height: AppSpacing.minTarget,
          child: AnimatedOpacity(
            opacity: selected == null ? 0 : 1,
            duration: AppMotion.of(context, AppMotion.quick),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.canvasMarked,
                borderRadius: AppRadius.allPill,
              ),
              // Marked by more than a tint: a short ink bar as well.
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Container(
                  width: 3,
                  height: AppSpacing.xl,
                  margin: const EdgeInsetsDirectional.only(
                    start: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: AppRadius.allPill,
                  ),
                ),
              ),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, item) in items.indexed)
              _PlaceRow(
                item: item,
                selected: i == selected,
                onTap: () {
                  AppHaptics.select();
                  onSelected(i);
                },
              ),
          ],
        ),
      ],
    );
  }
}

class _PlaceRow extends StatelessWidget {
  final ShellNavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _PlaceRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
      child: Semantics(
        button: true,
        selected: selected,
        label: item.label,
        excludeSemantics: true,
        onTap: onTap,
        child: AppFocusRing(
          borderRadius: AppRadius.allPill,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: AppRadius.allPill,
              child: SizedBox(
                height: AppSpacing.minTarget,
                child: Row(
                  children: [
                    const SizedBox(width: AppSpacing.xl),
                    Icon(item.icon, size: 20, color: foreground),
                    AppSpacing.gapMd,
                    Expanded(
                      child: DefaultTextStyle.merge(
                        style: TextStyle(color: foreground),
                        child: AppText(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          bold: selected,
                        ),
                      ),
                    ),
                    AppSpacing.gapMd,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
