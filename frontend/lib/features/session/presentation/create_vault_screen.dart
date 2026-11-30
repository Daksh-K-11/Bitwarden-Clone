import 'package:material_ui/material_ui.dart';
import '../../../app/ui/backdrops.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/common_widgets.dart';
import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/crypto/kdf_params.dart';
import '../../account/account_service.dart';
import '../../security_health/domain/password_strength.dart';
import '../../settings/settings_controller.dart';

class CreateVaultScreen extends ConsumerStatefulWidget {
  const CreateVaultScreen({super.key});
  @override
  ConsumerState<CreateVaultScreen> createState() => _CreateVaultScreenState();
}

class _CreateVaultScreenState extends ConsumerState<CreateVaultScreen> {
  final _pw = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  bool _ack = false;
  bool _busy = false;

  @override
  void dispose() {
    _pw.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? get _problem {
    final pw = _pw.text;
    if (pw.length < 12) return 'Use at least 12 characters.';
    if (PasswordStrength.evaluate(pw).isWeak) return 'This master password is too easy to guess.';
    if (pw != _confirm.text) return 'Passwords do not match.';
    if (!_ack) return 'Please confirm you understand there is no recovery.';
    return null;
  }

  Future<void> _create() async {
    final problem = _problem;
    if (problem != null) {
      showError(context, problem);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(accountServiceProvider).createVault(_pw.text);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final preset = ref.watch(settingsProvider).kdfPreset;
    final cloudUser = ref.watch(cloudUserProvider).value;
    final c = context.c;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(),
      body: AuroraBackground(
        intensity: 0.7,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 32),
            physics: const BouncingScrollPhysics(),
            children: [
              Center(
                child: VaultEmblem(size: 84, busy: _busy, icon: Icons.key_rounded),
              ).enter(0),
              Text('Create your master password', textAlign: TextAlign.center, style: context.t.headlineSmall).enter(1),
              const SizedBox(height: 8),
              Text(
                cloudUser == null
                    ? 'The one password you need to remember.'
                    : 'Encrypts your vault for ${cloudUser.email}.',
                textAlign: TextAlign.center,
                style: context.t.bodyMedium?.copyWith(color: c.textMuted),
              ).enter(2),
              const SizedBox(height: 22),
              const SizedBox(height: AppTheme.space4),
              TextField(
                controller: _pw,
                obscureText: _obscure,
                enableSuggestions: false,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Master password',
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
              StrengthMeter(password: _pw.text),
              const SizedBox(height: AppTheme.space3),
              TextField(
                controller: _confirm,
                obscureText: _obscure,
                enableSuggestions: false,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Confirm master password'),
              ),
              const SizedBox(height: AppTheme.space4),
              Text('Tip: 5-6 random words make a strong passphrase.', style: TextStyle(color: s.onSurfaceVariant)),
              const SizedBox(height: AppTheme.space4),
              Panel(
                color: c.danger.withValues(alpha: 0.10),
                padding: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(AppTheme.space4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.warning_amber_rounded, color: s.error),
                          const SizedBox(width: AppTheme.space2),
                          Text('There is no password recovery', style: Theme.of(context).textTheme.titleSmall),
                        ],
                      ),
                      const SizedBox(height: AppTheme.space2),
                      const Text(
                        'Nobody can reset it - not even us. Forget it and your data is lost. Write it down somewhere safe.',
                      ),
                      CheckboxListTile(
                        value: _ack,
                        onChanged: (v) => setState(() => _ack = v ?? false),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('I understand my master password cannot be recovered'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppTheme.space3),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.memory_rounded),
                title: const Text('Key derivation strength'),
                subtitle: Text(KdfParams.fromPreset(preset, ref.read(cryptoProvider).randomBytes(16)).describe()),
                trailing: DropdownButton<KdfPreset>(
                  value: preset,
                  underline: const SizedBox.shrink(),
                  items: [for (final p in KdfPreset.values) DropdownMenuItem(value: p, child: Text(p.name))],
                  onChanged: (p) => ref.read(settingsProvider.notifier).update((s) => s.copyWith(kdfPreset: p)),
                ),
              ),
              const SizedBox(height: AppTheme.space4),
              GradientButton(label: 'Create my vault', icon: Icons.lock_rounded, busy: _busy, onPressed: _create),
              if (_busy) ...[
                const SizedBox(height: 10),
                Text(
                  'Deriving your keys with Argon2id…',
                  textAlign: TextAlign.center,
                  style: context.t.bodySmall,
                ).animate().fadeIn(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
