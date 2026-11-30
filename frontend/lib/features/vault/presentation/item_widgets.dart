import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/common_widgets.dart';
import '../../../app/ui/effects.dart';
import '../../totp/domain/totp.dart';
import '../../totp/presentation/totp_widgets.dart';
import '../domain/item_type.dart';
import '../domain/vault_models.dart';

/// Non-sensitive one-line description for lists (never a secret).
String itemSubtitle(VaultItem item) {
  final t = item.type.template;
  for (final k in t.subtitleKeys) {
    final v = item.fields[k];
    if (v != null && v.isNotEmpty) return v;
  }
  if (item.type == ItemType.card) {
    final n = item.fields['number'] ?? '';
    if (n.length >= 4) return '•••• ${n.substring(n.length - 4)}';
  }
  if (item.uris.isNotEmpty) return Uri.tryParse(item.uris.first)?.host ?? item.uris.first;
  return t.label;
}

String formatCardNumber(String n) {
  final digits = n.replaceAll(RegExp(r'\D'), '');
  final groups = <String>[];
  for (var i = 0; i < digits.length; i += 4) {
    groups.add(digits.substring(i, (i + 4).clamp(0, digits.length)));
  }
  return groups.join(' ');
}

String? detectCardBrand(String n) {
  final d = n.replaceAll(RegExp(r'\D'), '');
  if (d.isEmpty) return null;
  if (d.startsWith('4')) return 'Visa';
  if (RegExp(r'^(5[1-5]|2[2-7])').hasMatch(d)) return 'Mastercard';
  if (RegExp(r'^3[47]').hasMatch(d)) return 'American Express';
  if (RegExp(r'^(60|65|81|82|508)').hasMatch(d)) return 'RuPay';
  if (RegExp(r'^(6011|64[4-9])').hasMatch(d)) return 'Discover';
  if (RegExp(r'^35').hasMatch(d)) return 'JCB';
  if (RegExp(r'^3(0[0-5]|[68])').hasMatch(d)) return 'Diners Club';
  if (d.startsWith('62')) return 'UnionPay';
  return null;
}

class ItemTile extends ConsumerWidget {
  const ItemTile({super.key, required this.item, this.selected = false, this.onTap, this.onLongPress, this.trailing});
  final VaultItem item;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    return Panel(
      onTap: onTap ?? () => context.push('/item/${item.id}'),
      onLongPress: onLongPress,
      highlight: selected,
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: Motion.medium,
            transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
            child: selected
                ? Container(
                    key: const ValueKey('sel'),
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(gradient: c.accentGradient, borderRadius: BorderRadius.circular(14)),
                    child: const Icon(Icons.check_rounded, color: Colors.white),
                  )
                : Hero(
                    key: const ValueKey('av'),
                    tag: 'avatar-${item.id}',
                    child: ItemAvatar(name: item.name, icon: item.type.template.icon),
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.name.isEmpty ? 'Untitled' : item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.titleSmall?.copyWith(fontSize: 15.5),
                      ),
                    ),
                    if (item.favorite) ...[
                      const SizedBox(width: 6),
                      const Icon(Icons.star_rounded, size: 16, color: Color(0xFFFFC145)),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Icon(item.type.template.icon, size: 13, color: c.textFaint),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        itemSubtitle(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.bodySmall?.copyWith(color: c.textMuted),
                      ),
                    ),
                    if (item.attachments.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.attach_file_rounded, size: 13, color: c.textFaint),
                    ],
                  ],
                ),
                if (!item.isTrashed && (item.totp ?? '').isNotEmpty && TotpConfig.isValid(item.totp!))
                  _InlineTotp(item: item, config: TotpConfig.parse(item.totp!)),
              ],
            ),
          ),
          trailing ?? _QuickCopy(item: item),
        ],
      ),
    );
  }
}

/// Live 2FA code shown right inside the vault card (no separate tab).
class _InlineTotp extends ConsumerWidget {
  const _InlineTotp({required this.item, required this.config});
  final VaultItem item;
  final TotpConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TotpTicker(
      builder: (context, now) => Pressable(
        onTap: () => copySecret(context, ref, config.codeAt(DateTime.now()), 'Code for ${item.name}'),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
          decoration: BoxDecoration(
            color: context.c.accent2.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.c.accent2.withValues(alpha: 0.22)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedCode(code: config.codeAt(now), urgent: config.secondsRemaining(now) <= 5, size: 17),
              const SizedBox(width: 10),
              SmoothCountdown(period: config.period, size: 22, stroke: 2.4),
            ],
          ),
        ),
      ),
    ),
  );
}

