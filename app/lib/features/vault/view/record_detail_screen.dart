import 'package:material_ui/material_ui.dart';
import 'package:revoked_app/features/vault/view/record_actions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:go_router/go_router.dart';
import 'package:revoked_app/core/utils/dates.dart';
import 'package:revoked_app/core/crypto/sealed_formats.dart';
import 'package:revoked_app/core/design/app_icons.dart';
import 'package:revoked_app/core/design/motion.dart';
import 'package:revoked_app/core/design/spacing.dart';
import 'package:revoked_app/core/design/text_styles.dart';
import 'package:revoked_app/core/files/file_saver.dart';
import 'package:revoked_app/core/models/reminder.dart';
import 'package:revoked_app/core/models/record.dart' as models;
import 'package:revoked_app/core/router/app_router.dart';
import 'package:revoked_app/core/state/local.dart';
import 'package:revoked_app/core/state/shell_slots.dart';
import 'package:revoked_app/core/stores.dart';
import 'package:revoked_app/core/widgets/access_sheet.dart';
import 'package:revoked_app/core/widgets/tool_tag.dart';
import 'package:revoked_app/core/utils/people.dart';
import 'package:revoked_app/core/widgets/app_alert.dart';
import 'package:revoked_app/core/widgets/app_animated_size.dart';
import 'package:revoked_app/core/widgets/app_badge.dart';
import 'package:revoked_app/core/widgets/audience_tag.dart';
import 'package:revoked_app/core/widgets/app_bar_title.dart';
import 'package:revoked_app/core/widgets/app_button.dart';
import 'package:revoked_app/core/widgets/app_detail.dart';
import 'package:revoked_app/core/widgets/app_dialog.dart';
import 'package:revoked_app/core/widgets/app_empty_state.dart';
import 'package:revoked_app/core/widgets/app_list_group.dart';
import 'package:revoked_app/core/widgets/app_list_row.dart';
import 'package:revoked_app/core/widgets/app_skeleton.dart';
import 'package:revoked_app/core/widgets/app_toast.dart';
import 'package:revoked_app/core/widgets/file_view_sheet.dart';
import 'package:revoked_app/features/reminders/view/reminder_sheet.dart';
import 'package:revoked_app/features/shares/utils/record_access.dart';
import 'package:revoked_app/features/shares/view/share_create_sheet.dart';
import 'package:revoked_app/features/vault/utils/record_type_utils.dart';
import 'package:revoked_app/features/settings/view/settings_pages.dart';
import 'package:revoked_app/features/vault/view/record_create_sheet.dart';
import 'package:revoked_app/features/vault/view/record_edit_sheet.dart';
import 'package:revoked_app/features/vault/view/record_access_tile.dart';
import 'package:revoked_app/features/vault/view/record_value_card.dart';

/// One vault record, opened from the Vault list: its value, which links hand
/// it out, where it is filed, and the actions on it.
class RecordDetailScreen extends StatefulWidget {
  final String recordId;

  const RecordDetailScreen({super.key, required this.recordId});

  @override
  State<RecordDetailScreen> createState() => _RecordDetailScreenState();
}

class _RecordDetailScreenState extends State<RecordDetailScreen> {
  /// Set while the record is being deleted, so the button spins.
  final Local<bool> _deleting = Local(false);

  /// The link being paused or taken up again.
  final Local<String?> _changing = Local(null);

