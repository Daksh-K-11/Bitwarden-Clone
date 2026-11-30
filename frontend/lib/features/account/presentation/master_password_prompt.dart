import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/common_widgets.dart';
import '../../../core/crypto/crypto_exceptions.dart';
import '../account_service.dart';

/// Asks for the master password and verifies it cryptographically (unwraps
/// the vault key). Biometrics / PIN are deliberately not accepted: this gates
/// security-critical actions such as revoking devices.
Future<bool> confirmMasterPassword(BuildContext context, WidgetRef ref, {required String title}) async {
  while (true) {
    if (!context.mounted) return false;
    final pw = await promptText(
      context,
      title: title,
      message: 'Fingerprint and PIN are not accepted for this action.',
      icon: Icons.verified_user_outlined,
      label: 'Master password',
      obscure: true,
      confirm: 'Confirm',
    );
    if (pw == null || pw.isEmpty || !context.mounted) return false;
    try {
      await runBusy(context, 'Verifying…', () => ref.read(accountServiceProvider).verifyMasterPassword(pw));
      return true;
    } on DecryptionFailedException {
      if (context.mounted) showError(context, 'Incorrect master password.');
    }
  }
}
