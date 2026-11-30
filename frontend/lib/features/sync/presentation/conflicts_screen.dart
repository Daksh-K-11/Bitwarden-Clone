import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/util/user_errors.dart';
import '../../../app/common_widgets.dart';
import '../../../app/providers.dart';
import '../../../core/db/database.dart';
import '../../account/account_service.dart';
import '../../session/session_controller.dart';
import '../../vault/application/vault_controller.dart';
import '../sync_engine.dart';

final _conflictsProvider = FutureProvider.autoDispose((ref) {
  ref.watch(vaultProvider);
  final db = ref.read(databaseProvider);
  return db.select(db.syncConflicts).get();
});

class ConflictsScreen extends ConsumerWidget {
  const ConflictsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conflicts = ref.watch(_conflictsProvider);
    final vault = ref.watch(vaultProvider);
    final keys = ref.watch(vaultKeysProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Sync conflicts')),
      body: conflicts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            EmptyState(icon: Icons.error_outline_rounded, title: 'Could not load conflicts', message: userMessage(e)),
        data: (list) {
          if (list.isEmpty || keys == null) {
            return const EmptyState(
              icon: Icons.check_circle_outline_rounded,
              title: 'No conflicts',
              message: 'Everything is in sync.',
            );
          }
          final codec = ref.read(recordCodecProvider);
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, Space.xxl),
            itemCount: list.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: InfoBanner(
                    icon: Icons.merge_type_rounded,
                    color: context.c.warn,
                    text: 'Edited on two devices at once. Your vault shows the other version; yours is kept here.',
                  ),
                );
              }
              final SyncConflict c = list[i - 1];
              final mine = codec.decryptItem(keys, c.recordId, codec.decryptConflict(keys, c.recordId, c.localPayload));
              final theirs = vault.items[c.recordId];
              final df = DateFormat.MMMd().add_jm();
              Future<void> pick(ConflictChoice choice) async {
                try {
                  await runBusy(
                    context,
                    'Resolving…',
                    () => ref.read(accountServiceProvider).resolveConflict(c, choice),
                  );
                  ref.invalidate(_conflictsProvider);
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              }

              return Padding(
                key: ValueKey(c.id),
                padding: const EdgeInsets.only(bottom: Space.md),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          ItemAvatar(name: mine.name, icon: mine.type.template.icon, size: 40),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Text(
                              mine.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.t.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.md),
                      _VersionRow(label: 'This device', detail: 'edited ${df.format(mine.updatedAt.toLocal())}'),
                      _VersionRow(
                        label: 'Other device',
                        detail: theirs == null ? 'deleted it' : 'edited ${df.format(theirs.updatedAt.toLocal())}',
                      ),
                      if (theirs != null) ..._diff(context, mine.toJson(), theirs.toJson()),
                      const SizedBox(height: Space.md),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                              onPressed: () => pick(ConflictChoice.keepMine),
                              child: const Text('Mine'),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                              onPressed: () => pick(ConflictChoice.keepTheirs),
                              child: const Text('Theirs'),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                              onPressed: () => pick(ConflictChoice.keepBoth),
                              child: const Text('Both'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// Names the changed top-level fields (never shows secret values).
  static List<Widget> _diff(BuildContext context, Map<String, dynamic> a, Map<String, dynamic> b) {
    const ignore = {'updatedAt', 'seq', 'passwordHistory'};
    final changed = <String>[];
    for (final k in {...a.keys, ...b.keys}) {
      if (ignore.contains(k)) continue;
      if (k == 'fields') {
        final fa = (a[k] as Map?) ?? {};
        final fb = (b[k] as Map?) ?? {};
        for (final f in {...fa.keys, ...fb.keys}) {
          if (fa[f] != fb[f]) changed.add('$f');
        }
      } else if ('${a[k]}' != '${b[k]}') {
        changed.add(k);
      }
    }
    return changed.isEmpty
        ? []
        : [const SizedBox(height: Space.sm), Text('Differs in: ${changed.join(', ')}', style: context.t.bodySmall)];
  }
}

class _VersionRow extends StatelessWidget {
  const _VersionRow({required this.label, required this.detail});
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Space.xxs),
    child: Row(
      children: [
        SizedBox(width: 96, child: Text(label, style: context.t.bodySmall)),
        Expanded(
          child: Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.t.bodySmall?.copyWith(color: context.c.text, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
