import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/common_widgets.dart';
import '../../../app/lock_guard.dart';
import '../../../app/providers.dart';
import '../../../core/config/app_settings.dart';
import '../../../core/crypto/crypto_exceptions.dart';
import '../../../core/storage/secure_store.dart';
import '../../../core/platform/platform_security.dart';
import '../../account/account_service.dart';
import '../../account/presentation/auth_screens.dart' show AuthPurpose;
import '../../security_health/domain/password_strength.dart';
import '../../session/session_controller.dart';
import '../../sync/sync_controller.dart';
import '../settings_controller.dart';

/// Firebase uid this local vault is connected to (null = not connected).
final boundUidProvider = FutureProvider.autoDispose((ref) {
  ref.watch(cloudUserProvider);
  return ref.read(secureStoreProvider).read(SecureKeys.boundUid);
});

final unlockOptionsProvider = FutureProvider.autoDispose((ref) async {
  ref.watch(sessionProvider);
  final unlock = ref.read(unlockServiceProvider);
  final platform = ref.read(platformSecurityProvider);
  return (await unlock.options(), await platform.biometricStatus());
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(settingsProvider);
    final ctrl = ref.read(settingsProvider.notifier);
    final session = ref.watch(sessionProvider);
    final user = ref.watch(cloudUserProvider).value;
    final cloud = ref.watch(cloudConfigProvider);
    final sync = ref.watch(syncProvider);
    final unlock = ref.watch(unlockOptionsProvider);
    final bound = ref.watch(boundUidProvider).value;

    Future<void> set(AppSettings Function(AppSettings) f) => ctrl.update(f);

    final c = context.c;
    String choice(Map<int, String> m, int v, String unit) => m[v] ?? '$v$unit';

    final groups = <Widget>[
      // ------------------------------------------------------------ account card
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Panel(
          padding: const EdgeInsets.all(18),
          gradient: LinearGradient(
            colors: [
              c.accent.withValues(alpha: context.isDark ? 0.26 : 0.14),
              c.surface1,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(gradient: c.accentGradient, borderRadius: BorderRadius.circular(18)),
                child: const Icon(Icons.shield_rounded, color: Colors.white, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.email ?? 'Vault on this device',
                      style: context.t.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      session is SessionUnlocked ? session.material.kdf.describe() : 'Locked',
                      style: context.t.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    StatusPill(
                      icon: user == null ? Icons.phone_android_rounded : Icons.cloud_done_rounded,
                      label: user == null ? 'Offline vault' : 'Encrypted sync',
                      color: user == null ? c.accent2 : c.secure,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      SettingsGroup(
        title: 'Unlock',
        children: [
          unlock.when(
            loading: () => const SettingsTile(icon: Icons.hourglass_empty_rounded, title: 'Checking this device…'),
            error: (e, _) => SettingsTile(icon: Icons.error_outline_rounded, title: '$e'),
            data: (d) {
              final (opts, bio) = d;
              return Column(
                children: [
                  SettingsSwitch(
                    icon: Icons.fingerprint_rounded,
                    color: c.accent,
                    title: 'Fingerprint unlock',
                    subtitle: bio.strongBiometric
                        ? 'Releases a key held in secure hardware'
                        : bio.noneEnrolled
                        ? 'Add a fingerprint in system settings first'
                        : bio.deviceCredential
                        ? 'Device PIN / pattern can be used'
                        : 'Not available on this device',
                    value: opts.biometric,
                    onChanged: !bio.canUseBiometricUnlock && !opts.biometric
                        ? null
                        : (v) => _toggleBiometric(context, ref, v, allowCredential: !bio.strongBiometric),
                  ),
                  if (bio.deviceCredential && opts.biometric) ...[
                    Divider(height: 1, indent: 66, color: c.hairline),
                    SettingsSwitch(
                      icon: Icons.pin_outlined,
                      color: c.accent2,
                      title: 'Allow device PIN as fallback',
                      value: opts.biometricWithDeviceCredential,
                      onChanged: (v) => _toggleBiometric(context, ref, true, allowCredential: v),
                    ),
                  ],
                  Divider(height: 1, indent: 66, color: c.hairline),
                  SettingsSwitch(
                    icon: Icons.dialpad_rounded,
                    color: const Color(0xFF00C6A7),
                    title: 'App PIN',
                    subtitle: 'Turns itself off after 5 wrong PINs',
                    value: opts.pin,
                    onChanged: (v) => _togglePin(context, ref, v),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      SettingsGroup(
        title: 'Auto-lock',
        children: [
          SettingsTile(
            icon: Icons.timer_outlined,
            color: c.warn,
            title: 'Lock after inactivity',
            subtitle: choice(AppSettings.timeoutChoices, st.vaultTimeoutSeconds, 's'),
            onTap: () async {
              final v = await _choose(context, 'Lock after', AppSettings.timeoutChoices, st.vaultTimeoutSeconds);
              if (v != null) await set((s) => s.copyWith(vaultTimeoutSeconds: v));
            },
          ),
          SettingsSwitch(
            icon: Icons.phonelink_lock_rounded,
            color: c.warn,
            title: 'Lock when leaving the app',
            value: st.lockOnBackground,
            onChanged: (v) => set((s) => s.copyWith(lockOnBackground: v)),
          ),
          SettingsTile(
            icon: Icons.lock_rounded,
            color: c.accent,
            title: 'Lock now',
            onTap: () => ref.read(sessionProvider.notifier).lock(),
          ),
        ],
      ),
      SettingsGroup(
        title: 'Privacy',
        children: [
          SettingsTile(
            icon: Icons.content_paste_off_rounded,
            color: const Color(0xFFFF6CAB),
            title: 'Clear clipboard',
            subtitle: choice(AppSettings.clipboardChoices, st.clipboardClearSeconds, 's'),
            onTap: () async {
              final v = await _choose(
                context,
                'Clear copied values after',
                AppSettings.clipboardChoices,
                st.clipboardClearSeconds,
              );
              if (v != null) await set((s) => s.copyWith(clipboardClearSeconds: v));
            },
          ),
          SettingsSwitch(
            icon: Icons.screenshot_monitor_rounded,
            color: const Color(0xFFFF6CAB),
            title: 'Block screenshots',
            subtitle: 'Also hides the app in recent apps',
            value: st.blockScreenshots,
            onChanged: (v) => set((s) => s.copyWith(blockScreenshots: v)),
          ),
          SettingsSwitch(
            icon: Icons.manage_search_rounded,
            color: c.accent2,
            title: 'Search inside notes',
            subtitle: 'Indexed in memory only while unlocked',
            value: st.searchNotes,
            onChanged: (v) => set((s) => s.copyWith(searchNotes: v)),
          ),
          SettingsSwitch(
            icon: Icons.travel_explore_rounded,
            color: c.danger,
            title: 'Breach checks',
            subtitle: 'Have I Been Pwned · only a 5-character hash prefix is sent',
            value: st.breachCheckEnabled,
            onChanged: (v) => set((s) => s.copyWith(breachCheckEnabled: v)),
          ),
        ],
      ),
      SettingsGroup(
        title: 'Cards',
        children: [
          SettingsSwitch(
            icon: Icons.verified_user_outlined,
            color: c.secure,
            title: 'Authenticate to reveal cards',
            value: st.requireAuthForCards,
            onChanged: (v) => set((s) => s.copyWith(requireAuthForCards: v)),
          ),
          SettingsSwitch(
            icon: Icons.credit_score_outlined,
            color: c.warn,
            title: 'Allow storing CVV',
            subtitle: 'Off by default - read the warning first',
            value: st.allowCvvStorage,
            onChanged: (v) async {
              if (v) {
                final ok = await confirmDialog(
                  context,
                  title: 'Store card security codes?',
                  message: 'Anyone with your unlocked vault could make purchases with your cards.',
                  confirm: 'Allow',
                );
                if (!ok) return;
              }
              await set((s) => s.copyWith(allowCvvStorage: v));
            },
          ),
        ],
      ),
      SettingsGroup(
        title: 'Vault',
        children: [
          SettingsSwitch(
            icon: Icons.history_rounded,
            color: c.accent,
            title: 'Password history',
            subtitle: 'Keeps the last ${st.passwordHistoryMax} passwords per item, encrypted',
            value: st.passwordHistoryEnabled,
            onChanged: (v) => set((s) => s.copyWith(passwordHistoryEnabled: v)),
          ),
          SettingsTile(
            icon: Icons.attach_file_rounded,
            color: c.accent2,
            title: 'Attachment size limit',
            subtitle: '${st.attachmentMaxMb} MB',
            onTap: () async {
              final v = await _choose(context, 'Maximum attachment size', {
                5: '5 MB',
                10: '10 MB',
                25: '25 MB',
                50: '50 MB',
                100: '100 MB',
              }, st.attachmentMaxMb);
              if (v != null) await set((s) => s.copyWith(attachmentMaxMb: v));
            },
          ),
          SettingsTile(
            icon: Icons.folder_rounded,
            color: c.warn,
            title: 'Folders',
            onTap: () => context.push('/folders'),
          ),
          SettingsTile(
            icon: Icons.sell_rounded,
            color: const Color(0xFF00C6A7),
            title: 'Tags',
            onTap: () => context.push('/tags'),
          ),
          SettingsTile(
            icon: Icons.backup_rounded,
            color: c.secure,
            title: 'Backup, export & import',
            subtitle: st.autoBackupEnabled ? 'Daily encrypted backup is on' : 'Automatic backup is off',
            onTap: () => context.push('/settings/backups'),
          ),
        ],
      ),
      SettingsGroup(
        title: 'Sync',
        children: [
          if (!cloud.signInReady)
            const SettingsTile(
              icon: Icons.cloud_off_rounded,
              title: 'Offline mode',
              subtitle: 'Not configured in this build',
            )
          else if (user == null)
            SettingsTile(
              icon: Icons.cloud_upload_rounded,
              title: 'Sync this vault to the cloud',
              subtitle: 'Continue with your email - no extra password',
              onTap: () => _connectCloud(context, ref),
            )
          else if (bound != user.uid)
            SettingsTile(
              icon: Icons.cloud_sync_rounded,
              title: 'Connect this vault',
              subtitle: 'Upload your encrypted vault to ${user.email}',
              onTap: () async {
                try {
                  await ref.read(accountServiceProvider).connectLocalVaultToCloud();
                  ref.invalidate(boundUidProvider);
                  if (context.mounted) showInfo(context, 'Vault connected. Encrypted sync started.');
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
            )
          else ...[
            SettingsTile(
              icon: Icons.sync_rounded,
              color: c.secure,
              title: 'Sync now',
              subtitle: sync.lastSyncAt == null
                  ? 'Not synced yet'
                  : 'Last synced ${DateFormat.MMMd().add_jm().format(sync.lastSyncAt!)}${sync.pending > 0 ? ' · ${sync.pending} pending' : ''}',
              onTap: () => ref.read(syncProvider.notifier).syncNow(),
            ),
            SettingsTile(icon: Icons.devices_rounded, title: 'Devices', onTap: () => context.push('/settings/devices')),
            SettingsTile(
              icon: Icons.call_split_rounded,
              color: c.warn,
              title: 'Sync conflicts',
              onTap: () => context.push('/settings/conflicts'),
            ),
          ],
        ],
      ),
      SettingsGroup(
        title: 'Security',
        children: [
          SettingsTile(
            icon: Icons.password_rounded,
            title: 'Change master password',
            onTap: () => _changeMaster(context, ref),
          ),
          SettingsTile(
            icon: Icons.autorenew_rounded,
            color: c.accent2,
            title: 'Rotate vault key',
            subtitle: 'Re-encrypts every item with a new key',
            onTap: () => _rotate(context, ref),
          ),
          SettingsTile(
            icon: Icons.shield_outlined,
            color: c.secure,
            title: 'How Citadel protects you',
            onTap: () => context.push('/settings/about-security'),
          ),
        ],
      ),
      SettingsGroup(
        title: 'Appearance',
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_rounded)),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_rounded)),
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('Auto'),
                    icon: Icon(Icons.brightness_auto_rounded),
                  ),
                ],
                selected: {st.themeMode},
                showSelectedIcon: false,
                onSelectionChanged: (v) => set((s) => s.copyWith(themeMode: v.first)),
              ),
            ),
          ),
        ],
      ),
      SettingsGroup(
        children: [
          SettingsTile(
            icon: Icons.logout_rounded,
            destructive: true,
            title: user == null ? 'Remove vault from this device' : 'Log out',
            onTap: () => _logout(context, ref, user != null),
          ),
          if (user != null)
            SettingsTile(
              icon: Icons.delete_forever_rounded,
              destructive: true,
              title: 'Delete account',
              onTap: () => _deleteAccount(context, ref),
            ),
        ],
      ),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 150),
        physics: const BouncingScrollPhysics(),
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
              child: Text('Settings', style: context.t.headlineLarge).enter(0),
            ),
          ),
          for (var i = 0; i < groups.length; i++) groups[i].enter(i + 1),
        ],
      ),
    );
  }

  Future<int?> _choose(BuildContext context, String title, Map<int, String> choices, int current) => showDialog<int>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        RadioGroup<int>(
          groupValue: current,
          onChanged: (v) => Navigator.pop(c, v),
          child: Column(
            children: [for (final e in choices.entries) RadioListTile<int>(value: e.key, title: Text(e.value))],
          ),
        ),
      ],
    ),
  );

  Future<void> _toggleBiometric(BuildContext context, WidgetRef ref, bool on, {required bool allowCredential}) async {
    final unlock = ref.read(unlockServiceProvider);
    try {
      if (on) {
        final s = ref.read(sessionProvider);
        if (s is! SessionUnlocked) return;
        await LockGuard.run(ref, () => unlock.enableBiometric(s.keys, allowDeviceCredential: allowCredential));
      } else {
        await unlock.disableBiometric();
      }
    } on BiometricException catch (e) {
      if (e.code != BiometricErrorCode.cancelled && context.mounted) {
        showError(context, 'Could not enable biometric unlock.');
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
    ref.invalidate(unlockOptionsProvider);
  }

  Future<void> _togglePin(BuildContext context, WidgetRef ref, bool on) async {
    final unlock = ref.read(unlockServiceProvider);
    if (!on) {
      await unlock.disablePin();
      ref.invalidate(unlockOptionsProvider);
      return;
    }
    final pin = await promptText(
      context,
      title: 'Choose a PIN (4-12 digits)',
      label: 'PIN',
      obscure: true,
      keyboard: TextInputType.number,
    );
    if (pin == null || !context.mounted) return;
    final again = await promptText(
      context,
      title: 'Confirm PIN',
      label: 'PIN',
      obscure: true,
      keyboard: TextInputType.number,
    );
    if (again != pin) {
      if (context.mounted) showError(context, 'PINs do not match.');
      return;
    }
    try {
      final s = ref.read(sessionProvider);
      if (s is SessionUnlocked) await runBusy(context, 'Setting PIN…', () => unlock.enablePin(s.keys, pin));
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
    ref.invalidate(unlockOptionsProvider);
  }

  Future<void> _changeMaster(BuildContext context, WidgetRef ref) async {
    final current = await promptText(
      context,
      title: 'Current master password',
      label: 'Current master password',
      obscure: true,
      confirm: 'Next',
    );
    if (current == null || !context.mounted) return;
    final next = await promptText(
      context,
      title: 'New master password',
      label: 'New master password (12+ characters)',
      obscure: true,
      confirm: 'Next',
    );
    if (next == null || !context.mounted) return;
    if (next.length < 12 || PasswordStrength.evaluate(next).isWeak) {
      showError(context, 'Choose a stronger master password (12+ characters, not easily guessed).');
      return;
    }
    final confirm = await promptText(
      context,
      title: 'Confirm new master password',
      label: 'New master password',
      obscure: true,
      confirm: 'Change',
    );
    if (confirm != next) {
      if (context.mounted) showError(context, 'Passwords do not match.');
      return;
    }
    try {
      await runBusy(
        context,
        'Updating master password…',
        () => ref.read(accountServiceProvider).changeMasterPassword(current, next),
      );
      if (context.mounted) {
        showInfo(context, 'Master password changed.');
      }
    } on DecryptionFailedException {
      if (context.mounted) showError(context, 'Current master password is incorrect.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _rotate(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: 'Rotate vault key?',
      message: 'Re-encrypts every item with a new key. Biometric and PIN unlock will be turned off.',
      confirm: 'Continue',
    );
    if (!ok || !context.mounted) return;
    final pw = await promptText(
      context,
      title: 'Master password',
      label: 'Master password',
      obscure: true,
      confirm: 'Rotate',
    );
    if (pw == null) return;
    try {
      await runBusy(context, 'Re-encrypting vault…', () => ref.read(accountServiceProvider).rotateVaultKey(pw));
      if (context.mounted) showInfo(context, 'Vault key rotated.');
    } on DecryptionFailedException {
      if (context.mounted) showError(context, 'Incorrect master password.');
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _logout(BuildContext context, WidgetRef ref, bool cloud) async {
    final pending = await runBusy(context, 'Checking sync…', () => ref.read(accountServiceProvider).unsyncedChanges());
    if (!context.mounted) return;
    final ok = await confirmDialog(
      context,
      title: cloud ? 'Log out?' : 'Remove vault from this device?',
      message: cloud
          ? 'Vault data is removed from this device.${pending > 0 ? ' $pending unsynced change(s) will be lost.' : ''}'
          : 'This vault exists only here. It will be deleted unless you have a backup.',
      confirm: cloud ? 'Log out' : 'Delete vault',
      destructive: true,
    );
    if (ok && context.mounted) {
      try {
        await runBusy(
          context,
          cloud ? 'Signing out…' : 'Removing vault…',
          () => ref.read(accountServiceProvider).logout(),
        );
      } catch (e) {
        if (context.mounted) showError(context, e);
      }
    }
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final ok = await typedConfirmDialog(
      context,
      title: 'Delete account?',
      message: 'Your vault is locked and erased after 30 days. Sign in again before then to restore it.',
      word: 'DELETE',
    );
    if (!ok || !context.mounted) return;
    final account = ref.read(accountServiceProvider);
    try {
      await runBusy(context, 'Sending code…', account.requestDeletionCode);
    } catch (e) {
      if (context.mounted) showError(context, e);
      return;
    }
    if (!context.mounted) return;
    final code = await promptText(
      context,
      title: 'Enter emailed code',
      label: '6-digit code',
      keyboard: TextInputType.number,
      confirm: 'Delete account',
    );
    if (code == null || code.trim().isEmpty) return;
    try {
      if (!context.mounted) return;
      final purgeAt = await runBusy(context, 'Deleting account…', () => account.deleteAccount(code: code.trim()));
      if (purgeAt != null && context.mounted) {
        showInfo(context, 'Deleted. Restorable until ${DateFormat.yMMMd().format(purgeAt)}.');
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  /// Signs in with an email code, then uploads this (offline) vault.
  Future<void> _connectCloud(BuildContext context, WidgetRef ref) async {
    await context.push('/auth/email', extra: AuthPurpose.connect);
    ref.invalidate(boundUidProvider);
  }
}
