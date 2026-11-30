import 'dart:io';

import 'package:flutter/services.dart';

enum ClipboardClearResult { cleared, changed, empty, unreadable, unsupported }

class BiometricStatus {
  const BiometricStatus({
    required this.strongBiometric,
    required this.deviceCredential,
    required this.noneEnrolled,
    required this.keyExists,
  });

  static const unsupported = BiometricStatus(
    strongBiometric: false,
    deviceCredential: false,
    noneEnrolled: false,
    keyExists: false,
  );

  /// Class 3 ("strong") biometrics that can release Keystore keys.
  final bool strongBiometric;

  /// Device PIN/pattern/password can release the key (Android 11+).
  final bool deviceCredential;
  final bool noneEnrolled;
  final bool keyExists;

  bool get canUseBiometricUnlock => strongBiometric || deviceCredential;
}

enum BiometricErrorCode { cancelled, lockout, invalidated, noKey, failed }

class BiometricException implements Exception {
  const BiometricException(this.code, [this.message]);
  final BiometricErrorCode code;
  final String? message;
  @override
  String toString() => 'BiometricException($code)';
}

/// Dart side of `SecurityChannel.kt`. Every method degrades gracefully on
/// platforms without a native implementation.
class PlatformSecurity {
  static const _channel = MethodChannel('app.citadel.vault/security');

  bool get isAndroid => Platform.isAndroid;

  Future<void> setSecureScreen(bool enabled) async {
    if (!isAndroid) return;
    await _channel.invokeMethod('setSecureScreen', {'enabled': enabled});
  }

  /// Copies text, flagged as sensitive on Android 13+ so the system preview
  /// overlay and clipboard history suggestions hide it.
  ///
  /// [clearAfter] schedules a native clear on Android that also runs while
  /// the app is in the background (Dart cannot read or verify the clipboard
  /// there).
  Future<void> copyToClipboard(String text, {bool sensitive = true, Duration clearAfter = Duration.zero}) async {
    if (isAndroid) {
      await _channel.invokeMethod('copyToClipboard', {
        'text': text,
        'sensitive': sensitive,
        'clearAfterMs': clearAfter.inMilliseconds,
      });
    } else {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  Future<ClipboardClearResult> clearClipboardIfMatches(String sha256Hex) async {
    if (!isAndroid) return ClipboardClearResult.unsupported;
    final result = await _channel.invokeMethod<String>('clearClipboardIfMatches', {'sha256': sha256Hex});
    return switch (result) {
      'cleared' || 'cleared_blind' => ClipboardClearResult.cleared,
      'changed' => ClipboardClearResult.changed,
      'empty' => ClipboardClearResult.empty,
      _ => ClipboardClearResult.unreadable,
    };
  }

  Future<BiometricStatus> biometricStatus() async {
    if (!isAndroid) return BiometricStatus.unsupported;
    final map = await _channel.invokeMapMethod<String, Object?>('biometricStatus');
    if (map == null) return BiometricStatus.unsupported;
    return BiometricStatus(
      strongBiometric: map['strongBiometric'] == true,
      deviceCredential: map['deviceCredential'] == true,
      noneEnrolled: map['noneEnrolled'] == true,
      keyExists: map['keyExists'] == true,
    );
  }

  /// Creates a fresh Keystore key and encrypts [data] with it after the user
  /// authenticates. Returns (iv, ciphertext).
  Future<(Uint8List, Uint8List, String)> biometricEncrypt(
    Uint8List data, {
    required String title,
    String? subtitle,
    bool allowDeviceCredential = false,
  }) async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('biometricEncrypt', {
        'data': data,
        'title': title,
        'subtitle': ?subtitle,
        'allowDeviceCredential': allowDeviceCredential,
      });
      // Channel buffers can be read-only views; copy into owned buffers.
      return (
        Uint8List.fromList(map!['iv']! as Uint8List),
        Uint8List.fromList(map['ct']! as Uint8List),
        map['alias']! as String,
      );
    } on PlatformException catch (e) {
      throw _map(e);
    }
  }

  Future<Uint8List> biometricDecrypt(
    Uint8List iv,
    Uint8List cipherText, {
    required String? alias,
    required String title,
    String? subtitle,
    bool allowDeviceCredential = false,
  }) async {
    try {
      final out = await _channel.invokeMethod<Uint8List>('biometricDecrypt', {
        'iv': iv,
        'ct': cipherText,
        'alias': ?alias,
        'title': title,
        'subtitle': ?subtitle,
        'allowDeviceCredential': allowDeviceCredential,
      });
      // Copy into an owned, writable buffer so the caller can zero it after use
      // (platform-channel buffers may be unmodifiable views).
      return Uint8List.fromList(out!);
    } on PlatformException catch (e) {
      throw _map(e);
    }
  }

  /// Deletes one key, or every Citadel biometric key when [alias] is null.
  Future<void> biometricDeleteKey({String? alias}) async {
    if (!isAndroid) return;
    await _channel.invokeMethod('biometricDeleteKey', {'alias': ?alias});
  }

  BiometricException _map(PlatformException e) => BiometricException(switch (e.code) {
    'cancelled' => BiometricErrorCode.cancelled,
    'lockout' => BiometricErrorCode.lockout,
    'invalidated' || 'crypto_failed' || 'no_cipher' => BiometricErrorCode.invalidated,
    'no_key' => BiometricErrorCode.noKey,
    _ => BiometricErrorCode.failed,
  }, e.message);
}
