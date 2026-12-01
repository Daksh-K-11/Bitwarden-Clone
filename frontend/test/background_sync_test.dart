import 'package:citadel/core/cloud/cloud_interfaces.dart';
import 'package:citadel/core/crypto/crypto_service.dart';
import 'package:citadel/core/crypto/key_hierarchy.dart';
import 'package:citadel/core/db/database.dart';
import 'package:citadel/features/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';

import 'sync_engine_test.dart' show Device, FakeRemote, item;

DeviceRecord registered(String id) => DeviceRecord(
  deviceId: id,
  name: id,
  platform: 'test',
  osVersion: '',
  model: '',
  createdAt: DateTime.utc(2026),
  lastActiveAt: DateTime.utc(2026),
  signPublicKey: '',
  kxPublicKey: '',
  registrationSignature: '',
);

void main() {
  late CryptoService crypto;
  late FakeRemote remote;
  late Device a;
  late Device b;

  setUpAll(() async => crypto = CryptoService(await SodiumSumoInit.init()));

  setUp(() async {
    remote = FakeRemote();
    final (material, keys) = await KeyHierarchy(
      crypto,
    ).createVault(vaultId: 'vault', masterPassword: 'background sync test');
    remote.material = material;
    a = Device('A', crypto, remote, keys, material);
    b = Device('B', crypto, remote, keys, material);
    remote.devices['A'] = registered('A');
    remote.devices['B'] = registered('B');
  });

  Future<SyncReport> lockedSync(Device d) => d.engine.runLocked(uid: 'u', localMaterial: d.material);

  group('locked (background) sync', () {
    test('uploads queued edits and stages incoming changes without decrypting', () async {
      await a.repo.saveItem(a.keys, item('1', 'Shared'));
      await a.sync();
      await b.sync();

      await a.repo.saveItem(a.keys, item('2', 'From A'));
      await a.sync();
      await b.repo.saveItem(b.keys, item('3', 'From B'));

      final r = await lockedSync(b);
      expect(r.pushed, 1);
      expect(remote.records.containsKey('3'), isTrue, reason: 'edit uploaded while locked');
      expect((await b.db.inbox()).map((x) => x.id), ['2']);
      expect((await b.load()).items.containsKey('2'), isFalse, reason: 'staged, not yet trusted');

      final unlocked = await b.sync();
      expect(unlocked.pulled, greaterThanOrEqualTo(1));
      expect((await b.load()).items['2']!.name, 'From A');
      expect(await b.db.inbox(), isEmpty);
    });

    test('a tampered staged change is rejected at unlock', () async {
      await a.repo.saveItem(a.keys, item('1', 'Real'));
      await a.sync();
      await b.sync();
      remote.records['evil'] = RemoteRecord(
        id: 'evil',
        kind: RecordKind.item,
        payload: crypto.randomBytes(120),
        revision: 1,
        deleted: false,
        keyGeneration: 1,
        serverUpdatedAt: DateTime.utc(2031),
        deviceId: 'attacker',
      );

      await lockedSync(b);
      expect(await b.db.inboxHas('evil'), isTrue);

      final report = await b.sync();
      expect(report.failedRecords, 1);
      expect((await b.load()).items.containsKey('evil'), isFalse);
      expect(await b.db.inbox(), isEmpty);
    });

    test('conflicts wait for the unlocked sync instead of overwriting', () async {
      await a.repo.saveItem(a.keys, item('1', 'original'));
      await a.sync();
      await b.sync();
      await a.edit('1', 'edited on A');
      await a.sync();
      await b.edit('1', 'edited on B');

      await lockedSync(b);
      final serverCopy = a.codec.decryptItem(a.keys, '1', remote.records['1']!.payload!);
      expect(serverCopy.name, 'edited on A', reason: 'locked sync must not push over a newer remote');
      expect(await b.db.dirtyCount(), 1);

      final report = await b.sync();
      expect(report.conflicts, 1);
      expect((await b.load()).items['1']!.name, 'edited on A');
      expect(await b.db.select(b.db.syncConflicts).get(), hasLength(1), reason: "B's edit is preserved");
    });

    test('a revoked device does nothing in the background', () async {
      await b.repo.saveItem(b.keys, item('1', 'queued'));
      await remote.revokeDevice('u', 'B');
      final r = await lockedSync(b);
      expect(r.pushed, 0);
      expect(remote.records, isEmpty);
    });

    test('rotated vault key stops background sync', () async {
      await b.repo.saveItem(b.keys, item('1', 'queued'));
      final m = remote.material!;
      remote.material = VaultKeyMaterial.fromJson({...m.toJson(), 'keyGeneration': m.keyGeneration + 1});
      final r = await lockedSync(b);
      expect(r.pushed, 0);
    });
  });

  group('tombstone garbage collection', () {
    test('a long-offline device drops items deleted and collected meanwhile', () async {
      await a.repo.saveItem(a.keys, item('1', 'will be deleted'));
      await a.repo.saveItem(a.keys, item('2', 'stays'));
      await a.sync();
      await b.sync();
      await b.repo.saveItem(b.keys, item('3', 'offline work'));

      await a.repo.deletePermanently(['1']);
      await a.sync();
      remote.records.remove('1'); // server GC removed the tombstone
      await b.db.setValue(
        SyncKeys.lastSyncAt,
        DateTime.now().toUtc().subtract(const Duration(days: 200)).toIso8601String(),
      );

      await b.sync();
      final items = (await b.load()).items;
      expect(items.containsKey('1'), isFalse);
      expect(items['2']!.name, 'stays');
      expect(items['3']!.name, 'offline work', reason: 'unsynced local work is kept');
      expect(remote.records.containsKey('3'), isTrue);
    });

    test('background sync leaves a stale device to the full foreground re-sync', () async {
      await a.repo.saveItem(a.keys, item('1', 'x'));
      await a.sync();
      await b.sync();
      final old = DateTime.now().toUtc().subtract(const Duration(days: 200)).toIso8601String();
      await b.db.setValue(SyncKeys.lastSyncAt, old);
      await lockedSync(b);
      expect(await b.db.getValue(SyncKeys.lastSyncAt), old, reason: 'must not hide the staleness');
    });
  });
}
