import 'dart:async';

import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/backup/backup_service.dart';
import '../features/session/session_controller.dart';
import '../features/settings/settings_controller.dart';
import '../features/sync/sync_controller.dart';
import 'common_widgets.dart';
import 'lock_guard.dart';
import 'providers.dart';
import 'ui/logo.dart';

/// Enforces the vault timeout:
///  * inactivity timer while in the foreground (reset on any touch/key),
///  * lock immediately when backgrounded (on by default) or once the app has
///    been away longer than the timeout,
///  * a privacy cover that blurs the unlocked vault the moment the app loses
///    focus (notification shade, app switcher, incoming call),
///  * clipboard and decrypted-preview cleanup on lock.
class AutoLockGuardian extends ConsumerStatefulWidget {
  const AutoLockGuardian({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AutoLockGuardian> createState() => _AutoLockGuardianState();
}

class _AutoLockGuardianState extends ConsumerState<AutoLockGuardian> {
  Timer? _idle;
  DateTime? _backgroundedAt;
  bool _covered = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _onHide,
      onShow: _onShow,
      onInactive: () => _setCover(true),
      onResume: () => _setCover(false),
    );
    // Register lock hooks once.
    final hooks = ref.read(lockHooksProvider);
    hooks
      ..add(() => ref.read(clipboardServiceProvider).clearNow())
      ..add(() => ref.read(appPathsProvider).wipePreviews())
      ..add(() => ref.read(hibpClientProvider).clearCache());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(platformSecurityProvider).setSecureScreen(ref.read(settingsProvider).blockScreenshots);
    });
  }

  @override
  void dispose() {
    _idle?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  bool get _unlocked => ref.read(sessionProvider) is SessionUnlocked;
  int get _timeout => ref.read(settingsProvider).vaultTimeoutSeconds;

  void _resetIdle() {
    _idle?.cancel();
    if (!_unlocked || _timeout <= 0) return;
    _idle = Timer(Duration(seconds: _timeout), () => ref.read(sessionProvider.notifier).lock());
  }

  void _setCover(bool on) {
    // Only an unlocked vault needs hiding, and system dialogs we opened on
    // purpose (file picker, camera, fingerprint prompt) should not flash it.
    final want = on && _unlocked && ref.read(lockGuardProvider) == 0;
    if (want != _covered && mounted) setState(() => _covered = want);
  }

  void _onHide() {
    ref.read(clipboardServiceProvider).onBackgrounded();
    if (!_unlocked || ref.read(lockGuardProvider) > 0) return;
    _backgroundedAt = DateTime.now();
    final s = ref.read(settingsProvider);
    if (s.lockOnBackground || s.vaultTimeoutSeconds == 0) {
      ref.read(sessionProvider.notifier).lock();
    }
  }

  void _onShow() {
    ref.read(clipboardServiceProvider).onResumed();
    final away = _backgroundedAt;
    _backgroundedAt = null;
    if (_unlocked && away != null && _timeout > 0 && DateTime.now().difference(away).inSeconds >= _timeout) {
      ref.read(sessionProvider.notifier).lock();
      return;
    }
    if (_unlocked) {
      _resetIdle();
      ref.read(syncProvider.notifier).schedule(delay: const Duration(seconds: 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (prev, next) {
      if (next is SessionUnlocked && prev is! SessionUnlocked) {
        _resetIdle();
        Future<void>.delayed(const Duration(seconds: 2), () async {
          try {
            await ref.read(backupServiceProvider).maybeAutoBackup();
          } catch (_) {}
        });
      }
      if (next is! SessionUnlocked) _idle?.cancel();
    });
    ref.listen(settingsProvider.select((s) => s.vaultTimeoutSeconds), (_, _) => _resetIdle());
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetIdle(),
      child: Stack(
        children: [
          widget.child,
          if (_covered) const Positioned.fill(child: _PrivacyCover()),
        ],
      ),
    );
  }
}

/// Blurs whatever is on screen and shows the mark, so the vault never shows
/// in the app switcher, behind the notification shade, or over a call.
class _PrivacyCover extends StatelessWidget {
  const _PrivacyCover();

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: ColoredBox(
          color: c.canvas.withValues(alpha: 0.72),
          child: Center(child: CitadelMark(size: 56, color: c.accent)),
        ),
      ),
    );
  }
}
