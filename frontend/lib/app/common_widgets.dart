import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clipboard/clipboard_service.dart';
import '../features/security_health/domain/password_strength.dart';
import '../features/settings/settings_controller.dart';
import 'lock_guard.dart';
import 'providers.dart';
import 'ui/effects.dart';
import 'ui/tokens.dart';

export 'ui/effects.dart' show showToast;
export 'ui/motion.dart';
export 'ui/surfaces.dart';
export 'ui/tokens.dart';

final clipboardServiceProvider = Provider<ClipboardService>((ref) {
  final svc = ClipboardService(
    ref.watch(platformSecurityProvider),
    timeoutSeconds: () => ref.read(settingsProvider).clipboardClearSeconds,
  );
  ref.onDispose(svc.dispose);
  return svc;
});

/// Copies one value with auto-clear and shows a toast whose bar drains until
/// the clipboard is wiped.
Future<void> copySecret(
  BuildContext context,
  WidgetRef ref,
  String value,
  String label, {
  bool sensitive = true,
}) async {
  if (value.isEmpty) return;
  HapticFeedback.lightImpact();
  await ref.read(clipboardServiceProvider).copy(value, sensitive: sensitive);
  if (!context.mounted) return;
  final secs = ref.read(settingsProvider).clipboardClearSeconds;
  showToast(
    context,
    secs > 0 ? '$label copied · clears in ${secs}s' : '$label copied',
    icon: Icons.content_copy_rounded,
    countdown: secs > 0 ? const Duration(milliseconds: 2600) : null,
  );
}

final _localAuth = LocalAuthentication();

/// Device re-authentication (biometric or device PIN) before revealing or
/// copying especially sensitive values. This is a UX gate on top of an
/// already-unlocked vault - the cryptographic protection is the vault key.
Future<bool> reauthenticate(WidgetRef ref, String reason) async {
  try {
    final supported = await _localAuth.isDeviceSupported();
    if (!supported) return true; // no device credential configured
    return await LockGuard.run(
      ref,
      () => _localAuth.authenticate(localizedReason: reason, biometricOnly: false, persistAcrossBackgrounding: true),
    );
  } catch (_) {
    return false;
  }
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirm = 'Confirm',
  bool destructive = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      icon: Icon(
        destructive ? Icons.warning_amber_rounded : Icons.help_outline_rounded,
        color: destructive ? c.c.danger : c.c.accent,
      ),
      title: Text(title, textAlign: TextAlign.center),
      content: Text(message, style: TextStyle(color: c.c.textMuted)),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(120, 46),
            backgroundColor: destructive ? c.c.danger : c.c.accent,
          ),
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Asks for typed confirmation for irreversible actions.
Future<bool> typedConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String word,
}) async {
  final ctrl = TextEditingController();
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        scrollable: true,
        icon: Icon(Icons.report_rounded, color: c.c.danger),
        title: Text(title, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message, style: TextStyle(color: c.c.textMuted)),
            const SizedBox(height: 16),
            Text('Type "$word" to confirm', style: Theme.of(c).textTheme.labelMedium),
            const SizedBox(height: 8),
            TextField(controller: ctrl, autofocus: true, onChanged: (_) => set(() {})),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(120, 46), backgroundColor: c.c.danger),
            onPressed: ctrl.text.trim().toUpperCase() == word.toUpperCase() ? () => Navigator.pop(c, true) : null,
            child: const Text('Confirm'),
          ),
        ],
      ),
    ),
  );
  _disposeAfterRouteAnimation(ctrl);
  return r ?? false;
}

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? initial,
  String label = 'Name',
  bool obscure = false,
  String confirm = 'Save',
  TextInputType? keyboard,
}) async {
  final ctrl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        obscureText: obscure,
        keyboardType: keyboard,
        enableSuggestions: !obscure,
        autocorrect: false,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(100, 46)),
          onPressed: () => Navigator.pop(c, ctrl.text),
          child: Text(confirm),
        ),
      ],
    ),
  );
  _disposeAfterRouteAnimation(ctrl);
  return r;
}

/// Runs [task] behind a blocking progress overlay with [label], so slow
/// network / crypto work always shows feedback and cannot be double-tapped.
/// Errors propagate to the caller after the overlay closes.
Future<T> runBusy<T>(BuildContext context, String label, Future<T> Function() task) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => PopScope(canPop: false, child: BusyCard(label: label)),
  );
  unawaited(nav.push(route));
  try {
    return await task();
  } finally {
    if (route.isActive) nav.removeRoute(route);
  }
}

class BusyCard extends StatelessWidget {
  const BusyCard({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Material(
        color: c.surface2,
        borderRadius: BorderRadius.circular(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 180, maxWidth: 280),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.6, color: c.accent)),
                const SizedBox(width: 16),
                Flexible(child: Text(label, style: context.t.titleSmall)),
              ],
            ),
          ),
        ),
      ),
    ).animate().fadeIn(duration: 180.ms).scaleXY(begin: 0.94, curve: Curves.easeOutCubic);
  }
}

