import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../app/common_widgets.dart';
import '../../vault/application/vault_controller.dart';
import '../../vault/domain/item_type.dart';
import '../domain/totp.dart';
import 'totp_widgets.dart';

/// Scans `otpauth://` QR codes. Decoding happens on-device (ML Kit bundled
/// model on Android, Vision on iOS); frames are never stored or uploaded.
class QrScanScreen extends ConsumerStatefulWidget {
  const QrScanScreen({super.key, this.returnResult = false});

  /// Pop with the URI (used from the item editor) instead of creating an item.
  final bool returnResult;

  @override
  ConsumerState<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends ConsumerState<QrScanScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  TotpConfig? _found;
  String? _uri;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_found != null) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null) continue;
      if (!raw.toLowerCase().startsWith('otpauth://')) {
        setState(
          () => _error = raw.toLowerCase().startsWith('otpauth-migration://')
              ? 'Bulk export codes from other authenticator apps are not supported yet. Add accounts one by one.'
              : 'This QR code is not an authenticator setup code.',
        );
        continue;
      }
      try {
        final cfg = TotpConfig.parse(raw);
        _controller.stop();
        setState(() {
          _found = cfg;
          _uri = raw;
          _error = null;
        });
        return;
      } on TotpFormatException catch (e) {
        setState(() => _error = e.message);
      }
    }
  }

  Future<void> _attachToExisting() async {
    final logins = ref.read(vaultProvider).items.values.where((i) => i.type == ItemType.login && !i.isTrashed).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final id = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false,
        builder: (c, scroll) => Column(
          children: [
            const SheetHeader(title: 'Add to which login?'),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.lg),
                itemCount: logins.length,
                itemBuilder: (_, i) {
                  final l = logins[i];
                  return Padding(
                    key: ValueKey(l.id),
                    padding: const EdgeInsets.only(bottom: Space.sm),
                    child: Panel(
                      padding: const EdgeInsets.all(Space.md),
                      onTap: () => Navigator.pop(c, l.id),
                      child: Row(
                        children: [
                          ItemAvatar(name: l.name, icon: l.type.template.icon, size: 40),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: c.t.titleSmall),
                                if (l.field('username').isNotEmpty)
                                  Text(
                                    l.field('username'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: c.t.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                          if ((l.totp ?? '').isNotEmpty) Icon(Icons.timer_rounded, size: 18, color: c.c.warn),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (id == null) return;
    final item = ref.read(vaultProvider).items[id]!;
    if ((item.totp ?? '').isNotEmpty && mounted) {
      final ok = await confirmDialog(
        context,
        title: 'Replace existing code?',
        message: '${item.name} already has an authenticator key.',
        confirm: 'Replace',
      );
      if (!ok) return;
    }
    await ref.read(vaultProvider.notifier).saveItem(item.copyWith(totp: _uri));
    if (mounted) context.pushReplacement('/item/$id');
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR code')),
      body: found == null
          ? Stack(
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                  errorBuilder: (context, error) => EmptyState(
                    icon: Icons.no_photography_outlined,
                    title: 'Camera unavailable',
                    message: error.errorCode == MobileScannerErrorCode.permissionDenied
                        ? 'Allow camera access in system settings, or enter the key manually.'
                        : 'The camera could not be started.',
                  ),
                ),
                Center(
                  child: const SizedBox.square(dimension: 250, child: CustomPaint(painter: _CornersPainter())),
                ),
                Positioned(
                  left: Space.page,
                  right: Space.page,
                  top: Space.lg,
                  child: Center(
                    child: Panel(
                      radius: 99,
                      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm + 2),
                      child: Text('Point at a 2FA QR code', style: context.t.labelLarge),
                    ),
                  ),
                ),
                if (_error != null)
                  Positioned(
                    left: Space.page,
                    right: Space.page,
                    bottom: Space.xxl,
                    child: Panel(
                      padding: EdgeInsets.zero,
                      child: InfoBanner(icon: Icons.error_outline_rounded, color: context.c.danger, text: _error!),
                    ),
                  ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(22, Space.lg, 22, Space.xxl),
              children: [
                Center(child: IconBadge(Icons.verified_rounded, color: context.c.secure, size: 64)).enter(0),
                const SizedBox(height: Space.md),
                Text(
                  found.displayName,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.t.titleLarge,
                ).enter(1),
                if (found.account != null)
                  Text(
                    found.account!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.bodyMedium?.copyWith(color: context.c.textMuted),
                  ).enter(1),
                const SizedBox(height: Space.xl),
                Panel(
                  child: Column(
                    children: [
                      Text('Matches the site\'s code?', style: context.t.bodySmall),
                      const SizedBox(height: Space.sm),
                      TotpCodeView(config: found),
                      const SizedBox(height: Space.xs),
                      Text(
                        '${found.algorithm.name.toUpperCase()} · ${found.digits} digits · ${found.period}s',
                        style: context.t.bodySmall?.copyWith(color: context.c.textFaint),
                      ),
                    ],
                  ),
                ).enter(2),
                const SizedBox(height: Space.xl),
                if (widget.returnResult)
                  PrimaryButton(label: 'Use this key', icon: Icons.check_rounded, onPressed: () => context.pop(_uri))
                else ...[
                  PrimaryButton(
                    label: 'Save as new login',
                    icon: Icons.add_rounded,
                    onPressed: () => context.pushReplacement('/item/new?type=login', extra: {'totp': _uri!}),
                  ),
                  const SizedBox(height: Space.md),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.link_rounded),
                    onPressed: _attachToExisting,
                    label: const Text('Add to an existing login'),
                  ),
                ],
                const SizedBox(height: Space.sm),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _found = null;
                      _uri = null;
                    });
                    _controller.start();
                  },
                  child: const Text('Scan again'),
                ),
              ],
            ),
    );
  }
}

/// Four corner brackets marking the scan area.
class _CornersPainter extends CustomPainter {
  const _CornersPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const len = 34.0;
    const r = 18.0;
    final p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final w = size.width;
    final h = size.height;
    for (final (dx, dy, sx, sy) in [
      (0.0, 0.0, 1.0, 1.0),
      (w, 0.0, -1.0, 1.0),
      (0.0, h, 1.0, -1.0),
      (w, h, -1.0, -1.0),
    ]) {
      final path = Path()
        ..moveTo(dx, dy + sy * len)
        ..lineTo(dx, dy + sy * r)
        ..arcToPoint(Offset(dx + sx * r, dy), radius: const Radius.circular(r), clockwise: sx * sy > 0)
        ..lineTo(dx + sx * len, dy);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_CornersPainter oldDelegate) => false;
}
