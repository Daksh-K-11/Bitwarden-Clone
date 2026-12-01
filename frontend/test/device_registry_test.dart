import 'dart:convert';
import 'dart:typed_data';

import 'package:citadel/core/cloud/cloud_interfaces.dart';
import 'package:citadel/core/crypto/crypto_service.dart';
import 'package:citadel/core/storage/secure_store.dart';
import 'package:citadel/features/devices/device_identity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

import 'sync_engine_test.dart' show FakeRemote;
import 'unlock_service_test.dart' show MemoryStore;

DeviceRecord dev(String id, {String? tag, bool revoked = false}) => DeviceRecord(
  deviceId: id,
  name: 'Phone',
  platform: 'android',
  osVersion: '',
  model: 'Phone',
  createdAt: DateTime.utc(2026),
  lastActiveAt: DateTime.utc(2026),
  signPublicKey: '',
  kxPublicKey: '',
  registrationSignature: '',
  hwTag: tag,
  revoked: revoked,
);

void main() {
  late CryptoService crypto;
  setUpAll(() async => crypto = CryptoService(await SodiumSumoInit.init()));

  group('device identity', () {
    test('concurrent first calls share one identity (no duplicate ids)', () async {
      final store = MemoryStore();
      final service = DeviceIdentityService(crypto, store);
      final results = await Future.wait([service.ensure(), service.ensure(), service.ensure()]);
      expect(results.map((r) => r.deviceId).toSet(), hasLength(1));
      // A fresh service (next app start) reads the same stored identity.
      final again = await DeviceIdentityService(crypto, store).ensure();
      expect(again.deviceId, results.first.deviceId);
    });

    test('existingDeviceId never creates an identity', () async {
      final store = MemoryStore();
      final service = DeviceIdentityService(crypto, store);
      expect(await service.existingDeviceId(), isNull);
      expect(await store.read(SecureKeys.deviceIdentity), isNull);
      final id = (await service.ensure()).deviceId;
      expect(await DeviceIdentityService(crypto, store).existingDeviceId(), id);
    });

    test('forget clears the identity so the next one is new', () async {
      final store = MemoryStore();
      final service = DeviceIdentityService(crypto, store);
      final first = (await service.ensure()).deviceId;
      await service.forget();
      expect((await service.ensure()).deviceId, isNot(first));
    });
  });

  group('stale registrations', () {
    test('only active entries with the same hardware tag are retired', () async {
      final remote = FakeRemote();
      final me = dev('me', tag: 'T');
      for (final d in [
        me,
        dev('old-install', tag: 'T'),
        dev('older-install', tag: 'T'),
        dev('already-revoked', tag: 'T', revoked: true),
        dev('other-phone', tag: 'OTHER'),
        dev('legacy-untagged'),
      ]) {
        remote.devices[d.deviceId] = d;
      }

      final retired = await retireStaleRegistrations(remote, 'u', me);
      expect(retired, 2);
      final revoked = remote.devices.values.where((d) => d.revoked).map((d) => d.deviceId).toSet();
      expect(revoked, {'old-install', 'older-install', 'already-revoked'});
      expect(remote.devices['me']!.revoked, isFalse);
      expect(remote.devices['other-phone']!.revoked, isFalse);
      expect(remote.devices['legacy-untagged']!.revoked, isFalse);
    });

    test('an untagged device retires nothing', () async {
      final remote = FakeRemote();
      remote.devices['x'] = dev('x');
      expect(await retireStaleRegistrations(remote, 'u', dev('me')), 0);
      expect(remote.devices['x']!.revoked, isFalse);
    });
  });

  group('session binding proof', () {
    test('signs exactly the statement the server verifies', () async {
      final id = await DeviceIdentityService(crypto, MemoryStore()).ensure();
      final at = DateTime.utc(2026, 12, 1, 10, 0, 0);
      final proof = await signSessionBind(crypto, id, 'uid-123', now: at);
      expect(proof.ts, at.millisecondsSinceEpoch ~/ 1000, reason: 'unix seconds');
      // Must match backend app/devices.py bind_statement().
      final stmt = utf8.encode('citadel-session-bind:v1|uid-123|${id.deviceId}|${proof.ts}');
      final ok = crypto.verifyDetached(Uint8List.fromList(stmt), base64.decode(proof.signature), id.signing.publicKey);
      expect(ok, isTrue);
      final other = utf8.encode('citadel-session-bind:v1|someone-else|${id.deviceId}|${proof.ts}');
      expect(
        crypto.verifyDetached(Uint8List.fromList(other), base64.decode(proof.signature), id.signing.publicKey),
        isFalse,
      );
    });
  });
}
