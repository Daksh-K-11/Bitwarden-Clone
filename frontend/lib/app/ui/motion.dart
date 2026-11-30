import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

extension EntranceX on Widget {
  /// Staggered fade + rise used for lists and screen sections.
  Widget enter(int index, {double rise = 0.08, Duration? delay}) =>
      animate(delay: delay ?? Motion.stagger * index.clamp(0, 14))
          .fadeIn(duration: Motion.medium, curve: Motion.out)
          .slideY(begin: rise, end: 0, duration: Motion.slow, curve: Motion.emphasized);
}

/// Scales down slightly while pressed, with a light haptic tick. Gives every
/// tappable surface a tactile, physical feel.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.965,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              HapticFeedback.mediumImpact();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Motion.fast,
        curve: Curves.easeOut,
        child: AnimatedOpacity(opacity: _down ? 0.86 : 1, duration: Motion.fast, child: widget.child),
      ),
    );
  }
}

/// Fade + gentle upward slide between pages; feels calmer than the default
/// zoom and keeps spatial continuity.
class CitadelPageTransitions extends PageTransitionsBuilder {
  const CitadelPageTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final inCurve = CurvedAnimation(parent: animation, curve: Motion.emphasized, reverseCurve: Curves.easeInCubic);
    final outCurve = CurvedAnimation(parent: secondaryAnimation, curve: Motion.emphasized);
    return FadeTransition(
      opacity: Tween(begin: 0.0, end: 1.0).animate(inCurve),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(inCurve),
        child: FadeTransition(
          opacity: Tween(begin: 1.0, end: 0.6).animate(outCurve),
          child: ScaleTransition(scale: Tween(begin: 1.0, end: 0.97).animate(outCurve), child: child),
        ),
      ),
    );
  }
}