class _QuickCopy extends ConsumerWidget {
  const _QuickCopy({required this.item});
  final VaultItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.c;
    final pw = item.fields['password'] ?? '';
    final username = item.fields['username'] ?? item.fields['email'] ?? '';
    final hasTotp = (item.totp ?? '').isNotEmpty && TotpConfig.isValid(item.totp!);
    // One-tap copy of the most useful secret; long-press for the menu.
    final primary = pw.isNotEmpty && !item.reprompt
        ? ('Password', pw, true, Icons.key_rounded)
        : hasTotp
        ? ('Code', '', true, Icons.timer_rounded)
        : username.isNotEmpty
        ? ('Username', username, false, Icons.person_rounded)
        : null;
    if (primary == null) return const SizedBox(width: 8);
    return IconButton(
      tooltip: 'Copy ${primary.$1.toLowerCase()} (hold for more)',
      icon: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.hairline),
        ),
        child: Icon(Icons.content_copy_rounded, size: 18, color: c.textMuted),
      ),
      onPressed: () {
        final value = primary.$1 == 'Code' ? TotpConfig.parse(item.totp!).codeAt(DateTime.now()) : primary.$2;
        copySecret(context, ref, value, primary.$1, sensitive: primary.$3);
      },
      onLongPress: () async {
        final actions = <(String, String, bool)>[
          if (username.isNotEmpty) ('Username', username, false),
          if (pw.isNotEmpty && !item.reprompt) ('Password', pw, true),
          if (hasTotp) ('Code', '', true),
        ];
        final pick = await showModalBottomSheet<(String, String, bool)>(
          context: context,
          useRootNavigator: true,
          builder: (s) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final a in actions)
                  ListTile(
                    leading: const Icon(Icons.content_copy_rounded),
                    title: Text('Copy ${a.$1.toLowerCase()}'),
                    onTap: () => Navigator.pop(s, a),
                  ),
              ],
            ),
          ),
        );
        if (pick == null || !context.mounted) return;
        final value = pick.$1 == 'Code' ? TotpConfig.parse(item.totp!).codeAt(DateTime.now()) : pick.$2;
        await copySecret(context, ref, value, pick.$1, sensitive: pick.$3);
      },
    );
  }
}

/// Type picker for the quick-add button. Responsive grid: the column count
/// follows the available width and tiles have a fixed height, so labels never
/// overflow; the whole sheet scrolls on short screens.
Future<ItemType?> pickItemType(BuildContext context) => showModalBottomSheet<ItemType>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (c) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.85),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('New item', style: c.t.titleLarge),
            const SizedBox(height: 2),
            Text('Encrypted on this device.', style: c.t.bodySmall),
            const SizedBox(height: 14),
            Panel(
              onTap: () {
                Navigator.pop(c);
                GoRouter.of(context).push('/scan');
              },
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              gradient: LinearGradient(colors: [c.c.accent2.withValues(alpha: 0.18), c.c.surface2]),
              child: Row(
                children: [
                  IconBadge(Icons.qr_code_scanner_rounded, color: c.c.accent2, size: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Scan 2FA QR code', style: c.t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        Text(
                          'Add an authenticator code',
                          style: c.t.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: c.c.textFaint),
                ],
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final cols = (box.maxWidth / 104).floor().clamp(3, 6);
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: ItemType.values.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    mainAxisExtent: 100,
                  ),
                  itemBuilder: (_, i) {
                    final t = ItemType.values[i].template;
                    return Panel(
                          onTap: () => Navigator.pop(c, ItemType.values[i]),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                          color: c.c.surface2,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: avatarGradient(t.label),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(t.icon, color: Colors.white, size: 19),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                t.label,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: c.t.labelSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.15),
                              ),
                            ],
                          ),
                        )
                        .animate(delay: (25 * i).ms)
                        .fadeIn(duration: 260.ms)
                        .scaleXY(begin: 0.85, curve: Curves.easeOutBack);
                  },
                );
              },
            ),
          ],
        ),
      ),
    ),
  ),
);
