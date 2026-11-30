import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/ui/floating_nav_bar.dart';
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

    return Scaffold(
      backgroundColor: Colors.transparent,
      drawer: const VaultDrawer(),
      floatingActionButton: inTrash || selecting
          ? null
          : Padding(
              padding: EdgeInsets.only(bottom: FloatingNavBar.fabLift(context)),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: c.accentGradient,
                  boxShadow: [BoxShadow(color: c.glow, blurRadius: 26, offset: const Offset(0, 10), spreadRadius: -6)],
                ),
                child: FloatingActionButton.extended(
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  highlightElevation: 0,
                  onPressed: _add,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New item', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ).animate().scale(delay: 300.ms, duration: 500.ms, curve: Curves.easeOutBack),
      body: RefreshIndicator(
        onRefresh: () => ref.read(syncProvider.notifier).syncNow(),
        edgeOffset: MediaQuery.paddingOf(context).top,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverSafeArea(
              bottom: false,
              sliver: SliverToBoxAdapter(
                child: AnimatedSwitcher(
                  duration: Motion.medium,
                  child: selecting
                      ? _SelectionBar(
                          key: const ValueKey('sel'),
                          count: _selected.length,
                          onClose: () => setState(_selected.clear),
                          actions: _selectionActions(inTrash),
                        )
                      : Padding(
                          key: const ValueKey('head'),
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                          child: Row(
                            children: [
                              Builder(
                                builder: (ctx) => IconButton(
                                  icon: const Icon(Icons.menu_rounded),
                                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                                ),
                              ),
                              const Spacer(),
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
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(home ? 'Your vault' : _title(filter, vault), style: context.t.headlineLarge).enter(0),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const StatusPill(icon: Icons.verified_user_rounded, label: 'End-to-end encrypted'),
                        const SizedBox(width: 10),
                        Text(
                          home ? '$total item${total == 1 ? '' : 's'}' : '${items.length} shown',
                          style: context.t.bodySmall?.copyWith(color: c.textMuted),
                        ),
                      ],
                    ).enter(1),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
                child: SearchBar(
                  controller: _search,
                  hintText: 'Search logins, cards, notes…',
                  leading: Icon(Icons.search_rounded, color: c.textMuted),
                  trailing: [
                    if (_search.text.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          ref.read(vaultFilterProvider.notifier).update((f) => f.copyWith(query: ''));
                          setState(() {});
                        },
                      ),
                    IconButton(
                      icon: Badge(
                        isLabelVisible: filter.hasRefinements,
                        backgroundColor: c.accent,
                        child: Icon(Icons.tune_rounded, color: c.textMuted),
                      ),
                      onPressed: () => showModalBottomSheet(
                        context: context,
                        useRootNavigator: true,
                        isScrollControlled: true,
                        builder: (_) => const _FilterSheet(),
                      ),
                    ),
                  ],
                  onChanged: (q) {
                    ref.read(vaultFilterProvider.notifier).update((f) => f.copyWith(query: q));
                    setState(() {});
                  },
                ).enter(2),
              ),
            ),
            if (home && vault.items.isNotEmpty) SliverToBoxAdapter(child: _CategoryStrip(vault: vault).enter(3)),
            if (!home)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    children: [
                      for (final t in const [
                        ItemType.login,
                        ItemType.card,
                        ItemType.identity,
                        ItemType.secureNote,
                        ItemType.sshKey,
                        ItemType.apiKey,
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            label: Text(t.template.label),
                            avatar: Icon(t.template.icon, size: 16),
                            selected: filter.types.contains(t),
                            onSelected: (on) => ref
                                .read(vaultFilterProvider.notifier)
                                .update((f) => f.copyWith(types: on ? {...f.types, t} : (f.types.toSet()..remove(t)))),
                          ),
                        ),
                    ],
                  ),
                ),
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
                  icon: Icons.gpp_maybe_rounded,
                  color: c.danger,
                  text: '${vault.snapshot.undecryptable.length} record(s) failed integrity checks and are hidden.',
                ),
              ),
            if (inTrash && items.isNotEmpty)
              SliverToBoxAdapter(
                child: _Notice(
                  icon: Icons.auto_delete_outlined,
                  color: c.textMuted,
                  text: 'Deleted forever after 30 days.',
                  action: 'Empty',
                  onAction: _emptyTrash,
                ),
              ),
            if (home && items.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 6),
                  child: Text(
                    'ALL ITEMS',
                    style: context.t.labelSmall?.copyWith(
                      color: c.textFaint,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w700,
                    ),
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
                      : 'Your vault is ready',
                  message: filter.query.isNotEmpty
                      ? 'Try a different word.'
                      : inTrash
                      ? null
                      : 'Tap New item to add your first one.',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 150),
                sliver: SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (_, i) {
                    final item = items[i];
                    final sel = _selected.contains(item.id);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ItemTile(
                        item: item,
                        selected: sel,
                        trailing: inTrash ? _TrashRemaining(trashedAt: item.trashedAt!) : null,
                        onTap: selecting
                            ? () => setState(() => sel ? _selected.remove(item.id) : _selected.add(item.id))
                            : null,
                        onLongPress: () => setState(() => _selected.add(item.id)),
                      ).enter(i),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _selectionActions(bool inTrash) {
    final vault = ref.read(vaultProvider.notifier);
    final ids = _selected.toList();
    void done() => setState(_selected.clear);
    if (inTrash) {
      return [
        IconButton(
          tooltip: 'Restore',
          icon: const Icon(Icons.restore_from_trash_rounded),
          onPressed: () async {
            await vault.restore(ids);
            done();
          },
        ),
        IconButton(
          tooltip: 'Delete permanently',
          icon: const Icon(Icons.delete_forever_rounded),
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Delete ${ids.length} item(s) permanently?',
              message: 'This cannot be undone.',
              confirm: 'Delete',
              destructive: true,
            );
            if (!ok) return;
            await vault.deleteForever(ids, deleteAttachments: ref.read(attachmentServiceProvider).deleteAllFor);
            done();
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
          await vault.moveToFolder(ids, target.isEmpty ? null : target);
          done();
        },
      ),
      IconButton(
        tooltip: 'Archive',
        icon: const Icon(Icons.archive_outlined),
        onPressed: () async {
          await vault.setArchived(ids, true);
          done();
        },
      ),
      IconButton(
        tooltip: 'Move to trash',
        icon: const Icon(Icons.delete_outline_rounded),
        onPressed: () async {
          await vault.moveToTrash(ids);
          done();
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
    return Text(days == 0 ? '< 1 day' : '$days days', style: Theme.of(context).textTheme.labelSmall);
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
          : Icon(icon, color: status.phase == SyncPhase.error ? Theme.of(context).colorScheme.error : null),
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
          padding: const EdgeInsets.fromLTRB(28, 16, 16, 8),
          child: Row(
            children: [
              Icon(Icons.shield_rounded, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 12),
              Text('Citadel', style: Theme.of(context).textTheme.titleLarge),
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
        const Divider(indent: 28, endIndent: 28),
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
        const Divider(indent: 28, endIndent: 28),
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
                  avatar: CircleAvatar(backgroundColor: Color(t.color), radius: 6),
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
        const Divider(indent: 28, endIndent: 28),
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
      color: selected ? context.c.accent.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(Radii.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.md - 1),
          child: Row(
            children: [
              Icon(icon, size: 22, color: selected ? context.c.accent : context.c.textMuted),
              const SizedBox(width: Space.md + 2),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.bodyLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
                          icon: Icons.star_rounded,
                          color: Hues.gold,
                          title: 'Favorites',
                          value: f.favoritesOnly,
                          onChanged: (v) => c.update((x) => x.copyWith(favoritesOnly: v)),
                        ),
                        Divider(height: 1, indent: 66, color: context.c.hairline),
                        SettingsSwitch(
                          icon: Icons.timer_rounded,
                          color: context.c.accent2,
                          title: 'With 2FA codes',
                          value: f.withTotpOnly,
                          onChanged: (v) => c.update((x) => x.copyWith(withTotpOnly: v)),
                        ),
                        Divider(height: 1, indent: 66, color: context.c.hairline),
                        SettingsSwitch(
                          icon: Icons.update_rounded,
                          color: context.c.secure,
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

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({super.key, required this.count, required this.onClose, required this.actions});
  final int count;
  final VoidCallback onClose;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
    child: Panel(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      highlight: true,
      child: Row(
        children: [
          IconButton(icon: const Icon(Icons.close_rounded), onPressed: onClose),
          Text('$count selected', style: context.t.titleSmall),
          const Spacer(),
          ...actions,
        ],
      ),
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.text, this.action, this.onAction});
  final IconData icon;
  final Color color;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
    child: Panel(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      color: color.withValues(alpha: 0.10),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: context.t.bodySmall?.copyWith(color: context.c.text)),
          ),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    ),
  ).animate().fadeIn().slideY(begin: -0.2);
}

/// "Browse by kind" tiles: a horizontally scrolling strip of glowing
/// category cards with live counts.
class _CategoryStrip extends ConsumerWidget {
  const _CategoryStrip({required this.vault});
  final VaultState vault;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final active = vault.items.values.where((i) => !i.isTrashed && !i.archived).toList();
    int count(ItemType t) => active.where((i) => i.type == t).length;
    final favs = active.where((i) => i.favorite).length;
    final totp = active.where((i) => (i.totp ?? '').isNotEmpty).length;
    final filter = ref.read(vaultFilterProvider.notifier);
    Color tint(ItemType t) => switch (t) {
      ItemType.login => c.accent,
      ItemType.card => Hues.pink,
      ItemType.identity => c.secure,
      ItemType.secureNote => c.warn,
      ItemType.sshKey => c.accent2,
      _ => Hues.teal,
    };
    final tiles = <(IconData, String, int, Color, VoidCallback)>[
      (
        Icons.star_rounded,
        'Favorites',
        favs,
        Hues.gold,
        () => filter.set(const VaultFilter(section: VaultSection.favorites)),
      ),
      for (final t in const [
        ItemType.login,
        ItemType.card,
        ItemType.identity,
        ItemType.secureNote,
        ItemType.sshKey,
        ItemType.apiKey,
      ])
        if (count(t) > 0 || t == ItemType.login || t == ItemType.card)
          (t.template.icon, t.template.label, count(t), tint(t), () => filter.set(VaultFilter(types: {t}))),
      (Icons.timer_rounded, '2FA codes', totp, c.accent2, () => filter.set(const VaultFilter(withTotpOnly: true))),
    ];
    return SizedBox(
      height: 122,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
        itemCount: tiles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final (icon, label, n, col, onTap) = tiles[i];
          return Panel(
                onTap: onTap,
                padding: const EdgeInsets.all(14),
                gradient: LinearGradient(
                  colors: [
                    col.withValues(alpha: context.isDark ? 0.24 : 0.16),
                    c.surface1,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                child: SizedBox(
                  width: 100,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, color: col, size: 24),
                      const Spacer(),
                      Text('$n', style: context.t.titleLarge),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.labelMedium?.copyWith(color: c.textMuted),
                      ),
                    ],
                  ),
                ),
              )
              .animate(delay: (60 * i).ms)
              .fadeIn(duration: 400.ms)
              .slideX(begin: 0.25, curve: Motion.emphasized, duration: 520.ms);
        },
      ),
    );
  }
}
