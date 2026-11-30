import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/common_widgets.dart';
import '../../../app/lock_guard.dart';
import '../../../app/providers.dart';
import '../../../app/ui/backdrops.dart';
import '../../../core/crypto/crypto_exceptions.dart';
import '../../../core/platform/platform_security.dart';
import '../../account/account_service.dart';
import '../session_controller.dart';
import '../unlock_service.dart';

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});
  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  bool _obscure = true;
  bool _busy = false;
  bool _opening = false;
  bool _pinMode = false;
  String? _error;
  int _errorTick = 0;
  bool _autoBioTried = false;

  @override
  void initState() {
    super.initState();
    final s = ref.read(sessionProvider);
    if (s is SessionLocked) _pinMode = s.options.pin;
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAutoBiometric());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _maybeAutoBiometric() {
    final s = ref.read(sessionProvider);
    if (!_autoBioTried && s is SessionLocked && s.options.biometric && s.reason == null) {
      _autoBioTried = true;
      _biometric();
    }
  }

  /// Plays the "vault opening" moment before the router swaps screens.
  Future<void> _celebrate() async {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _opening = true);
    await Future<void>.delayed(const Duration(milliseconds: 620));
  }

  Future<void> _run(Future<void> Function() fn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await fn();
    } on DecryptionFailedException {
      final fails = await ref.read(unlockServiceProvider).failureCount();
      _error = _pinMode ? 'Incorrect PIN' : 'Incorrect master password${fails >= 3 ? ' · $fails failed attempts' : ''}';
    } on UnlockThrottledException catch (e) {
      _error = e.toString();
    } on PinDisabledException catch (e) {
      _error = e.toString();
      _pinMode = false;
    } on BiometricException catch (e) {
      _error = switch (e.code) {
        BiometricErrorCode.cancelled => null,
        BiometricErrorCode.lockout => 'Too many biometric attempts. Use your master password.',
        BiometricErrorCode.invalidated ||
        BiometricErrorCode.noKey => 'Fingerprint changed. Use your master password, then re-enable it.',
        _ => 'Biometric unlock failed (${e.message ?? e.code.name}).',
      };
    } catch (e) {
      _error = '$e';
    } finally {
      _ctrl.clear();
      if (mounted) {
        setState(() {
          _busy = false;
          if (_error != null) {
            _errorTick++;
            _opening = false;
            HapticFeedback.heavyImpact();
          }
        });
        if (_error != null) _focus.requestFocus();
      }
    }
  }

  Future<void> _submit() {
    if (_ctrl.text.isEmpty) return Future.value();
    final text = _ctrl.text;
    return _run(() async {
      final c = ref.read(sessionProvider.notifier);
      if (_pinMode) {
        await c.unlockWithPin(text, beforeCommit: _celebrate);
      } else {
        await c.unlockWithPassword(text, beforeCommit: _celebrate);
      }
    });
  }

  Future<void> _biometric() => _run(
    () => LockGuard.run(ref, () => ref.read(sessionProvider.notifier).unlockWithBiometric(beforeCommit: _celebrate)),
  );

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (session is! SessionLocked) return const Scaffold();
    final c = context.c;
    final user = ref.watch(cloudUserProvider).value;
    final bio = session.options.biometric;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: AuroraBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 420),
                opacity: _opening ? 0.0 : 1.0,
                curve: Curves.easeIn,
                child: AnimatedScale(
                  duration: const Duration(milliseconds: 600),
                  scale: _opening ? 1.08 : 1.0,
                  curve: Motion.emphasized,
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    children: [
                      Center(
                            child: VaultEmblem(size: 116, busy: _busy, open: _opening, icon: Icons.lock_rounded),
                          )
                          .animate()
                          .fadeIn(duration: 500.ms)
                          .scaleXY(begin: 0.85, curve: Curves.easeOutBack, duration: 700.ms),
                      const SizedBox(height: 8),
                      Text('Welcome back', textAlign: TextAlign.center, style: context.t.headlineMedium).enter(2),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.lock_outline_rounded, size: 14, color: c.textFaint),
                          const SizedBox(width: 6),
                          Text(
                            user?.email ?? 'Vault on this device',
                            style: context.t.bodySmall?.copyWith(color: c.textMuted),
                          ),
                        ],
                      ).enter(3),
                      if (session.reason != null) ...[
                        const SizedBox(height: 14),
                        Panel(
                          padding: const EdgeInsets.all(12),
                          color: c.warn.withValues(alpha: 0.12),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline_rounded, color: c.warn, size: 18),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(session.reason!, style: context.t.bodySmall?.copyWith(color: c.text)),
                              ),
                            ],
                          ),
                        ).enter(4),
                      ],
                      const SizedBox(height: 28),
                      Panel(
                            glass: true,
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextField(
                                  controller: _ctrl,
                                  focusNode: _focus,
                                  autofocus: !bio,
                                  obscureText: _obscure,
                                  enableSuggestions: false,
                                  autocorrect: false,
                                  textInputAction: TextInputAction.go,
                                  keyboardType: _pinMode ? TextInputType.number : TextInputType.visiblePassword,
                                  style: context.t.bodyLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.4),
                                  onSubmitted: (_) => _submit(),
                                  decoration: InputDecoration(
                                    hintText: _pinMode ? 'Enter your PIN' : 'Master password',
                                    prefixIcon: Icon(
                                      _pinMode ? Icons.dialpad_rounded : Icons.key_rounded,
                                      color: c.textMuted,
                                    ),
                                    suffixIcon: IconButton(
                                      icon: AnimatedSwitcher(
                                        duration: Motion.fast,
                                        child: Icon(
                                          _obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                                          key: ValueKey(_obscure),
                                          color: c.textMuted,
                                        ),
                                      ),
                                      onPressed: () => setState(() => _obscure = !_obscure),
                                    ),
                                  ),
                                ),
                                AnimatedSize(
                                  duration: Motion.medium,
                                  curve: Motion.emphasized,
                                  child: _error == null
                                      ? const SizedBox(width: double.infinity)
                                      : Padding(
                                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Icon(Icons.error_outline_rounded, size: 16, color: c.danger),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  _error!,
                                                  style: context.t.bodySmall?.copyWith(color: c.danger),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                ),
                                const SizedBox(height: 14),
                                GradientButton(
                                  label: _pinMode ? 'Unlock with PIN' : 'Unlock',
                                  icon: Icons.lock_open_rounded,
                                  busy: _busy,
                                  onPressed: _submit,
                                ),
                              ],
                            ),
                          )
                          .animate(key: ValueKey(_errorTick), autoPlay: _errorTick > 0)
                          .shake(hz: 5, offset: const Offset(10, 0), duration: 420.ms),
                      if (bio) ...[
                        const SizedBox(height: 26),
                        Center(
                          child: _BiometricButton(
                            onTap: _busy ? null : _biometric,
                            label: session.options.biometricWithDeviceCredential
                                ? 'Fingerprint or device PIN'
                                : 'Use fingerprint',
                          ),
                        ).enter(6),
                      ],
                      const SizedBox(height: 18),
                      Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          if (session.options.pin)
                            TextButton(
                              onPressed: () => setState(() {
                                _pinMode = !_pinMode;
                                _error = null;
                                _ctrl.clear();
                              }),
                              child: Text(_pinMode ? 'Use master password' : 'Use PIN'),
                            ),
                          TextButton(
                            style: TextButton.styleFrom(foregroundColor: c.textFaint),
                            onPressed: () async {
                              final ok = await confirmDialog(
                                context,
                                title: user == null ? 'Remove vault from this device?' : 'Log out?',
                                message: user == null
                                    ? 'Deletes this vault. Without a backup it is gone.'
                                    : 'Removes vault data from this device. Unsynced changes are lost.',
                                confirm: user == null ? 'Delete vault' : 'Log out',
                                destructive: true,
                              );
                              if (ok) await ref.read(accountServiceProvider).logout();
                            },
                            child: Text(user == null ? 'Remove vault' : 'Log out'),
                          ),
                        ],
                      ).enter(7),
                    ],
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

class _BiometricButton extends StatelessWidget {
  const _BiometricButton({required this.onTap, required this.label});
  final VoidCallback? onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: onTap,
      child: Column(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Container(
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: c.accent.withValues(alpha: 0.5), width: 1.5),
                    ),
                  )
                  .animate(onPlay: (a) => a.repeat())
                  .scaleXY(begin: 1, end: 1.35, duration: 1800.ms, curve: Curves.easeOut)
                  .fadeOut(duration: 1800.ms),
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.surface2,
                  border: Border.all(color: c.hairline),
                  boxShadow: [BoxShadow(color: c.glow, blurRadius: 22, spreadRadius: -8)],
                ),
                child: Icon(Icons.fingerprint_rounded, size: 38, color: c.accent),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(label, style: context.t.labelLarge?.copyWith(color: c.textMuted)),
        ],
      ),
    );
  }
}
