import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/common_widgets.dart';
import '../../../app/ui/effects.dart';
import '../../../app/ui/payment_card_view.dart';
import '../../attachments/attachment_service.dart';
import '../../settings/settings_controller.dart';
import '../../totp/domain/totp.dart';
import '../../totp/presentation/totp_widgets.dart';
import '../application/vault_controller.dart';
import '../domain/item_type.dart';
import '../domain/vault_models.dart';
import 'item_widgets.dart';
import 'vault_screen.dart' show folderPath;

class ItemDetailScreen extends ConsumerStatefulWidget {
  const ItemDetailScreen({super.key, required this.itemId});
  final String itemId;
  @override
  ConsumerState<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends ConsumerState<ItemDetailScreen> {
  /// Re-authentication for this screen visit (re-prompt / card details).
  bool _authorized = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(vaultProvider.notifier).recordAccess(widget.itemId));
  }

  bool _needsAuth(VaultItem item, FieldSpec? spec) {
    if (_authorized) return false;
    if (item.reprompt) return true;
    if (item.type == ItemType.card && ref.read(settingsProvider).requireAuthForCards) {
      return spec?.key == 'number' || spec?.key == 'code' || spec?.key == 'pin';
    }
    return false;
  }

  Future<bool> _gate(VaultItem item, FieldSpec? spec) async {
    if (!_needsAuth(item, spec)) return true;
    final ok = await reauthenticate(ref, 'Confirm it is you to view this information');
    if (ok) setState(() => _authorized = true);
    return ok;
  }

  @override
  Widget build(BuildContext context) {
    final vault = ref.watch(vaultProvider);
    final item = vault.items[widget.itemId];
    if (item == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.search_off_rounded, title: 'Item not found'),
      );
    }
    final t = item.type.template;
    final settings = ref.watch(settingsProvider);
    final c = context.c;
    final ctrl = ref.read(vaultProvider.notifier);
    final df = DateFormat.yMMMd().add_jm();

    final visibleFields = [
      for (final spec in t.fields)
        if ((item.fields[spec.key] ?? '').isNotEmpty) spec,
    ];

    return Scaffold(
      appBar: AppBar(
        actions: [
          if (!item.isTrashed)
            IconButton(
              tooltip: item.favorite ? 'Remove from favorites' : 'Add to favorites',
              icon: Icon(
                item.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                color: item.favorite ? c.warn : null,
              ),
              onPressed: () async {
                final wasFav = item.favorite;
                await ctrl.toggleFavorite(item.id);
                if (!context.mounted) return;
                showActionSnack(
                  context,
                  wasFav ? 'Removed from favorites' : 'Added to favorites',
                  icon: wasFav ? Icons.star_outline_rounded : Icons.star_rounded,
                  actionLabel: 'Undo',
                  onAction: () => ctrl.toggleFavorite(item.id),
                  duration: const Duration(seconds: 3),
                );
              },
            ),
          PopupMenuButton<String>(
            onSelected: (v) => _menu(v, item),
            itemBuilder: (_) => [
              if (!item.isTrashed) ...[
                const PopupMenuItem(value: 'clone', child: Text('Clone')),
                PopupMenuItem(value: 'archive', child: Text(item.archived ? 'Unarchive' : 'Archive')),
                const PopupMenuItem(value: 'trash', child: Text('Move to trash')),
              ] else ...[
                const PopupMenuItem(value: 'restore', child: Text('Restore')),
                const PopupMenuItem(value: 'delete', child: Text('Delete permanently')),
              ],
            ],
          ),
        ],
      ),
      floatingActionButton: item.isTrashed
          ? null
          : FloatingActionButton.extended(
              onPressed: () => context.push('/item/${item.id}/edit'),
              icon: const Icon(Icons.edit_outlined, size: 20),
              label: const Text('Edit'),
            ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          _Header(
            item: item,
            subtitle: [t.label, if (item.folderId != null) folderPath(item.folderId!, vault)].join('  ·  '),
            gate: () => _gate(item, t.spec('number')),
            authorized: !_needsAuth(item, t.spec('number')),
          ),
          if (item.tagIds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, 0),
              child: Wrap(
                alignment: item.type == ItemType.card ? WrapAlignment.start : WrapAlignment.center,
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final id in item.tagIds)
                    if (vault.tags[id] case final tag?) _TagPill(name: tag.name, color: Color(tag.color)),
                ],
              ),
            ).enter(3),
          // if (!item.isTrashed) _QuickActions(item: item, gate: () => _gate(item, t.spec('password'))).enter(3),
          if (item.archived && !item.isTrashed)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
              child: InfoBanner(
                icon: Icons.archive_outlined,
                text: 'Archived · hidden from your vault and search',
                action: TextButton(onPressed: () => _menu('archive', item), child: const Text('Unarchive')),
              ),
            ),
          if (item.isTrashed)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
              child: InfoBanner(
                icon: Icons.delete_outline_rounded,
                color: c.danger,
                text:
                    'In trash · deleted forever in ${(trashRetention - DateTime.now().toUtc().difference(item.trashedAt!)).inDays.clamp(0, 30)} days',
                action: TextButton(onPressed: () => _menu('restore', item), child: const Text('Restore')),
              ),
            ),
          if (visibleFields.isNotEmpty) ...[
            const SectionHeader('Details'),
            _Group(
              children: [
                for (final spec in visibleFields)
                  FieldRow(
                    label: spec.label,
                    value: item.fields[spec.key]!,
                    sensitive: spec.isSensitive,
                    multiline: spec.isMultiline,
                    copyable: spec.copyable,
                    isUrl: spec.kind == FieldKind.url,
                    display: spec.kind == FieldKind.cardNumber ? formatCardNumber : null,
                    gate: () => _gate(item, spec),
                    authorized: !_needsAuth(item, spec),
                    heroTag: !spec.isSensitive && spec.key == itemSubtitleKey(item) ? 'sub-${item.id}' : null,
                  ),
              ],
            ),
          ],
          if ((item.totp ?? '').isNotEmpty) ...[
            const SectionHeader('Authenticator'),
            _Group(
              children: [
                Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: TotpConfig.isValid(item.totp!)
                      ? TotpCodeView(config: TotpConfig.parse(item.totp!), heroTag: 'totp-${item.id}')
                      : Text('Invalid authenticator key', style: TextStyle(color: c.danger)),
                ),
              ],
            ),
          ],
          if (item.uris.isNotEmpty) ...[
            const SectionHeader('Websites'),
            _Group(
              children: [
                for (final u in item.uris)
                  FieldRow(label: 'Website', value: u, isUrl: true, gate: () async => true, authorized: true),
              ],
            ),
          ],
          if (item.notes.isNotEmpty) ...[
            const SectionHeader('Notes'),
            _Group(
              children: [
                FieldRow(
                  label: 'Notes',
                  value: item.notes,
                  multiline: true,
                  sensitive: item.type == ItemType.secureNote && item.reprompt,
                  gate: () => _gate(item, null),
                  authorized: !_needsAuth(item, null),
                ),
              ],
            ),
          ],
          if (item.customFields.isNotEmpty) ...[
            const SectionHeader('Custom fields'),
            _Group(
              children: [
                for (final f in item.customFields)
                  f.type == CustomFieldType.boolean
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  f.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Icon(
                                f.value == 'true' ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                                color: f.value == 'true' ? c.secure : c.textFaint,
                              ),
                            ],
                          ),
                        )
                      : FieldRow(
                          label: f.name,
                          value: f.value,
                          sensitive: f.isSensitive,
                          multiline: f.type == CustomFieldType.multiline,
                          isUrl: f.type == CustomFieldType.url,
                          gate: () => _gate(item, null),
                          authorized: !_needsAuth(item, null),
                        ),
              ],
            ),
          ],
          if (item.attachments.isNotEmpty) ...[
            const SectionHeader('Attachments'),
            _Group(
              children: [
                for (final a in item.attachments)
                  SettingsTile(
                    icon: _iconFor(a.mimeType),
                    title: a.fileName,
                    subtitle: '${_size(a.size)} · ${DateFormat.yMMMd().format(a.createdAt.toLocal())}',
                    onTap: () async {
                      if (await _gate(item, null) && context.mounted) context.push('/attachment', extra: (item, a));
                    },
                  ),
              ],
            ),
          ],
          if (item.passwordHistory.isNotEmpty && settings.passwordHistoryEnabled) ...[
            const SectionHeader('Password history'),
            _Group(
              children: [
                for (final h in item.passwordHistory)
                  FieldRow(
                    label: DateFormat.yMMMd().add_jm().format(h.changedAt.toLocal()),
                    value: h.password,
                    sensitive: true,
                    gate: () => _gate(item, null),
                    authorized: !_needsAuth(item, null),
                  ),
              ],
            ),
          ],
          const SectionHeader('Item information'),
          _Group(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                child: Column(
                  children: [
                    _MetaRow(
                      icon: Icons.add_circle_outline_rounded,
                      label: 'Created',
                      value: df.format(item.createdAt.toLocal()),
                    ),
                    _MetaRow(icon: Icons.edit_outlined, label: 'Updated', value: df.format(item.updatedAt.toLocal())),
                    if (item.passwordUpdatedAt != null)
                      _MetaRow(
                        icon: Icons.key_rounded,
                        label: 'Password changed',
                        value: df.format(item.passwordUpdatedAt!.toLocal()),
                      ),
                    if (item.reprompt)
                      _MetaRow(icon: Icons.verified_user_outlined, label: 'Reveal', value: 'Needs verification'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _menu(String v, VaultItem item) async {
    final ctrl = ref.read(vaultProvider.notifier);
    switch (v) {
      case 'clone':
        final now = DateTime.now().toUtc();
        final copy = await ctrl.saveItem(
          item.copyWith(
            id: newId(),
            name: '${item.name} (copy)',
            createdAt: now,
            attachments: const [],
            passwordHistory: const [],
            seq: 0,
          ),
        );
        if (!mounted) return;
        showActionSnack(context, 'Duplicate created', icon: Icons.copy_all_rounded);
        context.replace('/item/${copy.id}');
      case 'archive':
        final archive = !item.archived;
        await ctrl.setArchived([item.id], archive);
        if (!mounted) return;
        showActionSnack(
          context,
          archive ? 'Archived' : 'Unarchived',
          icon: archive ? Icons.archive_outlined : Icons.unarchive_outlined,
          actionLabel: 'Undo',
          onAction: () => ctrl.setArchived([item.id], !archive),
        );
      case 'trash':
        await ctrl.moveToTrash([item.id]);
        if (!mounted) return;
        showActionSnack(
          context,
          'Moved to Trash',
          icon: Icons.delete_outline_rounded,
          actionLabel: 'Undo',
          onAction: () => ctrl.restore([item.id]),
        );
        context.pop();
      case 'restore':
        await ctrl.restore([item.id]);
        if (!mounted) return;
        showActionSnack(
          context,
          'Restored from Trash',
          icon: Icons.restore_rounded,
          actionLabel: 'Undo',
          onAction: () => ctrl.moveToTrash([item.id]),
        );
      case 'delete':
        final ok = await confirmDialog(
          context,
          title: 'Delete permanently?',
          message: '"${item.name}" will be deleted forever, including its attachments.',
          confirm: 'Delete',
          destructive: true,
        );
        if (!ok) return;
        await ctrl.deleteForever([item.id], deleteAttachments: ref.read(attachmentServiceProvider).deleteAllFor);
        if (!mounted) return;
        showActionSnack(context, 'Deleted permanently', icon: Icons.delete_forever_outlined);
        context.pop();
    }
  }

  static IconData _iconFor(String mime) {
    if (mime.startsWith('image/')) return Icons.image_outlined;
    if (mime == 'application/pdf') return Icons.picture_as_pdf_outlined;
    if (mime.startsWith('text/')) return Icons.description_outlined;
    return Icons.insert_drive_file_outlined;
  }

  static String _size(int b) => b < 1024
      ? '$b B'
      : b < 1024 * 1024
      ? '${(b / 1024).toStringAsFixed(1)} KB'
      : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
}

class _TagPill extends StatelessWidget {
  const _TagPill({required this.name, required this.color});
  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: color.withValues(alpha: 0.30)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(name, style: context.t.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
      ],
    ),
  );
}

/// One-tap actions under the header: copy username / password, open site.
// class _QuickActions extends ConsumerWidget {
//   const _QuickActions({required this.item, required this.gate});
//   final VaultItem item;
//   final Future<bool> Function() gate;

//   @override
//   Widget build(BuildContext context, WidgetRef ref) {
//     final user = item.fields['username'] ?? item.fields['email'] ?? '';
//     final pass = item.fields['password'] ?? '';
//     final site = item.uris.isEmpty ? '' : item.uris.first;
//     final actions = <Widget>[
//       if (user.isNotEmpty)
//         _QuickAction(
//           icon: Icons.person_rounded,
//           label: 'Copy username',
//           onTap: () => copySecret(context, ref, user, 'Username', sensitive: false),
//         ),
//       if (pass.isNotEmpty)
//         _QuickAction(
//           icon: Icons.key_rounded,
//           label: 'Copy password',
//           primary: true,
//           onTap: () async {
//             if (!await gate() || !context.mounted) return;
//             await copySecret(context, ref, pass, 'Password');
//           },
//         ),
//       if (site.isNotEmpty)
//         _QuickAction(
//           icon: Icons.open_in_new_rounded,
//           label: 'Open site',
//           onTap: () {
//             final uri = Uri.tryParse(site.contains('://') ? site : 'https://$site');
//             if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
//               launchUrl(uri, mode: LaunchMode.externalApplication);
//             }
//           },
//         ),
//     ];
//     if (actions.isEmpty) return const SizedBox.shrink();
//     return Padding(
//       padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
//       child: Row(
//         mainAxisAlignment: MainAxisAlignment.center,
//         children: [
//           for (var i = 0; i < actions.length; i++) ...[
//             if (i > 0) const SizedBox(width: Space.sm),
//             Flexible(
//               child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 190), child: actions[i]),
//             ),
//           ],
//         ],
//       ),
//     );
//   }
// }

// class _QuickAction extends StatelessWidget {
//   const _QuickAction({required this.icon, required this.label, required this.onTap, this.primary = false});
//   final IconData icon;
//   final String label;
//   final VoidCallback onTap;
//   final bool primary;

//   @override
//   Widget build(BuildContext context) {
//     final c = context.c;
//     return Pressable(
//       onTap: onTap,
//       child: Container(
//         height: 52,
//         decoration: BoxDecoration(
//           color: primary ? c.accentFill : c.surface1,
//           borderRadius: BorderRadius.circular(Radii.md),
//           border: primary ? null : Border.all(color: c.hairlineStrong),
//         ),
//         child: Row(
//           mainAxisAlignment: MainAxisAlignment.center,
//           children: [
//             Icon(icon, size: 18, color: primary ? c.onAccent : c.text),
//             const SizedBox(width: Space.sm),
//             Flexible(
//               child: Text(
//                 label,
//                 maxLines: 1,
//                 overflow: TextOverflow.ellipsis,
//                 style: context.t.labelLarge?.copyWith(color: primary ? c.onAccent : c.text),
//               ),
//             ),
//           ],
//         ),
//       ),
//     );
//   }
// }

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs + 1),
      child: Row(
        children: [
          Icon(icon, size: 16, color: c.textFaint),
          const SizedBox(width: Space.md),
          Text(label, style: context.t.bodySmall),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.t.bodySmall?.copyWith(color: c.text, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Panel(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(indent: 18, endIndent: 18, color: context.c.hairline),
            children[i],
          ],
        ],
      ),
    ),
  );
}

