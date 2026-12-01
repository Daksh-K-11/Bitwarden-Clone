import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as hashing;
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:sodium/sodium_sumo.dart';
import 'package:uuid/uuid.dart';

import '../../core/cloud/cloud_interfaces.dart';
import '../../core/crypto/crypto_service.dart';
import '../../core/storage/secure_store.dart';

/// This device's cryptographic identity.
///
/// * Ed25519 signing key: device identity; signs its registration statement
///   (and, in the multi-device enrollment flow, approval messages).
/// * X25519 key: lets an already-trusted device seal the vault key directly to
///   this device (crypto_box_seal) so a new device can be enrolled without the
///   server ever seeing the VEK. (Master-password enrollment is the default.)
///
/// Secret keys live in OS secure storage; only public keys are uploaded.
class DeviceIdentity {
  DeviceIdentity({required this.deviceId, required this.signing, required this.keyAgreement, required this.createdAt});

  final String deviceId;
  final KeyPair signing;
  final KeyPair keyAgreement;
  final DateTime createdAt;

  String get signPublicKeyB64 => base64.encode(signing.publicKey);
  String get kxPublicKeyB64 => base64.encode(keyAgreement.publicKey);

  /// Canonical registration statement bound to the account.
  Uint8List registrationStatement(String uid) => Uint8List.fromList(
    utf8.encode('citadel-device-registration:v1|$uid|$deviceId|$signPublicKeyB64|$kxPublicKeyB64'),
  );
}

class DeviceIdentityService {
  DeviceIdentityService(this.crypto, this.store);

  final CryptoService crypto;
  final SecureStore store;
  DeviceIdentity? _cached;
  Future<DeviceIdentity>? _loading;

  /// Loads or creates this device's identity. Concurrent first calls share one
  /// load, so two callers can never mint two different device ids.
  Future<DeviceIdentity> ensure() {
    final cached = _cached;
    if (cached != null) return Future.value(cached);
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  /// The stored device id, without creating one.
  Future<String?> existingDeviceId() async => _cached?.deviceId ?? await storedDeviceId(store);

  /// Reads the stored device id without crypto (background isolates).
  static Future<String?> storedDeviceId(SecureStore store) async {
    final raw = await store.read(SecureKeys.deviceIdentity);
    return raw == null ? null : (jsonDecode(raw) as Map<String, dynamic>)['deviceId'] as String?;
  }

  Future<DeviceIdentity> _load() async {
    final raw = await store.read(SecureKeys.deviceIdentity);
    if (raw != null) {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final signSk = base64.decode(j['signSk'] as String);
      final kxSk = base64.decode(j['kxSk'] as String);
      final id = DeviceIdentity(
        deviceId: j['deviceId'] as String,
        signing: KeyPair(publicKey: base64.decode(j['signPk'] as String), secretKey: crypto.keyFromBytes(signSk)),
        keyAgreement: KeyPair(publicKey: base64.decode(j['kxPk'] as String), secretKey: crypto.keyFromBytes(kxSk)),
        createdAt: DateTime.parse(j['createdAt'] as String),
      );
      signSk.fillRange(0, signSk.length, 0);
      kxSk.fillRange(0, kxSk.length, 0);
      return _cached = id;
    }
    final sign = crypto.signingKeyPair();
    final kx = crypto.keyAgreementKeyPair();
    final identity = DeviceIdentity(
      deviceId: const Uuid().v4(),
      signing: sign,
      keyAgreement: kx,
      createdAt: DateTime.now().toUtc(),
    );
    await store.write(
      SecureKeys.deviceIdentity,
      jsonEncode({
        'deviceId': identity.deviceId,
        'signPk': base64.encode(sign.publicKey),
        'signSk': sign.secretKey.runUnlockedSync(base64.encode),
        'kxPk': base64.encode(kx.publicKey),
        'kxSk': kx.secretKey.runUnlockedSync(base64.encode),
        'createdAt': identity.createdAt.toIso8601String(),
      }),
    );
    return _cached = identity;
  }

  Future<DeviceRecord> describe(String uid) async {
    final id = await ensure();
    final info = DeviceInfoPlugin();
    var name = 'This device';
    var model = '';
    var os = Platform.operatingSystemVersion;
    var platform = Platform.operatingSystem;
    try {
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        model = '${a.manufacturer} ${a.model}';
        name = model;
        os = 'Android ${a.version.release} (API ${a.version.sdkInt})';
        platform = 'android';
      } else if (Platform.isIOS) {
        final i = await info.iosInfo;
        model = i.utsname.machine;
        name = i.name;
        os = '${i.systemName} ${i.systemVersion}';
        platform = 'ios';
      }
    } catch (_) {}
    final signature = crypto.signDetached(id.registrationStatement(uid), id.signing.secretKey);
    final tag = await _hardwareTag(uid);
    return DeviceRecord(
      deviceId: id.deviceId,
      name: name,
      platform: platform,
      osVersion: os,
      model: model,
      createdAt: id.createdAt,
      lastActiveAt: DateTime.now(),
      signPublicKey: id.signPublicKeyB64,
      kxPublicKey: id.kxPublicKeyB64,
      registrationSignature: base64.encode(signature),
      hwTag: tag,
    );
  }

