import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

extension EntranceX on Widget {
  /// Quiet first-build fade for screen sections. Deliberately subtle: content
  /// should feel present, not performed. Stagger is capped so deep lists
  /// never wait on animation.
  Widget enter(int index, {Duration? delay}) => animate(delay: delay ?? Motion.stagger * index.clamp(0, 5))
      .fadeIn(duration: Motion.medium, curve: Motion.out)
      .moveY(begin: 6, end: 0, duration: Motion.medium, curve: Motion.out);
}

/// Tappable surface with a restrained press response (slight dim + scale)
/// and a light haptic tick.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.985,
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
        child: AnimatedOpacity(opacity: _down ? 0.78 : 1, duration: Motion.fast, child: widget.child),
      ),
    );
  }
}

/// Short fade with a 2% horizontal glide: reads as "moving deeper" without
/// theatrics. The outgoing page simply dims.
class CitadelPageTransitions extends PageTransitionsBuilder {
  const CitadelPageTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final inCurve = CurvedAnimation(parent: animation, curve: Motion.emphasized, reverseCurve: Curves.easeInCubic);
    final outCurve = CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: inCurve,
      child: SlideTransition(
        position: Tween(begin: const Offset(0.03, 0), end: Offset.zero).animate(inCurve),
        child: FadeTransition(opacity: Tween(begin: 1.0, end: 0.92).animate(outCurve), child: child),
      ),
    );
  }
}

/// Hero for text whose style differs between routes (e.g. a list title that
/// becomes a page title). In flight the size, weight and colour interpolate
/// instead of snapping, so the words appear to travel and grow in place.
class HeroText extends StatelessWidget {
  const HeroText(this.text, {super.key, required this.tag, this.style, this.maxLines = 1, this.textAlign, this.child});

  final Object tag;
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextAlign? textAlign;

  /// Widget shown when not in flight (e.g. a SelectableText); defaults to Text.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    return Hero(
      tag: tag,
      flightShuttleBuilder: _shuttle,
      child: _HeroTextBody(text: text, style: resolved, maxLines: maxLines, textAlign: textAlign, child: child),
    );
  }

  static Widget _shuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromContext,
    BuildContext toContext,
  ) {
    final from = (fromContext.widget as Hero).child as _HeroTextBody;
    final to = (toContext.widget as Hero).child as _HeroTextBody;
    // The animation runs 0 -> 1 on push and 1 -> 0 on pop; anchor the lerp to
    // the list-side style at 0 and the detail-side style at 1 either way.
    final (lo, hi) = direction == HeroFlightDirection.push ? (from, to) : (to, from);
    return AnimatedBuilder(
      animation: animation,
      builder: (_, _) => Material(
        type: MaterialType.transparency,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            hi.text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: TextStyle.lerp(lo.style, hi.style, animation.value),
          ),
        ),
      ),
    );
  }
}

class _HeroTextBody extends StatelessWidget {
  const _HeroTextBody({required this.text, required this.style, this.maxLines, this.textAlign, this.child});
  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextAlign? textAlign;
  final Widget? child;

  @override
  Widget build(BuildContext context) =>
      child ??
      Text(
        text,
        style: style,
        maxLines: maxLines,
        textAlign: textAlign,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      );
}
