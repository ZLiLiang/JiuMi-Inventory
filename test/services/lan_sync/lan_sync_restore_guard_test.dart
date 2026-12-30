import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_event_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_foreground_watcher.dart';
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
  group('LAN Sync restore syncEpoch guard E2E', () {
    late Directory tempDir;
    late TempFileTestDatabase hostDbHandle;
    late TempFileTestDatabase clientDbHandle;
    late FakeClock clock;
    late SyncPeerStore hostPeerStore;
    late SyncPeerStore clientPeerStore;
    late LanSyncService hostService;
    late LanSyncService clientService;
    late InventoryService hostInventory;
    late InventoryService clientInventory;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('jiumi_epoch_guard_');
      clock = FakeClock(DateTime.utc(2026, 5, 1, 9, 0));
      hostDbHandle = await createTempFileTestDatabase(
        deviceId: 'win-host-1',
        clock: clock,
        fileName: 'host.sqlite',
      );
      clientDbHandle = await createTempFileTestDatabase(
        deviceId: 'android-client-1',
        clock: clock,
        fileName: 'client.sqlite',
      );
      hostPeerStore = SyncPeerStore(
        filePath: p.join(tempDir.path, 'host_peers.json'),
      );
      clientPeerStore = SyncPeerStore(
        filePath: p.join(tempDir.path, 'client_peers.json'),
      );
      hostService = LanSyncService(
        db: hostDbHandle.db,
        deviceId: 'win-host-1',
        deviceName: 'Windows-Store-PC',
        peerStore: hostPeerStore,
        clock: clock,
        hostBindAddress: InternetAddress.loopbackIPv4,
        hostAdvertisedIp: '127.0.0.1',
        discoveryTransport: NoopDiscoveryTransport(),
        sseDebounce: const Duration(milliseconds: 40),
        sseMaxWait: const Duration(milliseconds: 120),
      );
      clientService = LanSyncService(
        db: clientDbHandle.db,
        deviceId: 'android-client-1',
        deviceName: 'Android-Phone',
        peerStore: clientPeerStore,
        clock: clock,
        discoveryTransport: NoopDiscoveryTransport(),
      );
      hostInventory = InventoryService(
        db: hostDbHandle.db,
        deviceId: 'win-host-1',
        clock: clock,
      );
      clientInventory = InventoryService(
        db: clientDbHandle.db,
        deviceId: 'android-client-1',
        clock: clock,
      );
    });

    tearDown(() async {
      await clientService.dispose();
      await hostService.dispose();
      await hostDbHandle.dispose();
      await clientDbHandle.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<LanSyncHostSession> pairAndInitialSync() async {
      final session = await hostService.startHost(port: 0);
      await clientService.syncWithPairCode(
        host: session.host,
        port: session.port,
        pairCode: session.pairCode,
      );
      return session;
    }

    test(
      'handshake and SSE hello/change carry hostSyncEpoch and reflect rotated epoch after host restore',
      () async {
        final session = await pairAndInitialSync();
        final initialEpoch = await hostPeerStore.getOrCreateHostSyncEpoch();
        final peer = (await clientService.listRememberedPeers()).single;
        expect(peer.lastPeerSyncEpoch, initialEpoch);

        // Connect SSE and verify hello + change carry initialEpoch.
        final events = <LanSyncSseEvent>[];
        final helloCompleter = Completer<LanSyncSseEvent>();
        final changeCompleter = Completer<LanSyncSseEvent>();
        final sub = const LanSyncEventClient().openEventStream(peer).listen((e) {
          events.add(e);
          if (e.type == LanSyncSseEventType.hello && !helloCompleter.isCompleted) {
            helloCompleter.complete(e);
          } else if (e.type == LanSyncSseEventType.change &&
              !changeCompleter.isCompleted) {
            changeCompleter.complete(e);
          }
        });
        addTearDown(sub.cancel);

        final hello = await helloCompleter.future.timeout(
          const Duration(seconds: 3),
        );
        expect(hello.hostSyncEpoch, initialEpoch);

        hostService.notifyLocalDataChanged();
        final change = await changeCompleter.future.timeout(
          const Duration(seconds: 3),
        );
        expect(change.hostSyncEpoch, initialEpoch);
        await sub.cancel();

        // Simulate Windows completing a .jmbak restore: stop host, rotate epoch, restart host.
        await hostService.stopHost();
        final rotatedEpoch = await hostService.rotateHostSyncEpoch();
        expect(rotatedEpoch, isNot(initialEpoch));
        final restarted = await hostService.startHost(port: session.port);

        // Verify SSE hello now carries the rotated epoch.
        final nextHello = await const LanSyncEventClient()
            .openEventStream(
              SyncPeerRecord(
                peerDeviceId: peer.peerDeviceId,
                displayName: peer.displayName,
                lastHost: restarted.host,
                lastPort: restarted.port,
                pairToken: peer.pairToken,
                tokenExpiresAtUtc: peer.tokenExpiresAtUtc,
                lastSyncedAtUtc: peer.lastSyncedAtUtc,
                lastPeerSyncEpoch: peer.lastPeerSyncEpoch,
              ),
            )
            .first
            .timeout(const Duration(seconds: 3));
        expect(nextHello.type, LanSyncSseEventType.hello);
        expect(nextHello.hostSyncEpoch, rotatedEpoch);
      },
    );

    test(
      'host epoch mismatch during syncWithPeer persists guard, aborts before /sync/exchange, and blocks silent merge',
      () async {
        final session = await pairAndInitialSync();
        final initialEpoch = await hostPeerStore.getOrCreateHostSyncEpoch();

        // Add a local edit on Android that MUST NOT be silently merged into host after host restore.
        final clientWarehouse = (await clientInventory.listWarehouses()).first;
        await clientInventory.registerStock(
          warehouseId: clientWarehouse.id,
          itemCode: 'ANDROID-NEW-01',
          color: '黑',
          size: 'L',
          quantity: 5,
        );

        // Host restores backup -> rotates hostSyncEpoch and restarts.
        await hostService.stopHost();
        final rotatedEpoch = await hostService.rotateHostSyncEpoch();
        await hostService.startHost(port: session.port);

        final peer = (await clientService.listRememberedPeers()).single;
        final guardEvents = <SyncRestoreConflictGuard?>[];
        final guardSub =
            clientService.onRestoreConflictGuardChanged.listen(guardEvents.add);
        addTearDown(guardSub.cancel);

        await expectLater(
          () => clientService.syncWithPeer(peer),
          throwsA(
            isA<LanSyncException>().having(
              (e) => e.code,
              'code',
              LanSyncErrorCode.restoreConflictGuardActive,
            ),
          ),
        );

        // Guard persisted with hostEpochMismatch reason and epochs.
        final persistedGuard = await clientPeerStore.getRestoreConflictGuard();
        expect(persistedGuard, isNotNull);
        expect(
          persistedGuard!.reason,
          SyncRestoreConflictReason.hostEpochMismatch,
        );
        expect(persistedGuard.expectedEpoch, initialEpoch);
        expect(persistedGuard.observedHostEpoch, rotatedEpoch);
        expect(guardEvents.whereType<SyncRestoreConflictGuard>(), isNotEmpty);

        // Crucial: no silent merge occurred on host!
        final hostWarehouse = (await hostInventory.listWarehouses()).first;
        final hostStyles = await hostInventory.listWarehouseInventory(
          warehouseId: hostWarehouse.id,
        );
        expect(
          hostStyles.where((s) => s.style.itemCode == 'ANDROID-NEW-01'),
          isEmpty,
        );

        // Explicit bidirectional merge resolves the conflict, merges data, updates
        // lastPeerSyncEpoch, and clears the persisted guard.
        final summary = await clientService
            .resolveRestoreConflictWithBidirectionalMerge(peer);
        expect(summary.sentCount, greaterThan(0));
        expect(await clientPeerStore.getRestoreConflictGuard(), isNull);
        final updatedPeer = (await clientService.listRememberedPeers()).single;
        expect(updatedPeer.lastPeerSyncEpoch, rotatedEpoch);

        final hostStylesAfterMerge = await hostInventory.listWarehouseInventory(
          warehouseId: hostWarehouse.id,
        );
        expect(
          hostStylesAfterMerge
              .where((s) => s.style.itemCode == 'ANDROID-NEW-01'),
          hasLength(1),
        );
      },
    );

    test(
      'host epoch mismatch detected on SSE hello persists guard and pauses watcher without triggering auto-sync',
      () async {
        final session = await pairAndInitialSync();
        await hostService.stopHost();
        final rotatedEpoch = await hostService.rotateHostSyncEpoch();
        await hostService.startHost(port: session.port);

        final detectedChanges = <int>[];
        final guardTriggered = Completer<SyncRestoreConflictGuard>();
        final guardSub =
            clientService.onRestoreConflictGuardChanged.listen((guard) {
          if (guard != null && !guardTriggered.isCompleted) {
            guardTriggered.complete(guard);
          }
        });
        addTearDown(guardSub.cancel);

        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: detectedChanges.add,
        );
        addTearDown(watcher.dispose);

        watcher.start();
        final guard = await guardTriggered.future.timeout(
          const Duration(seconds: 3),
        );
        expect(guard.reason, SyncRestoreConflictReason.hostEpochMismatch);
        expect(guard.observedHostEpoch, rotatedEpoch);

        // Subsequent host mutations must not trigger remote change detection while guarded.
        hostService.notifyLocalDataChanged();
        await Future<void>.delayed(const Duration(milliseconds: 160));
        expect(detectedChanges, isEmpty);
      },
    );

    test(
      'local Android restore guard pauses syncWithPeer and SSE watcher until explicitly merged',
      () async {
        await pairAndInitialSync();

        final guard = await clientService.markLocalBackupRestored();
        expect(guard, isNotNull);
        expect(guard!.reason, SyncRestoreConflictReason.localBackupRestored);

        final peer = (await clientService.listRememberedPeers()).single;
        await expectLater(
          () => clientService.syncWithPeer(peer),
          throwsA(
            isA<LanSyncException>().having(
              (e) => e.code,
              'code',
              LanSyncErrorCode.restoreConflictGuardActive,
            ),
          ),
        );

        final detectedChanges = <int>[];
        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: detectedChanges.add,
        );
        addTearDown(watcher.dispose);

        watcher.start();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(hostService.activeHostSseClientCount, 0);

        hostService.notifyLocalDataChanged();
        await Future<void>.delayed(const Duration(milliseconds: 120));
        expect(detectedChanges, isEmpty);

        // Resolving via bidirectional merge clears the guard and resumes SSE.
        await clientService.resolveRestoreConflictWithBidirectionalMerge(peer);
        expect(await clientService.getRestoreConflictGuard(), isNull);

        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(hostService.activeHostSseClientCount, 1);
      },
    );

    test(
      'legacy host omitting hostSyncEpoch in handshake and SSE does not trigger restore guard',
      () async {
        final server = LanSyncServer(
          db: hostDbHandle.db,
          deviceId: 'win-legacy-1',
          deviceName: 'Legacy-Windows-PC',
          peerStore: hostPeerStore,
          clock: clock,
          discoveryTransport: NoopDiscoveryTransport(),
        );
        final session = await server.start(
          bindAddress: InternetAddress.loopbackIPv4,
          port: 0,
          advertisedHost: '127.0.0.1',
        );
        addTearDown(server.dispose);

        // Wrap real server handler in a legacy proxy that strips hostSyncEpoch
        // from POST /sync/handshake and GET /sync/events.
        final baseHandler = server.buildHandler();
        final proxyServer = await shelf_io.serve(
          (Request request) async {
            final response = await baseHandler(request);
            if (request.method == 'POST' &&
                request.url.path == 'sync/handshake' &&
                response.statusCode == HttpStatus.ok) {
              final raw = await response.readAsString();
              final map = Map<String, dynamic>.from(
                jsonDecode(raw) as Map<String, dynamic>,
              )..remove('hostSyncEpoch');
              return Response.ok(
                jsonEncode(map),
                headers: const {
                  HttpHeaders.contentTypeHeader:
                      'application/json; charset=utf-8',
                },
              );
            }
            if (request.method == 'GET' &&
                request.url.path == 'sync/events' &&
                response.statusCode == HttpStatus.ok) {
              final strippedStream = response
                  .read()
                  .transform(utf8.decoder)
                  .map((chunk) => chunk.replaceAll(
                        RegExp(r',"hostSyncEpoch":"[^"]*"'),
                        '',
                      ))
                  .map(utf8.encode);
              return Response.ok(
                strippedStream,
                headers: response.headers,
                context: const {'shelf.io.buffer_output': false},
              );
            }
            return response;
          },
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(() => proxyServer.close(force: true));

        // Pair and sync twice against legacy proxy.
        await clientService.syncWithPairCode(
          host: '127.0.0.1',
          port: proxyServer.port,
          pairCode: session.pairCode,
        );
        final peer = (await clientService.listRememberedPeers()).single;
        expect(peer.lastPeerSyncEpoch, isNull);
        expect(await clientService.getRestoreConflictGuard(), isNull);

        await clientService.syncWithPeer(peer);
        expect(await clientService.getRestoreConflictGuard(), isNull);

        // SSE hello without hostSyncEpoch also does not trigger guard.
        final helloCompleter = Completer<LanSyncSseEvent>();
        final watcher = LanSyncForegroundWatcher(
          lanSyncService: clientService,
          onRemoteChangeDetected: (_) {},
          onEvent: (e) {
            if (e.type == LanSyncSseEventType.hello &&
                !helloCompleter.isCompleted) {
              helloCompleter.complete(e);
            }
          },
        );
        addTearDown(watcher.dispose);
        watcher.start();
        final hello = await helloCompleter.future.timeout(
          const Duration(seconds: 3),
        );
        expect(hello.hostSyncEpoch, isNull);
        expect(await clientService.getRestoreConflictGuard(), isNull);
      },
    );

    test(
      'rediscoverPeerAddress preserves lastPeerSyncEpoch when host endpoint changes',
      () async {
        final peer = const SyncPeerRecord(
          peerDeviceId: 'win-host-1',
          displayName: 'Windows-Store-PC',
          lastHost: '192.168.1.10',
          lastPort: 45890,
          pairToken: 'tok-abc',
          tokenExpiresAtUtc: 4102444800000,
          lastSyncedAtUtc: 1700000000000,
          lastPeerSyncEpoch: 'epoch-keep-me',
        );
        await clientPeerStore.upsertPeer(peer);

        final discovery = _StaticDiscoveryTransport(
          const LanDiscoveryAnnouncement(
            deviceId: 'win-host-1',
            deviceName: 'Windows-Store-PC',
            host: '192.168.1.99',
            port: 45892,
            protocolVersion: LanSyncProtocol.protocolVersion,
          ),
        );
        final rediscoveryClientService = LanSyncService(
          db: clientDbHandle.db,
          deviceId: 'android-client-1',
          deviceName: 'Android-Phone',
          peerStore: clientPeerStore,
          clock: clock,
          discoveryTransport: discovery,
        );
        addTearDown(rediscoveryClientService.dispose);

        final updated =
            await rediscoveryClientService.rediscoverPeerAddress(peer);
        expect(updated, isNotNull);
        expect(updated!.lastHost, '192.168.1.99');
        expect(updated.lastPort, 45892);
        expect(updated.lastPeerSyncEpoch, 'epoch-keep-me');

        final persisted = await clientPeerStore.findPeer('win-host-1');
        expect(persisted, isNotNull);
        expect(persisted!.lastHost, '192.168.1.99');
        expect(persisted.lastPort, 45892);
        expect(persisted.lastPeerSyncEpoch, 'epoch-keep-me');
      },
    );

    test(
      're-pairing via pair code clears persisted restore conflict guard and notifies onRestoreConflictGuardChanged(null)',
      () async {
        final session = await pairAndInitialSync();

        // Simulate a restore conflict guard active on the client (e.g. local restore).
        final activeGuard = await clientService.markLocalBackupRestored(
          requireRememberedPeer: true,
        );
        expect(activeGuard, isNotNull);

        final guardEvents = <SyncRestoreConflictGuard?>[];
        final sub = clientService.onRestoreConflictGuardChanged.listen(
          guardEvents.add,
        );
        addTearDown(sub.cancel);

        // Re-pair via pair code should clear the guard and emit null.
        await clientService.syncWithPairCode(
          host: session.host,
          port: session.port,
          pairCode: session.pairCode,
        );

        expect(await clientPeerStore.getRestoreConflictGuard(), isNull);
        expect(guardEvents, [null]);
      },
    );
  });
}

class _StaticDiscoveryTransport implements LanDiscoveryTransport {
  const _StaticDiscoveryTransport(this._announcement);

  final LanDiscoveryAnnouncement? _announcement;

  @override
  bool get isResponderRunning => false;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {}

  @override
  Future<void> stopResponder() async {}

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    Duration timeout = LanSyncProtocol.defaultDiscoveryTimeout,
  }) async {
    return _announcement?.deviceId == targetDeviceId ? _announcement : null;
  }
}