/// Detail header: Hero avatar (or a live payment card for cards).
class _Header extends ConsumerWidget {
  const _Header({required this.item, required this.subtitle, required this.gate, required this.authorized});
  final VaultItem item;
  final String subtitle;
  final Future<bool> Function() gate;
  final bool authorized;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final isCard = item.type == ItemType.card && (item.fields['number'] ?? '').isNotEmpty;
    final title = HeroText(
      item.name.isEmpty ? 'Untitled' : item.name,
      tag: 'name-${item.id}',
      style: context.t.headlineMedium,
      maxLines: 2,
      textAlign: isCard ? TextAlign.start : TextAlign.center,
    );
    if (item.type == ItemType.card && (item.fields['number'] ?? '').isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Hero(
              tag: 'avatar-${item.id}',
              child: Material(
                type: MaterialType.transparency,
                child: PaymentCardView(
                  number: item.field('number'),
                  holder: item.field('cardholderName'),
                  expMonth: item.field('expMonth'),
                  expYear: item.field('expYear'),
                  brand: item.field('brand'),
                  cvv: item.field('code'),
                  revealed: authorized,
                  onRequestReveal: gate,
                ),
              ),
            ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.06, curve: Motion.emphasized),
            const SizedBox(height: 10),
            Center(
              child: Text('Tap the card to flip it', style: context.t.labelSmall?.copyWith(color: c.textFaint)),
            ),
            const SizedBox(height: 16),
            title,
            const SizedBox(height: 4),
            Text(subtitle, style: context.t.bodySmall?.copyWith(color: c.textMuted)).enter(2),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: Column(
        children: [
          Hero(
            tag: 'avatar-${item.id}',
            child: ItemAvatar(name: item.name, icon: item.type.template.icon, size: 64),
          ),
          const SizedBox(height: 16),
          title,
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: context.t.bodySmall?.copyWith(color: c.textMuted),
          ).enter(2),
        ],
      ),
    );
  }
}

