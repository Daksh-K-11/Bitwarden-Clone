import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:sodium/sodium_sumo.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/cloud/cloud_bootstrap.dart';
import '../../core/cloud/firestore_remote_store.dart';
import '../../core/config/app_paths.dart';
import '../../core/crypto/crypto_service.dart';
import '../../core/crypto/key_hierarchy.dart';
import '../../core/db/database.dart';
import '../../core/storage/secure_store.dart';
import '../../core/util/log.dart';
import '../devices/device_identity.dart';
import '../vault/data/record_codec.dart';
import 'sync_engine.dart';

const _taskName = 'citadel.backgroundSync';
const _periodicName = 'citadel.sync.periodic';
const _flushName = 'citadel.sync.flush';

/// Set by the foreground sync when it starts; background runs skip while a
/// foreground run is recent (overlap is safe, just wasteful).
const kForegroundSyncAtKey = 'sync.foregroundAt';

/// Android background sync while the vault is locked.
///
/// * Hourly (network + battery-not-low constraints) and once, as soon as the
///   network is available, after the app closes with changes still queued.
/// * Uses only what is available without the master password: the database
///   key and the cloud session. It never decrypts anything; downloaded
///   changes wait, encrypted, until the next unlock (see
///   [SyncEngine.runLocked]).
abstract final class BackgroundSync {
  static bool _initialised = false;

  static bool get _supported => Platform.isAndroid;

  static Future<void> _init() async {
    if (_initialised) return;
    await Workmanager().initialize(citadelBackgroundDispatcher);
    _initialised = true;
  }

  /// Idempotent: keeps the existing schedule.
  static Future<void> ensureScheduled() async {
    if (!_supported) return;
    try {
      await _init();
      await Workmanager().registerPeriodicTask(
        _periodicName,
        _taskName,
        frequency: const Duration(hours: 1),
        constraints: Constraints(networkType: NetworkType.connected, requiresBatteryNotLow: true),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );
    } catch (e) {
      Log.w('bgsync', 'Could not schedule (${e.runtimeType})');
    }
  }

  /// Uploads queued changes as soon as the device is online, even if the app
  /// has been closed by then.
  static Future<void> flushIfPending(AppDatabase db) async {
    if (!_supported) return;
    try {
      if (await db.dirtyCount() == 0) return;
      await _init();
      await Workmanager().registerOneOffTask(
        _flushName,
        _taskName,
        initialDelay: const Duration(seconds: 20),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingWorkPolicy.replace,
      );
    } catch (e) {
      Log.w('bgsync', 'Could not queue upload (${e.runtimeType})');
    }
  }

  /// Called when local vault data is wiped (sign-out, revoke, delete).
  static Future<void> cancel() async {
    if (!_supported) return;
    try {
      await _init();
      await Workmanager().cancelAll();
    } catch (_) {}
  }
}

@pragma('vm:entry-point')
void citadelBackgroundDispatcher() {
  Workmanager().executeTask((task, _) async {
    try {
      await runBackgroundSync();
    } catch (e) {
      Log.w('bgsync', 'Background sync failed (${e.runtimeType})');
    }
    // Never ask WorkManager to retry: the next scheduled run will.
    return true;
  });
}

/// One locked-mode sync pass. Returns silently when there is nothing to do or
/// the device is not set up for cloud sync.
Future<void> runBackgroundSync() async {
  final store = SecureStore();
  final dbKey = await store.read(SecureKeys.databaseKey);
  final rawMaterial = await store.read(SecureKeys.vaultMaterial);
  final boundUid = await store.read(SecureKeys.boundUid);
  final deviceId = await DeviceIdentityService.storedDeviceId(store);
  if (dbKey == null || rawMaterial == null || boundUid == null || deviceId == null) return;

  if (Firebase.apps.isEmpty) {
    final cloud = await initCloud();
    if (!cloud.firebaseReady) return;
  }
  final auth = FirebaseAuth.instance;
  final user =
      auth.currentUser ??
      await auth.authStateChanges().first.timeout(const Duration(seconds: 10), onTimeout: () => null);
  if (user == null || user.uid != boundUid) return;

  final paths = await AppPaths.resolve();
  final db = AppDatabase.open(paths.database, dbKey);
  try {
    final fg = DateTime.tryParse(await db.getValue(kForegroundSyncAtKey) ?? '');
    if (fg != null && DateTime.now().toUtc().difference(fg) < const Duration(minutes: 2)) return;

    final engine = SyncEngine(
      db: db,
      remote: FirestoreRemoteVaultStore(FirebaseFirestore.instance),
      codec: RecordCodec(CryptoService(await SodiumSumoInit.init())),
      deviceId: deviceId,
      onRemoteMaterial: (_) async {},
    );
    final report = await engine.runLocked(uid: user.uid, localMaterial: VaultKeyMaterial.decode(rawMaterial));
    Log.d('bgsync', 'staged ${report.pulled}, uploaded ${report.pushed}');
  } finally {
    await db.close();
  }
}
