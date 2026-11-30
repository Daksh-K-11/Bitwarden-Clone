import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/common_widgets.dart';
import '../../../app/providers.dart';
import '../../../app/ui/backdrops.dart';
import '../../../core/util/log.dart';
import '../account_service.dart';

/// Why the user is going through the email-code flow.
enum AuthPurpose {
  /// No local vault yet: sign in, then create or unlock the vault.
  signIn,

  /// Already have an (offline) vault: sign in and upload it.
  connect,
}

/// Set when the account the user just signed in to is scheduled for deletion.
class PendingDeletion {
  const PendingDeletion({required this.until, required this.purpose});
  final DateTime until;
  final AuthPurpose purpose;
}

final pendingDeletionProvider = NotifierProvider<PendingDeletionController, PendingDeletion?>(
  PendingDeletionController.new,
);

class PendingDeletionController extends Notifier<PendingDeletion?> {
  @override
  PendingDeletion? build() => null;
  void set(PendingDeletion? v) => state = v;
}

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({
    required this.title,
    required this.subtitle,
    required this.children,
    this.icon = Icons.mail_rounded,
  });
  final String title;
  final String subtitle;
  final List<Widget> children;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: AppBar(),
    body: AuroraBackground(
      intensity: 0.7,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 32),
          physics: const BouncingScrollPhysics(),
          children: [
            Center(child: VaultEmblem(size: 78, icon: icon)).enter(0),
            Text(title, textAlign: TextAlign.center, style: context.t.headlineMedium).enter(1),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.c.textMuted, height: 1.45),
            ).enter(2),
            const SizedBox(height: 26),
            for (var i = 0; i < children.length; i++) children[i].enter(3 + i),
          ],
        ),
      ),
    ),
  );
}

// ------------------------------------------------------------------ email

class EmailEntryScreen extends ConsumerStatefulWidget {
  const EmailEntryScreen({super.key, this.purpose = AuthPurpose.signIn});
  final AuthPurpose purpose;

  @override
  ConsumerState<EmailEntryScreen> createState() => _EmailEntryScreenState();
}

class _EmailEntryScreenState extends ConsumerState<EmailEntryScreen> {
  final _email = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  bool get _valid => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(_email.text.trim());

