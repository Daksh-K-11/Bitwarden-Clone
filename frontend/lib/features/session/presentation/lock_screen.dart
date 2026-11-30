import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/util/user_errors.dart';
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
  bool _leaving = false;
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
    // The keyhole turns like a key, then the screen steps aside.
    setState(() => _opening = true);
    await Future<void>.delayed(const Duration(milliseconds: 460));
    if (!mounted) return;
    setState(() => _leaving = true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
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
      _error = userMessage(e);
    } finally {
      _ctrl.clear();
      if (mounted) {
        setState(() {
          _busy = false;
          if (_error != null) {
            _errorTick++;
            _opening = false;
            _leaving = false;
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

    return DoubleBackToExit(
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: ScreenBackground(
          child: SafeArea(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 260),
              opacity: _leaving ? 0.0 : 1.0,
              curve: Curves.easeIn,
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xl),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 400),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const SizedBox(height: Space.xl),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: VaultEmblem(size: 64, busy: _busy && !_opening, open: _opening),
                                ),
                                const SizedBox(height: Space.lg),
                                Text('Unlock Citadel', textAlign: TextAlign.center, style: context.t.headlineSmall),
                                const SizedBox(height: Space.xs + 2),
                                Text(
                                  user?.email ?? 'Vault on this device',
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.t.bodyMedium?.copyWith(color: c.textMuted),
                                ),
                                if (session.reason != null) ...[
                                  const SizedBox(height: Space.lg),
                                  InfoBanner(icon: Icons.info_outline_rounded, color: c.warn, text: session.reason!),
                                ],
                                const SizedBox(height: Space.xl + 4),
                                TextField(
                                      controller: _ctrl,
                                      focusNode: _focus,
                                      autofocus: !bio,
                                      obscureText: _obscure,
                                      enableSuggestions: false,
                                      autocorrect: false,
                                      textInputAction: TextInputAction.go,
                                      keyboardType: _pinMode ? TextInputType.number : TextInputType.visiblePassword,
                                      style: context.t.bodyLarge,
                                      onSubmitted: (_) => _submit(),
                                      decoration: InputDecoration(
                                        hintText: _pinMode ? 'PIN' : 'Master password',
                                        errorText: _error,
                                        errorMaxLines: 3,
                                        prefixIcon: Icon(
                                          _pinMode ? Icons.dialpad_rounded : Icons.key_outlined,
                                          size: 20,
                                        ),
                                        suffixIcon: IconButton(
                                          tooltip: _obscure ? 'Show' : 'Hide',
                                          icon: Icon(
                                            _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                            size: 20,
                                          ),
                                          onPressed: () => setState(() => _obscure = !_obscure),
                                        ),
                                      ),
                                    )
                                    .animate(key: ValueKey(_errorTick), autoPlay: _errorTick > 0)
                                    .shake(hz: 6, offset: const Offset(6, 0), duration: 360.ms),
                                const SizedBox(height: Space.md),
                                PrimaryButton(
                                  label: _pinMode ? 'Unlock with PIN' : 'Unlock',
                                  busy: _busy,
                                  onPressed: _submit,
                                ),
                                if (bio) ...[
                                  const SizedBox(height: Space.md),
                                  OutlinedButton.icon(
                                    onPressed: _busy ? null : _biometric,
                                    icon: Icon(Icons.fingerprint_rounded, color: c.accent),
                                    label: Text(
                                      session.options.biometricWithDeviceCredential
                                          ? 'Use fingerprint or device PIN'
                                          : 'Use fingerprint',
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: Space.xl, bottom: Space.sm),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (session.options.pin) ...[
                                    TextButton(
                                      onPressed: () => setState(() {
                                        _pinMode = !_pinMode;
                                        _error = null;
                                        _ctrl.clear();
                                      }),
                                      child: Text(_pinMode ? 'Use master password' : 'Use PIN'),
                                    ),
                                    Text('·', style: context.t.bodyMedium?.copyWith(color: c.textFaint)),
                                  ],
                                  TextButton(
                                    style: TextButton.styleFrom(foregroundColor: c.textMuted),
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
                              ),
                            ),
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
