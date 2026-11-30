import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The Citadel mark: a shield crowned with battlements, with a keyhole cut
/// through it. Geometry mirrors `tools/make_logo.py` (launcher icons), so the
/// in-app mark and the home-screen icon are the same drawing.
///
/// [turn] rotates the keyhole like a key (0 = locked, 1 = a quarter turn),
/// used for the unlock moment.
class CitadelMark extends StatelessWidget {
  const CitadelMark({super.key, this.size = 32, this.color, this.turn = 0});
  final double size;
  final Color? color;
  final double turn;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkPainter(color ?? DefaultTextStyle.of(context).style.color!, turn)),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color, this.turn);
  final Color color;
  final double turn;

  static Path shield(double s) {
    Offset p(double x, double y) => Offset(x * s, y * s);
    const top = 0.15, notch = 0.245, l = 0.20, r = 0.80;
    final path = Path()..moveTo(p(l, top).dx, p(l, top).dy);
    for (final (x, y) in const [
      (0.335, top),
      (0.335, notch),
      (0.43, notch),
      (0.43, top),
      (0.57, top),
      (0.57, notch),
      (0.665, notch),
      (0.665, top),
      (r, top),
      (r, 0.52),
    ]) {
      path.lineTo(x * s, y * s);
    }
    path
      ..cubicTo(r * s, 0.72 * s, 0.645 * s, 0.825 * s, 0.5 * s, 0.885 * s)
      ..cubicTo(0.355 * s, 0.825 * s, l * s, 0.72 * s, l * s, 0.52 * s)
      ..close();
    return path;
  }

  static Path keyhole(double s) => Path()
    ..addOval(Rect.fromCircle(center: Offset(0.5 * s, 0.475 * s), radius: 0.075 * s))
    ..addPolygon([
      Offset(0.474 * s, 0.50 * s),
      Offset(0.526 * s, 0.50 * s),
      Offset(0.546 * s, 0.685 * s),
      Offset(0.454 * s, 0.685 * s),
    ], true);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    var hole = keyhole(s);
    if (turn != 0) {
      // Rotate around the keyhole's visual centre, like a key turning.
      final c = Offset(0.5 * s, 0.56 * s);
      final m = Matrix4.identity()
        ..translateByDouble(c.dx, c.dy, 0, 1)
        ..rotateZ(turn * math.pi / 2)
        ..translateByDouble(-c.dx, -c.dy, 0, 1);
      hole = hole.transform(m.storage);
    }
    final mark = Path.combine(PathOperation.difference, shield(s), hole);
    // Extremely soft lift: a whisper of shadow under the mark.
    canvas.drawPath(
      mark.shift(Offset(0, s * 0.02)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.16 * color.a)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.03),
    );
    // Barely-there vertical fade, as if lit from above.
    final top = Color.lerp(color, Colors.white, 0.14)!;
    canvas.drawPath(
      mark,
      Paint()
        ..isAntiAlias = true
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, color],
        ).createShader(Offset(0, s * 0.15) & Size(s, s * 0.74)),
    );
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color || old.turn != turn;
}
