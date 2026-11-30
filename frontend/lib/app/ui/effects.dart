import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

// ------------------------------------------------------------------- toast

OverlayEntry? _toast;

/// Top-of-screen confirmation pill. With [countdown] it shows a draining bar
/// so the user can *see* when the clipboard will be wiped.
void showToast(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_rounded,
  Duration? countdown,
  bool error = false,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _toast?.remove();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Toast(
      message: message,
      icon: icon,
      countdown: countdown,
      error: error,
      onDone: () {
        if (_toast == entry) _toast = null;
        if (entry.mounted) entry.remove();
      },
    ),
  );
  _toast = entry;
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  const _Toast({required this.message, required this.icon, required this.onDone, this.countdown, this.error = false});
  final String message;
  final IconData icon;
  final Duration? countdown;
  final bool error;
  final VoidCallback onDone;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with TickerProviderStateMixin {
  late final AnimationController _in = AnimationController(vsync: this, duration: Motion.slow)..forward();
  late final AnimationController _bar = AnimationController(
    vsync: this,
    duration: widget.countdown ?? const Duration(seconds: 1),
  );
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    if (widget.countdown != null) _bar.reverse(from: 1);
    _hide = Timer(const Duration(milliseconds: 2600), () async {
      if (!mounted) return;
      await _in.reverse();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    _in.dispose();
    _bar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // Inverse surface: reads instantly on either canvas without colour noise.
    final bg = c.text;
    final fg = c.canvas;
    final iconCol = widget.error ? c.danger : (c.isDark ? c.secure.withValues(alpha: 1) : c.secure);
    final top = MediaQuery.paddingOf(context).top + 8;
    final anim = CurvedAnimation(parent: _in, curve: Motion.emphasized, reverseCurve: Curves.easeIn);
    return Positioned(
      top: top,
      left: 16,
      right: 16,
      child: IgnorePointer(
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -0.35), end: Offset.zero).animate(anim),
          child: FadeTransition(
            opacity: _in,
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 420),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(Radii.md),
                  boxShadow: [BoxShadow(color: c.shadow, blurRadius: 18, offset: const Offset(0, 6))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(widget.icon, size: 18, color: widget.error ? c.danger : iconCol),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              widget.message,
                              style: context.t.bodyMedium?.copyWith(color: fg, fontWeight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.countdown != null)
                      AnimatedBuilder(
                        animation: _bar,
                        builder: (_, _) => LinearProgressIndicator(
                          value: _bar.value,
                          minHeight: 2,
                          color: fg.withValues(alpha: 0.55),
                          backgroundColor: Colors.transparent,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- scramble

/// Text that crossfades when its value changes (e.g. a regenerated password).
class ScrambleText extends StatefulWidget {
  const ScrambleText(
    this.text, {
    super.key,
    this.style,
    this.duration = const Duration(milliseconds: 140),
    this.maxLines,
  });
  final String text;
  final TextStyle? style;
  final Duration duration;
  final int? maxLines;

  @override
  State<ScrambleText> createState() => _ScrambleTextState();
}

class _ScrambleTextState extends State<ScrambleText> {
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.fast,
    switchInCurve: Motion.out,
    transitionBuilder: (w, a) => FadeTransition(opacity: a, child: w),
    layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
    child: Text(
      widget.text,
      key: ValueKey(widget.text),
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
    ),
  );
}

// ----------------------------------------------------------------- reveal

/// Secret value that is masked by default and "un-blurs" into view.
class BlurReveal extends StatelessWidget {
  const BlurReveal({super.key, required this.revealed, required this.child, required this.masked});
  final bool revealed;
  final Widget child;
  final Widget masked;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.medium,
    switchInCurve: Motion.out,
    transitionBuilder: (w, a) => AnimatedBuilder(
      animation: a,
      builder: (_, _) => ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: (1 - a.value) * 4, sigmaY: (1 - a.value) * 4),
        child: Opacity(opacity: a.value, child: w),
      ),
    ),
    layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
    child: KeyedSubtree(key: ValueKey(revealed), child: revealed ? child : masked),
  );
}

// ------------------------------------------------------------------- ring

/// Progress ring that animates to [value] and counts up its label.
class ScoreRing extends StatelessWidget {
  const ScoreRing({super.key, required this.value, this.size = 120, this.stroke = 10, this.color, this.label});
  final double value; // 0..1
  final double size;
  final double stroke;
  final Color? color;
  final String Function(double v)? label;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 900),
      curve: Motion.emphasized,
      builder: (context, v, _) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(v, stroke, color ?? c.accent, c.surface3),
          child: Center(
            child: Text(
              label?.call(v) ?? '${(v * 100).round()}',
              style: context.t.headlineMedium?.copyWith(
                color: c.text,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.stroke, this.a, this.track);
  final double v;
  final double stroke;
  final Color a;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(stroke / 2, stroke / 2) & Size(size.width - stroke, size.height - stroke);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    if (v <= 0) return;
    final sweep = math.pi * 2 * v;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = a,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.v != v || old.a != a;
}

/// Continuous countdown ring for TOTP (60 fps, not 1 s ticks).
class SmoothCountdown extends StatefulWidget {
  const SmoothCountdown({super.key, required this.period, this.size = 34, this.stroke = 3.2});
  final int period;
  final double size;
  final double stroke;

  @override
  State<SmoothCountdown> createState() => _SmoothCountdownState();
}

class _SmoothCountdownState extends State<SmoothCountdown> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final ms = DateTime.now().millisecondsSinceEpoch;
        final periodMs = widget.period * 1000;
        final left = periodMs - ms % periodMs;
        final frac = left / periodMs;
        final secs = (left / 1000).ceil();
        final urgent = secs <= 5;
        final col = urgent ? c.danger : c.accent;
        return SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(
            painter: _CountdownPainter(frac, widget.stroke, col, c.surface3),
            child: widget.size < 26
                ? null
                : Center(
                    child: Text(
                      '$secs',
                      style: context.t.labelSmall?.copyWith(
                        color: urgent ? c.danger : c.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class _CountdownPainter extends CustomPainter {
  _CountdownPainter(this.frac, this.stroke, this.color, this.track);
  final double frac;
  final double stroke;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset(stroke / 2, stroke / 2) & Size(size.width - stroke, size.height - stroke);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      -math.pi * 2 * frac,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_CountdownPainter old) => true;
}

/// Light haptic helper for success moments.
void hapticSuccess() => HapticFeedback.lightImpact();