/// One field: label, value (masked if sensitive), reveal + copy actions.
class FieldRow extends ConsumerStatefulWidget {
  const FieldRow({
    super.key,
    required this.label,
    required this.value,
    required this.gate,
    required this.authorized,
    this.sensitive = false,
    this.multiline = false,
    this.copyable = true,
    this.isUrl = false,
    this.display,
    this.heroTag,
  });

  final String label;
  final String value;
  final bool sensitive;
  final bool multiline;
  final bool copyable;
  final bool isUrl;
  final bool authorized;
  final String Function(String)? display;
  final Future<bool> Function() gate;

  /// Shared-element tag when this value is the one shown in the vault row.
  final Object? heroTag;

  @override
  ConsumerState<FieldRow> createState() => _FieldRowState();
}

class _FieldRowState extends ConsumerState<FieldRow> {
  bool _revealed = false;

  Widget _action(IconData icon, String tip, VoidCallback onTap, {Color? color}) => IconButton(
    tooltip: tip,
    visualDensity: VisualDensity.compact,
    icon: AnimatedSwitcher(
      duration: Motion.fast,
      transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
      child: Icon(icon, key: ValueKey(icon), size: 20, color: color ?? context.c.textMuted),
    ),
    onPressed: onTap,
  );

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final shown = widget.display?.call(widget.value) ?? widget.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.label,
                  style: context.t.labelMedium?.copyWith(color: c.textFaint, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                if (widget.sensitive)
                  BlurReveal(
                    revealed: _revealed,
                    masked: Text(
                      widget.multiline ? '•••••• •••••••• •••••' : '•' * 12,
                      style: context.t.bodyLarge?.copyWith(letterSpacing: 2, color: c.textMuted),
                    ),
                    child: SecretText(shown),
                  )
                else if (widget.heroTag != null)
                  HeroText(
                    shown,
                    tag: widget.heroTag!,
                    maxLines: null,
                    style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: c.text),
                    child: SelectableText(
                      shown,
                      style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w500, color: c.text),
                    ),
                  )
                else
                  SelectableText(
                    shown,
                    style: context.t.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w500,
                      color: widget.isUrl ? c.accent : c.text,
                    ),
                  ),
              ],
            ),
          ),
          if (widget.sensitive)
            _action(
              _revealed ? Icons.visibility_off_rounded : Icons.visibility_rounded,
              _revealed ? 'Hide' : 'Reveal',
              () async {
                if (!_revealed && !await widget.gate()) return;
                setState(() => _revealed = !_revealed);
              },
              color: _revealed ? c.accent : null,
            ),
          if (widget.isUrl)
            _action(Icons.open_in_new_rounded, 'Open', () {
              final raw = widget.value.contains('://') ? widget.value : 'https://${widget.value}';
              final uri = Uri.tryParse(raw);
              if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http')) {
                launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            }),
          if (widget.copyable)
            _action(Icons.content_copy_rounded, 'Copy', () async {
              if (widget.sensitive && !await widget.gate()) return;
              if (!context.mounted) return;
              await copySecret(context, ref, widget.value, widget.label, sensitive: widget.sensitive);
            }),
        ],
      ),
    );
  }
}
