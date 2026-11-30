import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/common_widgets.dart';
import '../../app/providers.dart';
import '../../app/ui/backdrops.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = ref.watch(cloudConfigProvider).signInReady;
    final c = context.c;
    const features = [
      (Icons.key_rounded, 'Zero-knowledge', 'Only your master password can open your vault.'),
      (Icons.cloud_off_rounded, 'Offline first', 'Works without internet. Syncs ciphertext only.'),
      (Icons.fingerprint_rounded, 'Hardware unlock', 'Your fingerprint releases a key from secure hardware.'),
    ];
    return Scaffold(
      body: AuroraBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                const Center(
                  child: VaultEmblem(size: 116),
                ).animate().fadeIn(duration: 700.ms).scaleXY(begin: 0.6, curve: Curves.easeOutBack, duration: 900.ms),
                const SizedBox(height: 14),
                Text('Citadel', textAlign: TextAlign.center, style: context.t.displaySmall).enter(3),
                const SizedBox(height: 10),
                Text(
                  'Everything sensitive, sealed on this device\nbefore it goes anywhere.',
                  textAlign: TextAlign.center,
                  style: context.t.bodyLarge?.copyWith(color: c.textMuted, height: 1.5),
                ).enter(4),
                const SizedBox(height: 28),
                for (var i = 0; i < features.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Panel(
                      glass: true,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          IconBadge(features[i].$1, color: [c.accent, c.accent2, c.secure][i], size: 40),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(features[i].$2, style: context.t.titleSmall),
                                const SizedBox(height: 2),
                                Text(features[i].$3, style: context.t.bodySmall),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ).enter(6 + i, rise: 0.25),
                const Spacer(flex: 2),
                if (cloud) ...[
                  GradientButton(
                    label: 'Continue with email',
                    icon: Icons.mail_rounded,
                    onPressed: () => context.push('/auth/email'),
                  ).enter(10),
                  const SizedBox(height: 8),
                  Text(
                    'New or returning, same button.',
                    textAlign: TextAlign.center,
                    style: context.t.bodySmall?.copyWith(color: c.textFaint),
                  ).enter(11),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => context.push('/setup/create'),
                    child: const Text('Use offline on this device only'),
                  ).enter(12),
                ] else ...[
                  GradientButton(
                    label: 'Create your vault',
                    icon: Icons.arrow_forward_rounded,
                    onPressed: () => context.push('/setup/create'),
                  ).enter(10),
                  const SizedBox(height: 14),
                  Text(
                    'Offline build. Keep encrypted backups.',
                    textAlign: TextAlign.center,
                    style: context.t.bodySmall?.copyWith(color: c.textFaint),
                  ).enter(11),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
