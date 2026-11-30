import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/common_widgets.dart';
import '../../vault/application/vault_controller.dart';
import '../../vault/application/vault_search.dart';
import '../../vault/domain/vault_models.dart';
import '../../vault/presentation/item_edit_screen.dart' show tagPalette;
import '../../vault/presentation/vault_screen.dart';

class TagsScreen extends ConsumerWidget {
  const TagsScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, {Tag? tag}) async {
    final r = await showAppSheet<(String, int)>(context, (_) => _TagSheet(tag: tag));
    if (r == null) return;
    final (name, color) = r;
    await ref.read(vaultProvider.notifier).saveTag(id: tag?.id, name: name, color: color);
    if (context.mounted) {
      showActionSnack(context, tag == null ? 'Tag "$name" created' : 'Tag updated', icon: Icons.sell_outlined);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = ref.watch(vaultProvider.select((v) => v.tags)).values.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final counts = ref.watch(tagCountsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Tags')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Tag'),
      ),
      body: tags.isEmpty
          ? const EmptyState(
              icon: Icons.sell_outlined,
              title: 'No tags',
              message: 'Tags work across folders and item types. An item can have many.',
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, Space.navClearance),
              itemCount: tags.length,
              itemBuilder: (context, i) {
                final t = tags[i];
                final n = counts[t.id] ?? 0;
                return Padding(
                  key: ValueKey(t.id),
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: Panel(
                    padding: EdgeInsets.zero,
                    child: SettingsTile(
                      icon: Icons.sell_rounded,
                      color: Color(t.color),
                      title: t.name,
                      subtitle: '$n item${n == 1 ? '' : 's'}',
                      onTap: () {
                        ref.read(vaultFilterProvider.notifier).set(VaultFilter(tagIds: {t.id}));
                        context.go('/vault');
                      },
                      trailing: PopupMenuButton<String>(
                        icon: Icon(Icons.more_horiz_rounded, color: context.c.textMuted),
                        onSelected: (v) async {
                          if (v == 'edit') await _edit(context, ref, tag: t);
                          if (v == 'delete' && context.mounted) {
                            final ok = await confirmDialog(
                              context,
                              title: 'Delete tag "${t.name}"?',
                              message: 'Removed from $n item(s). Items are kept.',
                              confirm: 'Delete',
                              destructive: true,
                            );
                            if (ok) {
                              await ref.read(vaultProvider.notifier).deleteTag(t.id);
                              if (context.mounted) {
                                showActionSnack(context, 'Tag "${t.name}" deleted', icon: Icons.sell_outlined);
                              }
                            }
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Create / edit a tag: live preview, name, colour swatches.
class _TagSheet extends StatefulWidget {
  const _TagSheet({this.tag});
  final Tag? tag;
  @override
  State<_TagSheet> createState() => _TagSheetState();
}

class _TagSheetState extends State<_TagSheet> {
  late final _name = TextEditingController(text: widget.tag?.name);
  late int _color = widget.tag?.color ?? tagPalette.first;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isEmpty) return;
    Navigator.pop(context, (_name.text.trim(), _color));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final col = Color(_color);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(
          title: widget.tag == null ? 'New tag' : 'Edit tag',
          message: 'Tags work across folders and item types.',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl - 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: AnimatedContainer(
                  duration: Motion.fast,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: col.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: col.withValues(alpha: 0.32)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _name.text.trim().isEmpty ? 'Tag name' : _name.text.trim(),
                        style: context.t.labelLarge?.copyWith(color: _name.text.trim().isEmpty ? c.textFaint : c.text),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.lg),
              TextField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _save(),
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: Space.lg),
              Text('Colour', style: context.t.labelMedium?.copyWith(color: c.textMuted)),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm + 2,
                runSpacing: Space.sm + 2,
                children: [
                  for (final p in tagPalette)
                    GestureDetector(
                      onTap: () => setState(() => _color = p),
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        width: 38,
                        height: 38,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(Radii.md),
                          border: Border.all(color: _color == p ? Color(p) : Colors.transparent, width: 2),
                        ),
                        child: Container(
                          decoration: BoxDecoration(color: Color(p), borderRadius: BorderRadius.circular(Radii.sm)),
                          child: _color == p ? const Icon(Icons.check_rounded, color: Colors.white, size: 16) : null,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: Space.xl),
            ],
          ),
        ),
        SheetActions(confirm: 'Save', onConfirm: _name.text.trim().isEmpty ? null : _save),
      ],
    );
  }
}
