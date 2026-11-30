import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/common_widgets.dart';
import '../../../app/ui/effects.dart';
import '../domain/totp.dart';

/// Rebuilds twice a second while mounted. Codes are computed on demand and
/// never stored.
class TotpTicker extends StatefulWidget {
  const TotpTicker({super.key, required this.builder});
  final Widget Function(BuildContext context, DateTime now) builder;
  @override
  State<TotpTicker> createState() => _TotpTickerState();
}

class _TotpTickerState extends State<TotpTicker> {
  late Timer _t;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 500), (_) => setState(() => _now = DateTime.now()));
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}

/// Countdown ring kept for API compatibility; now continuous.
class CountdownRing extends StatelessWidget {
  const CountdownRing({super.key, required this.remaining, required this.period, this.size = 28});
  final int remaining;
  final int period;
  final double size;

  @override
  Widget build(BuildContext context) => SmoothCountdown(period: period, size: size);
}

/// The code itself; slides to the next code when it rolls over.
class AnimatedCode extends StatelessWidget {
  const AnimatedCode({super.key, required this.code, required this.urgent, this.size = 30});
  final String code;
  final bool urgent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return AnimatedSwitcher(
      duration: Motion.slow,
      switchInCurve: Motion.emphasized,
      transitionBuilder: (w, a) => ClipRect(
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.6), end: Offset.zero).animate(a),
          child: FadeTransition(opacity: a, child: w),
        ),
      ),
      child: Text(
        formatTotpCode(code),
        key: ValueKey(code),
        style: TextStyle(
          fontFamily: Fonts.mono,
          fontSize: size,
          fontWeight: FontWeight.w600,
          letterSpacing: 3,
          color: urgent ? c.danger : c.text,
          height: 1.1,
        ),
      ),
    );
  }
}

/// Large live code with countdown and copy.
class TotpCodeView extends ConsumerWidget {
  const TotpCodeView({super.key, required this.config, this.compact = false, this.heroTag});
  final TotpConfig config;
  final bool compact;

  /// Shared-element tag so the code flies in from the vault row.
  final Object? heroTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TotpTicker(
    builder: (context, now) {
      final code = config.codeAt(now);
      final remaining = config.secondsRemaining(now);
      return Pressable(
        onTap: () => copySecret(context, ref, config.codeAt(DateTime.now()), 'Code'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (heroTag != null)
                HeroTotpCode(tag: heroTag!, code: code, urgent: remaining <= 5, size: compact ? 24 : 30)
              else
                AnimatedCode(code: code, urgent: remaining <= 5, size: compact ? 24 : 30),
              const SizedBox(width: 14),
              SmoothCountdown(period: config.period, size: compact ? 30 : 36),
              const SizedBox(width: 6),
              Icon(Icons.content_copy_rounded, size: 18, color: context.c.textMuted),
            ],
          ),
        ),
      );
    },
  );
}

/// A TOTP code that travels between routes, its size interpolating in flight.
class HeroTotpCode extends StatelessWidget {
  const HeroTotpCode({super.key, required this.tag, required this.code, required this.urgent, required this.size});
  final Object tag;
  final String code;
  final bool urgent;
  final double size;

  @override
  Widget build(BuildContext context) => Hero(
    tag: tag,
    flightShuttleBuilder: (_, animation, direction, fromContext, toContext) {
      // Render once at the larger size and scale it to the flying rect, so
      // the digits can never be clipped mid-flight in either direction.
      final from = (fromContext.widget as Hero).child as _CodeBody;
      final to = (toContext.widget as Hero).child as _CodeBody;
      final big = from.size >= to.size ? from : to;
      return Material(
        type: MaterialType.transparency,
        child: FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.centerLeft,
          child: AnimatedCode(code: to.code, urgent: to.urgent, size: big.size),
        ),
      );
    },
    child: _CodeBody(code: code, urgent: urgent, size: size),
  );
}

class _CodeBody extends StatelessWidget {
  const _CodeBody({required this.code, required this.urgent, required this.size});
  final String code;
  final bool urgent;
  final double size;

  @override
  Widget build(BuildContext context) => AnimatedCode(code: code, urgent: urgent, size: size);
}
