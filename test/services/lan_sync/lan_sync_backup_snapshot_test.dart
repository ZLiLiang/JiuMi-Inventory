import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/backup/backup_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/backup/backup_archive_codec.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../../support/fake_clock.dart';
import '../../support/fake_lan_sync_support.dart';
import '../../support/test_database.dart';

void main() {
  group('GET /sync/backup-snapshot host endpoint', () {
    late TempFileTestDatabase tempHost;
    late TempFileTestDatabase tempClient;
    late FakeClock clockHost;
    late FakeClock clockClient;
    late InventoryService inventoryHost;
    late SyncPeerStore peerStoreHost;
    late SyncPeerStore peerStoreClient;
    late Directory snapshotTempRoot;
    late LanSyncServer serverHost;
    late LanSyncClient client;

    setUp(() async {
      clockHost = FakeClock(DateTime.utc(2026, 12, 20, 10, 0, 0));
      clockClient = FakeClock(DateTime.utc(2026, 12, 20, 10, 0, 0));

      tempHost = await createTempFileTestDatabase(
        deviceId: '11111111-1111-4111-8111-111111111111',
        clock: clockHost,
      );
      tempClient = await createTempFileTestDatabase(
        deviceId: '22222222-2222-4222-8222-222222222222',
        clock: clockClient,
      );
      await tempHost.db.listWarehouses();
      await tempClient.db.listWarehouses();

      inventoryHost = InventoryService(
        db: tempHost.db,
        deviceId: '11111111-1111-4111-8111-111111111111',
        clock: clockHost,
      );
      peerStoreHost = SyncPeerStore(
        filePath: p.join(tempHost.directory.path, 'sync_peers.json'),
      );
      peerStoreClient = SyncPeerStore(
        filePath: p.join(tempClient.directory.path, 'sync_peers.json'),
      );
      snapshotTempRoot = await Directory.systemTemp.createTemp(
        'jiumi_test_host_snap_root_',
      );

      serverHost = LanSyncServer(
        db: tempHost.db,
        deviceId: '11111111-1111-4111-8111-111111111111',
        deviceName: 'Windows-PC',
        peerStore: peerStoreHost,
        clock: clockHost,
        snapshotTempParentDir: snapshotTempRoot,
      );
      client = LanSyncClient(
        db: tempClient.db,
        deviceId: '22222222-2222-4222-8222-222222222222',
        deviceName: 'Android-Phone',
        peerStore: peerStoreClient,
        clock: clockClient,
      );
    });

    tearDown(() async {
      await serverHost.stop();
      await tempHost.dispose();
      await tempClient.dispose();
      if (await snapshotTempRoot.exists()) {
        await snapshotTempRoot.delete(recursive: true);
      }
    });

    Future<String> pairAndGetToken() async {
      final session = await serverHost.start(
        bindAddress: InternetAddress.loopbackIPv4,
        port: 0,
        advertisedHost: '127.0.0.1',
      );
      await client.syncWithPairCode(
        host: session.host,
        port: session.port,
        pairCode: session.pairCode,
      );
      final peers = await peerStoreClient.listPeers();
      return peers.first.pairToken;
    }

    test('enforces private IP (403), Bearer auth (401), and schemaVersion (400/409)', () async {
      final token = await pairAndGetToken();

      // 1. Public IP rejected with 403.
      final publicHandler = serverHost.buildHandler(
        remoteAddressResolver: (_) => InternetAddress('8.8.8.8'),
      );
      final forbiddenResp = await publicHandler(
        Request(
          'GET',
          Uri.parse(
            'http://127.0.0.1/sync/backup-snapshot?schemaVersion=${AppDatabase.currentSchemaVersion}',
          ),
          headers: {HttpHeaders.authorizationHeader: 'Bearer $token'},
        ),
      );
      expect(forbiddenResp.statusCode, HttpStatus.forbidden);

      final localHandler = serverHost.buildHandler(
        remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
      );

      // 2. Missing / invalid Bearer token rejected with 401.
      final unauthResp = await localHandler(
        Request(
          'GET',
          Uri.parse(
            'http://127.0.0.1/sync/backup-snapshot?schemaVersion=${AppDatabase.currentSchemaVersion}',
          ),
        ),
      );
      expect(unauthResp.statusCode, HttpStatus.unauthorized);

      final badTokenResp = await localHandler(
        Request(
          'GET',
          Uri.parse(
            'http://127.0.0.1/sync/backup-snapshot?schemaVersion=${AppDatabase.currentSchemaVersion}',
          ),
          headers: const {
            HttpHeaders.authorizationHeader: 'Bearer invalid-token',
          },
        ),
      );
      expect(badTokenResp.statusCode, HttpStatus.unauthorized);

      // 3. Missing schemaVersion rejected with 400.
      final missingSchemaResp = await localHandler(
        Request(
          'GET',
          Uri.parse('http://127.0.0.1/sync/backup-snapshot'),
          headers: {HttpHeaders.authorizationHeader: 'Bearer $token'},
        ),
      );
      expect(missingSchemaResp.statusCode, HttpStatus.badRequest);

      // 4. Mismatched schemaVersion rejected with 409.
      final mismatchResp = await localHandler(
        Request(
          'GET',
          Uri.parse(
            'http://127.0.0.1/sync/backup-snapshot?schemaVersion=${AppDatabase.currentSchemaVersion + 1}',
          ),
          headers: {HttpHeaders.authorizationHeader: 'Bearer $token'},
        ),
      );
      expect(mismatchResp.statusCode, HttpStatus.conflict);
      final mismatchJson =
          jsonDecode(await mismatchResp.readAsString()) as Map<String, dynamic>;
      expect(mismatchJson['error'], 'schema_version_mismatch');
      expect(mismatchJson['hostSchemaVersion'], AppDatabase.currentSchemaVersion);
      expect(
        mismatchJson['clientSchemaVersion'],
        AppDatabase.currentSchemaVersion + 1,
      );
    });

    test(
      'streams valid .jmbak archive with X-JiuMi-Host-Sync-Epoch and cleans up host temp dir',
      () async {
        await inventoryHost.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'HOST-SNAP-001',
          color: '黑',
          size: 'L',
          quantity: 12,
        );
        final token = await pairAndGetToken();
        final expectedEpoch = await peerStoreHost.getOrCreateHostSyncEpoch();

        final handler = serverHost.buildHandler(
          remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
        );
        final response = await handler(
          Request(
            'GET',
            Uri.parse(
              'http://127.0.0.1/sync/backup-snapshot?schemaVersion=${AppDatabase.currentSchemaVersion}',
            ),
            headers: {HttpHeaders.authorizationHeader: 'Bearer $token'},
          ),
        );

        expect(response.statusCode, HttpStatus.ok);
        expect(
          response.headers[LanSyncProtocol.hostSyncEpochHeader],
          expectedEpoch,
        );

        final bytes = await response.read().expand((chunk) => chunk).toList();
        expect(bytes, isNotEmpty);

        // Host temp snapshot directory must be cleaned up once streaming finishes.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(snapshotTempRoot.listSync(), isEmpty);

        // Verify streamed bytes form a valid .jmbak archive matching ADR 0002.
        final verifyFile = File(
          p.join(tempClient.directory.path, 'received.jmbak'),
        );
        await verifyFile.writeAsBytes(bytes, flush: true);
        final manifest = validateBackupArchiveSync(
          archivePath: verifyFile.path,
          appSchemaVersion: AppDatabase.currentSchemaVersion,
        );
        expect(manifest.schemaVersion, AppDatabase.currentSchemaVersion);
        expect(manifest.styleCount, 1);
        expect(manifest.skuCount, 1);
        expect(manifest.movementCount, 1);
      },
    );
  });

  group('Android remote .jmbak overwrite E2E', () {
    test(
      'downloadBackupSnapshot supports UDP discovery fallback when cached host port is unreachable',
      () async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 20, 11, 0, 0));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 20, 11, 0, 0));
        final tempHost = await createTempFileTestDatabase(
          deviceId: 'host-udp-1',
          clock: clockHost,
        );
        final tempClient = await createTempFileTestDatabase(
          deviceId: 'client-udp-1',
          clock: clockClient,
        );
        addTearDown(tempHost.dispose);
        addTearDown(tempClient.dispose);
        await tempHost.db.listWarehouses();
        await tempClient.db.listWarehouses();

        final bus = _InMemoryDiscoveryBus();
        final peerStoreHost = SyncPeerStore(
          filePath: p.join(tempHost.directory.path, 'sync_peers.json'),
        );
        final peerStoreClient = SyncPeerStore(
          filePath: p.join(tempClient.directory.path, 'sync_peers.json'),
        );
        final serverHost = LanSyncServer(
          db: tempHost.db,
          deviceId: 'host-udp-1',
          deviceName: 'Windows-PC',
          peerStore: peerStoreHost,
          clock: clockHost,
          discoveryTransport: bus.createEndpoint(),
        );
        final client = LanSyncClient(
          db: tempClient.db,
          deviceId: 'client-udp-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: bus.createEndpoint(),
          discoveryTimeout: const Duration(milliseconds: 200),
        );
        addTearDown(serverHost.stop);

        final firstSession = await serverHost.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );
        await client.syncWithPairCode(
          host: firstSession.host,
          port: firstSession.port,
          pairCode: firstSession.pairCode,
        );

        // Restart host on a different ephemeral port so cached port is unreachable.
        await serverHost.stop();
        final secondSession = await serverHost.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );
        expect(secondSession.port, isNot(firstSession.port));

        final rememberedPeer = (await peerStoreClient.listPeers()).first;
        final destPath = p.join(tempClient.directory.path, 'downloaded.jmbak');
        final downloaded = await client.downloadBackupSnapshot(
          rememberedPeer,
          destinationPath: destPath,
        );

        expect(downloaded.host, secondSession.host);
        expect(downloaded.port, secondSession.port);
        expect(
          downloaded.hostSyncEpoch,
          await peerStoreHost.getOrCreateHostSyncEpoch(),
        );
        expect(File(destPath).existsSync(), isTrue);
        final manifest = validateBackupArchiveSync(
          archivePath: destPath,
          appSchemaVersion: AppDatabase.currentSchemaVersion,
        );
        expect(manifest.schemaVersion, AppDatabase.currentSchemaVersion);
      },
    );

    test(
      'resolveRestoreConflictWithHostOverwrite creates pre-restore snapshot, replaces DB, preserves device.json & sync_peers.json, aligns epoch, and clears guard',
      () async {
        final clockHost = FakeClock(DateTime.utc(2026, 12, 20, 12, 0, 0));
        final clockClient = FakeClock(DateTime.utc(2026, 12, 20, 12, 0, 0));
        final hostRoot = await Directory.systemTemp.createTemp('jiumi_e2e_host_');
        final clientRoot =
            await Directory.systemTemp.createTemp('jiumi_e2e_client_');
        addTearDown(() async {
          if (await hostRoot.exists()) await hostRoot.delete(recursive: true);
          if (await clientRoot.exists()) {
            await clientRoot.delete(recursive: true);
          }
        });

        final hostLayout = _buildLayout(hostRoot.path);
        final clientLayout = _buildLayout(clientRoot.path);

        var activeHostDb = AppDatabase.forFile(
          File(hostLayout.databasePath),
          deviceId: 'host-overwrite-1',
          clock: clockHost,
        );
        var activeClientDb = AppDatabase.forFile(
          File(clientLayout.databasePath),
          deviceId: 'client-overwrite-1',
          clock: clockClient,
        );
        addTearDown(() async {
          await activeHostDb.close();
          await activeClientDb.close();
        });
        await activeHostDb.listWarehouses();
        await activeClientDb.listWarehouses();

        // Persist device.json on Android to verify strict preservation.
        final deviceJsonFile = File(clientLayout.deviceJsonPath);
        await deviceJsonFile.parent.create(recursive: true);
        const originalDeviceJson = '{"device_id":"client-overwrite-1"}';
        await deviceJsonFile.writeAsString(originalDeviceJson, flush: true);

        final peerStoreHost = SyncPeerStore(
          filePath: hostLayout.syncPeersJsonPath,
        );
        final peerStoreClient = SyncPeerStore(
          filePath: clientLayout.syncPeersJsonPath,
        );

        final hostBackupService = BackupRestoreService(
          layout: hostLayout,
          platformIO: const DartPlatformIO(),
          clock: clockHost,
          getDatabase: () => activeHostDb,
          openDatabase: (file) async => AppDatabase.forFile(
            file,
            deviceId: 'host-overwrite-1',
            clock: clockHost,
          ),
          onDatabaseReplaced: (newDb) async {
            activeHostDb = newDb;
          },
        );

        var defaultLocalRestoreHookCalled = false;
        final clientBackupService = BackupRestoreService(
          layout: clientLayout,
          platformIO: const DartPlatformIO(),
          clock: clockClient,
          getDatabase: () => activeClientDb,
          openDatabase: (file) async => AppDatabase.forFile(
            file,
            deviceId: 'client-overwrite-1',
            clock: clockClient,
          ),
          onRestoreCompleted: () async {
            defaultLocalRestoreHookCalled = true;
          },
          onDatabaseReplaced: (newDb) async {
            activeClientDb = newDb;
          },
        );

        var hostSync = LanSyncService(
          db: activeHostDb,
          deviceId: 'host-overwrite-1',
          deviceName: 'Windows-PC',
          peerStore: peerStoreHost,
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
          backupSnapshotProducer: (outPath) async {
            await hostBackupService.createBackupArchiveToPath(outPath);
          },
        );
        var clientSync = LanSyncService(
          db: activeClientDb,
          deviceId: 'client-overwrite-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(() async {
          await hostSync.dispose();
          await clientSync.dispose();
        });

        // 1. Seed initial shared state and pair.
        final inventoryHost = InventoryService(
          db: activeHostDb,
          deviceId: 'host-overwrite-1',
          clock: clockHost,
        );
        await inventoryHost.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'SHARED-V1',
          color: '白',
          size: 'M',
          quantity: 5,
        );
        final v1BackupPath = p.join(hostRoot.path, 'v1.jmbak');
        await hostBackupService.createBackupArchiveToPath(v1BackupPath);

        final session1 = await hostSync.startHost();
        await clientSync.syncWithPairCode(
          host: session1.host,
          port: session1.port,
          pairCode: session1.pairCode,
        );

        // 2. Phone adds local-only stock; Host restores v1 and rotates epoch.
        final inventoryClient = InventoryService(
          db: activeClientDb,
          deviceId: 'client-overwrite-1',
          clock: clockClient,
        );
        await inventoryClient.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'PHONE-ONLY-BEFORE-OVERWRITE',
          color: '蓝',
          size: 'XL',
          quantity: 9,
        );

        await hostSync.stopHost();
        await hostBackupService.restoreFromBackup(v1BackupPath);
        final rotatedHostEpoch = await peerStoreHost.rotateHostSyncEpoch();
        await hostSync.dispose();
        hostSync = LanSyncService(
          db: activeHostDb,
          deviceId: 'host-overwrite-1',
          deviceName: 'Windows-PC',
          peerStore: peerStoreHost,
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
          backupSnapshotProducer: (outPath) async {
            await hostBackupService.createBackupArchiveToPath(outPath);
          },
        );
        final session2 = await hostSync.startHost();

        // Update peer's port in client store to session2 and trigger conflict guard.
        final oldPeer = (await peerStoreClient.listPeers()).first;
        final updatedPeer = SyncPeerRecord(
          peerDeviceId: oldPeer.peerDeviceId,
          displayName: oldPeer.displayName,
          lastHost: session2.host,
          lastPort: session2.port,
          pairToken: oldPeer.pairToken,
          tokenExpiresAtUtc: oldPeer.tokenExpiresAtUtc,
          lastSyncedAtUtc: oldPeer.lastSyncedAtUtc,
          lastPeerSyncEpoch: oldPeer.lastPeerSyncEpoch,
        );
        await peerStoreClient.upsertPeer(updatedPeer);

        await expectLater(
          () => clientSync.syncWithPeer(updatedPeer),
          throwsA(
            isA<LanSyncException>().having(
              (e) => e.code,
              'code',
              LanSyncErrorCode.restoreConflictGuardActive,
            ),
          ),
        );
        expect(await clientSync.getRestoreConflictGuard(), isNotNull);

        // 3. Execute remote overwrite from host.
        final result = await clientSync.resolveRestoreConflictWithHostOverwrite(
          peer: updatedPeer,
          backupRestoreService: clientBackupService,
        );

        expect(result.preRestoreBackupPath, isNotNull);
        expect(File(result.preRestoreBackupPath!).existsSync(), isTrue);
        expect(defaultLocalRestoreHookCalled, isFalse);

        // 4. Verify Android DB now matches host v1 (PHONE-ONLY removed).
        final reloadedClientInventory = InventoryService(
          db: activeClientDb,
          deviceId: 'client-overwrite-1',
          clock: clockClient,
        );
        final clientStyles = await reloadedClientInventory
            .listWarehouseInventory(warehouseId: WarehouseIds.warehouseA);
        expect(
          clientStyles.map((s) => s.style.itemCode).toList(),
          ['SHARED-V1'],
        );

        // 5. Verify device.json & sync_peers.json preserved, epoch aligned, guard cleared.
        expect(await deviceJsonFile.readAsString(), originalDeviceJson);
        final peerAfter = await peerStoreClient.findPeer(updatedPeer.peerDeviceId);
        expect(peerAfter, isNotNull);
        expect(peerAfter!.lastPeerSyncEpoch, rotatedHostEpoch);
        expect(await peerStoreClient.getRestoreConflictGuard(), isNull);

        // 6. Verify subsequent normal syncWithPeer succeeds without conflict.
        await clientSync.dispose();
        clientSync = LanSyncService(
          db: activeClientDb,
          deviceId: 'client-overwrite-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final postOverwriteSync = await clientSync.syncWithPeer(peerAfter);
        expect(postOverwriteSync.peerDeviceId, updatedPeer.peerDeviceId);
      },
    );

    test(
      'corrupted snapshot download fails validation and leaves original DB and conflict guard intact',
      () async {
        final clockClient = FakeClock(DateTime.utc(2026, 12, 20, 13, 0, 0));
        final clientRoot =
            await Directory.systemTemp.createTemp('jiumi_e2e_corrupt_');
        addTearDown(() async {
          if (await clientRoot.exists()) {
            await clientRoot.delete(recursive: true);
          }
        });
        final clientLayout = _buildLayout(clientRoot.path);
        var activeClientDb = AppDatabase.forFile(
          File(clientLayout.databasePath),
          deviceId: 'client-corrupt-1',
          clock: clockClient,
        );
        addTearDown(() async => activeClientDb.close());
        await activeClientDb.listWarehouses();

        final inventoryClient = InventoryService(
          db: activeClientDb,
          deviceId: 'client-corrupt-1',
          clock: clockClient,
        );
        await inventoryClient.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'KEEP-SAFE-001',
          color: '黑',
          size: 'M',
          quantity: 7,
        );

        // Spin up a rogue local server returning corrupted bytes on /sync/backup-snapshot.
        final fakeHostServer = await shelf_io.serve(
          (Request req) {
            if (req.url.path == 'sync/backup-snapshot') {
              return Response.ok(
                utf8.encode('NOT-A-VALID-ZIP-ARCHIVE'),
                headers: const {
                  HttpHeaders.contentTypeHeader: 'application/octet-stream',
                  LanSyncProtocol.hostSyncEpochHeader: 'epoch-new-999',
                },
              );
            }
            return Response.notFound('not found');
          },
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => fakeHostServer.close(force: true));

        final peerStoreClient = SyncPeerStore(
          filePath: clientLayout.syncPeersJsonPath,
        );
        final peer = SyncPeerRecord(
          peerDeviceId: 'host-corrupt-1',
          displayName: 'Windows-PC',
          lastHost: '127.0.0.1',
          lastPort: fakeHostServer.port,
          pairToken: 'valid-token',
          tokenExpiresAtUtc: clockClient.nowUtcEpochMs() + 100000,
          lastPeerSyncEpoch: 'epoch-old-111',
        );
        await peerStoreClient.upsertPeer(peer);
        await peerStoreClient.setRestoreConflictGuard(
          SyncRestoreConflictGuard(
            reason: SyncRestoreConflictReason.hostEpochMismatch,
            detectedAtUtc: clockClient.nowUtcEpochMs(),
            peerDeviceId: peer.peerDeviceId,
            peerName: peer.displayName,
            expectedEpoch: 'epoch-old-111',
            observedHostEpoch: 'epoch-new-999',
          ),
        );

        final clientBackupService = BackupRestoreService(
          layout: clientLayout,
          platformIO: const DartPlatformIO(),
          clock: clockClient,
          getDatabase: () => activeClientDb,
          openDatabase: (file) async => AppDatabase.forFile(
            file,
            deviceId: 'client-corrupt-1',
            clock: clockClient,
          ),
          onDatabaseReplaced: (newDb) async {
            activeClientDb = newDb;
          },
        );
        final clientSync = LanSyncService(
          db: activeClientDb,
          deviceId: 'client-corrupt-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(clientSync.dispose);

        await expectLater(
          () => clientSync.resolveRestoreConflictWithHostOverwrite(
            peer: peer,
            backupRestoreService: clientBackupService,
          ),
          throwsA(isA<BackupException>()),
        );

        // Original DB data and conflict guard must remain intact.
        final stylesAfter = await inventoryClient.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(stylesAfter.map((s) => s.style.itemCode), ['KEEP-SAFE-001']);
        final guardAfter = await peerStoreClient.getRestoreConflictGuard();
        expect(guardAfter, isNotNull);
        expect(guardAfter!.reason, SyncRestoreConflictReason.hostEpochMismatch);
        final peerAfter = await peerStoreClient.findPeer(peer.peerDeviceId);
        expect(peerAfter!.lastPeerSyncEpoch, 'epoch-old-111');
      },
    );
  });
}

