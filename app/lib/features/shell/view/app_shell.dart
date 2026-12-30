import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:go_router/go_router.dart';
import 'package:revoked_app/core/design/app_colors.dart';
import 'package:revoked_app/core/design/app_icons.dart';
import 'package:revoked_app/core/design/radius.dart';
import 'package:revoked_app/core/design/spacing.dart';
import 'package:revoked_app/core/state/sheet_tracker.dart';
import 'package:revoked_app/core/router/app_router.dart';
import 'package:revoked_app/core/state/shell_slots.dart';
import 'package:revoked_app/core/stores.dart';
import 'package:revoked_app/core/widgets/app_bar_title.dart';
import 'package:revoked_app/core/widgets/app_button.dart';
import 'package:revoked_app/core/widgets/app_search_field.dart';
import 'package:revoked_app/core/widgets/app_key_hint.dart';
import 'package:revoked_app/core/widgets/app_options_sheet.dart';
import 'package:revoked_app/core/widgets/feature_notice.dart';
import 'package:revoked_app/features/settings/view/settings_pages.dart';
import 'package:revoked_app/features/shell/view/account_menu.dart';
import 'package:revoked_app/features/shell/view/link_search_sheet.dart';
import 'package:revoked_app/features/shell/utils/new_actions.dart';
import 'package:revoked_app/features/shell/view/new_picker.dart';
import 'package:revoked_app/features/shell/view/shell_navigation.dart';

/// One of the shell's places, keyed by its root in `AppRoutes.allDestinations`.
class _Destination {
  final String route;
  final IconData icon;
  final String label;

  const _Destination(this.route, this.icon, this.label);

  ShellNavItem get item => (icon: icon, label: label);
}

const _places = [
  _Destination(AppRoutes.overview, AppIcons.home, 'Home'),
  _Destination(AppRoutes.vault, AppIcons.safe, 'Vault'),
  _Destination(AppRoutes.shared, AppIcons.share, 'Shares'),
  _Destination(AppRoutes.requests, AppIcons.inboxFill, 'Requests'),
  _Destination(AppRoutes.attestations, AppIcons.attestation, 'Attestations'),
  _Destination(AppRoutes.contacts, AppIcons.person, 'Contacts'),
  _Destination(AppRoutes.worksWith, AppIcons.worksWith, 'Works with Revoked'),
];

/// The places the person has on, in their fixed order: a feature turned off
/// takes its tab away and the rest close up without changing places.
List<_Destination> _shownDestinations() => [
  for (final root in AppRoutes.destinations)
    _places.firstWhere((d) => d.route == root),
];

/// How many of the shown destinations a phone's bottom bar holds; the rest sit
/// behind More. A sixth tab leaves under 64 pixels each on a small phone,
/// where longer labels break mid-word.
const _phoneBarDestinations = 4;

/// The frame around every signed-in screen.
///
/// The same destinations at every width: a bottom bar with More on a phone, a
/// rail on a mid-sized window and a sidebar on a wide one. One "New" button,
/// in the navigation or floating on a phone, opens the picker for everything
/// that can be created; search and the account menu are reachable from every
/// layout.
class AppShell extends StatefulWidget {
  final Widget child;

