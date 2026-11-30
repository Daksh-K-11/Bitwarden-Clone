import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/common_widgets.dart';
import '../../../app/ui/backdrops.dart';
import '../../../app/providers.dart';
import '../../../core/crypto/crypto_exceptions.dart';
import '../../../core/crypto/key_hierarchy.dart';
import '../account_service.dart';

/// After cloud sign-in on a device without a local vault: either unlock the
/// account's existing vault (download key material) or create a new one.
class RemoteSetupScreen extends ConsumerStatefulWidget {
  const RemoteSetupScreen({super.key});
  @override
  ConsumerState<RemoteSetupScreen> createState() => _RemoteSetupScreenState();
}

class _RemoteSetupScreenState extends ConsumerState<RemoteSetupScreen> {
  late Future<VaultKeyMaterial?> _material;
  final _pw = TextEditingController();
  bool _busy = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _material = ref.read(accountServiceProvider).fetchRemoteMaterial();
  }

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _unlock(VaultKeyMaterial m) async {
    setState(() => _busy = true);
    try {
      await ref.read(accountServiceProvider).unlockRemoteVault(m, _pw.text);
    } on DecryptionFailedException {
      if (mounted) showError(context, 'Incorrect master password.');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(cloudUserProvider).value;
    final c = context.c;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        actions: [
          TextButton(onPressed: () => ref.read(authRepositoryProvider).signOut(), child: const Text('Sign out')),
        ],
      ),
      body: AuroraBackground(
        intensity: 0.7,
        child: SafeArea(
          child: FutureBuilder<VaultKeyMaterial?>(
            future: _material,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: VaultEmblem(size: 96, busy: true));
              }
              if (snap.hasError) {
                return EmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not reach the server',
                  message: 'Check your connection and try again.',
                  action: FilledButton(
                    onPressed: () => setState(() => _material = ref.read(accountServiceProvider).fetchRemoteMaterial()),
                    child: const Text('Retry'),
                  ),
                );
              }
              final m = snap.data;
              if (m == null) {
                return EmptyState(
                  icon: Icons.add_moderator_rounded,
                  title: 'Set up your vault',
                  message: '${user?.email ?? 'This account'} has no vault yet.',
                  action: SizedBox(
                    width: 260,
                    child: GradientButton(
                      label: 'Create master password',
                      icon: Icons.key_rounded,
                      onPressed: () => context.push('/setup/create'),
                    ),
                  ),
                );
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(22, Space.xl, 22, Space.xxl),
                physics: const BouncingScrollPhysics(),
                children: [
                  Center(child: VaultEmblem(size: 96, busy: _busy)).enter(0),
                  const SizedBox(height: Space.sm),
                  Text('Unlock your vault', textAlign: TextAlign.center, style: context.t.headlineSmall).enter(1),
                  const SizedBox(height: Space.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.cloud_done_rounded, size: 16, color: c.secure),
                      const SizedBox(width: Space.sm),
                      Flexible(
                        child: Text(
                          user?.email ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.t.bodyMedium?.copyWith(color: c.textMuted),
                        ),
                      ),
                    ],
                  ).enter(2),
                  const SizedBox(height: Space.xl),
                  Panel(
                    glass: true,
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _pw,
                          obscureText: _obscure,
                          autofocus: true,
                          enableSuggestions: false,
                          autocorrect: false,
                          textInputAction: TextInputAction.go,
                          onSubmitted: (_) => _unlock(m),
                          decoration: InputDecoration(
                            hintText: 'Master password',
                            prefixIcon: const Icon(Icons.key_rounded),
                            suffixIcon: IconButton(
                              icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                              onPressed: () => setState(() => _obscure = !_obscure),
                            ),
                          ),
                        ),
                        const SizedBox(height: Space.md),
                        GradientButton(
                          label: 'Unlock',
                          icon: Icons.lock_open_rounded,
                          busy: _busy,
                          onPressed: () => _unlock(m),
                        ),
                      ],
                    ),
                  ).enter(3),
                  const SizedBox(height: Space.lg),
                  Text(
                    'Decrypted on this device only.',
                    textAlign: TextAlign.center,
                    style: context.t.bodySmall?.copyWith(color: c.textFaint),
                  ).enter(4),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
