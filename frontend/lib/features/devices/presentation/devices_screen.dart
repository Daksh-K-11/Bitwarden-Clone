import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/util/user_errors.dart';
import '../../../app/common_widgets.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/cloud/cloud_interfaces.dart';
import '../../account/presentation/master_password_prompt.dart';

final _devicesProvider = FutureProvider.autoDispose<(List<DeviceRecord>, String)>((ref) async {
  final user = ref.watch(cloudUserProvider).value;
  final remote = ref.read(remoteVaultStoreProvider);
  final me = await ref.read(deviceIdentityProvider).ensure();
  if (user == null || remote == null) return (<DeviceRecord>[], me.deviceId);
  return (await remote.listDevices(user.uid), me.deviceId);
});

/// Authorised devices. Revocation requires the master password and takes effect
/// on the revoked device's next sync (it wipes its local vault and signs out).
class DevicesScreen extends ConsumerWidget {
  const DevicesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(_devicesProvider);
    final user = ref.watch(cloudUserProvider).value;
    final identity = ref.read(deviceIdentityProvider);

    Future<void> revoke(List<DeviceRecord> targets) async {
      final ok = await confirmDialog(
        context,
        title: targets.length == 1 ? 'Revoke "${targets.first.name}"?' : 'Revoke ${targets.length} devices?',
        message:
            'They will be signed out and their local vault wiped on next connect. '
            'If a device was lost, also change your master password.',
        confirm: 'Revoke',
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      // Master password required - biometrics / PIN are not enough here.
      if (!await confirmMasterPassword(context, ref, title: 'Confirm with master password')) return;
      if (!context.mounted) return;
      try {
        await runBusy(context, targets.length == 1 ? 'Revoking device…' : 'Revoking devices…', () async {
          for (final d in targets) {
            await ref.read(remoteVaultStoreProvider)!.revokeDevice(user!.uid, d.deviceId);
          }
        });
        ref.invalidate(_devicesProvider);
        if (context.mounted) showInfo(context, targets.length == 1 ? 'Device revoked.' : 'Devices revoked.');
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Devices')),
      body: devices.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) =>
            EmptyState(icon: Icons.cloud_off_rounded, title: 'Could not load devices', message: userMessage(e)),
        data: (d) {
          final (list, myId) = d;
          if (user == null) {
            return EmptyState(
              icon: Icons.phone_android_rounded,
              title: 'This device only',
              message: 'Turn on cloud sync to manage devices.',
            );
          }
          final others = list.where((x) => x.deviceId != myId && !x.revoked).toList();
          final active = list.where((x) => !x.revoked).toList()
            ..sort((a, b) => (b.deviceId == myId ? 1 : 0) - (a.deviceId == myId ? 1 : 0));
          final signedOut = list.where((x) => x.revoked).toList();
          Widget card(DeviceRecord dev) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
              child: Row(
                children: [
                  IconBadge(
                    dev.platform == 'ios' ? Icons.phone_iphone_rounded : Icons.phone_android_rounded,
                    color: dev.revoked
                        ? context.c.danger
                        : (dev.deviceId == myId ? context.c.secure : context.c.accent),
                    size: 40,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(dev.name, style: context.t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(
                          '${dev.osVersion} · ${DateFormat.MMMd().add_jm().format(dev.lastActiveAt.toLocal())}',
                          style: context.t.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (dev.deviceId == myId || dev.revoked || !identity.verify(user.uid, dev)) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            children: [
                              if (dev.deviceId == myId)
                                StatusPill(
                                  icon: Icons.check_circle_rounded,
                                  label: 'This device',
                                  color: context.c.secure,
                                ),
                              if (dev.revoked)
                                StatusPill(icon: Icons.block_rounded, label: 'Revoked', color: context.c.danger),
                              if (!identity.verify(user.uid, dev))
                                StatusPill(
                                  icon: Icons.warning_amber_rounded,
                                  label: 'Unverified',
                                  color: context.c.warn,
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'rename') {
                        final name = await promptText(context, title: 'Rename device', initial: dev.name);
                        if (name != null && name.trim().isNotEmpty && context.mounted) {
                          try {
                            await runBusy(
                              context,
                              'Renaming…',
                              () =>
                                  ref.read(remoteVaultStoreProvider)!.renameDevice(user.uid, dev.deviceId, name.trim()),
                            );
                            ref.invalidate(_devicesProvider);
                          } catch (e) {
                            if (context.mounted) showError(context, e);
                          }
                        }
                      } else if (v == 'revoke') {
                        await revoke([dev]);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'rename', child: Text('Rename')),
                      if (dev.deviceId != myId && !dev.revoked)
                        const PopupMenuItem(value: 'revoke', child: Text('Revoke access')),
                    ],
                  ),
                ],
              ),
            ),
          );
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(_devicesProvider),
            child: ListView(
              padding: const EdgeInsets.all(AppTheme.space4),
              children: [
                for (final dev in active) card(dev),
                if (others.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => revoke(others),
                    icon: const Icon(Icons.phonelink_erase_rounded),
                    label: const Text('Revoke all other devices'),
                  ),
                if (signedOut.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text('Signed out · ${signedOut.length}', style: context.t.titleSmall),
                      subtitle: Text(
                        'Signed out, revoked, or replaced by a reinstall. These can no longer access your vault.',
                        style: context.t.bodySmall?.copyWith(color: context.c.textMuted),
                      ),
                      children: [for (final dev in signedOut) Opacity(opacity: 0.72, child: card(dev))],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