void showError(BuildContext context, Object error) {
  if (!context.mounted) return;
  HapticFeedback.heavyImpact();
  showToast(context, '$error', icon: Icons.error_outline_rounded, error: true);
}

void showInfo(BuildContext context, String message) {
  if (!context.mounted) return;
  showToast(context, message, icon: Icons.check_rounded);
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 22, 16, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: context.t.labelSmall?.copyWith(
              color: context.c.textFaint,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [c.accent.withValues(alpha: 0.28), c.accent.withValues(alpha: 0.02)],
                    ),
                    border: Border.all(color: c.accent.withValues(alpha: 0.25)),
                  ),
                  child: Icon(icon, size: 40, color: c.accent),
                )
                .animate(onPlay: (a) => a.repeat(reverse: true))
                .moveY(begin: -4, end: 4, duration: 2200.ms, curve: Curves.easeInOutSine),
            const SizedBox(height: 22),
            Text(title, style: context.t.titleLarge, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textMuted, height: 1.45),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 26), action!],
          ],
        ).animate().fadeIn(duration: Motion.slow).scaleXY(begin: 0.96, curve: Motion.emphasized),
      ),
    );
  }
}

/// Gradient avatar for items. No favicon fetching: requesting icons from a
/// third-party service would leak which sites are in the vault.
class ItemAvatar extends StatelessWidget {
  const ItemAvatar({super.key, required this.name, required this.icon, this.size = 44});
  final String name;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final g = avatarGradient(name);
    final initial = name.trim().isEmpty ? null : name.trim().characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: g,
        borderRadius: BorderRadius.circular(size * 0.32),
        boxShadow: [
          BoxShadow(
            color: g.colors.first.withValues(alpha: 0.35),
            blurRadius: 14,
            offset: const Offset(0, 6),
            spreadRadius: -6,
          ),
        ],
      ),
      alignment: Alignment.center,
      child: initial != null && RegExp(r'[A-Z0-9]').hasMatch(initial)
          ? Text(
              initial,
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.42),
            )
          : Icon(icon, size: size * 0.48, color: Colors.white),
    );
  }
}

class StrengthMeter extends StatelessWidget {
  const StrengthMeter({super.key, required this.password, this.showFeedback = true});
  final String password;
  final bool showFeedback;

  @override
  Widget build(BuildContext context) {
    if (password.isEmpty) return const SizedBox.shrink();
    final r = PasswordStrength.evaluate(password);
    final c = context.c;
    final (label, color) = switch (r.level) {
      StrengthLevel.veryWeak => ('Very weak', c.danger),
      StrengthLevel.weak => ('Weak', const Color(0xFFFF7A45)),
      StrengthLevel.fair => ('Fair', c.warn),
      StrengthLevel.strong => ('Strong', c.secure),
      StrengthLevel.veryStrong => ('Excellent', c.secure),
    };
    final filled = r.level.index + 1;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < 5; i++) ...[
                Expanded(
                  child: AnimatedContainer(
                    duration: Motion.slow,
                    curve: Motion.emphasized,
                    height: 5,
                    decoration: BoxDecoration(
                      color: i < filled ? color : c.surface3,
                      borderRadius: BorderRadius.circular(3),
                      boxShadow: i < filled ? [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 6)] : null,
                    ),
                  ),
                ),
                if (i < 4) const SizedBox(width: 5),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              AnimatedDefaultTextStyle(
                duration: Motion.medium,
                style: context.t.labelMedium!.copyWith(color: color, fontWeight: FontWeight.w800),
                child: Text(label),
              ),
              Text('  ·  ${r.entropyBits.round()} bits', style: context.t.labelSmall?.copyWith(color: c.textFaint)),
              if (showFeedback && r.feedback.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    r.feedback.first,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.labelSmall?.copyWith(color: c.textMuted),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Monospace, character-coloured rendering of a revealed secret.
class SecretText extends StatelessWidget {
  const SecretText(this.value, {super.key, this.maxLines, this.size = 16});
  final String value;
  final int? maxLines;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final base = TextStyle(fontFamily: 'JetBrainsMono', fontSize: size, letterSpacing: 0.4, color: c.text, height: 1.5);
    return Text.rich(
      TextSpan(
        children: [
          for (final ch in value.characters)
            TextSpan(
              text: ch,
              style: RegExp(r'[0-9]').hasMatch(ch)
                  ? base.copyWith(color: c.accent2)
                  : RegExp(r'[A-Za-z]').hasMatch(ch)
                  ? base
                  : base.copyWith(color: const Color(0xFFFF8FB1)),
            ),
        ],
      ),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}

/// Dialog routes keep building their content during the close animation, so a
/// controller disposed right after `showDialog` returns throws "used after
/// being disposed". Dispose once the transition has finished instead.
void _disposeAfterRouteAnimation(TextEditingController ctrl) =>
    Future<void>.delayed(const Duration(milliseconds: 500), ctrl.dispose);