StorageLayout _buildLayout(String rootPath) {
  final dataDir = p.join(rootPath, 'data');
  final backupsDir = p.join(dataDir, 'backups');
  return StorageLayout(
    mode: StorageMode.androidPrivate,
    rootDir: rootPath,
    dataDir: dataDir,
    databasePath: p.join(dataDir, 'inventory.sqlite'),
    deviceJsonPath: p.join(dataDir, 'device.json'),
    syncPeersJsonPath: p.join(dataDir, 'sync_peers.json'),
    exportPrefsJsonPath: p.join(dataDir, 'export_prefs.json'),
    updatePrefsJsonPath: p.join(dataDir, 'update_prefs.json'),
    backupsDir: backupsDir,
    autoBackupsDir: p.join(backupsDir, 'auto'),
    preRestoreBackupsDir: p.join(backupsDir, 'pre-restore'),
    preMigrationBackupsDir: p.join(backupsDir, 'pre-migration'),
    exportCacheDir: p.join(dataDir, 'export_cache'),
    backupCacheDir: p.join(dataDir, 'backup_cache'),
    updatesCacheDir: p.join(dataDir, 'updates_cache'),
  );
}

class _InMemoryDiscoveryBus {
  final Map<String, LanDiscoveryAnnouncement> _hosts = {};

  LanDiscoveryTransport createEndpoint() => _InMemoryDiscoveryEndpoint(this);
}

class _InMemoryDiscoveryEndpoint implements LanDiscoveryTransport {
  _InMemoryDiscoveryEndpoint(this._bus);

  final _InMemoryDiscoveryBus _bus;
  String? _registeredDeviceId;

  @override
  bool get isResponderRunning => _registeredDeviceId != null;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {
    _registeredDeviceId = hostInfo.deviceId;
    _bus._hosts[hostInfo.deviceId] = LanDiscoveryAnnouncement(
      deviceId: hostInfo.deviceId,
      deviceName: hostInfo.deviceName,
      host: hostInfo.host ?? '127.0.0.1',
      port: hostInfo.port,
      protocolVersion: hostInfo.protocolVersion,
    );
  }

  @override
  Future<void> stopResponder() async {
    final id = _registeredDeviceId;
    _registeredDeviceId = null;
    if (id != null) {
      _bus._hosts.remove(id);
    }
  }

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  }) async {
    return _bus._hosts[targetDeviceId];
  }
}
