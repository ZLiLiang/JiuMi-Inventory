import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_merge_engine.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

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

      expect(invA.map((s) => s.style.itemCode).toList(), ['6112', '1001']);
      expect(invB.map((s) => s.style.itemCode).toList(), ['6112', '1001']);
      expect(invA[0].skus.single.onHandQuantity, 10);
      expect(invB[0].skus.single.onHandQuantity, 10);
      expect(invA[1].skus.single.onHandQuantity, 13);
      expect(invB[1].skus.single.onHandQuantity, 13);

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

    test(
      'propagates custom Style sortOrder bidirectionally over HTTP LAN Sync and preserves conflict isolation',
      () async {
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
        );

        // Seed 3 styles on Windows host (A): newest first -> [ST-3, ST-2, ST-1].
        await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'ST-1',
          color: '黑色',
          size: 'M',
          quantity: 10,
        );
        clockA.advance(const Duration(seconds: 10));
        final style2 = await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'ST-2',
          color: '黑色',
          size: 'M',
          quantity: 10,
          note: '初始备注',
        );
        clockA.advance(const Duration(seconds: 10));
        await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'ST-3',
          color: '黑色',
          size: 'M',
          quantity: 10,
        );

        // Initial pair & sync to Android client (B).
        await clientB.syncWithPairCode(
          host: session.host,
          port: session.port,
          pairCode: session.pairCode,
        );

        expect(
          (await inventoryB.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          ))
              .map((d) => d.style.itemCode)
              .toList(),
          ['ST-3', 'ST-2', 'ST-1'],
        );

        // 1) Reorder on Windows (A): move ST-1 (index 2) to top (index 0) -> [ST-1, ST-3, ST-2].
        clockA.advance(const Duration(minutes: 1));
        await inventoryA.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 2,
          newIndex: 0,
        );
        await clientB.syncWithPeer((await peerStoreB.listPeers()).first);

        expect(
          (await inventoryB.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          ))
              .map((d) => d.style.itemCode)
              .toList(),
          ['ST-1', 'ST-3', 'ST-2'],
        );

        // 2) Reorder on Android (B): move ST-2 (index 2) to middle (index 1) -> [ST-1, ST-2, ST-3].
        clockB.advance(const Duration(minutes: 2));
        await inventoryB.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 2,
          newIndex: 1,
        );
        await clientB.syncWithPeer((await peerStoreB.listPeers()).first);

        expect(
          (await inventoryA.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          ))
              .map((d) => d.style.itemCode)
              .toList(),
          ['ST-1', 'ST-2', 'ST-3'],
        );

        // 3) Conflict isolation: Android (B) edits ST-2's note while Windows (A)
        // concurrently drags ST-3 (index 2) to top (index 0) -> [ST-3, ST-1, ST-2].
        clockB.advance(const Duration(minutes: 1));
        await inventoryB.updateStyle(
          styleId: style2.styleId,
          note: '手机端更新备注',
        );
        clockA.advance(const Duration(minutes: 2));
        await inventoryA.reorderStyles(
          warehouseId: WarehouseIds.warehouseA,
          oldIndex: 2,
          newIndex: 0,
        );

        await clientB.syncWithPeer((await peerStoreB.listPeers()).first);

        final invA = await inventoryA.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        final invB = await inventoryB.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(invA.map((d) => d.style.itemCode).toList(), ['ST-3', 'ST-1', 'ST-2']);
        expect(invB.map((d) => d.style.itemCode).toList(), ['ST-3', 'ST-1', 'ST-2']);
        expect(
          invA.firstWhere((d) => d.style.id == style2.styleId).style.note,
          '手机端更新备注',
        );
        expect(
          invB.firstWhere((d) => d.style.id == style2.styleId).style.note,
          '手机端更新备注',
        );

        // Idempotent follow-up sync reports zero delta.
        final repeat = await clientB.syncWithPeer(
          (await peerStoreB.listPeers()).first,
        );
        expect(repeat.sentCount, 0);
        expect(repeat.receivedCount, 0);
      },
    );

    test(
      'converges concurrent offline Style creations with identical sortOrder deterministically over HTTP LAN Sync',
      () async {
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
        );

        // Both devices start with an empty Warehouse A, so first Style on each
        // gets sortOrder = 0 and second gets sortOrder = -1000.
        await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'W-OLD',
          color: '黑色',
          size: 'M',
          quantity: 3,
        );
        clockB.advance(const Duration(seconds: 15));
        await inventoryB.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'M-NEW',
          color: '黑色',
          size: 'M',
          quantity: 3,
        );

        // Second pair shares both sortOrder (-1000) and createdAt (T+30s):
        // natural itemCodeNorm orders K-2 before K-10.
        clockA.advance(const Duration(seconds: 30));
        clockB.advance(const Duration(seconds: 15));
        await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'K-10',
          color: '白色',
          size: 'L',
          quantity: 1,
        );
        await inventoryB.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'K-2',
          color: '白色',
          size: 'L',
          quantity: 1,
        );

        await clientB.syncWithPairCode(
          host: session.host,
          port: session.port,
          pairCode: session.pairCode,
        );

        final invA = await inventoryA.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        final invB = await inventoryB.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );

        const expected = ['K-2', 'K-10', 'M-NEW', 'W-OLD'];
        expect(invA.map((d) => d.style.itemCode).toList(), expected);
        expect(invB.map((d) => d.style.itemCode).toList(), expected);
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

      // Verify sliding renewal extended expiry to (now + 365 days) while reusing the valid token.
      final renewedPeer = (await peerStoreB.listPeers()).single;
      final expectedRenewedExpiry =
          clockA.nowUtcEpochMs() + const Duration(days: 365).inMilliseconds;
      expect(renewedPeer.tokenExpiresAtUtc, expectedRenewedExpiry);
      expect(renewedPeer.pairToken, initialPeer.pairToken);

      // 3) Advance another 200 days (400 days total since initial pair) -> still valid due to sliding renewal!
      clockA.advance(const Duration(days: 200));
      clockB.advance(const Duration(days: 200));
      await clientB.syncWithPeer(renewedPeer);

      // 4) Manual forget removes the remembered peer cleanly.
      await peerStoreB.removePeer(renewedPeer.peerDeviceId);
      expect(await peerStoreB.listPeers(), isEmpty);
    });

    test(
      'rotates token near expiration while honoring previous grace token if handshake response is dropped',
      () async {
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );

        await clientB.syncWithPairCode(
          host: session.host,
          port: session.port,
          pairCode: session.pairCode,
        );
        final initialPeer = (await peerStoreB.listPeers()).single;

        // Advance to within the renewal threshold (e.g. 345 days elapsed, 20 days left).
        clockA.advance(const Duration(days: 345));
        clockB.advance(const Duration(days: 345));

        // Simulate a handshake whose HTTP response is lost before the client persists it.
        final handler = serverA.buildHandler(
          remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
        );
        final droppedResp = await handler(
          Request(
            'POST',
            Uri.parse('http://127.0.0.1/sync/handshake'),
            body: jsonEncode({
              'peerDeviceId': '22222222-2222-4222-8222-222222222222',
              'peerName': 'Android-Phone',
              'pairToken': initialPeer.pairToken,
            }),
          ),
        );
        expect(droppedResp.statusCode, 200);
        final droppedBody =
            jsonDecode(await droppedResp.readAsString()) as Map<String, dynamic>;
        final rotatedToken = droppedBody['pairToken'] as String;
        expect(rotatedToken, isNot(initialPeer.pairToken));

        // Client still holds initialPeer.pairToken; next sync must succeed via grace token
        // and converge onto rotatedToken.
        final recovered = await clientB.syncWithPeer(initialPeer);
        expect(recovered.peerDeviceId, '11111111-1111-4111-8111-111111111111');

        final updatedPeer = (await peerStoreB.listPeers()).single;
        expect(updatedPeer.pairToken, rotatedToken);

        // Once rotatedToken was confirmed on /sync/exchange, the old grace token is revoked.
        final revokedResp = await handler(
          Request(
            'POST',
            Uri.parse('http://127.0.0.1/sync/handshake'),
            body: jsonEncode({
              'peerDeviceId': '22222222-2222-4222-8222-222222222222',
              'peerName': 'Android-Phone',
              'pairToken': initialPeer.pairToken,
            }),
          ),
        );
        expect(revokedResp.statusCode, 401);
      },
    );

    test(
      'persists rotated token immediately after handshake even if /sync/exchange fails, preserving lastSyncedAtUtc until exchange succeeds',
      () async {
        // Start serverA purely to generate a valid active pairCode and handler.
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );
        final innerHandler = serverA.buildHandler(
          remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
        );

        var failNextExchange = false;
        final proxyServer = await shelf_io.serve(
          (Request req) async {
            if (failNextExchange && req.url.path == 'sync/exchange') {
              failNextExchange = false;
              return Response.internalServerError(body: '{"error":"dropped"}');
            }
            return innerHandler(req);
          },
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => proxyServer.close(force: true));

        // 1) Initial pairing through proxy succeeds cleanly.
        await clientB.syncWithPairCode(
          host: '127.0.0.1',
          port: proxyServer.port,
          pairCode: session.pairCode,
        );
        final initialPeer = (await peerStoreB.listPeers()).single;
        final initialSyncedAt = initialPeer.lastSyncedAtUtc;
        expect(initialSyncedAt, isNotNull);

        // 2) Advance to near-expiration so server rotates token on handshake,
        //    and inject a failure on /sync/exchange.
        clockA.advance(const Duration(days: 345));
        clockB.advance(const Duration(days: 345));
        failNextExchange = true;

        await expectLater(
          () => clientB.syncWithPeer(initialPeer),
          throwsA(isA<LanSyncException>()),
        );

        // Client MUST have persisted the rotated token immediately after handshake,
        // while keeping lastSyncedAtUtc unchanged because exchange failed.
        final afterFailedExchange = (await peerStoreB.listPeers()).single;
        expect(afterFailedExchange.pairToken, isNot(initialPeer.pairToken));
        expect(afterFailedExchange.lastSyncedAtUtc, initialSyncedAt);

        // 3) Retry sync -> succeeds cleanly (no 401) and updates lastSyncedAtUtc.
        clockA.advance(const Duration(minutes: 1));
        clockB.advance(const Duration(minutes: 1));
        await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'RECOVER-1',
          color: '黑色',
          size: 'M',
          quantity: 6,
        );

        final retrySummary = await clientB.syncWithPeer(afterFailedExchange);
        expect(retrySummary.receivedCount, greaterThan(0));

        final afterRetry = (await peerStoreB.listPeers()).single;
        expect(afterRetry.lastSyncedAtUtc, greaterThan(initialSyncedAt!));
      },
    );

    test(
      'coalesces concurrent syncWithPeer calls in LanSyncService into a single handshake and exchange',
      () async {
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );
        final innerHandler = serverA.buildHandler(
          remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
        );

        var handshakeCount = 0;
        var exchangeCount = 0;
        final countingServer = await shelf_io.serve(
          (Request req) async {
            if (req.url.path == 'sync/handshake') {
              handshakeCount++;
              await Future<void>.delayed(const Duration(milliseconds: 60));
            } else if (req.url.path == 'sync/exchange') {
              exchangeCount++;
              await Future<void>.delayed(const Duration(milliseconds: 60));
            }
            return innerHandler(req);
          },
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => countingServer.close(force: true));

        final clientService = LanSyncService(
          db: tempB.db,
          deviceId: '22222222-2222-4222-8222-222222222222',
          deviceName: 'Android-Phone',
          peerStore: peerStoreB,
          clock: clockB,
        );
        addTearDown(clientService.dispose);

        await clientService.syncWithPairCode(
          host: '127.0.0.1',
          port: countingServer.port,
          pairCode: session.pairCode,
        );
        final peer = (await clientService.listRememberedPeers()).single;

        handshakeCount = 0;
        exchangeCount = 0;

        // Fire three overlapping syncWithPeer calls (simulating auto-sync + quick sync + page sync).
        final results = await Future.wait([
          clientService.syncWithPeer(peer),
          clientService.syncWithPeer(peer),
          clientService.syncWithPeer(peer),
        ]);

        expect(results, hasLength(3));
        expect(handshakeCount, 1);
        expect(exchangeCount, 1);
      },
    );

    test(
      'handles concurrent syncs from multiple paired mobile devices without clobbering host peerStore',
      () async {
        final session = await serverA.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );

        final clockC = FakeClock(DateTime.utc(2026, 12, 15, 10, 0, 0));
        final tempC = await createTempFileTestDatabase(
          deviceId: '33333333-3333-4333-8333-333333333333',
          clock: clockC,
        );
        addTearDown(tempC.dispose);
        await tempC.db.listWarehouses();

        final peerStoreC = SyncPeerStore(
          filePath: p.join(tempC.directory.path, 'sync_peers.json'),
        );
        final clientC = LanSyncClient(
          db: tempC.db,
          deviceId: '33333333-3333-4333-8333-333333333333',
          deviceName: 'Android-Phone-2',
          peerStore: peerStoreC,
          clock: clockC,
        );

        // Pair both phones concurrently against the same desktop host.
        await Future.wait([
          clientB.syncWithPairCode(
            host: session.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
          clientC.syncWithPairCode(
            host: session.host,
            port: session.port,
            pairCode: session.pairCode,
          ),
        ]);

        final peerB = (await peerStoreB.listPeers()).single;
        final peerC = (await peerStoreC.listPeers()).single;

        // Both phones can immediately sync concurrently using their remembered tokens.
        final results = await Future.wait([
          clientB.syncWithPeer(peerB),
          clientC.syncWithPeer(peerC),
        ]);
        expect(results, hasLength(2));
      },
    );

    test(
      'ensureHostRunning recovers from offline startup, dead UDP responder, and changed LAN IP',
      () async {
        String? currentIp;
        final bus = _InMemoryDiscoveryBus();
        final discoveryEndpoint = bus.createEndpoint();

        final hostService = LanSyncService(
          db: tempA.db,
          deviceId: '11111111-1111-4111-8111-111111111111',
          deviceName: 'Windows-PC',
          peerStore: peerStoreA,
          clock: clockA,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostPreferredPort: 0,
          localIpResolver: () async => currentIp,
          discoveryTransport: discoveryEndpoint,
        );
        addTearDown(hostService.dispose);

        // 1) Initially offline -> ensureHostRunning throws localNetworkUnavailable.
        await expectLater(
          () => hostService.ensureHostRunning(),
          throwsA(
            isA<LanSyncException>().having(
              (e) => e.code,
              'code',
              LanSyncErrorCode.localNetworkUnavailable,
            ),
          ),
        );
        expect(hostService.isHosting, isFalse);

        // 2) Network comes online -> ensureHostRunning starts host & responder.
        currentIp = '127.0.0.1';
        final session1 = await hostService.ensureHostRunning();
        expect(hostService.isHosting, isTrue);
        expect(session1.host, '127.0.0.1');
        expect(discoveryEndpoint.isResponderRunning, isTrue);

        // 3) Simulate UDP responder dying (e.g., OS sleep) -> ensureHostRunning revives it.
        await discoveryEndpoint.stopResponder();
        expect(discoveryEndpoint.isResponderRunning, isFalse);

        final sessionAfterResponderRecovery =
            await hostService.ensureHostRunning();
        expect(discoveryEndpoint.isResponderRunning, isTrue);
        expect(sessionAfterResponderRecovery.host, '127.0.0.1');
        expect(sessionAfterResponderRecovery.port, session1.port);

        // 4) Local LAN IP changes -> ensureHostRunning refreshes session host & QR payload.
        currentIp = '127.0.0.2';
        final session2 = await hostService.ensureHostRunning();
        expect(session2.host, '127.0.0.2');
        expect(session2.qrPayload.host, '127.0.0.2');
        expect(session2.pairCode, session1.pairCode);
        expect(discoveryEndpoint.isResponderRunning, isTrue);
      },
    );

    test(
      'ensureHostRunning restarts HTTP server when health probe reports stale socket with unchanged IP',
      () async {
        var healthy = true;
        final serverWithProbe = LanSyncServer(
          db: tempA.db,
          deviceId: '11111111-1111-4111-8111-111111111111',
          deviceName: 'Windows-PC',
          peerStore: peerStoreA,
          clock: clockA,
          localIpResolver: () async => '127.0.0.1',
          httpHealthCheck: (_) async => healthy,
        );
        addTearDown(serverWithProbe.dispose);

        final session1 = await serverWithProbe.ensureHostRunning(
          bindAddress: InternetAddress.loopbackIPv4,
          preferredPort: 0,
        );

        // Simulate stale/dead HTTP socket after OS sleep while IP stays 127.0.0.1.
        healthy = false;
        final session2 = await serverWithProbe.ensureHostRunning(
          bindAddress: InternetAddress.loopbackIPv4,
          preferredPort: 0,
        );
        expect(session2.host, '127.0.0.1');
        expect(session2.pairCode, session1.pairCode);

        // Verify the restarted HTTP server accepts real pairing and sync traffic.
        healthy = true;
        final summary = await clientB.syncWithPairCode(
          host: '127.0.0.1',
          port: session2.port,
          pairCode: session2.pairCode,
        );
        expect(summary.peerDeviceId, '11111111-1111-4111-8111-111111111111');
      },
    );
  });

  group('LAN auto-discovery IP/port change recovery', () {
    test(
      'discovers restarted host on a different IP and port, completes bidirectional sync without re-scanning, and updates stored peer address',
      () async {
        final bus = _InMemoryDiscoveryBus();

        final host1 = LanSyncServer(
          db: tempA.db,
          deviceId: '11111111-1111-4111-8111-111111111111',
          deviceName: 'Windows-PC',
          peerStore: peerStoreA,
          clock: clockA,
          discoveryTransport: bus.createEndpoint(),
        );
        addTearDown(host1.dispose);

        final client = LanSyncClient(
          db: tempB.db,
          deviceId: '22222222-2222-4222-8222-222222222222',
          deviceName: 'Android-Phone',
          peerStore: peerStoreB,
          clock: clockB,
          discoveryTransport: bus.createEndpoint(),
          discoveryTimeout: const Duration(milliseconds: 500),
        );

        // 1) Initial pair on initial ephemeral port.
        final initialSession = await host1.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );
        await client.syncWithPairCode(
          host: initialSession.host,
          port: initialSession.port,
          pairCode: initialSession.pairCode,
        );
        final initialPeer = (await peerStoreB.listPeers()).single;
        expect(initialPeer.lastPort, initialSession.port);

        // 2) Stop initial host and restart a brand-new host on a DIFFERENT port.
        await host1.stop();
        // Keep the old port occupied so the restarted host is guaranteed a new port.
        final oldPortOccupier = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          initialSession.port,
        );
        addTearDown(oldPortOccupier.close);

        final host2 = LanSyncServer(
          db: tempA.db,
          deviceId: '11111111-1111-4111-8111-111111111111',
          deviceName: 'Windows-PC',
          peerStore: SyncPeerStore(
            filePath: p.join(tempA.directory.path, 'sync_peers.json'),
          ),
          clock: clockA,
          discoveryTransport: bus.createEndpoint(),
        );
        addTearDown(host2.dispose);

        final restartedSession = await host2.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );
        expect(restartedSession.port, isNot(initialSession.port));

        // Simulate both IP and port having changed since the last sync.
        final stalePeer = SyncPeerRecord(
          peerDeviceId: initialPeer.peerDeviceId,
          displayName: initialPeer.displayName,
          lastHost: '127.0.0.2',
          lastPort: initialSession.port,
          pairToken: initialPeer.pairToken,
          tokenExpiresAtUtc: initialPeer.tokenExpiresAtUtc,
          lastSyncedAtUtc: initialPeer.lastSyncedAtUtc,
        );
        await peerStoreB.upsertPeer(stalePeer);

        // Make bidirectional offline changes on both devices.
        clockA.advance(const Duration(minutes: 1));
        await inventoryA.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'PC-901',
          color: '黑色',
          size: 'L',
          quantity: 12,
        );
        clockB.advance(const Duration(minutes: 2));
        await inventoryB.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'AND-902',
          color: '白色',
          size: 'M',
          quantity: 5,
        );

        // 3) One-tap reconnect with stale IP/port automatically discovers the new endpoint!
        final summary = await client.syncWithPeer(stalePeer);
        expect(summary.sentCount, greaterThan(0));
        expect(summary.receivedCount, greaterThan(0));
        expect(bus.probedDeviceIds, ['11111111-1111-4111-8111-111111111111']);

        // Both DBs converged bidirectionally.
        final invA = await inventoryA.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        final invB = await inventoryB.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(invA.map((s) => s.style.itemCode).toSet(), {'PC-901', 'AND-902'});
        expect(invB.map((s) => s.style.itemCode).toSet(), {'PC-901', 'AND-902'});

        // Stored peer record was updated to the newly discovered host & port.
        final updatedPeer = (await peerStoreB.listPeers()).single;
        expect(updatedPeer.lastHost, '127.0.0.1');
        expect(updatedPeer.lastPort, restartedSession.port);

        // Subsequent one-tap reconnect hits the updated endpoint directly without probing.
        bus.probedDeviceIds.clear();
        final nextSummary = await client.syncWithPeer(updatedPeer);
        expect(nextSummary.sentCount, 0);
        expect(nextSummary.receivedCount, 0);
        expect(bus.probedDeviceIds, isEmpty);
      },
    );

    test(
      'ignores non-private discovery announcements and fails cleanly with serverUnavailable',
      () async {
        final publicBus = _FixedAnnouncementDiscoveryTransport(
          const LanDiscoveryAnnouncement(
            deviceId: '11111111-1111-4111-8111-111111111111',
            deviceName: 'Malicious-Public',
            host: '8.8.8.8',
            port: 45890,
            protocolVersion: LanSyncProtocol.protocolVersion,
          ),
        );

        final client = LanSyncClient(
          db: tempB.db,
          deviceId: '22222222-2222-4222-8222-222222222222',
          deviceName: 'Android-Phone',
          peerStore: peerStoreB,
          clock: clockB,
          discoveryTransport: publicBus,
          discoveryTimeout: const Duration(milliseconds: 200),
        );

        // Bind and immediately close a port so it is guaranteed unreachable.
        final closedProbe = await ServerSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final closedPort = closedProbe.port;
        await closedProbe.close();

        const peer = SyncPeerRecord(
          peerDeviceId: '11111111-1111-4111-8111-111111111111',
          displayName: 'Windows-PC',
          lastHost: '127.0.0.1',
          lastPort: 1,
          pairToken: 'dummy-token',
          tokenExpiresAtUtc: 9999999999999,
        );

        await expectLater(
          () => client.syncWithPeer(
            SyncPeerRecord(
              peerDeviceId: peer.peerDeviceId,
              displayName: peer.displayName,
              lastHost: '127.0.0.1',
              lastPort: closedPort,
              pairToken: peer.pairToken,
              tokenExpiresAtUtc: peer.tokenExpiresAtUtc,
            ),
          ),
          throwsA(
            isA<LanSyncException>().having(
              (e) => e.code,
              'code',
              LanSyncErrorCode.serverUnavailable,
            ),
          ),
        );
      },
    );
  });
}

class _InMemoryDiscoveryBus {
  final Map<String, LanDiscoveryAnnouncement> _hosts = {};
  final List<String> probedDeviceIds = [];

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
    _bus.probedDeviceIds.add(targetDeviceId);
    return _bus._hosts[targetDeviceId];
  }
}

class _FixedAnnouncementDiscoveryTransport implements LanDiscoveryTransport {
  _FixedAnnouncementDiscoveryTransport(this._announcement);

  final LanDiscoveryAnnouncement _announcement;

  @override
  bool get isResponderRunning => false;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {}

  @override
  Future<void> stopResponder() async {}

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  }) async {
    return _announcement;
  }
}
