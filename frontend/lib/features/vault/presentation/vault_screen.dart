import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/ui/logo.dart';
import '../../../app/common_widgets.dart';
import '../../attachments/attachment_service.dart';
import '../../backup/backup_service.dart';
import '../../session/session_controller.dart';
import '../../sync/sync_controller.dart';
import '../application/vault_controller.dart';
import '../application/vault_search.dart';
import '../domain/item_type.dart';
import 'item_widgets.dart';

final vaultFilterProvider = NotifierProvider<VaultFilterController, VaultFilter>(VaultFilterController.new);

class VaultFilterController extends Notifier<VaultFilter> {
  @override
  VaultFilter build() => const VaultFilter();
  void set(VaultFilter f) => state = f;
  void update(VaultFilter Function(VaultFilter) fn) => state = fn(state);
}

final filteredItemsProvider = Provider((ref) {
  final vault = ref.watch(vaultProvider);
  final filter = ref.watch(vaultFilterProvider);
  return applyFilter(
    vault.items.values,
    filter,
    index: vault.index,
    folders: vault.folders,
    recentIds: vault.recentIds,
  );
});

/// Set by [VaultScreen] while back should be consumed (selection mode, or a
/// filter / search is active); read by the shell's back handler.
final vaultBackHandler = ValueNotifier<VoidCallback?>(null);