  const AppShell({super.key, required this.child});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// The destination last shown, so the bottom bar still has one to sit on
  /// while Settings is open.
  String _lastRoot = AppRoutes.vault;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Notifications power the bell, which is visible on every screen.
      Stores.notifications.load();
      Stores.notifications.startPolling();
      // Which tabs show is the person's choice crossed with what the
      // workspace lets them do: the catalogue names the permission each
      // feature needs, and the roster says which of those they hold.
      Stores.features.loadIfDue();
      // What this person may do in the workspace, such as publishing to its
      // vault, gates the create and edit sheets on every screen.
      if (Stores.auth.isAuthenticated) {
        Stores.settings.loadWorkspaces(Stores.auth.userId);
      }
      final ws = Stores.auth.activeWorkspace ?? '';
      if (ws.isNotEmpty && Stores.invites.members.isEmpty) {
        Stores.invites.loadMembers(ws);
      }
    });
  }

  @override
  void dispose() {
    Stores.notifications.stopPolling();
    super.dispose();
  }

  void _go(int index) => context.go(AppRoutes.destinations[index]);

  void _openNew(String? root) => openNewPicker(context, destination: root);

  void _openMore() {
    final shown = _shownDestinations();
    showAppOptionsSheet(
      context: context,
      title: 'More',
      actions: [
        AppSheetAction(
          icon: AppIcons.plus,
          label: 'Create something new',
          onTap: () => _openNew(AppRoutes.rootOf(_lastRoot)),
        ),
        for (var i = _phoneBarDestinations; i < shown.length; i++)
          AppSheetAction(
            icon: shown[i].icon,
            label: shown[i].label,
            onTap: () => _go(i),
          ),
        AppSheetAction(
          icon: AppIcons.personGear,
          label: 'Settings',
          onTap: () => context.go(AppRoutes.settings),
        ),
      ],
    );
  }

  /// A control the active screen registered, with the gap that belongs to it —
  /// an unclaimed slot takes no space at all.
  Widget _slot(ShellSlot slot) {
    return Observer(
      builder: (context) {
        final builder = slot.builder;
        if (builder == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(right: AppSpacing.xs),
          child: builder(context),
        );
      },
    );
  }

  /// The screen's own title, or the place's name while it has none. On a
  /// list only its own claim counts: see [ShellSlot.builderAt].
  Widget _title(String? root, {required bool isSubPage}) {
    final path = GoRouterState.of(context).uri.path;
    final onNotifications = path.startsWith(AppRoutes.notifications);
    final fallback = root != null
        ? _places.firstWhere((d) => d.route == root).label
        : onNotifications
        ? 'Notifications'
        : 'Settings';
    return Observer(
      builder: (context) =>
          (isSubPage
                  ? ShellSlots.title.builder
                  : ShellSlots.title.builderAt(path))
              ?.call(context) ??
          AppBarTitle(title: fallback),
    );
  }

  /// The screen, with a word above it when it belongs to a feature the
  /// person has off: a link or an old bookmark still opens the page, and
  /// the notice is what keeps that from being a dead end.
  Widget _body(String path) {
    final root = AppRoutes.rootOf(path) ?? '';
    final feature = featureForLocation(path);
    // Rebuilt collection pages own their titles, search and primary actions.
    Widget host(Widget child) =>
        root == AppRoutes.vault ||
            root == AppRoutes.shared ||
            root == AppRoutes.requests ||
            root == AppRoutes.contacts ||
            root == AppRoutes.attestations ||
            root == AppRoutes.overview
        ? child
        : ShellSearchHost(root: root, child: child);
    if (feature == null) return host(widget.child);
    return host(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FeatureNotice(feature),
          Expanded(child: widget.child),
        ],
      ),
    );
  }

  bool get _titleInBody {
    final uri = GoRouterState.of(context).uri;
    // A phone names these in the top bar; their create button floats.
    if (AppSpacing.isNarrow(context) && _phoneTitled.contains(uri.path)) {
      return false;
    }
    if ([
      AppRoutes.overview,
      AppRoutes.requests,
      AppRoutes.contacts,
      AppRoutes.attestations,
      AppRoutes.worksWith,
    ].contains(uri.path)) {
      return true;
    }
    if (uri.path == AppRoutes.shared ||
        (AppRoutes.rootOf(uri.path) == AppRoutes.shared &&
            MediaQuery.sizeOf(context).width >= AppSpacing.wideWidth)) {
      return true;
    }
    // Settings and its topics name themselves above their groups.
    final segments = uri.pathSegments;
    if (uri.path == AppRoutes.settings ||
        (segments.length == 2 &&
            '/${segments.first}' == AppRoutes.settings &&
            SettingsPage.fromSlug(segments[1]) != null)) {
      return true;
    }
    return uri.path == AppRoutes.vault &&
        Stores.vault.editingSectionId == null &&
        !uri.queryParameters.containsKey('editShareId') &&
        !uri.queryParameters.containsKey('shareFilterId');
  }

  static const _phoneTitled = [
    AppRoutes.overview,
    AppRoutes.vault,
    AppRoutes.shared,
    AppRoutes.requests,
    AppRoutes.contacts,
  ];

  @override
  Widget build(BuildContext context) {
    // Which places show follows the feature store, so the frame is reactive.
    return Observer(builder: _build);
  }

  Widget _build(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;
    ShellSlots.title.location = path;
    final root = AppRoutes.rootOf(path);
    final destination = AppRoutes.destinationOf(path);
    if (destination != null) _lastRoot = root!;
    final width = MediaQuery.sizeOf(context).width;
    final isSubPage = path != (root ?? AppRoutes.settings);
    return _BackToHome(
      path: path,
      parent: isSubPage ? root ?? AppRoutes.settings : null,
      child: width < AppSpacing.narrowWidth
          ? _narrow(root, destination, path, isSubPage: isSubPage)
          : _wide(
              root,
              destination,
              path,
              isSubPage: isSubPage,
              sidebar: width >= AppSpacing.wideWidth,
            ),
    );
  }

  /// A sub-page keeps the title space beside its back arrow.
  Widget _narrow(
    String? root,
    int? destination,
    String path, {
    required bool isSubPage,
  }) {
    // The list's search, filters and order, behind one button that opens
    // them in a sheet; an empty list keeps it too, so it never moves.
    final search = isSubPage ? null : ShellSlots.search.toolbarFor(root);
    return Scaffold(
      floatingActionButton: Observer(
        builder: (_) {
          // Yields while a sheet is up, so it never covers a sheet's actions.
          final action = pageActionFor(path);
          if (action == null ||
              SheetTracker.anyOpen ||
              (path != root && subPageActionFor(path) == null)) {
            return const SizedBox.shrink();
          }
          return FloatingActionButton.extended(
            heroTag: 'shell-new',
            onPressed: () => action.start(context),
            icon: Icon(action.icon, size: 18),
            label: Text(action.label),
          );
        },
      ),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leadingWidth: isSubPage
            ? null
            : AppSpacing.lg + AppButton.normalExtent + AppSpacing.xs,
        leading: isSubPage
            ? null
            : const Padding(
                padding: EdgeInsets.only(
                  left: AppSpacing.lg,
                  right: AppSpacing.xs,
                ),
                child: Center(child: AccountMenu()),
              ),
        titleSpacing: isSubPage ? AppSpacing.lg : AppSpacing.xs,
        title: _titleInBody ? null : _title(root, isSubPage: isSubPage),
        actions: [
          _slot(ShellSlots.action),
          ?search?.button(),
          AppButton(
            // The link, not a magnifier: a magnifier is a list's own search.
            icon: AppIcons.link,
            style: AppButtonStyle.ghost,
            tooltip: 'Open link or go to',
            onTap: () => openLinkSearchSheet(context),
          ),
          AppSpacing.gapXs,
          const _NotificationBell(),
          AppSpacing.gapXs,
        ],
      ),
      body: _body(path),
      bottomNavigationBar: _bottomBar(destination),
    );
  }

  Widget _bottomBar(int? destination) {
    final shown = _shownDestinations();
    final onBar = shown.take(_phoneBarDestinations).toList();
    return ShellBottomBar(
      // A place past the bar shows More as current; on Settings none is.
      selected: destination == null ? null : min(destination, onBar.length),
      onSelected: (i) => i == onBar.length ? _openMore() : _go(i),
      items: [
        for (final d in onBar) d.item,
        (icon: AppIcons.threeDots, label: 'More'),
      ],
    );
  }

  Widget _wide(
    String? root,
    int? destination,
    String path, {
    required bool isSubPage,
    required bool sidebar,
  }) {
    final shown = _shownDestinations();
    // A page's own "New …" belongs to its list. A detail page has its own
    // actions, and the navigation's New is always at hand; only Shares keeps
    // its list beside the open link on a wide window.
    final onList =
        path == root ||
        subPageActionFor(path) != null ||
        (sidebar && root == AppRoutes.shared);
    final listSearch = onList ? ShellSlots.search.toolbarFor(root) : null;
    final onSettings =
        path == AppRoutes.settings || path.startsWith('${AppRoutes.settings}/');
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.canvas,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sidebar)
            _Sidebar(
              shown: shown,
              destination: destination,
              onSelect: _go,
              onNew: () => _openNew(root),
            )
          else
            ShellRail(
              // Settings follows the places as one more destination, so it
              // looks and sits like them.
              selected: onSettings ? shown.length : destination,
              onSelected: (i) =>
                  i == shown.length ? context.go(AppRoutes.settings) : _go(i),
              // On the rail rather than in a top bar of their own, so the
              // page starts at the top of the window.
              leading: _RailCommandPanel(
                notificationsSelected: path == AppRoutes.notifications,
                onNew: () => _openNew(root),
              ),
              items: [
                for (final d in shown) d.item,
                (icon: AppIcons.personGear, label: 'Settings'),
              ],
            ),
          Expanded(
            child: _PagePanel(
              margin: sidebar ? AppSpacing.md : AppSpacing.sm,
              child: Scaffold(
                // Pages that name themselves need no bar: the sidebar or the
                // rail carries search, the link field and notifications.
                appBar: _titleInBody
                    ? null
                    : AppBar(
                        titleSpacing: AppSpacing.screenH(context),
                        title: _title(root, isSubPage: isSubPage),
                        actions: [
                          _slot(ShellSlots.action),
                          // The sidebar carries its own "Open link or go to", so it is not repeated.
                          // A mid-sized window keeps the bar's room for the title and
                          // the page's action, and searches from an icon.
                          // Beside a list's Search and filter a field would read as
                          // the list's own search, so it stays an icon there.
                          // The rail has the link button, so no search field here.
                          // The list's search, filters and order, behind one button
                          // that opens them under it; an empty list keeps it too.
                          if (listSearch != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: AppSpacing.xs,
                              ),
                              child: listSearch.button(),
                            ),
                          SizedBox(width: AppSpacing.screenH(context)),
                        ],
                      ),
                body: _body(path),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The page beside the navigation: a rounded panel on the canvas, clear of
/// the status bar. Its foot runs under the home indicator, so a list there
/// scrolls through instead of stopping above it.
class _PagePanel extends StatelessWidget {
  final double margin;
  final Widget child;

  const _PagePanel({required this.margin, required this.child});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      left: false,
      bottom: false,
      minimum: EdgeInsets.fromLTRB(0, margin, margin, margin),
      child: Padding(
        padding: EdgeInsets.only(bottom: margin),
        child: ClipRRect(borderRadius: AppRadius.allPanel, child: child),
      ),
    );
  }
}