  /// SHA-256(account id | OS install id), base64. The raw OS id never leaves
  /// the device; the hash only matches within one account.
  Future<String?> _hardwareTag(String uid) async {
    try {
      String? source;
      if (Platform.isAndroid) {
        source = await const MethodChannel('app.citadel.vault/security').invokeMethod<String>('installTagSource');
      } else if (Platform.isIOS) {
        source = (await DeviceInfoPlugin().iosInfo).identifierForVendor;
      }
      if (source == null || source.isEmpty) return null;
      return base64.encode(hashing.sha256.convert(utf8.encode('citadel-device-tag:v1|$uid|$source')).bytes);
    } catch (_) {
      return null;
    }
  }

  /// Verifies a device's self-signature (shown as "verified" in the UI).
  bool verify(String uid, DeviceRecord d) {
    try {
      final stmt = utf8.encode('citadel-device-registration:v1|$uid|${d.deviceId}|${d.signPublicKey}|${d.kxPublicKey}');
      return crypto.verifyDetached(
        Uint8List.fromList(stmt),
        base64.decode(d.registrationSignature),
        base64.decode(d.signPublicKey),
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> forget() async {
    _cached?.signing.dispose();
    _cached?.keyAgreement.dispose();
    _cached = null;
    _loading = null;
    await store.delete(SecureKeys.deviceIdentity);
  }
}

/// Signs the session-binding statement the server verifies against this
/// device's registered public key (see backend `app/devices.py`).
Future<({int ts, String signature})> signSessionBind(
  CryptoService crypto,
  DeviceIdentity id,
  String uid, {
  DateTime? now,
}) async {
  final ts = (now ?? DateTime.now()).toUtc().millisecondsSinceEpoch ~/ 1000;
  final stmt = utf8.encode('citadel-session-bind:v1|$uid|${id.deviceId}|$ts');
  final sig = crypto.signDetached(Uint8List.fromList(stmt), id.signing.secretKey);
  return (ts: ts, signature: base64.encode(sig));
}

/// Revokes this device's earlier registrations: other, still-active entries
/// with the same hardware tag. Their identity keys were wiped (reinstall,
/// sign-out, account restore), so nothing can ever use them again. Returns
/// how many were retired.
Future<int> retireStaleRegistrations(RemoteVaultStore remote, String uid, DeviceRecord me) async {
  final tag = me.hwTag;
  if (tag == null) return 0;
  var retired = 0;
  for (final d in await remote.listDevices(uid)) {
    if (d.deviceId != me.deviceId && !d.revoked && d.hwTag == tag) {
      await remote.revokeDevice(uid, d.deviceId);
      retired++;
    }
  }
  return retired;
}