class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key});
  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen> {
  final _search = TextEditingController();
  final _selected = <String>{};

  @override
  void dispose() {
    vaultBackHandler.value = null;
    _search.dispose();
    super.dispose();
  }

  String _title(VaultFilter f, VaultState v) {
    if (f.folderId != null) return f.folderId!.isEmpty ? 'No folder' : (v.folders[f.folderId]?.name ?? 'Folder');
    if (f.tagIds.length == 1) return '#${v.tags[f.tagIds.first]?.name ?? 'tag'}';
    return switch (f.section) {
      VaultSection.all => 'All items',
      VaultSection.favorites => 'Favorites',
      VaultSection.recent => 'Recently used',
      VaultSection.archive => 'Archive',
      VaultSection.trash => 'Trash',
    };
  }

  Future<void> _add() async {
    final type = await pickItemType(context);
    if (type == null || !mounted) return;
    final f = ref.read(vaultFilterProvider);
    final folder = (f.folderId?.isNotEmpty ?? false) ? '&folder=${f.folderId}' : '';
    context.push('/item/new?type=${type.name}$folder');
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultProvider);
    final filter = ref.watch(vaultFilterProvider);
    final items = ref.watch(filteredItemsProvider);
    final sync = ref.watch(syncProvider);
    final selecting = _selected.isNotEmpty;
    final inTrash = filter.section == VaultSection.trash;
    final c = context.c;
    final home = filter.section == VaultSection.all && filter.query.isEmpty && !filter.hasRefinements;
    final total = vault.items.values.where((i) => !i.isTrashed && !i.archived).length;
    vaultBackHandler.value = selecting
        ? () => setState(_selected.clear)
        : home
        ? null
        : () {
            _search.clear();
            ref.read(vaultFilterProvider.notifier).set(const VaultFilter());
            setState(() {});
          };

    return Scaffold(
      drawer: const VaultDrawer(),
      // Selection actions live in a dock at the bottom: always in reach,
      // however far down the list the selected item is.
      floatingActionButtonLocation: selecting ? FloatingActionButtonLocation.centerFloat : null,
      floatingActionButton: selecting
          ? _SelectionDock(
              key: const ValueKey('dock'),
              count: _selected.length,
              onClose: () => setState(_selected.clear),
              actions: _selectionActions(inTrash, inArchive: filter.section == VaultSection.archive),
            )
          : inTrash
          ? null
          : FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('New item'),
            ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(syncProvider.notifier).syncNow(),
        edgeOffset: MediaQuery.paddingOf(context).top,
        color: c.accent,
        backgroundColor: c.surface1,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverSafeArea(
              bottom: false,
              sliver: SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Row(
                    children: [
                      Builder(
                        builder: (ctx) => IconButton(
                          tooltip: 'Folders & filters',
                          icon: const Icon(Icons.menu_rounded),
                          onPressed: () => Scaffold.of(ctx).openDrawer(),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Text(
                          home ? 'Vault' : _title(filter, vault),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.t.headlineSmall,
                        ),
                      ),
                      _SyncIndicator(status: sync),
                      IconButton(
                        tooltip: 'Lock now',
                        icon: const Icon(Icons.lock_outline_rounded),
                        onPressed: () {
                          HapticFeedback.mediumImpact();
                          ref.read(sessionProvider.notifier).lock();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
                child: _SearchField(
                  controller: _search,
                  refined: filter.hasRefinements,
                  onChanged: (q) {
                    ref.read(vaultFilterProvider.notifier).update((f) => f.copyWith(query: q));
                    setState(() {});
                  },
                  onClear: () {
                    _search.clear();
                    ref.read(vaultFilterProvider.notifier).update((f) => f.copyWith(query: ''));
                    setState(() {});
                  },
                  onFilters: () => showModalBottomSheet(
                    context: context,
                    useRootNavigator: true,
                    isScrollControlled: true,
                    builder: (_) => const _FilterSheet(),
                  ),
                ),
              ),
            ),
            if (vault.items.isNotEmpty && !inTrash && filter.section != VaultSection.archive)
              SliverToBoxAdapter(
                child: _QuickFilters(vault: vault, filter: filter),
              ),
            if (vault.conflictCount > 0)
              SliverToBoxAdapter(
                child: _Notice(
                  icon: Icons.call_split_rounded,
                  color: c.warn,
                  text: '${vault.conflictCount} item(s) changed on two devices at once.',
                  action: 'Review',
                  onAction: () => context.push('/settings/conflicts'),
                ),
              ),
            if (vault.snapshot.undecryptable.isNotEmpty)
              SliverToBoxAdapter(
                child: _Notice(
                  icon: Icons.gpp_maybe_outlined,
                  color: c.danger,
                  text: '${vault.snapshot.undecryptable.length} record(s) failed integrity checks and are hidden.',
                ),
              ),
            if (inTrash && items.isNotEmpty)
              SliverToBoxAdapter(
                child: _Notice(
                  icon: Icons.auto_delete_outlined,
                  text: 'Items here are deleted forever after 30 days.',
                  action: 'Empty',
                  onAction: _emptyTrash,
                ),
              ),
            if (items.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page + 4, Space.lg, Space.page + 4, Space.sm),
                  child: Row(
                    children: [
                      Text(
                        home ? 'All items' : 'Results',
                        style: context.t.labelMedium?.copyWith(color: c.textMuted, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        home ? '$total' : '${items.length}',
                        style: context.t.labelMedium?.copyWith(color: c.textFaint),
                      ),
                      const Spacer(),
                      Icon(Icons.lock_outline_rounded, size: 12, color: c.secure),
                      const SizedBox(width: 4),
                      Text('End-to-end encrypted', style: context.t.labelSmall?.copyWith(color: c.textFaint)),
                    ],
                  ),
                ),
              ),
            if (vault.loading)
              const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator()))
            else if (items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: inTrash
                      ? Icons.delete_outline_rounded
                      : (filter.query.isNotEmpty ? Icons.search_off_rounded : Icons.shield_outlined),
                  title: filter.query.isNotEmpty
                      ? 'No matches'
                      : inTrash
                      ? 'Trash is empty'
                      : vault.items.isEmpty
                      ? 'Your vault is ready'
                      : filter.section == VaultSection.archive
                      ? 'Archive is empty'
                      : 'Nothing here',
                  message: filter.query.isNotEmpty
                      ? 'Try a different word.'
                      : inTrash
                      ? null
                      : vault.items.isEmpty
                      ? 'Add your first login, card or note.'
                      : filter.section == VaultSection.archive
                      ? 'Archived items are kept but hidden from your vault and search.'
                      : 'No items match this view.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.navClearance),
                sliver: DecoratedSliver(
                  decoration: BoxDecoration(
                    color: c.surface1,
                    borderRadius: BorderRadius.circular(Radii.lg),
                    border: Border.all(color: c.hairline),
                  ),
                  sliver: SliverClipRRect(
                    borderRadius: BorderRadius.circular(Radii.lg),
                    sliver: SliverList.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => Divider(height: 1, indent: 68, color: c.hairline),
                      itemBuilder: (_, i) {
                        final item = items[i];
                        final sel = _selected.contains(item.id);
                        return ItemTile(
                          key: ValueKey(item.id),
                          item: item,
                          selected: sel,
                          trailing: inTrash ? _TrashRemaining(trashedAt: item.trashedAt!) : null,
                          onTap: selecting
                              ? () => setState(() => sel ? _selected.remove(item.id) : _selected.add(item.id))
                              : null,
                          onLongPress: () => setState(() => _selected.add(item.id)),
                        );
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _n(int n) => n == 1 ? '1 item' : '$n items';

  List<Widget> _selectionActions(bool inTrash, {bool inArchive = false}) {
    final vault = ref.read(vaultProvider.notifier);
    final ids = _selected.toList();
    void done() => setState(_selected.clear);
    if (inTrash) {
      return [
        IconButton(
          tooltip: 'Restore',
          icon: const Icon(Icons.restore_from_trash_outlined),
          onPressed: () async {
            await vault.restore(ids);
            done();
            if (!mounted) return;
            showActionSnack(
              context,
              '${_n(ids.length)} restored',
              icon: Icons.restore_rounded,
              actionLabel: 'Undo',
              onAction: () => vault.moveToTrash(ids),
            );
          },
        ),
        IconButton(
          tooltip: 'Delete permanently',
          icon: const Icon(Icons.delete_forever_outlined),
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Delete ${_n(ids.length)} permanently?',
              message: 'This cannot be undone.',
              confirm: 'Delete',
              destructive: true,
            );
            if (!ok) return;
            await vault.deleteForever(ids, deleteAttachments: ref.read(attachmentServiceProvider).deleteAllFor);
            done();
            if (mounted) {
              showActionSnack(context, '${_n(ids.length)} deleted permanently', icon: Icons.delete_forever_outlined);
            }
          },
        ),
      ];
    }
    return [
      IconButton(
        tooltip: 'Move to folder',
        icon: const Icon(Icons.drive_file_move_outline),
        onPressed: () async {
          final target = await pickFolder(context, ref);
          if (target == null) return;
          final state = ref.read(vaultProvider);
          final before = {for (final id in ids) id: state.items[id]?.folderId};
          await vault.moveToFolder(ids, target.isEmpty ? null : target);
          done();
          if (!mounted) return;
          final name = target.isEmpty ? 'No folder' : (state.folders[target]?.name ?? 'folder');
          showActionSnack(
            context,
            '${_n(ids.length)} moved to $name',
            icon: Icons.drive_file_move_outline,
            actionLabel: 'Undo',
            onAction: () async {
              // Put each item back where it was.
              final groups = <String?, List<String>>{};
              before.forEach((id, f) => (groups[f] ??= []).add(id));
              for (final e in groups.entries) {
                await vault.moveToFolder(e.value, e.key);
              }
            },
          );
        },
      ),
      if (inArchive)
        IconButton(
          tooltip: 'Unarchive',
          icon: const Icon(Icons.unarchive_outlined),
          onPressed: () async {
            await vault.setArchived(ids, false);
            done();
            if (!mounted) return;
            showActionSnack(
              context,
              '${_n(ids.length)} unarchived',
              icon: Icons.unarchive_outlined,
              actionLabel: 'Undo',
              onAction: () => vault.setArchived(ids, true),
            );
          },
        )
      else
        IconButton(
          tooltip: 'Archive',
          icon: const Icon(Icons.archive_outlined),
          onPressed: () async {
            await vault.setArchived(ids, true);
            done();
            if (!mounted) return;
            showActionSnack(
              context,
              '${_n(ids.length)} archived',
              icon: Icons.archive_outlined,
              actionLabel: 'Undo',
              onAction: () => vault.setArchived(ids, false),
            );
          },
        ),
      IconButton(
        tooltip: 'Move to trash',
        icon: const Icon(Icons.delete_outline_rounded),
        onPressed: () async {
          await vault.moveToTrash(ids);
          done();
          if (!mounted) return;
          showActionSnack(
            context,
            '${_n(ids.length)} moved to Trash',
            icon: Icons.delete_outline_rounded,
            actionLabel: 'Undo',
            onAction: () => vault.restore(ids),
          );
        },
      ),
    ];
  }

  Future<void> _emptyTrash() async {
    final ok = await confirmDialog(
      context,
      title: 'Empty trash?',
      message: 'All items in Trash will be permanently deleted. An encrypted backup is taken first.',
      confirm: 'Empty trash',
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref.read(backupServiceProvider).backupBeforeDestructive('empty-trash');
      await ref
          .read(vaultProvider.notifier)
          .emptyTrash(deleteAttachments: ref.read(attachmentServiceProvider).deleteAllFor);
      if (mounted) showActionSnack(context, 'Trash emptied', icon: Icons.delete_sweep_outlined);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }
}

class _TrashRemaining extends StatelessWidget {
  const _TrashRemaining({required this.trashedAt});
  final DateTime trashedAt;
  @override
  Widget build(BuildContext context) {
    final left = trashRetention - DateTime.now().toUtc().difference(trashedAt);
    final days = left.inDays.clamp(0, 30);
    return Padding(
      padding: const EdgeInsets.only(right: Space.sm),
      child: Text(
        days == 0 ? '< 1 day' : '${days}d left',
        style: context.t.labelMedium?.copyWith(color: context.c.textFaint),
      ),
    );
  }
}

class _SyncIndicator extends StatelessWidget {
  const _SyncIndicator({required this.status});
  final SyncStatus status;
  @override
  Widget build(BuildContext context) {
    final (icon, tip) = switch (status.phase) {
      SyncPhase.disabled => (null, ''),
      SyncPhase.idle => (
        status.pending > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
        status.pending > 0 ? '${status.pending} change(s) waiting to sync' : 'Synced',
      ),
      SyncPhase.syncing => (Icons.cloud_sync_outlined, 'Syncing...'),
      SyncPhase.offline => (Icons.cloud_off_outlined, status.message ?? 'Offline'),
      SyncPhase.error => (Icons.sync_problem_rounded, status.message ?? 'Sync error'),
    };
    if (icon == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: tip,
      icon: status.phase == SyncPhase.syncing
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(
              icon,
              size: 22,
              color: status.phase == SyncPhase.error
                  ? context.c.danger
                  : status.phase == SyncPhase.idle && status.pending == 0
                  ? context.c.textMuted
                  : context.c.warn,
            ),
      onPressed: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tip))),
    );
  }
}

/// Returns a folder id, '' for "No folder", or null if cancelled.
Future<String?> pickFolder(BuildContext context, WidgetRef ref) {
  final vault = ref.read(vaultProvider);
  final folders = vault.folders.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetHeader(title: 'Move to folder'),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.md),
                itemCount: folders.length + 1,
                itemBuilder: (_, i) => i == 0
                    ? PickRow(icon: Icons.folder_off_rounded, label: 'No folder', onTap: () => Navigator.pop(c, ''))
                    : PickRow(
                        icon: Icons.folder_rounded,
                        label: folderPath(folders[i - 1].id, vault),
                        onTap: () => Navigator.pop(c, folders[i - 1].id),
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

String folderPath(String id, VaultState v) {
  final parts = <String>[];
  String? cur = id;
  var guard = 0;
  while (cur != null && guard++ < 20) {
    final f = v.folders[cur];
    if (f == null) break;
    parts.insert(0, f.name);
    cur = f.parentId;
  }
  return parts.join(' / ');
}

class VaultDrawer extends ConsumerWidget {
  const VaultDrawer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(vaultFilterProvider);
    final vault = ref.watch(vaultProvider);
    final counts = ref.watch(folderCountsProvider);
    final tagCounts = ref.watch(tagCountsProvider);
    final ctrl = ref.read(vaultFilterProvider.notifier);
    final items = vault.items.values;

    void go(VaultFilter f) {
      ctrl.set(f.copyWith(query: filter.query));
      Navigator.pop(context);
    }

    int count(bool Function(dynamic) test) => items.where(test).length;

    final topFolders =
        vault.folders.values.where((f) => f.parentId == null || !vault.folders.containsKey(f.parentId)).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    Widget folderTile(String id, int depth) {
      final f = vault.folders[id]!;
      final children = vault.folders.values.where((c) => c.parentId == id).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      return Column(
        children: [
          NavigationDrawerTile(
            icon: Icons.folder_outlined,
            label: f.name,
            count: counts[id] ?? 0,
            indent: depth,
            selected: filter.folderId == id,
            onTap: () => go(VaultFilter(folderId: id)),
          ),
          for (final c in children) folderTile(c.id, depth + 1),
        ],
      );
    }

    return NavigationDrawer(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
          child: Row(
            children: [
              CitadelMark(size: 28, color: context.c.accent),
              const SizedBox(width: Space.sm + 2),
              Text('Citadel', style: context.t.titleLarge),
            ],
          ),
        ),
        NavigationDrawerTile(
          icon: Icons.all_inbox_rounded,
          label: 'All items',
          count: count((i) => !i.isTrashed && !i.archived),
          selected: filter.section == VaultSection.all && filter.folderId == null && filter.tagIds.isEmpty,
          onTap: () => go(const VaultFilter()),
        ),
        NavigationDrawerTile(
          icon: Icons.star_outline_rounded,
          label: 'Favorites',
          count: count((i) => i.favorite && !i.isTrashed && !i.archived),
          selected: filter.section == VaultSection.favorites,
          onTap: () => go(const VaultFilter(section: VaultSection.favorites)),
        ),
        NavigationDrawerTile(
          icon: Icons.history_rounded,
          label: 'Recently used',
          selected: filter.section == VaultSection.recent,
          onTap: () => go(const VaultFilter(section: VaultSection.recent)),
        ),
        NavigationDrawerTile(
          icon: Icons.update_rounded,
          label: 'Modified in last 7 days',
          selected: filter.modifiedWithinDays == 7,
          onTap: () => go(const VaultFilter(modifiedWithinDays: 7, sort: SortOrder.recentlyModified)),
        ),
        Divider(indent: 24, endIndent: 24, height: 24, color: context.c.hairline),
        SectionHeader(
          'Folders',
          trailing: IconButton(
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: () => context.push('/folders'),
          ),
        ),
        NavigationDrawerTile(
          icon: Icons.folder_off_outlined,
          label: 'No folder',
          count: counts[null] ?? 0,
          selected: filter.folderId == '',
          onTap: () => go(const VaultFilter(folderId: '')),
        ),
        for (final f in topFolders) folderTile(f.id, 0),
        Divider(indent: 24, endIndent: 24, height: 24, color: context.c.hairline),
        SectionHeader(
          'Tags',
          trailing: IconButton(icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => context.push('/tags')),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in vault.tags.values)
                FilterChip(
                  avatar: CircleAvatar(backgroundColor: Color(t.color), radius: 5),
                  label: Text('${t.name} ${tagCounts[t.id] ?? 0}'),
                  selected: filter.tagIds.contains(t.id),
                  onSelected: (on) => ctrl.update(
                    (f) => f.copyWith(tagIds: on ? {...f.tagIds, t.id} : (f.tagIds.toSet()..remove(t.id))),
                  ),
                ),
              if (vault.tags.isEmpty) Text('No tags yet', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        Divider(indent: 24, endIndent: 24, height: 24, color: context.c.hairline),
        NavigationDrawerTile(
          icon: Icons.archive_outlined,
          label: 'Archive',
          count: count((i) => i.archived && !i.isTrashed),
          selected: filter.section == VaultSection.archive,
          onTap: () => go(const VaultFilter(section: VaultSection.archive)),
        ),
        NavigationDrawerTile(
          icon: Icons.delete_outline_rounded,
          label: 'Trash',
          count: count((i) => i.isTrashed),
          selected: filter.section == VaultSection.trash,
          onTap: () => go(const VaultFilter(section: VaultSection.trash)),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class NavigationDrawerTile extends StatelessWidget {
  const NavigationDrawerTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count,
    this.selected = false,
    this.indent = 0,
  });
  final IconData icon;
  final String label;
  final int? count;
  final bool selected;
  final int indent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: 12.0 + indent * 16, right: 12),
    child: Material(
      color: selected ? context.c.tint(context.c.accent) : Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md - 1),
          child: Row(
            children: [
              Icon(icon, size: 20, color: selected ? context.c.accent : context.c.textMuted),
              const SizedBox(width: Space.md + 2),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.bodyLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? context.c.text : context.c.textMuted,
                  ),
                ),
              ),
              if (count != null)
                Text(
                  '$count',
                  style: context.t.labelMedium?.copyWith(color: selected ? context.c.accent : context.c.textFaint),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _FilterSheet extends ConsumerWidget {
  const _FilterSheet();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(vaultFilterProvider);
    final c = ref.read(vaultFilterProvider.notifier);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(
              title: 'Filter & sort',
              trailing: TextButton(
                onPressed: () => c.set(VaultFilter(section: f.section, query: f.query)),
                child: const Text('Reset'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionLabel('Item types'),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      for (final t in ItemType.values)
                        FilterChip(
                          avatar: Icon(t.template.icon, size: 16),
                          label: Text(t.template.label),
                          selected: f.types.contains(t),
                          showCheckmark: false,
                          onSelected: (on) =>
                              c.update((x) => x.copyWith(types: on ? {...x.types, t} : (x.types.toSet()..remove(t)))),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  const SectionLabel('Show only'),
                  Panel(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        SettingsSwitch(
                          icon: Icons.star_outline_rounded,
                          title: 'Favorites',
                          value: f.favoritesOnly,
                          onChanged: (v) => c.update((x) => x.copyWith(favoritesOnly: v)),
                        ),
                        Divider(height: 1, indent: 62, color: context.c.hairline),
                        SettingsSwitch(
                          icon: Icons.timer_outlined,
                          title: 'With 2FA codes',
                          value: f.withTotpOnly,
                          onChanged: (v) => c.update((x) => x.copyWith(withTotpOnly: v)),
                        ),
                        Divider(height: 1, indent: 62, color: context.c.hairline),
                        SettingsSwitch(
                          icon: Icons.update_rounded,
                          title: 'Changed in last 30 days',
                          value: f.modifiedWithinDays == 30,
                          onChanged: (v) => c.update((x) => x.copyWith(modifiedWithinDays: () => v ? 30 : null)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  const SectionLabel('Sort by'),
                  SegmentedButton<SortOrder>(
                    segments: const [
                      ButtonSegment(value: SortOrder.name, label: Text('Name')),
                      ButtonSegment(value: SortOrder.recentlyModified, label: Text('Modified')),
                      ButtonSegment(value: SortOrder.recentlyCreated, label: Text('Created')),
                    ],
                    selected: {f.sort},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => c.update((x) => x.copyWith(sort: s.first)),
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

/// Floating bottom dock shown while items are selected.
class _SelectionDock extends StatelessWidget {
  const _SelectionDock({super.key, required this.count, required this.onClose, required this.actions});
  final int count;
  final VoidCallback onClose;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(520, MediaQuery.sizeOf(context).width - 2 * Space.page)),
      child: Material(
        color: c.surface2,
        elevation: 6,
        shadowColor: c.shadow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.xl),
          side: BorderSide(color: c.hairline),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              IconButton(tooltip: 'Cancel', icon: const Icon(Icons.close_rounded), onPressed: onClose),
              Expanded(
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  child: Text(
                    '$count selected',
                    key: ValueKey(count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.titleSmall,
                  ),
                ),
              ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, this.color, this.action, this.onAction});
  final IconData icon;
  final Color? color;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 0),
    child: InfoBanner(
      icon: icon,
      color: color,
      text: text,
      action: action == null ? null : TextButton(onPressed: onAction, child: Text(action!)),
    ),
  );
}

/// Search with an inline filter button (dot = refinements active).
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.refined,
    required this.onChanged,
    required this.onClear,
    required this.onFilters,
  });
  final TextEditingController controller;
  final bool refined;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final VoidCallback onFilters;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: context.t.bodyLarge,
      decoration: InputDecoration(
        hintText: 'Search vault',
        isDense: true,
        fillColor: c.surface1,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: Icon(Icons.search_rounded, color: c.textMuted, size: 20),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (controller.text.isNotEmpty)
              IconButton(
                tooltip: 'Clear',
                icon: Icon(Icons.close_rounded, size: 18, color: c.textMuted),
                onPressed: onClear,
              ),
            IconButton(
              tooltip: 'Filter & sort',
              icon: Badge(
                isLabelVisible: refined,
                smallSize: 7,
                backgroundColor: c.accent,
                child: Icon(Icons.tune_rounded, size: 20, color: refined ? c.accent : c.textMuted),
              ),
              onPressed: onFilters,
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of quick views with live counts. Single-select; reflects the
/// current filter so it doubles as "where am I".
class _QuickFilters extends ConsumerWidget {
  const _QuickFilters({required this.vault, required this.filter});
  final VaultState vault;
  final VaultFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = vault.items.values.where((i) => !i.isTrashed && !i.archived).toList();
    int count(ItemType t) => active.where((i) => i.type == t).length;
    final ctrl = ref.read(vaultFilterProvider.notifier);
    final q = filter.query;
    final plain = filter.folderId == null && filter.tagIds.isEmpty && !filter.favoritesOnly;
    bool onlyType(ItemType t) =>
        plain && filter.section == VaultSection.all && filter.types.length == 1 && filter.types.first == t;

    final entries = <(String, int, bool, VaultFilter)>[
      (
        'All',
        active.length,
        plain && filter.section == VaultSection.all && filter.types.isEmpty && !filter.withTotpOnly,
        VaultFilter(query: q),
      ),
      (
        'Favorites',
        active.where((i) => i.favorite).length,
        filter.section == VaultSection.favorites,
        VaultFilter(section: VaultSection.favorites, query: q),
      ),
      for (final t in const [
        ItemType.login,
        ItemType.card,
        ItemType.secureNote,
        ItemType.identity,
        ItemType.sshKey,
        ItemType.apiKey,
      ])
        if (count(t) > 0) (_plural(t), count(t), onlyType(t), VaultFilter(types: {t}, query: q)),
      if (active.any((i) => (i.totp ?? '').isNotEmpty))
        (
          '2FA',
          active.where((i) => (i.totp ?? '').isNotEmpty).length,
          filter.withTotpOnly && filter.types.isEmpty,
          VaultFilter(withTotpOnly: true, query: q),
        ),
    ];
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 0),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
        itemBuilder: (_, i) {
          final (label, n, selected, target) = entries[i];
          return _QuickChip(label: label, count: n, selected: selected, onTap: () => ctrl.set(target));
        },
      ),
    );
  }

  static String _plural(ItemType t) => switch (t) {
    ItemType.login => 'Logins',
    ItemType.card => 'Cards',
    ItemType.secureNote => 'Notes',
    ItemType.identity => 'Identities',
    ItemType.sshKey => 'SSH keys',
    ItemType.apiKey => 'API keys',
    _ => t.template.label,
  };
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.label, required this.count, required this.selected, required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: Motion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.text : c.surface1,
          borderRadius: BorderRadius.circular(Radii.sm + 2),
          border: Border.all(color: selected ? c.text : c.hairlineStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: context.t.labelLarge?.copyWith(color: selected ? c.canvas : c.text)),
            const SizedBox(width: 6),
            Text(
              '$count',
              style: context.t.labelMedium?.copyWith(
                color: selected ? c.canvas.withValues(alpha: 0.7) : c.textFaint,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
