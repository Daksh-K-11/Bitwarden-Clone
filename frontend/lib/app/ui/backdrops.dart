import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Slowly drifting aurora of soft colour blobs behind the content. Paints on
/// the GPU only (no rebuilds of children) and is very cheap.
class AuroraBackground extends StatefulWidget {
  const AuroraBackground({super.key, required this.child, this.intensity = 1});
  final Widget child;
  final double intensity;

  @override
  State<AuroraBackground> createState() => _AuroraBackgroundState();
}

class _AuroraBackgroundState extends State<AuroraBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.c;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: colors.canvas),
        RepaintBoundary(
          child: CustomPaint(
            painter: _AuroraPainter(_c, colors, context.isDark ? widget.intensity : widget.intensity * 0.55),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter(this.anim, this.colors, this.intensity) : super(repaint: anim);
  final Animation<double> anim;
  final AppColors colors;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value * 2 * math.pi;
    void blob(Color color, double cx, double cy, double r, double phase) {
      final center = Offset(
        size.width * (cx + 0.08 * math.sin(t + phase)),
        size.height * (cy + 0.05 * math.cos(t * 0.8 + phase)),
      );
      final radius = size.width * r;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: 0.32 * intensity),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    blob(colors.accent, 0.15, 0.12, 0.95, 0);
    blob(colors.accent2, 0.95, 0.30, 0.85, 2.1);
    blob(const Color(0xFFFF6CAB), 0.30, 0.95, 0.75, 4.2);
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => old.colors != colors || old.intensity != intensity;
}

/// The Citadel emblem: a shield inside rotating dashed rings with a
/// breathing glow. `pulse` speeds it up (e.g. while unlocking) and `open`
/// plays the "vault door" burst when the vault opens.
class VaultEmblem extends StatefulWidget {
  const VaultEmblem({
    super.key,
    this.size = 132,
    this.busy = false,
    this.open = false,
    this.icon = Icons.shield_rounded,
  });
  final double size;
  final bool busy;
  final bool open;
  final IconData icon;

  @override
  State<VaultEmblem> createState() => _VaultEmblemState();
}

class _VaultEmblemState extends State<VaultEmblem> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 18))
    ..repeat();
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat(reverse: true);
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void didUpdateWidget(VaultEmblem old) {
    super.didUpdateWidget(old);
    _spin.duration = Duration(seconds: widget.busy ? 3 : 18);
    if (_spin.isAnimating) _spin.repeat();
    if (widget.open && !old.open) _burst.forward(from: 0);
  }

  @override
  void dispose() {
    _spin.dispose();
    _breath.dispose();
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = widget.size;
    return SizedBox.square(
      dimension: s * 1.5,
      child: AnimatedBuilder(
        animation: Listenable.merge([_spin, _breath, _burst]),
        builder: (context, _) {
          final burst = Curves.easeOutCubic.transform(_burst.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              // Glow.
              Container(
                width: s * (0.9 + 0.08 * _breath.value + burst * 0.8),
                height: s * (0.9 + 0.08 * _breath.value + burst * 0.8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: c.accent.withValues(alpha: (0.35 + 0.15 * _breath.value) * (1 - burst)),
                      blurRadius: s * 0.5,
                      spreadRadius: s * 0.05,
                    ),
                  ],
                ),
              ),
              CustomPaint(size: Size.square(s * 1.45), painter: _RingsPainter(_spin.value, c, burst)),
              Transform.scale(
                scale: 1 + burst * 0.12,
                child: Container(
                  width: s * 0.62,
                  height: s * 0.62,
                  decoration: BoxDecoration(
                    gradient: c.accentGradient,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: c.glow, blurRadius: 30, spreadRadius: -4)],
                  ),
                  alignment: Alignment.center,
                  child: AnimatedSwitcher(
                    duration: Motion.medium,
                    transitionBuilder: (child, a) => ScaleTransition(
                      scale: a,
                      child: FadeTransition(opacity: a, child: child),
                    ),
                    child: Icon(
                      widget.open ? Icons.lock_open_rounded : widget.icon,
                      key: ValueKey(widget.open),
                      color: Colors.white,
                      size: s * 0.3,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.t, this.c, this.burst);
  final double t;
  final AppColors c;
  final double burst;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final base = size.width / 2;
    void ring(double radius, int dashes, double sweepFrac, double speed, Color color, double width) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: color.a * (1 - burst));
      final rect = Rect.fromCircle(center: center, radius: radius * (1 + burst * 0.35));
      final step = 2 * math.pi / dashes;
      for (var i = 0; i < dashes; i++) {
        canvas.drawArc(rect, i * step + t * 2 * math.pi * speed, step * sweepFrac, false, paint);
      }
    }

    ring(base * 0.62, 3, 0.70, 1, c.accent.withValues(alpha: 0.85), 2.2);
    ring(base * 0.80, 24, 0.35, -0.6, c.accent2.withValues(alpha: 0.55), 1.6);
    ring(base * 0.97, 60, 0.18, 0.35, c.textFaint.withValues(alpha: 0.6), 1.2);
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.t != t || old.burst != burst || old.c != c;
}
