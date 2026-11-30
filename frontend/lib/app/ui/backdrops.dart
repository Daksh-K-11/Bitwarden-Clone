import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'logo.dart';
import 'tokens.dart';

/// Plain canvas behind full-bleed screens (auth, lock, onboarding). Kept as a
/// widget so a subtle texture can be introduced in one place if ever wanted.
class ScreenBackground extends StatelessWidget {
  const ScreenBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(color: context.c.canvas, child: child);
}

/// The Citadel mark: a shield in a rounded tile with a hairline border.
/// Shows the Citadel mark by default, or [icon] for contextual screens.
/// `busy` draws a thin progress arc around it (key derivation, unlocking);
/// `open` turns the keyhole a quarter turn and the tile secure-green.
class VaultEmblem extends StatefulWidget {
  const VaultEmblem({super.key, this.size = 72, this.busy = false, this.open = false, this.icon});
  final double size;
  final bool busy;
  final bool open;
  final IconData? icon;

  @override
  State<VaultEmblem> createState() => _VaultEmblemState();
}

class _VaultEmblemState extends State<VaultEmblem> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    if (widget.busy) _spin.repeat();
  }

  @override
  void didUpdateWidget(VaultEmblem old) {
    super.didUpdateWidget(old);
    if (widget.busy && !_spin.isAnimating) _spin.repeat();
    if (!widget.busy && _spin.isAnimating) _spin.stop();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = widget.size;
    final tone = widget.open ? c.secure : c.accent;
    return SizedBox.square(
      dimension: s + 16,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (widget.busy)
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _spin,
                builder: (_, _) =>
                    CustomPaint(size: Size.square(s + 14), painter: _ArcPainter(_spin.value, tone, c.hairline)),
              ),
            ),
          AnimatedContainer(
            duration: Motion.medium,
            curve: Motion.out,
            width: s,
            height: s,
            decoration: BoxDecoration(
              color: widget.open ? c.tint(c.secure) : c.surface1,
              borderRadius: BorderRadius.circular(s * 0.28),
              border: Border.all(color: widget.open ? c.secure.withValues(alpha: 0.35) : c.hairlineStrong),
            ),
            alignment: Alignment.center,
            child: widget.icon == null
                ? TweenAnimationBuilder<double>(
                    tween: Tween(end: widget.open ? 1 : 0),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeInOutCubic,
                    builder: (_, turn, _) => TweenAnimationBuilder<Color?>(
                      tween: ColorTween(end: tone),
                      duration: Motion.medium,
                      builder: (_, col, _) => CitadelMark(size: s * 0.64, color: col, turn: turn),
                    ),
                  )
                : AnimatedSwitcher(
                    duration: Motion.medium,
                    transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
                    child: Icon(
                      widget.open ? Icons.lock_open_rounded : widget.icon,
                      key: ValueKey(widget.open),
                      color: tone,
                      size: s * 0.44,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  _ArcPainter(this.t, this.color, this.track);
  final double t;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = RRect.fromRectAndRadius(rect.deflate(1), Radius.circular(size.width * 0.3));
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = track,
    );
    // Travelling segment along the rounded outline.
    final metric = (Path()..addRRect(r)).computeMetrics().first;
    final len = metric.length;
    final start = (t * len) % len;
    final seg = len * 0.22;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = color;
    final end = start + seg;
    canvas.drawPath(metric.extractPath(start, math.min(end, len)), paint);
    if (end > len) canvas.drawPath(metric.extractPath(0, end - len), paint);
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.t != t || old.color != color;
}
