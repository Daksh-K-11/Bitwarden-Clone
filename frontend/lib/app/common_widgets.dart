import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clipboard/clipboard_service.dart';
import '../core/util/user_errors.dart';
import '../features/security_health/domain/password_strength.dart';
import '../features/settings/settings_controller.dart';
import 'lock_guard.dart';
import 'providers.dart';
import 'ui/effects.dart';
import 'ui/sheets.dart';
import 'ui/surfaces.dart';
import 'ui/tokens.dart';

export 'ui/effects.dart' show showToast;
export 'ui/motion.dart';
export 'ui/sheets.dart';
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
    builder: (c) => _ConfirmDialog(
      icon: destructive ? Icons.warning_amber_rounded : Icons.help_outline_rounded,
      tone: destructive ? c.c.danger : c.c.accent,
      title: title,
      message: message,
      confirm: confirm,
      destructive: destructive,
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
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => _ConfirmDialog(
      icon: Icons.report_gmailerrorred_rounded,
      tone: c.c.danger,
      title: title,
      message: message,
      confirm: 'Confirm',
      destructive: true,
      word: word,
    ),
  );
  return r ?? false;
}

/// Shared confirmation layout: tinted icon, left-aligned text, equal-width
/// buttons. With [word], the confirm button unlocks once it is typed.
class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.icon,
    required this.tone,
    required this.title,
    required this.message,
    required this.confirm,
    required this.destructive,
    this.word,
  });
  final IconData icon;
  final Color tone;
  final String title;
  final String message;
  final String confirm;
  final bool destructive;
  final String? word;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  bool get _ok => widget.word == null || _ctrl.text.trim().toUpperCase() == widget.word!.toUpperCase();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.xl - 2, Space.xl - 2, Space.xl - 2, Space.lg + 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconBadge(widget.icon, color: widget.tone, size: 40),
              ),
              const SizedBox(height: Space.lg),
              Text(widget.title, style: context.t.titleLarge),
              const SizedBox(height: Space.sm),
              Text(widget.message, style: context.t.bodyMedium?.copyWith(color: c.textMuted)),
              if (widget.word != null) ...[
                const SizedBox(height: Space.lg),
                TextField(
                  controller: _ctrl,
                  autofocus: true,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Type ${widget.word} to confirm',
                    hintText: widget.word,
                    suffixIcon: _ok ? Icon(Icons.check_circle_rounded, color: c.danger, size: 20) : null,
                  ),
                ),
              ],
              const SizedBox(height: Space.xl),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                  ),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: FilledButton(
                      style: widget.destructive
                          ? FilledButton.styleFrom(backgroundColor: c.danger, foregroundColor: Colors.white)
                          : null,
                      onPressed: _ok ? () => Navigator.pop(context, true) : null,
                      child: Text(widget.confirm, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Text prompt (bottom sheet). Kept as the app-wide entry point.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? message,
  IconData? icon,
  String? initial,
  String label = 'Name',
  String? hint,
  bool obscure = false,
  String confirm = 'Save',
  TextInputType? keyboard,
}) => showTextSheet(
  context,
  title: title,
  message: message,
  icon: icon ?? (obscure ? Icons.key_outlined : null),
  initial: initial,
  label: label,
  hint: hint,
  obscure: obscure,
  confirm: confirm,
  keyboard: keyboard,
);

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
    ).animate().fadeIn(duration: Motion.fast);
  }
}

/// Bottom confirmation for a completed operation, with an optional action
/// (usually Undo). Lives in the app-level ScaffoldMessenger, so it survives
/// the current screen closing (e.g. "Moved to Trash" after leaving an item).
void showActionSnack(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle_outline_rounded,
  String? actionLabel,
  FutureOr<void> Function()? onAction,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  // Match the snackbar's own text colour so the icon reads in both themes.
  final fg = Theme.of(context).snackBarTheme.contentTextStyle?.color ?? context.c.canvas;
  HapticFeedback.lightImpact();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: duration,
        // With an action, Flutter keeps snackbars until tapped; always time out.
        persist: false,
        dismissDirection: DismissDirection.horizontal,
        content: Row(
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: 12),
            Expanded(child: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis)),
          ],
        ),
        action: actionLabel == null
            ? null
            : SnackBarAction(
                label: actionLabel,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onAction?.call();
                },
              ),
      ),
    );
}

