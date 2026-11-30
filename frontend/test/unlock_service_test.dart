import 'package:citadel/core/crypto/crypto_exceptions.dart';
import 'package:citadel/core/crypto/crypto_service.dart';
import 'package:citadel/core/crypto/key_hierarchy.dart';
import 'package:citadel/core/platform/platform_security.dart';
import 'package:citadel/core/storage/secure_store.dart';
import 'package:citadel/features/session/unlock_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

/// In-memory secure storage for tests.
class MemoryStore extends SecureStore {
  final _m = <String, String>{};
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
  @override
  Future<void> delete(String key) async => _m.remove(key);
  @override
  Future<bool> contains(String key) async => _m.containsKey(key);
  @override
  Future<void> wipeAll() async => _m.clear();
}

void main() {
  late CryptoService crypto;
  setUpAll(() async => crypto = CryptoService(await SodiumSumoInit.init()));

  test('app PIN: enable, unlock, wrong PIN, lockout after 5 tries', () async {
    final h = KeyHierarchy(crypto);
    final store = MemoryStore();
    final svc = UnlockService(crypto: crypto, hierarchy: h, store: store, platform: PlatformSecurity());
    final (material, keys) = await h.createVault(vaultId: 'pin-vault', masterPassword: 'pin test master pw');

    await svc.enablePin(keys, '482916');
    expect((await svc.options()).pin, isTrue);

    final unlocked = await svc.unlockWithPin(material, '482916');
    expect(unlocked.vek == keys.vek, isTrue);

    for (var i = 0; i < UnlockService.maxPinAttempts - 1; i++) {
      await expectLater(svc.unlockWithPin(material, '000000'), throwsA(isA<DecryptionFailedException>()));
    }
    await expectLater(svc.unlockWithPin(material, '000000'), throwsA(isA<PinDisabledException>()));
    expect((await svc.options()).pin, isFalse);
  });

  test('PIN format is validated', () async {
    final h = KeyHierarchy(crypto);
    final svc = UnlockService(crypto: crypto, hierarchy: h, store: MemoryStore(), platform: PlatformSecurity());
    final (_, keys) = await h.createVault(vaultId: 'v', masterPassword: 'pin test master pw');
    expect(() => svc.enablePin(keys, '12'), throwsArgumentError);
    expect(() => svc.enablePin(keys, 'abcd'), throwsArgumentError);
  });
}