/// The phone's back button, on Android: one level up from a page opened
/// straight at its address, then Home, and only from Home out of the app.
class _BackToHome extends StatelessWidget {
  final String path;

  /// The list a page belongs to; null on the list itself.
  final String? parent;
  final Widget child;

  const _BackToHome({
    required this.path,
    required this.parent,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final home = AppRoutes.destinations.first;
    return PopScope(
      canPop: !android || path == home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go(parent ?? home);
      },
      child: child,
    );
  }
}

/// The wide layout's navigation: the workspace and account on top with the
/// grouped workspace controls, followed by destinations and settings.
class _Sidebar extends StatelessWidget {
  final List<_Destination> shown;
  final int? destination;
  final ValueChanged<int> onSelect;
  final VoidCallback onNew;

  const _Sidebar({
    required this.shown,
    required this.destination,
    required this.onSelect,
    required this.onNew,
  });

  /// Home has its own icon beside New rather than a second navigation row.
  bool _isHome(int i) => shown[i].route == AppRoutes.overview;

  static const double width = 256;

  @override
  Widget build(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;
    final onSettings = path.startsWith(AppRoutes.settings);
    final onNotifications = path.startsWith(AppRoutes.notifications);
    final homeIndex = shown.indexWhere((d) => d.route == AppRoutes.overview);
    final places = [
      for (var i = 0; i < shown.length; i++)
        if (!_isHome(i)) i,
    ];
    final current = places.indexOf(destination ?? -1);
    return SizedBox(
      width: width,
      child: SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SidebarCommandPanel(
                homeSelected: destination == homeIndex && homeIndex >= 0,
                onHome: homeIndex < 0 ? null : () => onSelect(homeIndex),
                notificationsSelected: onNotifications,
                onNew: onNew,
              ),
              AppSpacing.gapLg,
              Semantics(
                container: true,
                explicitChildNodes: true,
                label: 'Main navigation',
                child: ShellPlaceList(
                  selected: current < 0 ? null : current,
                  onSelected: (i) => onSelect(places[i]),
                  items: [for (final i in places) shown[i].item],
                ),
              ),
              const Spacer(),
              ShellPlaceList(
                selected: onSettings ? 0 : null,
                onSelected: (_) => context.go(AppRoutes.settings),
                items: const [(icon: AppIcons.personGear, label: 'Settings')],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One workspace control surface: context, search, then a shared action bar.
class _SidebarCommandPanel extends StatelessWidget {
  final bool homeSelected;
  final VoidCallback? onHome;
  final bool notificationsSelected;
  final VoidCallback onNew;

  const _SidebarCommandPanel({
    required this.homeSelected,
    required this.onHome,
    required this.notificationsSelected,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final create = AppButton(
      icon: AppIcons.plus,
      label: 'New',
      size: AppButtonSize.small,
      borderRadius: AppRadius.allPill,
      tooltip: 'Create something new (N)',
      onTap: onNew,
    );
    final home = onHome == null
        ? null
        : Semantics(
            selected: homeSelected,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: AppRadius.allPill,
                color: homeSelected ? scheme.canvasMarked : Colors.transparent,
              ),
              child: AppButton(
                icon: AppIcons.home,
                label: 'Home',
                style: AppButtonStyle.ghost,
                size: AppButtonSize.small,
                borderRadius: AppRadius.allPill,
                onTap: onHome,
              ),
            ),
          );
    final bell = _NotificationBell(
      selected: notificationsSelected,
      size: AppButtonSize.small,
      borderRadius: AppRadius.allPill,
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Workspace controls',
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.xxs,
                AppSpacing.sm,
                AppSpacing.xxs,
                AppSpacing.xxs,
              ),
              child: AccountMenu(expanded: true),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xxs,
                AppSpacing.xxs,
                AppSpacing.xxs,
                AppSpacing.md,
              ),
              child: AppSearchTrigger(
                icon: AppIcons.search,
                hint: 'Search everything…',
                compact: true,
                height: AppButton.normalExtent,
                borderRadius: AppRadius.allPill,
                trailing: const AppKeyHint('/'),
                onTap: () => openLinkSearchSheet(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
              child: Builder(
                builder: (context) {
                  final navigation = Row(
                    children: [
                      if (home case final home?) ...[
                        Flexible(child: home),
                        AppSpacing.gapXs,
                      ],
                      bell,
                    ],
                  );
                  // Large text has no room for all three on one line.
                  if (MediaQuery.textScalerOf(context).scale(16) > 22) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [navigation, AppSpacing.gapSm, create],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: navigation),
                      AppSpacing.gapSm,
                      create,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The notifications bell with an unread dot: in the top bar without the
/// sidebar, beside the workspace in it. [selected] while Notifications is
/// open, as the sidebar marks the page on screen.
class _NotificationBell extends StatelessWidget {
  final bool selected;
  final AppButtonSize size;
  final BorderRadius borderRadius;

  const _NotificationBell({
    this.selected = false,
    this.size = AppButtonSize.normal,
    this.borderRadius = AppRadius.allPill,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Observer(
      builder: (_) {
        final unread = Stores.notifications.unreadCount;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // The current page's fill, as on the sidebar's own rows.
            if (selected)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.canvasMarked,
                    borderRadius: borderRadius,
                  ),
                ),
              ),
            AppButton(
              size: size,
              borderRadius: borderRadius,
              icon: AppIcons.bell,
              style: AppButtonStyle.ghost,
              tooltip: unread > 0
                  ? 'Notifications, $unread unread'
                  : 'Notifications',
              onTap: () => context.go(AppRoutes.notifications),
            ),
            if (unread > 0)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: scheme.error,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The rail's workspace controls in one surface, as the sidebar groups
/// them: the account, then search and notifications, then New.
class _RailCommandPanel extends StatelessWidget {
  final bool notificationsSelected;
  final VoidCallback onNew;

  const _RailCommandPanel({
    required this.notificationsSelected,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget divider() => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: SizedBox(
        width: AppSpacing.xl,
        child: Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Workspace controls',
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.xxs),
                child: AccountMenu(),
              ),
              divider(),
              AppButton(
                icon: AppIcons.link,
                style: AppButtonStyle.ghost,
                tooltip: 'Open link or go to',
                onTap: () => openLinkSearchSheet(context),
              ),
              AppSpacing.gapXxs,
              _NotificationBell(selected: notificationsSelected),
              divider(),
              AppButton(
                icon: AppIcons.plus,
                tooltip: 'Create something new (N)',
                onTap: onNew,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
