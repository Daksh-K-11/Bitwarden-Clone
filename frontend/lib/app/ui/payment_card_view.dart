import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// A realistic payment card. The front always shows the masked number;
/// tapping (after authentication) flips it in 3D to the back, which shows the
/// full number and the security code.
class PaymentCardView extends StatefulWidget {
  const PaymentCardView({
    super.key,
    required this.number,
    required this.holder,
    required this.expMonth,
    required this.expYear,
    required this.brand,
    required this.revealed,
    this.cvv = '',
    this.onRequestReveal,
  });

  final String number;
  final String holder;
  final String expMonth;
  final String expYear;
  final String brand;
  final String cvv;
  final bool revealed;

  /// Called before flipping/revealing; return false to cancel (auth failed).
  final Future<bool> Function()? onRequestReveal;

  @override
  State<PaymentCardView> createState() => _PaymentCardViewState();
}

class _PaymentCardViewState extends State<PaymentCardView> with SingleTickerProviderStateMixin {
  late final AnimationController _flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_flip.value < 0.5) {
      if (widget.onRequestReveal != null && !await widget.onRequestReveal!()) return;
      _flip.forward();
    } else {
      _flip.reverse();
    }
  }

  static LinearGradient _gradient(String brand) => switch (brand.toLowerCase()) {
    'visa' => const LinearGradient(colors: [Color(0xFF1A1F71), Color(0xFF3B4BD8), Color(0xFF6A7BFF)]),
    'mastercard' => const LinearGradient(colors: [Color(0xFF231F20), Color(0xFF3A2A2A), Color(0xFFEB001B)]),
    'american express' => const LinearGradient(colors: [Color(0xFF0B6E99), Color(0xFF16A2C9), Color(0xFF7FD3E8)]),
    'rupay' => const LinearGradient(colors: [Color(0xFF0F2B5B), Color(0xFF1C5EA8), Color(0xFFF58220)]),
    _ => const LinearGradient(colors: [Color(0xFF14151C), Color(0xFF2B2E3D), Color(0xFF8B6CFF)]),
  };

  String get _full {
    final d = widget.number.replaceAll(RegExp(r'\D'), '');
    return [for (var i = 0; i < d.length; i += 4) d.substring(i, math.min(i + 4, d.length))].join('  ');
  }

  String _masked() {
    final d = widget.number.replaceAll(RegExp(r'\D'), '');
    final last = d.length >= 4 ? d.substring(d.length - 4) : d;
    return '••••  ••••  ••••  $last';
  }

  @override
  Widget build(BuildContext context) {
    final grad = _gradient(widget.brand);
    return GestureDetector(
      onTap: _toggle,
      child: AspectRatio(
        aspectRatio: 1.586,
        child: AnimatedBuilder(
          animation: _flip,
          builder: (context, _) {
            final v = Curves.easeInOutCubic.transform(_flip.value);
            final angle = v * math.pi;
            final showBack = v > 0.5;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(angle),
              child: showBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()..rotateY(math.pi),
                      child: _back(grad),
                    )
                  : _front(grad),
            );
          },
        ),
      ),
    );
  }

  Widget _shell(LinearGradient grad, Widget child) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: grad.colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
      borderRadius: BorderRadius.circular(Radii.xl),
      boxShadow: [
        BoxShadow(
          color: grad.colors.last.withValues(alpha: 0.35),
          blurRadius: 36,
          offset: const Offset(0, 18),
          spreadRadius: -10,
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(Radii.xl),
      child: Stack(
        children: [
          // Sheen.
          Positioned(
            right: -60,
            top: -80,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.07)),
            ),
          ),
          Positioned(
            left: -40,
            bottom: -120,
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.05)),
            ),
          ),
          child,
        ],
      ),
    ),
  );

  Widget _front(LinearGradient grad) {
    const white = TextStyle(color: Colors.white);
    return _shell(
      grad,
      Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    gradient: const LinearGradient(colors: [Color(0xFFE9D8A6), Color(0xFFC5A86B)]),
                  ),
                ),
                const SizedBox(width: 12),
                const Icon(Icons.contactless_rounded, color: Colors.white70, size: 26),
                const Spacer(),
                Text(
                  widget.brand.isEmpty ? 'CARD' : widget.brand.toUpperCase(),
                  style: white.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1.6, fontSize: 14),
                ),
              ],
            ),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _masked(),
                style: white.copyWith(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 21,
                  letterSpacing: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CARDHOLDER',
                        style: white.copyWith(fontSize: 9.5, letterSpacing: 1.4, color: Colors.white60),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.holder.isEmpty ? '—' : widget.holder.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: white.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.8),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('EXPIRES', style: white.copyWith(fontSize: 9.5, letterSpacing: 1.4, color: Colors.white60)),
                    const SizedBox(height: 3),
                    Text(
                      widget.expMonth.isEmpty
                          ? '—'
                          : '${widget.expMonth.padLeft(2, '0')}/${widget.expYear.length >= 2 ? widget.expYear.substring(widget.expYear.length - 2) : widget.expYear}',
                      style: white.copyWith(fontFamily: 'JetBrainsMono', fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _back(LinearGradient grad) => _shell(
    grad,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 26),
        Container(height: 44, color: Colors.black.withValues(alpha: 0.75)),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _full,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'JetBrainsMono',
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                child: Text(
                  widget.cvv.isEmpty ? 'No CVV' : widget.cvv,
                  style: const TextStyle(
                    fontFamily: 'JetBrainsMono',
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        const Padding(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 18),
          child: Text('Tap to flip back', style: TextStyle(color: Colors.white60, fontSize: 11)),
        ),
      ],
    ),
  );
}