/// Back handling for root screens. [onBack] gets the first chance (return
/// true if it consumed the press, e.g. leaving selection mode); otherwise the
/// first press shows a hint and a second press within 2 s leaves the app.
class DoubleBackToExit extends StatefulWidget {
  const DoubleBackToExit({super.key, required this.child, this.onBack});
  final Widget child;
  final bool Function()? onBack;

  @override
  State<DoubleBackToExit> createState() => _DoubleBackToExitState();
}

class _DoubleBackToExitState extends State<DoubleBackToExit> {
  static const _window = Duration(seconds: 2);
  DateTime? _last;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      if (widget.onBack?.call() ?? false) return;
      final now = DateTime.now();
      if (_last != null && now.difference(_last!) < _window) {
        ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
        SystemNavigator.pop();
        return;
      }
      _last = now;
      showActionSnack(context, 'Press back again to exit', icon: Icons.keyboard_return_rounded, duration: _window);
    },
    child: widget.child,
  );
}

void showError(BuildContext context, Object error) {
  if (!context.mounted) return;
  HapticFeedback.heavyImpact();
  showToast(context, userMessage(error), icon: Icons.error_outline_rounded, error: true);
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
    padding: const EdgeInsets.fromLTRB(Space.page + 4, Space.lg + 2, Space.page, Space.sm),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: context.t.labelMedium?.copyWith(color: context.c.textMuted, fontWeight: FontWeight.w600),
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
            IconBadge(icon, size: 52),
            const SizedBox(height: Space.lg),
            Text(title, style: context.t.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: Space.xs + 2),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: context.t.bodyMedium?.copyWith(color: c.textMuted),
              ),
            ],
            if (action != null) ...[const SizedBox(height: Space.xl), action!],
          ],
        ).animate().fadeIn(duration: Motion.medium),
      ),
    );
  }
}

/// Identity avatar for items: a muted per-name hue as a soft tile with the
/// initial in that hue. No favicon fetching: requesting icons from a
/// third-party service would leak which sites are in the vault.
class ItemAvatar extends StatelessWidget {
  const ItemAvatar({super.key, required this.name, required this.icon, this.size = 44});
  final String name;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final hue = avatarHue(name);
    final ink = c.isDark ? Color.lerp(hue, Colors.white, 0.25)! : Color.lerp(hue, Colors.black, 0.12)!;
    final initial = name.trim().isEmpty ? null : name.trim().characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: hue.withValues(alpha: c.isDark ? 0.18 : 0.13),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: hue.withValues(alpha: c.isDark ? 0.22 : 0.16)),
      ),
      alignment: Alignment.center,
      child: initial != null && RegExp(r'[A-Z0-9]').hasMatch(initial)
          ? Text(
              initial,
              style: context.t.titleMedium?.copyWith(color: ink, fontSize: size * 0.42, height: 1),
            )
          : Icon(icon, size: size * 0.46, color: ink),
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
      StrengthLevel.weak => ('Weak', Hues.orange),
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
                    height: 4,
                    decoration: BoxDecoration(
                      color: i < filled ? color : c.surface3,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                if (i < 4) const SizedBox(width: 4),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              AnimatedDefaultTextStyle(
                duration: Motion.medium,
                style: context.t.labelMedium!.copyWith(color: color, fontWeight: FontWeight.w600),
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
    final base = TextStyle(fontFamily: Fonts.mono, fontSize: size, letterSpacing: 0.3, color: c.text, height: 1.5);
    return Text.rich(
      TextSpan(
        children: [
          for (final ch in value.characters)
            TextSpan(
              text: ch,
              style: RegExp(r'[0-9]').hasMatch(ch)
                  ? base.copyWith(color: c.accent)
                  : RegExp(r'[A-Za-z]').hasMatch(ch)
                  ? base
                  : base.copyWith(color: c.warn),
            ),
        ],
      ),
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
