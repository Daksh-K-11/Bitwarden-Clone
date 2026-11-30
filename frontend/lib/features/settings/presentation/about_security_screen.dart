import 'package:material_ui/material_ui.dart';

import '../../../app/common_widgets.dart';

/// Plain-language summary of the security model (full detail: docs/SECURITY.md).
class AboutSecurityScreen extends StatelessWidget {
  const AboutSecurityScreen({super.key});

  static const _sections = [
    (
      Icons.key_rounded,
      'Your master password never leaves this device',
      'It is stretched with a slow, memory-hard function into a key that unwraps a random 256-bit vault key, '
          'which encrypts everything. Neither the password nor any key is ever stored in plain form, logged, or '
          'sent anywhere.',
    ),
    (
      Icons.lock_rounded,
      'Every item is sealed individually',
      'Each item is encrypted with modern authenticated encryption and a fresh random value, and bound to its '
          'own identity - so encrypted data cannot be swapped between items or accounts without detection. The '
          'data stored on this phone is encrypted as a whole as well.',
    ),
    (
      Icons.cloud_rounded,
      'The cloud only ever sees encrypted data',
      'Our servers store encrypted items and the minimum needed to sync (ids, version numbers, times). Files '
          'and backups are encrypted on this device before upload. Sign-in uses a one-time email code; it proves '
          'who you are but cannot decrypt anything.',
    ),
    (
      Icons.fingerprint_rounded,
      'Fingerprint releases a key - it does not replace it',
      'With fingerprint unlock on, your vault key is protected by a key held in this phone\'s secure hardware, '
          'which is only used after a successful fingerprint check. Adding a new fingerprint invalidates it. App '
          'PINs are stretched the same slow way as your password and turn off after 5 wrong attempts.',
    ),
    (
      Icons.content_paste_off_rounded,
      'Clipboard and screen protection',
      'Copied secrets are marked sensitive and cleared after a timeout. Screenshots and the app switcher '
          'preview are blocked by default, and the vault locks when you leave the app.',
    ),
    (
      Icons.report_problem_rounded,
      'If you forget your master password',
      'Nobody can recover your vault - not us, not anyone else. An unlocked device can still export your data '
          'or change the password. Otherwise the data is permanently inaccessible. Keep a written copy of your '
          'master password somewhere safe, and keep encrypted backups.',
    ),
    (
      Icons.devices_other_rounded,
      'Limits of revocation and deletion',
      'Revoking a device stops it syncing and makes it wipe its vault when it next connects, but a device that '
          'never reconnects keeps whatever it already decrypted. Revoking needs your master password. Deleted '
          'accounts are locked, restorable for 30 days, then erased; exports you saved elsewhere are not reachable.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Security model')),
    body: ListView.builder(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, Space.xxl),
      itemCount: _sections.length,
      itemBuilder: (context, i) {
        final (icon, title, body) = _sections[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: Panel(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(icon, color: i == 5 ? context.c.danger : context.c.accent),
                const SizedBox(width: Space.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.t.titleSmall),
                      const SizedBox(height: Space.xs + 2),
                      Text(body, style: context.t.bodySmall?.copyWith(color: context.c.textMuted, height: 1.5)),
                    ],
                  ),
                ),
              ],
            ),
          ).enter(i),
        );
      },
    ),
  );
}