  /// Links in view before the rest is asked for.
  static const int _accessPreview = 6;
  final Local<bool> _allAccess = Local(false);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ShellSlots.title.claim(_title);
      // Opened straight from a link, the list has not loaded anything yet.
      if (Stores.vault.records.isEmpty) Stores.vault.loadRecords();
      if (Stores.shares.shares.isEmpty) Stores.shares.loadShares();
      // Always: one may have fired, or been added on another device.
      Stores.reminders.load();
    });
  }

  @override
  void dispose() {
    ShellSlots.title.release(_title);
    super.dispose();
  }

  models.Record? _find(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final r in Stores.vault.records) {
      if (r.id == id) return r;
    }
    return null;
  }

  models.Record? get _record => _find(widget.recordId);

  void _back() => context.go(AppRoutes.vault);

  String _name(models.Record r) => r.label.isEmpty ? r.key : r.label;

  Widget _title(BuildContext context) {
    return AppBarTitle(title: 'Vault', onBack: _back);
  }

  /// An alias carries no value of its own; it forwards its parent's.
  String _value(models.Record r) =>
      r.isAlias ? (_find(r.aliasOf)?.value ?? '') : r.value;

  @override
  Widget build(BuildContext context) {
    return Observer(
      builder: (_) {
        final record = _record;
        if (record == null) {
          if (Stores.vault.isLoading) {
            return const AppDetailSkeleton(
              badges: ['text'],
              primary: 'Copy value',
              icons: 3,
              sections: [
                AppSkeletonGroup('Value'),
                AppSkeletonGroup('Who can see this'),
                AppSkeletonGroup('Sections'),
                AppSkeletonGroup('Reminders'),
              ],
            );
          }
          return AppEmptyState(
            icon: AppIcons.safe,
            title: 'Record not found',
            subtitle: 'The record may have been deleted.',
            action: AppButton(
              icon: AppIcons.arrowLeft,
              label: 'Back to vault',
              style: AppButtonStyle.accent,
              onTap: _back,
            ),
          );
        }

        final openAccess = accessForRecord(
          record.id,
          links: Stores.shares.shares,
          sections: Stores.vault.sections,
          records: Stores.vault.records,
        ).where((a) => a.isOpen).length;
        return AppDetailPage(
          header: _BesideHeader(
            card: _valueCard(record),
            header: _header(context, record),
          ),
          sections: [
            if (record.unsealedElsewhere) _unsealedElsewhereAlert(record),
            _sharedIn(context, record),
            if (record.sealed) _readableBy(record),
            _Halves(
              start: [_sections(record), _reminders(context, record)],
              end: _details(record),
            ),
            AppDetailManage(
              note: openAccess == 0
                  ? null
                  : '$openAccess open '
                        '${openAccess == 1 ? 'link shows' : 'links show'} '
                        'this record. Deleting it removes it from '
                        '${openAccess == 1 ? 'that link' : 'them'}. The '
                        '${openAccess == 1 ? 'link stays' : 'links stay'} '
                        'open.',
              actions: [
                AppButton(
                  icon: AppIcons.trash,
                  label: 'Delete',
                  style: AppButtonStyle.danger,
                  busy: _deleting.value,
                  onTap: _deleting.value
                      ? null
                      : () => _confirmDelete(context, record),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  AppDetailHeader _header(BuildContext context, models.Record r) {
    final store = Stores.vault;
    return AppDetailHeader(
      // The type is a fact about the record, not a state, so it reads with
      // the key rather than among the badges.
      badges: [
        // Everyone who sees it: its own audience and its sections' together.
        // The Sections list below says which section opens it to whom.
        AudienceTag(
          Audience.combined([
            Audience(r.audienceKind, r.audienceGroups),
            for (final s in store.sections)
              if (s.records.contains(r.id))
                Audience(s.audienceKind, s.audienceGroups),
          ]),
        ),
        if (r.sealed)
          const AppBadge(icon: AppIcons.lock, label: 'End-to-end encrypted'),
        if (r.isAlias) const AppBadge(icon: AppIcons.link, label: 'Alias'),
        if (r.isRequested)
          AppBadge(
            icon: AppIcons.inboxFill,
            label: 'Requested by ${r.requestedBy}',
          ),
        if (r.isWrittenByTool)
          AppBadge(icon: AppIcons.plug, label: 'Added by ${r.writerName}'),
      ],
      title: _name(r),
      subtitle: '${r.key} · ${RecordTypeUtils.label(r.type)}',
      subtitleMono: true,
      primaryAction: r.isFile && !r.isLocked
          ? AppButton(
              icon: AppIcons.eye,
              label: 'View',
              onTap: () => _viewFile(r),
            )
          : r.isLocked
          ? AppButton(
              icon: AppIcons.personPlus,
              label: 'Add this device',
              onTap: () => context.go(
                AppRoutes.settingsPage(SettingsPage.encryption.slug),
              ),
            )
          : AppButton(
              icon: AppIcons.copy,
              label: 'Copy value',
              onTap: () {
                Clipboard.setData(ClipboardData(text: _value(r)));
                AppToast.success(context, 'Copied to clipboard');
              },
            ),
      secondaryActions: [
        if (r.isFile && !r.isLocked)
          AppButton(
            icon: AppIcons.download,
            tooltip: 'Download',
            style: AppButtonStyle.accent,
            onTap: () => _downloadFile(r),
          ),
        if (!r.isLocked)
          AppButton(
            icon: AppIcons.share,
            tooltip: 'Share',
            style: AppButtonStyle.accent,
            onTap: () =>
                openShareCreateSheet(context: context, records: [r.id]),
          ),
        // Its own visibility, for its owner, when they may publish: an alias,
        // a file and an answer stay with them.
        if (r.user == Stores.auth.userId &&
            Stores.settings.canPublishVault &&
            !r.isFile &&
            !r.isAlias &&
            r.requestedBy == null)
          AppButton(
            icon: AppIcons.personWorkspace,
            tooltip: 'Visibility',
            style: AppButtonStyle.accent,
            onTap: () => openAccessSheet(
              context,
              area: AccessArea.records,
              id: r.id,
              name: r.label.isEmpty ? r.key : r.label,
              audienceKind: r.audienceKind,
              editing: r.editing,
              save: (kind, editing, groups) => store.updateRecord(r.id, {
                'audienceKind': kind,
                'editing': editing,
                'audienceGroups': groups,
              }),
              saveError: () => store.errorMessage,
            ),
          ),
        if (!r.isLocked && !r.unsealedElsewhere)
          AppButton(
            icon: AppIcons.pencil,
            tooltip: 'Edit',
            style: AppButtonStyle.accent,
            onTap: () => openRecordEditSheet(context, store, r),
          ),
        if (Stores.keys.isAvailable && !r.isAlias && !r.isLocked)
          AppButton(
            icon: AppIcons.lock,
            tooltip: r.sealed ? 'Stop encrypting' : 'Encrypt end to end',
            style: AppButtonStyle.accent,
            onTap: () => r.sealed ? _unseal(r) : _seal(r),
          ),
        if (!r.isFile && !r.isLocked)
          AppButton(
            icon: AppIcons.duplicate,
            tooltip: 'Duplicate',
            style: AppButtonStyle.accent,
            onTap: () => openRecordCreateSheet(
              context: context,
              store: store,
              authStore: Stores.auth,
              initialRecord: r,
            ),
          ),
      ],
    );
  }

  Future<void> _seal(models.Record r) => RecordActions(context).seal(r);
  Future<void> _unseal(models.Record r) => RecordActions(context).unseal(r);

  Widget _unsealedElsewhereAlert(models.Record r) => AppAlert(
    destructive: true,
    title: const Text('This record is no longer encrypted'),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'If encryption was not turned off on another device, this value '
          'should not be trusted.',
        ),
        const SizedBox(height: AppSpacing.sm),
        AppButton(
          icon: AppIcons.check,
          label: 'Confirm change',
          style: AppButtonStyle.accent,
          size: AppButtonSize.small,
          onTap: () => Stores.vault.acceptUnsealedRecord(r.id),
        ),
      ],
    ),
  );

  Widget _valueCard(models.Record r) {
    final value = r.isFile ? r.displayName : _value(r);
    final sections = [
      for (final s in Stores.vault.sections)
        if (s.records.contains(r.id)) s.name.isEmpty ? s.key : s.name,
    ];
    return RecordValueCard(
      place: sections.isEmpty ? 'Vault' : sections.join(', '),
      type: r.isFile ? 'File' : RecordTypeUtils.label(r.type),
      icon: r.isFile ? AppIcons.fileEarmark : RecordTypeUtils.icon(r.type),
      value: r.isLocked
          ? 'Not readable on this device'
          : value.isEmpty
          ? '—'
          : value,
      hidden: r.isHidden && !r.isLocked ? !Stores.vault.isRevealed(r.id) : null,
      onToggle: () => Stores.vault.toggleRevealed(r.id),
    );
  }

  /// This account's devices, alongside the links that carry this record.
  Widget _readableBy(models.Record r) {
    final keys = Stores.keys;
    final chain = keys.chain;
    final devices = chain.live
        .where((e) => e.kind == DeviceChainEntry.kindDevice)
        .toList();
    return AppListGroup(
      title: 'Who can read this',
      trailing: const SizedBox.shrink(),
      footer: const Text(
        'Not readable by the server. Shared links open with their address key; '
        'workspace members need encryption access.',
      ).muted.small,
      children: chain.entries.isEmpty
          ? [
              const AppListRow(
                icon: AppIcons.lock,
                title: 'Your devices',
                subtitle: 'Listed once this device is added',
                showChevron: false,
              ),
            ]
          : [
              for (final d in devices)
                AppListRow(
                  icon: AppIcons.shieldLock,
                  title: d.seq == keys.thisDeviceSeq ? 'This device' : d.label,
                  subtitle: d.seq == keys.thisDeviceSeq ? d.label : null,
                  showChevron: false,
                ),
              for (final p in chain.livePasskeys)
                AppListRow(
                  icon: AppIcons.key,
                  title: p.label,
                  subtitle: 'Passkey · any device signed in with it',
                  showChevron: false,
                ),
            ],
    );
  }

  /// Every link that hands this record out — directly, or because it shares
  /// a section the record is filed in.
  Widget _sharedIn(BuildContext context, models.Record r) {
    final access = accessForRecord(
      r.id,
      links: Stores.shares.shares,
      sections: Stores.vault.sections,
      records: Stores.vault.records,
    );
    final open = access.where((a) => a.isOpen).toList();
    // Active and paused together, newest first: a tile stays where it is
    // when its switch is used.
    final live = [
      for (final a in access)
        if (a.isOpen || a.link.status == 'paused') a,
    ]..sort((a, b) => (b.link.created ?? '').compareTo(a.link.created ?? ''));
    final closed = [
      for (final a in access)
        if (!a.isOpen && a.link.status != 'paused') a,
    ];
    final all = [...live, ...closed];
    final shown = _allAccess.value ? all : all.take(_accessPreview).toList();
    final rest = all.length - _accessPreview;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppListHeader(
            title: 'Who can see this',
            count: open.isEmpty ? null : open.length,
            trailing: open.length < 2
                ? null
                : AppButton(
                    icon: AppIcons.xCircle,
                    label: 'Revoke all',
                    style: AppButtonStyle.accent,
                    size: AppButtonSize.small,
                    onTap: () => _confirmRevokeAll(context, r, open),
                  ),
          ),
          if (all.isEmpty)
            AppListCard(
              children: [
                AppListRow(
                  icon: AppIcons.lock,
                  title: 'Only you',
                  subtitle: 'Not shared through any link',
                  onTap: r.isLocked
                      ? null
                      : () => openShareCreateSheet(
                          context: context,
                          records: [r.id],
                        ),
                  trailing: const AppBadge(
                    icon: AppIcons.share,
                    label: 'Share',
                    variant: AppBadgeVariant.outline,
                  ),
                ),
              ],
            )
          else
            AppAnimatedSize(
              child: TileGrid(
                children: [
                  for (final a in shown)
                    RecordAccessTile(
                      key: ValueKey(a.link.id),
                      access: a,
                      busy: _changing.value == a.link.id,
                      onOpen: () =>
                          context.go(AppRoutes.shareDetailFor(a.link.id)),
                      onActive: (on) => _setActive(context, a, on),
                      onRevoke: () => _confirmRevokeAll(context, r, [a]),
                    ),
                ],
              ),
            ),
          if (rest > 0) ...[
            AppSpacing.gapSm,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppButton(
                label: _allAccess.value ? 'Show less' : '$rest more',
                icon: _allAccess.value
                    ? AppIcons.chevronUp
                    : AppIcons.chevronDown,
                style: AppButtonStyle.ghost,
                size: AppButtonSize.small,
                onTap: () => _allAccess.value = !_allAccess.value,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Pauses a link or takes it up again. A link may carry other records too,
  /// so the message says that they go with it.
  Future<void> _setActive(
    BuildContext context,
    RecordAccess access,
    bool on,
  ) async {
    final link = access.link;
    _changing.value = link.id;
    final ok = await Stores.shares.updateShare(link.id, {
      'status': on ? 'active' : 'paused',
    });
    _changing.value = null;
    if (!context.mounted) return;
    if (!ok) {
      AppToast.error(
        context,
        on
            ? 'The link could not be activated.'
            : 'The link could not be paused.',
        subtitle: Stores.shares.errorMessage,
      );
      return;
    }
    final more = link.records.length + link.sections.length > 1;
    AppToast.success(
      context,
      on ? 'Link active again' : 'Link paused',
      subtitle: more ? 'This includes everything else it shares.' : null,
    );
  }

  Widget _sections(models.Record r) {
    final sections = Stores.vault.sections
        .where((s) => s.records.contains(r.id))
        .toList();
    return AppListGroup(
      title: 'Sections',
      trailing: sections.isEmpty ? const SizedBox.shrink() : null,
      children: sections.isEmpty
          ? const [AppDetailRow(icon: AppIcons.info, label: 'Not in a section')]
          : [
              for (final s in sections)
                AppDetailRow(
                  icon: AppIcons.folder,
                  label: s.name.isEmpty ? s.key : s.name,
                  value:
                      '${s.records.length} '
                      '${s.records.length == 1 ? 'record' : 'records'}',
                  badge: AudienceTag(
                    Audience(s.audienceKind, s.audienceGroups),
                  ),
                ),
            ],
    );
  }

  /// Closes every open link that shows [r]. A link may carry other records
  /// too; the dialog says so, because revoking it closes those as well.
  Future<void> _confirmRevokeAll(
    BuildContext context,
    models.Record r,
    List<RecordAccess> open,
  ) async {
    final n = open.length;
    final confirmed = await showAppDialog(
      context: context,
      title: n == 1 ? 'Revoke this link?' : 'Revoke all $n links?',
      message:
          '${_name(r)} is no longer visible through '
          '${n == 1 ? 'it' : 'them'}, and neither is anything else '
          '${n == 1 ? 'the link shares' : 'these links share'}. '
          'The record stays in the vault. This cannot be undone.',
      confirmLabel: n == 1 ? 'Revoke' : 'Revoke all',
      confirmIcon: AppIcons.xCircle,
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    var failed = 0;
    for (final a in open) {
      final ok = await Stores.shares.updateShare(a.link.id, {
        'status': 'revoked',
      });
      if (!ok) failed++;
    }
    if (!context.mounted) return;
    if (failed == 0) {
      AppHaptics.done();
      AppToast.success(context, n == 1 ? 'Link revoked' : '$n links revoked');
    } else {
      AppToast.error(
        context,
        '$failed of $n links could not be revoked.',
        subtitle: Stores.shares.errorMessage,
      );
    }
  }

  /// The owner's own reminders on this record, and the way to add one.
  Widget _reminders(BuildContext context, models.Record r) {
    final list = Stores.reminders.forRecord(r.id);
    String nameOf(String id) {
      final other = _find(id);
      return other == null ? 'another entry' : _name(other);
    }

    return AppListGroup(
      title: 'Reminders',
      trailing: AppButton(
        icon: AppIcons.plus,
        label: 'Add',
        style: AppButtonStyle.accent,
        size: AppButtonSize.small,
        onTap: () => openReminderSheet(context, r),
      ),
      children: list.isEmpty
          ? const [
              AppDetailRow(
                icon: AppIcons.bell,
                label: 'No reminders. A reminder can be set for a date or the next change.',
              ),
            ]
          : [
              for (final rem in list)
                AppListRow(
                  icon: rem.isDate ? AppIcons.calendar : AppIcons.arrowRepeat,
                  title: describeReminder(rem, r.id, nameOf),
                  subtitle: _reminderStatus(rem),
                  showChevron: false,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (rem.hasFired)
                        AppButton(
                          icon: AppIcons.arrowClockwise,
                          tooltip: 'Remind again',
                          style: AppButtonStyle.ghost,
                          size: AppButtonSize.small,
                          onTap: () => _rearmReminder(context, rem),
                        ),
                      AppButton(
                        icon: AppIcons.trash,
                        tooltip: 'Delete reminder',
                        style: AppButtonStyle.ghost,
                        size: AppButtonSize.small,
                        onTap: () => _deleteReminder(context, rem),
                      ),
                    ],
                  ),
                ),
            ],
    );
  }

  String _reminderStatus(Reminder rem) {
    final parts = <String>[
      if (rem.note.isNotEmpty) rem.note,
      if (rem.hasFired)
        'Reminded on ${formatReminderDay(rem.firedAt!)}'
      else if (!rem.isDate)
        'Waiting for a change',
    ];
    return parts.join(' · ');
  }

  Future<void> _rearmReminder(BuildContext context, Reminder rem) async {
    // A date that has passed would fire again at once: ask for a new one.
    if (rem.isDate) {
      final record = _record;
      if (record != null) await openReminderSheet(context, record);
      return;
    }
    final ok = await Stores.reminders.rearm(rem.id);
    if (!context.mounted) return;
    if (ok) {
      AppToast.success(context, 'Reminder set for the next change');
    } else {
      AppToast.error(
        context,
        'The reminder could not be updated.',
        subtitle: Stores.reminders.error?.description,
      );
    }
  }

  Future<void> _deleteReminder(BuildContext context, Reminder rem) async {
    final ok = await Stores.reminders.delete(rem.id);
    if (!context.mounted || ok) return;
    AppToast.error(
      context,
      'The reminder could not be deleted.',
      subtitle: Stores.reminders.error?.description,
    );
  }

  Widget _details(models.Record r) {
    final parent = _find(r.aliasOf);
    final mime = (r.mime ?? '').split(';').first;
    return AppListGroup(
      title: 'Details',
      trailing: const SizedBox.shrink(),
      children: [
        if (r.isAlias)
          AppDetailRow(
            icon: AppIcons.link,
            label: 'Alias of',
            value: parent == null ? r.aliasOf ?? '' : _name(parent),
            onTap: parent == null
                ? null
                : () => context.go(AppRoutes.recordDetailFor(parent.id)),
          ),
        // What a locked row holds describes only the encrypted blob.
        if (r.isFile && !r.isLocked) ...[
          AppDetailRow(
            icon: AppIcons.fileEarmark,
            label: 'Size',
            value: formatBytes(r.size),
          ),
          if (mime.isNotEmpty)
            AppDetailRow(icon: AppIcons.info, label: 'Type', value: mime),
        ],
        AppDetailRow(
          icon: AppIcons.key,
          label: 'Key',
          value: r.key,
          valueMono: true,
        ),
        if (r.isRequested)
          AppDetailRow(
            icon: AppIcons.inboxFill,
            label: 'Requested by',
            value: r.requestedBy ?? '',
          ),
        if (r.isWrittenByTool)
          AppDetailRow(
            icon: AppIcons.plug,
            label: 'Added by',
            value: r.writerName,
            badge: ToolIdChip(r.writtenBy),
            onTap: () => _openWriter(r),
          ),
        if (r.isWrittenByTool)
          if (memberEmail(r.user) case final email?)
            AppDetailRow(
              icon: AppIcons.person,
              label: 'Connected by',
              value: email,
            ),
        AppDetailRow(
          icon: AppIcons.plus,
          label: 'Created',
          value: dayTimeOf(r.created) ?? '—',
        ),
        AppDetailRow(
          icon: AppIcons.pen,
          label: 'Last changed',
          value: dayTimeOf(r.updated) ?? '—',
        ),
      ],
    );
  }

  /// Opens the tool that wrote the record, or the API keys when a key did.
  Future<void> _openWriter(models.Record r) async {
    if (Stores.connections.connections.isEmpty) {
      await Stores.connections.loadSummariesIfDue();
    }
    if (!mounted) return;
    for (final c in Stores.connections.connections) {
      if (c.id == r.writtenBy) {
        context.go(AppRoutes.connectedToolFor(c.id));
        return;
      }
    }
    context.go(AppRoutes.apiKeys);
  }

  /// Images and text open in the app from memory; anything else goes to the
  /// app the OS uses for that type.
  Future<void> _viewFile(models.Record r) async {
    final bytes = await Stores.vault.fetchRecordFileBytes(r);
    if (!mounted) return;
    if (bytes == null) {
      AppToast.error(
        context,
        'The file could not be opened.',
        subtitle: Stores.vault.errorMessage,
      );
      return;
    }
    await viewFile(
      context,
      bytes: bytes,
      filename: r.displayName,
      mime: r.mime,
    );
  }

  Future<void> _downloadFile(models.Record r) =>
      RecordActions(context).download(r);

  Future<void> _confirmDelete(BuildContext context, models.Record r) =>
      RecordActions(
        context,
        onDeleted: _back,
        onBusy: (busy) => _deleting.value = busy,
      ).delete(r);
}

/// The value card beside what the record is called and can do, or above it
/// where the two would crowd each other.
class _BesideHeader extends StatelessWidget {
  final Widget card;
  final Widget header;

  const _BesideHeader({required this.card, required this.header});

  static const double _beside = 720;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth < _beside
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [card, AppSpacing.gapXl, header],
          )
        : Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Row(
              children: [
                Expanded(child: card),
                const SizedBox(width: AppSpacing.xxl),
                Expanded(child: header),
              ],
            ),
          ),
  );
}

/// Two columns of groups where there is room, one after the other elsewhere.
class _Halves extends StatelessWidget {
  final List<Widget> start;
  final Widget end;

  const _Halves({required this.start, required this.end});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth < 720
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [...start, end],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: start,
                ),
              ),
              AppSpacing.gapLg,
              Expanded(child: end),
            ],
          ),
  );
}
