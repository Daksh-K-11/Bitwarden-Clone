import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/common_widgets.dart';
import '../../../app/ui/effects.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../settings/settings_controller.dart';
import '../../vault/application/vault_controller.dart';
import '../../vault/domain/vault_models.dart';
import '../../vault/presentation/item_widgets.dart';
import '../domain/health_report.dart';

final healthReportProvider = Provider<HealthReport>((ref) {
  final items = ref.watch(vaultProvider.select((v) => v.items));
  return HealthAnalyzer.analyze(items.values);
});

/// Breach results: item id -> times seen. Memory only; cleared on lock.
final breachResultsProvider = NotifierProvider<BreachResults, Map<String, int>?>(BreachResults.new);

class BreachResults extends Notifier<Map<String, int>?> {
  bool running = false;
  int done = 0;
  int total = 0;

  @override
  Map<String, int>? build() {
    ref.watch(vaultProvider.select((v) => v.snapshot)); // reset when vault changes/locks
    return null;
  }

  Future<void> run() async {
    if (running) return;
    final client = ref.read(hibpClientProvider);
    final items = ref
        .read(vaultProvider)
        .items
        .values
        .where((i) => !i.isTrashed && (i.fields['password'] ?? '').isNotEmpty)
        .toList();
    running = true;
    total = items.length;
    done = 0;
    final results = <String, int>{};
    state = {};
    try {
      for (final i in items) {
        results[i.id] = await client.breachCount(i.fields['password']!);
        done++;
        state = Map.of(results);
      }
    } finally {
      running = false;
      state = Map.of(results);
    }
  }
}

class SecurityScreen extends ConsumerWidget {
  const SecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(healthReportProvider);
    final breaches = ref.watch(breachResultsProvider);
    final breachCtrl = ref.read(breachResultsProvider.notifier);
    final settings = ref.watch(settingsProvider);
    final items = ref.watch(vaultProvider.select((v) => v.items));
    final breached = [
      for (final e in (breaches ?? const <String, int>{}).entries)
        if (e.value > 0 && items[e.key] != null) (items[e.key]!, e.value),
    ];

