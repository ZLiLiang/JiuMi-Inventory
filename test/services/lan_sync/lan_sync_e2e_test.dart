import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_merge_engine.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

void main() {
  late TempFileTestDatabase tempA;
  late TempFileTestDatabase tempB;
  late FakeClock clockA;
  late FakeClock clockB;
  late InventoryService inventoryA;
  late InventoryService inventoryB;
  late SyncPeerStore peerStoreA;
  late SyncPeerStore peerStoreB;
  late LanSyncServer serverA;
  late LanSyncClient clientB;

  setUp(() async {
    clockA = FakeClock(DateTime.utc(2026, 12, 15, 10, 0, 0));
    clockB = FakeClock(DateTime.utc(2026, 12, 15, 10, 0, 0));

    tempA = await createTempFileTestDatabase(
      deviceId: '11111111-1111-4111-8111-111111111111',
      clock: clockA,
    );
    tempB = await createTempFileTestDatabase(
      deviceId: '22222222-2222-4222-8222-222222222222',
      clock: clockB,
    );

    await tempA.db.listWarehouses();
    await tempB.db.listWarehouses();

    inventoryA = InventoryService(
      db: tempA.db,
      deviceId: '11111111-1111-4111-8111-111111111111',
      clock: clockA,
    );
    inventoryB = InventoryService(
      db: tempB.db,
      deviceId: '22222222-2222-4222-8222-222222222222',
      clock: clockB,
    );

    peerStoreA = SyncPeerStore(
      filePath: p.join(tempA.directory.path, 'sync_peers.json'),
    );
    peerStoreB = SyncPeerStore(
      filePath: p.join(tempB.directory.path, 'sync_peers.json'),
    );

    serverA = LanSyncServer(
      db: tempA.db,
      deviceId: '11111111-1111-4111-8111-111111111111',
      deviceName: 'Windows-PC',
      peerStore: peerStoreA,
      clock: clockA,
    );

    clientB = LanSyncClient(
      db: tempB.db,
      deviceId: '22222222-2222-4222-8222-222222222222',
      deviceName: 'Android-Phone',
      peerStore: peerStoreB,
      clock: clockB,
    );
  });

  tearDown(() async {
    await serverA.stop();
    await tempA.dispose();
    await tempB.dispose();
  });

  group('LanSyncServer security & protocol guards', () {
    test('returns 403 for non-private remote IP addresses', () async {
      final handler = serverA.buildHandler(
        remoteAddressResolver: (_) => InternetAddress('8.8.8.8'),
      );
      final response = await handler(
        Request(
          'POST',
          Uri.parse('http://localhost/sync/handshake'),
          body: jsonEncode({
            'peerDeviceId': '22222222-2222-4222-8222-222222222222',
            'peerName': 'Phone',
            'pairCode': '123456',
          }),
        ),
      );
      expect(response.statusCode, 403);
    });

    test('returns 401 for wrong pair code, expired token, or missing auth',
        () async {
      final session = await serverA.start(
        bindAddress: InternetAddress.loopbackIPv4,
        advertisedHost: '127.0.0.1',
      );

      // Wrong 6-digit pair code
      final wrongCode = session.pairCode == '000000' ? '999999' : '000000';
      await expectLater(
        () => clientB.syncWithPairCode(
          host: '127.0.0.1',
          port: session.port,
          pairCode: wrongCode,
        ),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.code,
            'code',
            LanSyncErrorCode.unauthorized,
          ),
        ),
      );

      // Pair once cleanly to get a token, then expire it on server clock.
      await clientB.syncWithPairCode(
        host: '127.0.0.1',
        port: session.port,
        pairCode: session.pairCode,
      );
      final peers = await peerStoreB.listPeers();
      expect(peers, hasLength(1));

      clockA.advance(const Duration(days: 366));
      await expectLater(
        () => clientB.syncWithPeer(peers.first),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.code,
            'code',
            LanSyncErrorCode.unauthorized,
          ),
        ),
      );

      // Missing bearer header on /sync/exchange returns 401.
      final handler = serverA.buildHandler(
        remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
      );
      final unauthExchange = await handler(
        Request(
          'POST',
          Uri.parse('http://127.0.0.1/sync/exchange'),
          body: '{}',
        ),
      );
      expect(unauthExchange.statusCode, 401);
    });

    test('returns 409 when schemaVersion mismatches', () async {
      final session = await serverA.start(
        bindAddress: InternetAddress.loopbackIPv4,
        advertisedHost: '127.0.0.1',
      );
      // Pair first to obtain a valid token.
      await clientB.syncWithPairCode(
        host: '127.0.0.1',
        port: session.port,
        pairCode: session.pairCode,
      );
      final peer = (await peerStoreB.listPeers()).first;

      final engineB = LanSyncMergeEngine(
        db: tempB.db,
        deviceId: '22222222-2222-4222-8222-222222222222',
        clock: clockB,
      );
      final snapJson = (await engineB.exportSnapshot()).toJson();
      snapJson['schemaVersion'] = 999;

      final httpClient = HttpClient();
      try {
        final req = await httpClient.postUrl(
          Uri.parse('http://127.0.0.1:${session.port}/sync/exchange'),
        );
        req.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/json; charset=utf-8',
        );
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer ${peer.pairToken}',
        );
        req.add(utf8.encode(jsonEncode(snapJson)));
        final resp = await req.close();
        final respBody = await resp.transform(utf8.decoder).join();
        expect(resp.statusCode, 409);
        expect(respBody, contains('升级'));
      } finally {
        httpClient.close(force: true);
      }
    });
  });

  group('End-to-end loopback HTTP sync across two file-backed databases', () {
    test('covers concurrent edits, duplicate keys, soft delete/restore, warehouse LWW, peer persistence & reconnect',
        () async {
      final session = await serverA.start(
        bindAddress: InternetAddress.loopbackIPv4,
        advertisedHost: '127.0.0.1',
      );

      // 1) Initial shared SKU on A, synced via 6-digit pair code to B.
      final sharedSku = await inventoryA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: '1001',
        color: '黑色',
        size: 'M',
        quantity: 10,
      );
      final firstSummary = await clientB.syncWithPairCode(
        host: '127.0.0.1',
        port: session.port,
        pairCode: session.pairCode,
      );
      expect(firstSummary.peerName, 'Windows-PC');
      expect(firstSummary.receivedCount, greaterThan(0));

      // Verify sync_peers.json was written outside SQLite.
      final peerFileB = File(p.join(tempB.directory.path, 'sync_peers.json'));
      expect(await peerFileB.exists(), isTrue);
      final rememberedPeers = await peerStoreB.listPeers();
      expect(rememberedPeers, hasLength(1));
      expect(rememberedPeers.first.displayName, 'Windows-PC');

      // 2) Concurrent offline edits on shared SKU (1001 / 黑色 / M):
      // A: +5, B: -2 => expected final = 13.
      clockA.advance(const Duration(minutes: 1));
      await inventoryA.stepSkuQuantity(skuId: sharedSku.skuId, step: 5);
      clockB.advance(const Duration(minutes: 1));
      await inventoryB.stepSkuQuantity(skuId: sharedSku.skuId, step: -2);

      // 3) Offline duplicate normalized style & SKU creation (different UUIDs):
      // A creates 6112 / 白色 / L (+4); B creates " 6112 " / " 白色 " / "l" (+6) => expected 10.
      await inventoryA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: '6112',
        color: '白色',
        size: 'L',
        quantity: 4,
      );
      clockB.advance(const Duration(seconds: 30));
      await inventoryB.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: ' 6112 ',
        color: ' 白色 ',
        size: 'l',
        quantity: 6,
      );

      // 4) Warehouse rename & default switch LWW: B is newer than A.
      await inventoryA.renameWarehouse(
        warehouseId: WarehouseIds.warehouseA,
        name: '旧名仓A',
      );
      clockB.advance(const Duration(minutes: 2));
      await inventoryB.renameWarehouse(
        warehouseId: WarehouseIds.warehouseA,
        name: '总仓A',
      );
      await inventoryB.setDefaultWarehouse(WarehouseIds.warehouseB);

      // Reconnect using remembered pairToken (one-tap reconnect!).
      final secondSummary = await clientB.syncWithPeer(rememberedPeers.first);
      expect(secondSummary.sentCount, greaterThan(0));
      expect(secondSummary.receivedCount, greaterThan(0));

      // Repeat sync twice more to verify strict idempotency.
      final thirdSummary = await clientB.syncWithPeer(
        (await peerStoreB.listPeers()).first,
      );
      expect(thirdSummary.sentCount, 0);
      expect(thirdSummary.receivedCount, 0);

      final fourthSummary = await clientB.syncWithPeer(
        (await peerStoreB.listPeers()).first,
      );
      expect(fourthSummary.sentCount, 0);
      expect(fourthSummary.receivedCount, 0);

      // Verify both DBs match on every single invariant!
      final invA = await inventoryA.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      final invB = await inventoryB.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );

      expect(invA.map((s) => s.style.itemCode).toList(), ['1001', '6112']);
      expect(invB.map((s) => s.style.itemCode).toList(), ['1001', '6112']);
      expect(invA[0].skus.single.onHandQuantity, 13);
      expect(invB[0].skus.single.onHandQuantity, 13);
      expect(invA[1].skus.single.onHandQuantity, 10);
      expect(invB[1].skus.single.onHandQuantity, 10);

      final whA = await inventoryA.listWarehouses();
      final whB = await inventoryB.listWarehouses();
      expect(whA.firstWhere((w) => w.id == WarehouseIds.warehouseA).name, '总仓A');
      expect(whB.firstWhere((w) => w.id == WarehouseIds.warehouseA).name, '总仓A');
      expect(whA.where((w) => w.isDefault == 1).single.id, WarehouseIds.warehouseB);
      expect(whB.where((w) => w.isDefault == 1).single.id, WarehouseIds.warehouseB);

      // 5) Soft delete on A -> sync -> propagates to B -> restore on B -> sync -> propagates to A.
      clockA.advance(const Duration(minutes: 5));
      await inventoryA.softDeleteSku(sharedSku.skuId);
      await clientB.syncWithPeer((await peerStoreB.listPeers()).first);

      final afterDeleteB = await inventoryB.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(
        afterDeleteB.firstWhere((s) => s.style.itemCode == '1001').skus,
        isEmpty,
      );

      clockB.advance(const Duration(minutes: 10));
      await inventoryB.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: '1001',
        color: '黑色',
        size: 'M',
        quantity: 7,
      );
      await clientB.syncWithPeer((await peerStoreB.listPeers()).first);

      final afterRestoreA = await inventoryA.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      );
      expect(
        afterRestoreA
            .firstWhere((s) => s.style.itemCode == '1001')
            .skus
            .single
            .onHandQuantity,
        7,
      );

      // 6) Stop server -> one-tap reconnect fails cleanly with serverUnavailable.
      await serverA.stop();
      final latestPeer = (await peerStoreB.listPeers()).first;
      await expectLater(
        () => clientB.syncWithPeer(latestPeer),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.code,
            'code',
            LanSyncErrorCode.serverUnavailable,
          ),
        ),
      );
    });

    test(
      'bidirectionally syncs newly created warehouses along with their styles and SKUs',
      () async {
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );

        // Device A creates a new warehouse and registers stock in it.
        clockA.advance(const Duration(seconds: 10));
        final whFromA = await inventoryA.createWarehouse(name: '广州十三行仓');
        await inventoryA.registerStock(
          warehouseId: whFromA.id,
          itemCode: 'A900',
          color: '米白色',
          size: 'M',
          quantity: 15,
        );

        // Device B independently creates another new warehouse and registers stock.
        clockB.advance(const Duration(seconds: 20));
        final whFromB = await inventoryB.createWarehouse(name: '杭州四季青仓');
        await inventoryB.registerStock(
          warehouseId: whFromB.id,
          itemCode: 'B800',
          color: '黑色',
          size: 'L',
          quantity: 9,
        );

        // Pair & sync B -> A.
        await clientB.syncWithPairCode(
          host: session.host,
          port: session.port,
          pairCode: session.pairCode,
        );

        // Both devices must have all 4 warehouses.
        final warehousesA = await inventoryA.listWarehouses();
        final warehousesB = await inventoryB.listWarehouses();
        expect(
          warehousesA.map((w) => w.id).toSet(),
          {
            WarehouseIds.warehouseA,
            WarehouseIds.warehouseB,
            whFromA.id,
            whFromB.id,
          },
        );
        expect(
          warehousesB.map((w) => w.id).toSet(),
          {
            WarehouseIds.warehouseA,
            WarehouseIds.warehouseB,
            whFromA.id,
            whFromB.id,
          },
        );

        // Styles & SKUs in both newly created warehouses converged on both devices.
        final invFromAOnB = await inventoryB.listWarehouseInventory(
          warehouseId: whFromA.id,
        );
        expect(invFromAOnB, hasLength(1));
        expect(invFromAOnB.single.style.itemCode, 'A900');
        expect(invFromAOnB.single.skus.single.onHandQuantity, 15);

        final invFromBOnA = await inventoryA.listWarehouseInventory(
          warehouseId: whFromB.id,
        );
        expect(invFromBOnA, hasLength(1));
        expect(invFromBOnA.single.style.itemCode, 'B800');
        expect(invFromBOnA.single.skus.single.onHandQuantity, 9);

        // Subsequent sync is idempotent with zero delta.
        final repeat = await clientB.syncWithPeer(
          (await peerStoreB.listPeers()).first,
        );
        expect(repeat.sentCount, 0);
        expect(repeat.receivedCount, 0);
      },
    );

    test(
      'propagates Warehouse soft delete and default promotion over HTTP LAN Sync idempotently',
      () async {
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
        );

        await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'DEL-SYNC-1',
          color: '白色',
          size: 'L',
          quantity: 11,
        );

        // Initial pair & sync so both devices are in sync.
        await clientB.syncWithPairCode(
          host: session.host,
          port: session.port,
          pairCode: session.pairCode,
        );

        // Device A soft-deletes Default Warehouse A -> promotes Warehouse B.
        clockA.advance(const Duration(minutes: 1));
        await inventoryA.softDeleteWarehouse(WarehouseIds.warehouseA);

        final peer = (await peerStoreB.listPeers()).first;
        final syncResult = await clientB.syncWithPeer(peer);
        expect(syncResult.receivedCount, greaterThan(0));

        final activeB = await inventoryB.listWarehouses();
        expect(activeB.map((w) => w.id).toList(), [WarehouseIds.warehouseB]);
        final defaultB = await inventoryB.getDefaultWarehouse();
        expect(defaultB.id, WarehouseIds.warehouseB);
        expect(
          await inventoryB.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          ),
          isEmpty,
        );

        // Idempotent follow-up sync reports zero delta.
        final repeat = await clientB.syncWithPeer(
          (await peerStoreB.listPeers()).first,
        );
        expect(repeat.sentCount, 0);
        expect(repeat.receivedCount, 0);
      },
    );
  });

  group('Persistent host fixed-port binding and fallback', () {
    test('binds preferred fixed port when free and falls back to ephemeral port when occupied',
        () async {
      expect(LanSyncProtocol.defaultHostPort, greaterThan(1024));
      expect(LanSyncProtocol.defaultHostPort, lessThanOrEqualTo(65535));

      // Reserve an ephemeral port, then release it to get a known-free preferred port.
      final probeSocket = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final freePreferredPort = probeSocket.port;
      await probeSocket.close();

      final session = await serverA.start(
        bindAddress: InternetAddress.loopbackIPv4,
        preferredPort: freePreferredPort,
        advertisedHost: '127.0.0.1',
      );
      expect(session.port, freePreferredPort);
      await serverA.stop();

      // Now occupy a port and verify serverA falls back cleanly to a different ephemeral port.
      final occupier = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(occupier.close);

      final fallbackSession = await serverA.start(
        bindAddress: InternetAddress.loopbackIPv4,
        preferredPort: occupier.port,
        advertisedHost: '127.0.0.1',
      );
      expect(fallbackSession.port, greaterThan(0));
      expect(fallbackSession.port, isNot(occupier.port));

      // Verify the fallback port is actually serving sync requests.
      final summary = await clientB.syncWithPairCode(
        host: '127.0.0.1',
        port: fallbackSession.port,
        pairCode: fallbackSession.pairCode,
      );
      expect(summary.peerName, 'Windows-PC');
    });

    test(
        'issues 365-day token, slides TTL on handshake, and reconnects across host restart without re-scanning',
        () async {
      final probeSocket = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final fixedPort = probeSocket.port;
      await probeSocket.close();

      // 1) Initial pairing on fixedPort.
      final firstSession = await serverA.start(
        bindAddress: InternetAddress.loopbackIPv4,
        preferredPort: fixedPort,
        advertisedHost: '127.0.0.1',
      );
      expect(firstSession.port, fixedPort);

      await clientB.syncWithPairCode(
        host: '127.0.0.1',
        port: firstSession.port,
        pairCode: firstSession.pairCode,
      );
      final initialPeer = (await peerStoreB.listPeers()).single;
      final expectedInitialExpiry =
          clockA.nowUtcEpochMs() + const Duration(days: 365).inMilliseconds;
      expect(initialPeer.tokenExpiresAtUtc, expectedInitialExpiry);

      // 2) Simulate Windows PC restart: stop old server, create brand-new LanSyncServer
      // backed by the same persisted sync_peers.json on the same fixed port.
      await serverA.stop();
      clockA.advance(const Duration(days: 200));
      clockB.advance(const Duration(days: 200));

      final restartedServerA = LanSyncServer(
        db: tempA.db,
        deviceId: '11111111-1111-4111-8111-111111111111',
        deviceName: 'Windows-PC',
        peerStore: SyncPeerStore(
          filePath: p.join(tempA.directory.path, 'sync_peers.json'),
        ),
        clock: clockA,
      );
      addTearDown(restartedServerA.dispose);

      final restartedSession = await restartedServerA.start(
        bindAddress: InternetAddress.loopbackIPv4,
        preferredPort: fixedPort,
        advertisedHost: '127.0.0.1',
      );
      expect(restartedSession.port, fixedPort);

      // Add inventory on restarted host, then reconnect from client using ONLY the saved peer token.
      await inventoryA.registerStock(
        warehouseId: WarehouseIds.warehouseA,
        itemCode: '2026',
        color: '米白',
        size: 'L',
        quantity: 8,
      );
      final reconnectSummary = await clientB.syncWithPeer(initialPeer);
      expect(reconnectSummary.receivedCount, greaterThan(0));

      // Verify sliding renewal extended expiry to (now + 365 days) and rotated the token.
      final renewedPeer = (await peerStoreB.listPeers()).single;
      final expectedRenewedExpiry =
          clockA.nowUtcEpochMs() + const Duration(days: 365).inMilliseconds;
      expect(renewedPeer.tokenExpiresAtUtc, expectedRenewedExpiry);
      expect(renewedPeer.pairToken, isNot(initialPeer.pairToken));

      // 3) Advance another 200 days (400 days total since initial pair) -> still valid due to sliding renewal!
      clockA.advance(const Duration(days: 200));
      clockB.advance(const Duration(days: 200));
      await clientB.syncWithPeer(renewedPeer);

      // 4) Manual forget removes the remembered peer cleanly.
      await peerStoreB.removePeer(renewedPeer.peerDeviceId);
      expect(await peerStoreB.listPeers(), isEmpty);
    });
  });
}