  Future<void> _send() async {
    if (!_valid) {
      showError(context, 'Enter a valid email address.');
      return;
    }
    setState(() => _busy = true);
    try {
      final cooldown = await ref.read(authRepositoryProvider).requestCode(_email.text);
      if (!mounted) return;
      context.push('/auth/code', extra: (_email.text.trim().toLowerCase(), widget.purpose, cooldown));
    } catch (e, st) {
      Log.e('auth', '$e', e);
      if (kDebugMode) debugPrintStack(stackTrace: st, label: 'auth');
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _AuthScaffold(
      title: widget.purpose == AuthPurpose.connect ? 'Sync this vault' : 'Continue with email',
      subtitle: "We'll email you a 6-digit code. No account password - your master password is the only one you need.",
      children: [
        TextField(
          controller: _email,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.send,
          autocorrect: false,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _send(),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            hintText: 'you@example.com',
            prefixIcon: Icon(Icons.alternate_email_rounded, color: c.textMuted),
          ),
        ),
        const SizedBox(height: 16),
        GradientButton(
          label: 'Send code',
          icon: Icons.arrow_forward_rounded,
          busy: _busy,
          onPressed: _valid ? _send : null,
        ),
        const SizedBox(height: 18),
        Panel(
          glass: true,
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_rounded, color: c.secure, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Your master password never leaves this device.',
                  style: context.t.bodySmall?.copyWith(color: c.textMuted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- code

class CodeEntryScreen extends ConsumerStatefulWidget {
  const CodeEntryScreen({super.key, required this.email, required this.purpose, required this.cooldown});
  final String email;
  final AuthPurpose purpose;
  final Duration cooldown;

  @override
  ConsumerState<CodeEntryScreen> createState() => _CodeEntryScreenState();
}

class _CodeEntryScreenState extends ConsumerState<CodeEntryScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;
  int _errorTick = 0;
  late int _resendIn = widget.cooldown.inSeconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _resendIn = (_resendIn - 1).clamp(0, 9999));
      if (_resendIn == 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_code.text.length != 6 || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = ref.read(authRepositoryProvider);
      final result = await auth.verifyCode(widget.email, _code.text);
      if (result.pendingDeletionUntil != null) {
        // Previously deleted account: ask restore vs start fresh first. Set
        // before signing in so the router goes straight to that screen.
        ref
            .read(pendingDeletionProvider.notifier)
            .set(PendingDeletion(until: result.pendingDeletionUntil!, purpose: widget.purpose));
      }
      await auth.signInWithToken(result.token);
      HapticFeedback.mediumImpact();
      if (!mounted || result.pendingDeletionUntil != null) return;
      if (widget.purpose == AuthPurpose.connect) {
        await ref.read(accountServiceProvider).connectLocalVaultToCloud();
        if (!mounted) return;
        showInfo(context, 'Vault connected - encrypted sync started.');
        context.go('/settings');
      }
      // signIn: the router moves on to vault setup / unlock automatically.
    } catch (e, st) {
      Log.e('auth', '$e', e);
      if (kDebugMode) debugPrintStack(stackTrace: st, label: 'auth');
      HapticFeedback.heavyImpact();
      if (mounted) {
        setState(() {
          _error = '$e';
          _errorTick++;
          _code.clear();
        });
        _focus.requestFocus();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    try {
      final cd = await ref.read(authRepositoryProvider).requestCode(widget.email);
      if (!mounted) return;
      setState(() => _resendIn = cd.inSeconds);
      _startTimer();
      showInfo(context, 'New code sent.');
    } catch (e, st) {
      Log.e('auth', '$e', e);
      if (kDebugMode) debugPrintStack(stackTrace: st, label: 'auth');
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return _AuthScaffold(
      icon: Icons.mark_email_read_rounded,
      title: 'Check your email',
      subtitle: 'Enter the 6-digit code we sent to\n${widget.email}',
      children: [
        _CodeBoxes(controller: _code, focus: _focus, busy: _busy, onComplete: _verify)
            .animate(key: ValueKey(_errorTick), autoPlay: _errorTick > 0)
            .shake(hz: 5, offset: const Offset(10, 0), duration: 420.ms),
        AnimatedSize(
          duration: Motion.medium,
          child: _error == null
              ? const SizedBox(height: 12, width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: context.t.bodySmall?.copyWith(color: c.danger),
                  ),
                ),
        ),
        const SizedBox(height: 10),
        GradientButton(
          label: widget.purpose == AuthPurpose.connect ? 'Verify & sync' : 'Verify',
          icon: Icons.lock_open_rounded,
          busy: _busy,
          onPressed: _code.text.length == 6 ? _verify : null,
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: _resendIn > 0 ? null : _resend,
            child: AnimatedSwitcher(
              duration: Motion.fast,
              child: Text(_resendIn > 0 ? 'Resend code in ${_resendIn}s' : 'Resend code', key: ValueKey(_resendIn > 0)),
            ),
          ),
        ),
        Center(
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: c.textFaint),
            onPressed: () => context.pop(),
            child: const Text('Use a different email'),
          ),
        ),
      ],
    );
  }
}

/// Six digit boxes backed by one hidden text field (supports paste and the
/// system's one-time-code autofill).
class _CodeBoxes extends StatelessWidget {
  const _CodeBoxes({required this.controller, required this.focus, required this.busy, required this.onComplete});
  final TextEditingController controller;
  final FocusNode focus;
  final bool busy;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Stack(
      children: [
        // Hidden real input.
        Opacity(
          opacity: 0,
          child: TextField(
            controller: controller,
            focusNode: focus,
            autofocus: true,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            enableInteractiveSelection: false,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            onChanged: (v) {
              if (v.length == 6) onComplete();
            },
          ),
        ),
        GestureDetector(
          onTap: focus.requestFocus,
          child: ListenableBuilder(
            listenable: Listenable.merge([controller, focus]),
            builder: (context, _) {
              final text = controller.text;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 6; i++) ...[
                    if (i == 3) const SizedBox(width: 6),
                    Expanded(
                      child: AnimatedContainer(
                        duration: Motion.fast,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        height: 62,
                        decoration: BoxDecoration(
                          color: c.surface2,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: focus.hasFocus && i == text.length.clamp(0, 5)
                                ? c.accent
                                : (i < text.length ? c.accent.withValues(alpha: 0.4) : c.hairline),
                            width: focus.hasFocus && i == text.length.clamp(0, 5) ? 1.8 : 1,
                          ),
                          boxShadow: i < text.length
                              ? [BoxShadow(color: c.glow, blurRadius: 14, spreadRadius: -8)]
                              : null,
                        ),
                        alignment: Alignment.center,
                        child: AnimatedSwitcher(
                          duration: Motion.fast,
                          transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                          child: Text(
                            i < text.length ? text[i] : '',
                            key: ValueKey('$i${i < text.length ? text[i] : ''}'),
                            style: TextStyle(
                              fontFamily: 'JetBrainsMono',
                              fontSize: 26,
                              fontWeight: FontWeight.w600,
                              color: busy ? c.textMuted : c.text,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- restore

/// Shown after signing in to an account that was deleted less than 30 days
/// ago: bring the old vault back, or erase it for good and start over.
class RestoreAccountScreen extends ConsumerStatefulWidget {
  const RestoreAccountScreen({super.key});
  @override
  ConsumerState<RestoreAccountScreen> createState() => _RestoreAccountScreenState();
}

class _RestoreAccountScreenState extends ConsumerState<RestoreAccountScreen> {
  bool _busy = false;

  Future<void> _finish(PendingDeletion p, String message) async {
    ref.read(pendingDeletionProvider.notifier).set(null);
    if (p.purpose == AuthPurpose.connect) {
      await ref.read(accountServiceProvider).connectLocalVaultToCloud();
      if (!mounted) return;
      showInfo(context, message);
      context.go('/settings');
    } else if (mounted) {
      showInfo(context, message);
      // Router continues to vault setup / unlock.
    }
  }

  Future<void> _restore(PendingDeletion p) async {
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).restoreAccount();
      await _finish(p, 'Account restored. Unlock it with your master password.');
    } catch (e, st) {
      Log.e('auth', '$e', e);
      if (kDebugMode) debugPrintStack(stackTrace: st, label: 'auth');
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startFresh(PendingDeletion p) async {
    final ok = await typedConfirmDialog(
      context,
      title: 'Erase the old vault for good?',
      message: 'Your old vault, files and backups are deleted now. This cannot be undone.',
      word: 'ERASE',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).startFresh();
      await _finish(p, 'Old data erased. Let\'s set up your new vault.');
    } catch (e, st) {
      Log.e('auth', '$e', e);
      if (kDebugMode) debugPrintStack(stackTrace: st, label: 'auth');
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(pendingDeletionProvider);
    final c = context.c;
    if (p == null) return const Scaffold();
    final date =
        '${p.until.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][p.until.month - 1]} ${p.until.year}';
    return PopScope(
      canPop: false,
      child: _AuthScaffold(
        icon: Icons.history_rounded,
        title: 'Welcome back',
        subtitle: 'This account was deleted. You can restore it until $date.',
        children: [
          Panel(
            onTap: _busy ? null : () => _restore(p),
            highlight: true,
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                IconBadge(Icons.restore_rounded, color: c.secure, size: 46),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Restore my vault', style: context.t.titleMedium),
                      const SizedBox(height: 4),
                      Text('Get everything back. Unlock with your old master password.', style: context.t.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            onTap: _busy ? null : () => _startFresh(p),
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                IconBadge(Icons.auto_delete_rounded, color: c.danger, size: 46),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Start fresh', style: context.t.titleMedium),
                      const SizedBox(height: 4),
                      Text('Erase the old vault and begin again.', style: context.t.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_busy) ...[const SizedBox(height: 20), const Center(child: CircularProgressIndicator())],
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: c.textFaint),
              onPressed: _busy
                  ? null
                  : () async {
                      ref.read(pendingDeletionProvider.notifier).set(null);
                      await ref.read(authRepositoryProvider).signOut();
                      if (context.mounted) context.go(p.purpose == AuthPurpose.connect ? '/settings' : '/welcome');
                    },
              child: const Text('Not now - sign out'),
            ),
          ),
        ],
      ),
    );
  }
}
