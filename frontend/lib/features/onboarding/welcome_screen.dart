import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/common_widgets.dart';
import '../../app/providers.dart';
import '../../app/ui/backdrops.dart';
import '../../app/ui/logo.dart';

class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = ref.watch(cloudConfigProvider).signInReady;
    final c = context.c;
    const points = [
      (Icons.key_outlined, 'Only you hold the key', 'Your master password never leaves this device.'),
      (Icons.cloud_off_outlined, 'Works offline', 'Sync carries ciphertext only, never your data.'),
      (Icons.fingerprint_rounded, 'Hardware-backed unlock', 'Fingerprint releases a key from secure hardware.'),
    ];
    return DoubleBackToExit(
      child: Scaffold(
        body: ScreenBackground(
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: Space.xl),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: IntrinsicHeight(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox(height: Space.md),
                            Row(
                              children: [
                                CitadelMark(size: 30, color: c.accent),
                                const SizedBox(width: Space.sm),
                                Text('Citadel', style: context.t.titleLarge),
                              ],
                            ),
                            const Spacer(),
                            Text('Your secrets,\nsealed on this device.', style: context.t.displaySmall).enter(0),
                            const SizedBox(height: Space.md),
                            Text(
                              'A password manager built so that nobody but you - not even us - can read what you store.',
                              style: context.t.bodyLarge?.copyWith(color: c.textMuted),
                            ).enter(1),
                            const SizedBox(height: Space.xl + 4),
                            for (var i = 0; i < points.length; i++) ...[
                              if (i > 0) Divider(height: Space.xl, color: c.hairline),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(points[i].$1, size: 20, color: c.accent),
                                  const SizedBox(width: Space.md + 2),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(points[i].$2, style: context.t.titleSmall),
                                        const SizedBox(height: 2),
                                        Text(points[i].$3, style: context.t.bodySmall),
                                      ],
                                    ),
                                  ),
                                ],
                              ).enter(2 + i),
                            ],
                            const Spacer(flex: 2),
                            const SizedBox(height: Space.xl),
                            if (cloud) ...[
                              PrimaryButton(label: 'Continue with email', onPressed: () => context.push('/auth/email')),
                              const SizedBox(height: Space.md),
                              OutlinedButton(
                                onPressed: () => context.push('/setup/create'),
                                child: const Text('Use offline on this device'),
                              ),
                            ] else
                              PrimaryButton(label: 'Create your vault', onPressed: () => context.push('/setup/create')),
                            const SizedBox(height: Space.lg),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.lock_outline_rounded, size: 12, color: c.textFaint),
                                const SizedBox(width: Space.xs + 2),
                                Text(
                                  'XChaCha20-Poly1305 · Argon2id · zero knowledge',
                                  style: context.t.labelSmall?.copyWith(color: c.textFaint),
                                ),
                              ],
                            ),
                            const SizedBox(height: Space.md),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