    final score = report.score;
    final c = context.c;
    final scoreColor = score >= 80 ? c.secure : (score >= 50 ? c.warn : c.danger);
    final verdict = report.totalWithPassword == 0
        ? 'Add some logins to see how healthy your passwords are.'
        : score >= 80
        ? 'Looking strong. Keep it that way.'
        : score >= 50
        ? 'A few passwords need attention.'
        : 'Several passwords are at risk.';

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.only(bottom: Space.xxl),
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Text('Health', style: context.t.headlineSmall),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
            child: Panel(
              padding: const EdgeInsets.all(Space.lg + 4),
              child: Row(
                children: [
                  ScoreRing(value: score / 100, size: 96, stroke: 8, color: scoreColor),
                  const SizedBox(width: 22),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Password health', style: context.t.titleMedium),
                        const SizedBox(height: 6),
                        Text(verdict, style: context.t.bodyMedium?.copyWith(color: c.text)),
                        const SizedBox(height: 8),
                        Text('${report.totalWithPassword} passwords checked on-device.', style: context.t.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ).enter(1),
          ),
          const SectionHeader('Checks'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _Metric(icon: Icons.gpp_bad_outlined, color: c.danger, title: 'Weak passwords', items: report.weak),
                  Divider(height: 1, indent: 62, color: c.hairline),
                  _Metric(
                    icon: Icons.copy_all_rounded,
                    color: c.warn,
                    title: 'Reused passwords',
                    items: report.reused.expand((g) => g).toList(),
                    detail: report.reused.isEmpty
                        ? null
                        : '${report.reused.length} password(s) shared by ${report.reusedItemCount} items',
                  ),
                  Divider(height: 1, indent: 62, color: c.hairline),
                  _Metric(
                    icon: Icons.history_toggle_off_rounded,
                    color: c.warn,
                    title: 'Unchanged for a year',
                    items: report.old,
                  ),
                  Divider(height: 1, indent: 62, color: c.hairline),
                  _Metric(
                    icon: Icons.phonelink_lock_outlined,
                    color: c.accent,
                    title: 'Logins without 2FA',
                    items: report.missingTotp,
                  ),
                ],
              ),
            ),
          ),
          const SectionHeader('Data breaches'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.space4),
            child: Panel(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconBadge(
                        Icons.travel_explore_rounded,
                        color: breaches == null ? c.accent : (breached.isEmpty ? c.secure : c.danger),
                        size: 40,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Have I Been Pwned', style: context.t.titleSmall),
                            const SizedBox(height: 2),
                            Text(
                              breachCtrl.running
                                  ? 'Checked ${breachCtrl.done} of ${breachCtrl.total}'
                                  : breaches == null
                                  ? 'Passwords never leave this device.'
                                  : breached.isEmpty
                                  ? 'No breached passwords found.'
                                  : '${breached.length} breached - change ${breached.length == 1 ? 'it' : 'them'}.',
                              style: context.t.bodySmall?.copyWith(
                                color: breaches != null && breached.isNotEmpty && !breachCtrl.running ? c.danger : null,
                                fontWeight: breaches != null && !breachCtrl.running ? FontWeight.w600 : null,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (!settings.breachCheckEnabled)
                    FilledButton.tonal(
                      onPressed: () =>
                          ref.read(settingsProvider.notifier).update((x) => x.copyWith(breachCheckEnabled: true)),
                      child: const Text('Enable breach checks'),
                    )
                  else if (breachCtrl.running)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        minHeight: 6,
                        value: breachCtrl.total == 0 ? null : breachCtrl.done / breachCtrl.total,
                      ),
                    )
                  else
                    FilledButton.icon(
                      onPressed: () async {
                        try {
                          await breachCtrl.run();
                        } catch (e) {
                          if (context.mounted) showError(context, e);
                        }
                      },
                      icon: const Icon(Icons.travel_explore_rounded, size: 18),
                      label: Text(breaches == null ? 'Check now' : 'Check again'),
                    ),
                  if (breached.isNotEmpty && !breachCtrl.running) ...[
                    const SizedBox(height: 12),
                    Divider(height: 1, color: c.hairline),
                    for (final (item, count) in breached) _BreachRow(item: item, count: count),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BreachRow extends StatelessWidget {
  const _BreachRow({required this.item, required this.count});
  final VaultItem item;
  final int count;

  String get _seen => count >= 1000000
      ? '${(count / 1000000).toStringAsFixed(1)}M'
      : count >= 1000
      ? '${(count / 1000).toStringAsFixed(count >= 10000 ? 0 : 1)}K'
      : '$count';

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final sub = itemSubtitle(item);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.push('/item/${item.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, style: context.t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (sub.isNotEmpty)
                    Text(sub, style: context.t.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: c.danger.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                'Seen $_seen×',
                style: context.t.labelSmall?.copyWith(color: c.danger, fontWeight: FontWeight.w700),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.color, required this.title, required this.items, this.detail});
  final IconData icon;
  final Color color;
  final String title;
  final List<VaultItem> items;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final clean = items.isEmpty;
    return ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: IconBadge(icon, color: clean ? null : color),
      title: Text(title, style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
      subtitle: detail == null ? null : Text(detail!, style: context.t.bodySmall),
      trailing: clean
          ? Icon(Icons.check_circle_outline_rounded, color: c.secure, size: 20)
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: c.tint(color), borderRadius: BorderRadius.circular(Radii.sm - 2)),
              child: Text(
                '${items.length}',
                style: context.t.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ),
      enabled: !clean,
      childrenPadding: const EdgeInsets.only(bottom: Space.sm),
      children: [
        for (final i in items)
          ListTile(
            dense: true,
            contentPadding: const EdgeInsets.only(left: 62, right: 14),
            title: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(itemSubtitle(i), maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Icon(Icons.chevron_right_rounded, color: c.textFaint, size: 20),
            onTap: () => context.push('/item/${i.id}'),
          ),
      ],
    );
  }
}
