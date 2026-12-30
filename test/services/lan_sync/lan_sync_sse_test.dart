import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_event_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';

import '../../support/fake_clock.dart';
import '../../support/fake_lan_sync_support.dart';
import '../../support/test_database.dart';

void main() {
  late TempFileTestDatabase tempHost;
  late TempFileTestDatabase tempClient;
  late FakeClock clockHost;
  late FakeClock clockClient;
  late SyncPeerStore peerStoreHost;
  late SyncPeerStore peerStoreClient;
  late LanSyncServer server;
  late LanSyncClient client;
  late LanSyncEventClient eventClient;

  setUp(() async {
    clockHost = FakeClock(DateTime.utc(2026, 12, 15, 10, 0, 0));
    clockClient = FakeClock(DateTime.utc(2026, 12, 15, 10, 0, 0));

    tempHost = await createTempFileTestDatabase(
      deviceId: 'host-sse-1',
      clock: clockHost,
    );
    tempClient = await createTempFileTestDatabase(
      deviceId: 'client-sse-1',
      clock: clockClient,
    );
    await tempHost.db.listWarehouses();
    await tempClient.db.listWarehouses();

    peerStoreHost = SyncPeerStore(
      filePath: p.join(tempHost.directory.path, 'sync_peers.json'),
    );
    peerStoreClient = SyncPeerStore(
      filePath: p.join(tempClient.directory.path, 'sync_peers.json'),
    );

    server = LanSyncServer(
      db: tempHost.db,
      deviceId: 'host-sse-1',
      deviceName: 'Windows-PC',
      peerStore: peerStoreHost,
      clock: clockHost,
      sseDebounce: const Duration(milliseconds: 60),
      sseMaxWait: const Duration(milliseconds: 180),
    );
    client = LanSyncClient(
      db: tempClient.db,
      deviceId: 'client-sse-1',
      deviceName: 'Android-Phone',
      peerStore: peerStoreClient,
      clock: clockClient,
    );
    eventClient = const LanSyncEventClient();
  });

  tearDown(() async {
    await server.dispose();
    await tempHost.dispose();
    await tempClient.dispose();
  });

  group('GET /sync/events security, auth, and hello event', () {
    test('returns 403 for non-private remote IP addresses', () async {
      final handler = server.buildHandler(
        remoteAddressResolver: (_) => InternetAddress('8.8.8.8'),
      );
      final response = await handler(
        Request('GET', Uri.parse('http://localhost/sync/events')),
      );
      expect(response.statusCode, 403);
    });

    test('returns 401 for missing, invalid, or expired Bearer token', () async {
      final session = await server.start(
        bindAddress: InternetAddress.loopbackIPv4,
        advertisedHost: '127.0.0.1',
        port: 0,
      );

      // Pair once to obtain a valid token.
      await client.syncWithPairCode(
        host: '127.0.0.1',
        port: session.port,
        pairCode: session.pairCode,
      );
      final peer = (await peerStoreClient.listPeers()).first;

      // Invalid token -> 401
      final invalidPeer = SyncPeerRecord(
        peerDeviceId: peer.peerDeviceId,
        displayName: peer.displayName,
        lastHost: peer.lastHost,
        lastPort: peer.lastPort,
        pairToken: 'invalid-token',
        tokenExpiresAtUtc: peer.tokenExpiresAtUtc,
      );
      await expectLater(
        eventClient.openEventStream(invalidPeer).first,
        throwsA(
          isA<LanSyncSseHttpException>().having(
            (e) => e.statusCode,
            'statusCode',
            HttpStatus.unauthorized,
          ),
        ),
      );

      // Missing Authorization header -> 401 via handler
      final handler = server.buildHandler(
        remoteAddressResolver: (_) => InternetAddress.loopbackIPv4,
      );
      final missingAuthResponse = await handler(
        Request('GET', Uri.parse('http://localhost/sync/events')),
      );
      expect(missingAuthResponse.statusCode, HttpStatus.unauthorized);

      // Expired token -> 401
      clockHost.advance(const Duration(days: 366));
      await expectLater(
        eventClient.openEventStream(peer).first,
        throwsA(
          isA<LanSyncSseHttpException>().having(
            (e) => e.statusCode,
            'statusCode',
            HttpStatus.unauthorized,
          ),
        ),
      );
    });

    test(
      'pushes immediate hello event with hostSessionId and revision 0, and rotates hostSessionId on server restart',
      () async {
        final session1 = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        await client.syncWithPairCode(
          host: '127.0.0.1',
          port: session1.port,
          pairCode: session1.pairCode,
        );
        final peer1 = (await peerStoreClient.listPeers()).first;

        final hello1 = await eventClient
            .openEventStream(peer1)
            .first
            .timeout(const Duration(seconds: 2));
        expect(hello1.type, LanSyncSseEventType.hello);
        expect(hello1.hostSessionId, isNotEmpty);
        expect(hello1.revision, 0);

        await server.stop();
        final session2 = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        final peer2 = SyncPeerRecord(
          peerDeviceId: peer1.peerDeviceId,
          displayName: peer1.displayName,
          lastHost: '127.0.0.1',
          lastPort: session2.port,
          pairToken: peer1.pairToken,
          tokenExpiresAtUtc: peer1.tokenExpiresAtUtc,
        );

        final hello2 = await eventClient
            .openEventStream(peer2)
            .first
            .timeout(const Duration(seconds: 2));
        expect(hello2.type, LanSyncSseEventType.hello);
        expect(hello2.hostSessionId, isNotEmpty);
        expect(hello2.hostSessionId, isNot(hello1.hostSessionId));
        expect(hello2.revision, 0);
      },
    );
  });

  group('SSE change debouncing, max-wait, and multi-device originDeviceId', () {
    test(
      'coalesces rapid local InventoryService edits with trailing debounce and flushes at max-wait cap under continuous edits',
      () async {
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        await client.syncWithPairCode(
          host: '127.0.0.1',
          port: session.port,
          pairCode: session.pairCode,
        );
        final peer = (await peerStoreClient.listPeers()).first;

        final inventoryHost = InventoryService(
          db: tempHost.db,
          deviceId: 'host-sse-1',
          clock: clockHost,
          onDataMutated: server.notifyDataChanged,
        );

        final received = <LanSyncSseEvent>[];
        final firstChangeCompleter = Completer<LanSyncSseEvent>();
        final secondChangeCompleter = Completer<LanSyncSseEvent>();
        final helloCompleter = Completer<LanSyncSseEvent>();

        final sub = eventClient.openEventStream(peer).listen((event) {
          received.add(event);
          if (event.type == LanSyncSseEventType.hello &&
              !helloCompleter.isCompleted) {
            helloCompleter.complete(event);
          } else if (event.type == LanSyncSseEventType.change) {
            if (!firstChangeCompleter.isCompleted) {
              firstChangeCompleter.complete(event);
            } else if (!secondChangeCompleter.isCompleted) {
              secondChangeCompleter.complete(event);
            }
          }
        });
        addTearDown(sub.cancel);

        final hello =
            await helloCompleter.future.timeout(const Duration(seconds: 2));
        expect(hello.revision, 0);

        // Rapid burst of edits (register, quantity step, style edit, warehouse create)
        // within debounce window (60ms) -> coalesced into a single revision 1 change.
        final reg = await inventoryHost.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'SSE-001',
          color: '黑色',
          size: 'M',
          quantity: 5,
        );
        await inventoryHost.stepSkuQuantity(skuId: reg.skuId, step: 2);
        await inventoryHost.updateStyle(
          styleId: reg.styleId,
          itemCode: 'SSE-001',
          note: '新款',
        );
        await inventoryHost.createWarehouse(name: '二号仓');

        final change1 = await firstChangeCompleter.future
            .timeout(const Duration(seconds: 2));
        expect(change1.hostSessionId, hello.hostSessionId);
        expect(change1.revision, 1);
        expect(change1.originDeviceId, isNull);

        // Wait a bit to confirm burst only produced one change event.
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(
          received.where((e) => e.type == LanSyncSseEventType.change),
          hasLength(1),
        );

        // Continuous edits every 35ms (< 60ms debounce) must still flush at max-wait (180ms).
        final stopwatch = Stopwatch()..start();
        for (var i = 0; i < 7; i++) {
          await inventoryHost.stepSkuQuantity(skuId: reg.skuId, step: 1);
          await Future<void>.delayed(const Duration(milliseconds: 35));
          if (secondChangeCompleter.isCompleted) break;
        }
        final change2 = await secondChangeCompleter.future
            .timeout(const Duration(seconds: 2));
        stopwatch.stop();
        expect(change2.hostSessionId, hello.hostSessionId);
        expect(change2.revision, 2);
        expect(change2.originDeviceId, isNull);
        expect(stopwatch.elapsedMilliseconds, lessThan(500));
      },
    );

    test(
      'broadcasts change with originDeviceId when another device writes records, and stays silent when receivedCount == 0',
      () async {
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          advertisedHost: '127.0.0.1',
          port: 0,
        );
        await client.syncWithPairCode(
          host: '127.0.0.1',
          port: session.port,
          pairCode: session.pairCode,
        );
        final peer1 = (await peerStoreClient.listPeers()).first;

        // Second Android device pairs with the same Windows host.
        final tempClient2 = await createTempFileTestDatabase(
          deviceId: 'client-sse-2',
          clock: clockClient,
        );
        addTearDown(tempClient2.dispose);
        await tempClient2.db.listWarehouses();
        final peerStoreClient2 = SyncPeerStore(
          filePath: p.join(tempClient2.directory.path, 'sync_peers.json'),
        );
        final client2 = LanSyncClient(
          db: tempClient2.db,
          deviceId: 'client-sse-2',
          deviceName: 'Android-Phone-2',
          peerStore: peerStoreClient2,
          clock: clockClient,
        );
        final inventoryClient2 = InventoryService(
          db: tempClient2.db,
          deviceId: 'client-sse-2',
          clock: clockClient,
        );
        await client2.syncWithPairCode(
          host: '127.0.0.1',
          port: session.port,
          pairCode: session.pairCode,
        );
        final peer2 = (await peerStoreClient2.listPeers()).first;

        final helloCompleter = Completer<LanSyncSseEvent>();
        final changes = <LanSyncSseEvent>[];
        final firstChangeCompleter = Completer<LanSyncSseEvent>();
        final sub = eventClient.openEventStream(peer1).listen((event) {
          if (event.type == LanSyncSseEventType.hello &&
              !helloCompleter.isCompleted) {
            helloCompleter.complete(event);
          } else if (event.type == LanSyncSseEventType.change) {
            changes.add(event);
            if (!firstChangeCompleter.isCompleted) {
              firstChangeCompleter.complete(event);
            }
          }
        });
        addTearDown(sub.cancel);

        await helloCompleter.future.timeout(const Duration(seconds: 2));

        // Zero-change sync from client2 -> no SSE change event.
        final emptySummary = await client2.syncWithPeer(peer2);
        expect(emptySummary.sentCount, 0);
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(changes, isEmpty);

        // Real write on client2 synced to host -> SSE change carries originDeviceId = client-sse-2.
        clockClient.advance(const Duration(minutes: 1));
        await inventoryClient2.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'PEER2-888',
          color: '白色',
          size: 'L',
          quantity: 4,
        );
        final writeSummary = await client2.syncWithPeer(peer2);
        expect(writeSummary.sentCount, greaterThan(0));

        final change = await firstChangeCompleter.future
            .timeout(const Duration(seconds: 2));
        expect(change.revision, 1);
        expect(change.originDeviceId, 'client-sse-2');
      },
    );

    test(
      'LanSyncService exposes notifyLocalDataChanged, openEventStream, and onPeersChanged',
      () async {
        final hostService = LanSyncService(
          db: tempHost.db,
          deviceId: 'host-sse-1',
          deviceName: 'Windows-PC',
          peerStore: peerStoreHost,
          clock: clockHost,
          hostBindAddress: InternetAddress.loopbackIPv4,
          hostAdvertisedIp: '127.0.0.1',
          hostPreferredPort: 0,
          discoveryTransport: NoopDiscoveryTransport(),
          sseDebounce: const Duration(milliseconds: 40),
          sseMaxWait: const Duration(milliseconds: 120),
        );
        final clientService = LanSyncService(
          db: tempClient.db,
          deviceId: 'client-sse-1',
          deviceName: 'Android-Phone',
          peerStore: peerStoreClient,
          clock: clockClient,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        addTearDown(hostService.dispose);
        addTearDown(clientService.dispose);

        var peersChangedCount = 0;
        final peerSub = clientService.onPeersChanged.listen((_) {
          peersChangedCount++;
        });
        addTearDown(peerSub.cancel);

        final session = await hostService.startHost();
        await clientService.syncWithPairCode(
          host: session.host,
          port: session.port,
          pairCode: session.pairCode,
        );
        expect(peersChangedCount, 1);
        expect(clientService.deviceId, 'client-sse-1');

        final peer = (await clientService.listRememberedPeers()).first;
        final events = <LanSyncSseEvent>[];
        final changeCompleter = Completer<LanSyncSseEvent>();
        final helloCompleter = Completer<LanSyncSseEvent>();
        final sub = clientService.openEventStream(peer).listen((event) {
          events.add(event);
          if (event.type == LanSyncSseEventType.hello &&
              !helloCompleter.isCompleted) {
            helloCompleter.complete(event);
          } else if (event.type == LanSyncSseEventType.change &&
              !changeCompleter.isCompleted) {
            changeCompleter.complete(event);
          }
        });
        addTearDown(sub.cancel);

        await helloCompleter.future.timeout(const Duration(seconds: 2));
        hostService.notifyLocalDataChanged();
        final change =
            await changeCompleter.future.timeout(const Duration(seconds: 2));
        expect(change.revision, 1);

        await clientService.removeRememberedPeer(peer.peerDeviceId);
        await pumpEventQueue();
        expect(peersChangedCount, 2);
      },
    );
  });
}
