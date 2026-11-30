import 'package:material_ui/material_ui.dart';
import '../../../app/ui/backdrops.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/common_widgets.dart';
import '../../../app/providers.dart';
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
    final preset = ref.watch(settingsProvider).kdfPreset;
    final cloudUser = ref.watch(cloudUserProvider).value;
    final c = context.c;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(),
      body: ScreenBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 32),
            physics: const BouncingScrollPhysics(),
            children: [
              Center(child: VaultEmblem(size: 64, busy: _busy)).enter(0),
              Text('Create your master password', textAlign: TextAlign.center, style: context.t.headlineSmall).enter(1),
              const SizedBox(height: 8),
              Text(
                cloudUser == null
                    ? 'The one password you need to remember.'
                    : 'Encrypts your vault for ${cloudUser.email}.',
                textAlign: TextAlign.center,
                style: context.t.bodyMedium?.copyWith(color: c.textMuted),
              ).enter(2),
              const SizedBox(height: Space.xl),
              Panel(
                padding: const EdgeInsets.all(Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _pw,
                      obscureText: _obscure,
                      enableSuggestions: false,
                      autocorrect: false,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Master password',
                        prefixIcon: const Icon(Icons.key_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                    ),
                    StrengthMeter(password: _pw.text),
                    const SizedBox(height: Space.md),
                    TextField(
                      controller: _confirm,
                      obscureText: _obscure,
                      enableSuggestions: false,
                      autocorrect: false,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Confirm',
                        prefixIcon: const Icon(Icons.done_all_rounded),
                        suffixIcon: _confirm.text.isEmpty
                            ? null
                            : Icon(
                                _confirm.text == _pw.text ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                                color: _confirm.text == _pw.text ? c.secure : c.danger,
                              ),
                      ),
                    ),
                  ],
                ),
              ).enter(3),
              const SizedBox(height: Space.md),
              InfoBanner(
                icon: Icons.lightbulb_outline_rounded,
                text: 'Tip: 5-6 random words make a strong passphrase.',
              ).enter(4),
              const SizedBox(height: Space.md),
              Panel(
                color: c.danger.withValues(alpha: 0.08),
                padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.xs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, color: c.danger, size: 20),
                        const SizedBox(width: Space.sm),
                        Expanded(child: Text('No password recovery', style: context.t.titleSmall)),
                      ],
                    ),
                    const SizedBox(height: Space.sm),
                    Text(
                      'Nobody can reset it - not even us. Forget it and your data is lost. Write it down somewhere safe.',
                      style: context.t.bodySmall?.copyWith(color: c.text),
                    ),
                    CheckboxListTile(
                      value: _ack,
                      onChanged: (v) => setState(() => _ack = v ?? false),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('I understand', style: context.t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ).enter(5),
              const SizedBox(height: Space.md),
              Panel(
                padding: EdgeInsets.zero,
                child: SettingsTile(
                  icon: Icons.memory_rounded,
                  title: 'Key strength',
                  subtitle: KdfParams.fromPreset(preset, ref.read(cryptoProvider).randomBytes(16)).describe(),
                  trailing: Text(preset.name, style: context.t.labelLarge?.copyWith(color: c.accent)),
                  onTap: () async {
                    final p = await showChoiceSheet<KdfPreset>(
                      context,
                      title: 'Key strength',
                      message: 'Higher is harder to crack but slower to unlock on this device.',
                      selected: preset,
                      options: [
                        for (final p in KdfPreset.values)
                          ChoiceOption(
                            p,
                            p.name,
                            detail: KdfParams.fromPreset(p, ref.read(cryptoProvider).randomBytes(16)).describe(),
                          ),
                      ],
                    );
                    if (p != null) await ref.read(settingsProvider.notifier).update((s) => s.copyWith(kdfPreset: p));
                  },
                ),
              ),
              const SizedBox(height: Space.xl),
              PrimaryButton(label: 'Create my vault', icon: Icons.lock_rounded, busy: _busy, onPressed: _create),
              if (_busy) ...[
                const SizedBox(height: 10),
                Text(
                  'Securing your vault - this takes a moment…',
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
