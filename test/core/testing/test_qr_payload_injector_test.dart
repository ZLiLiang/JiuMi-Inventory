import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/test_mode_config.dart';
import 'package:jiumi_inventory/core/testing/test_mode_platform_io.dart';
import 'package:jiumi_inventory/core/testing/test_mode_runtime.dart';
import 'package:jiumi_inventory/core/testing/test_qr_payload_injector.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/features/lan_sync/lan_sync_page.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_lan_sync_support.dart';
import '../../support/test_database.dart';

void main() {
  test('TestQrPayloadInjector delivers queued payloads FIFO and tracks consumption', () async {
    final injector = TestQrPayloadInjector();
    expect(injector.hasPending, isFalse);
    expect(await injector.nextPayload(), isNull);

    injector.enqueue('jiumi-sync://v1?host=127.0.0.1&port=12345&code=111111');
    injector.enqueue(null);
    injector.enqueue('jiumi-sync://v1?host=127.0.0.1&port=12345&code=222222');
    expect(injector.hasPending, isTrue);

    expect(
      await injector.nextPayload(),
      'jiumi-sync://v1?host=127.0.0.1&port=12345&code=111111',
    );
    expect(await injector.nextPayload(), isNull);
    expect(
      await injector.nextPayload(),
      'jiumi-sync://v1?host=127.0.0.1&port=12345&code=222222',
    );
    expect(injector.hasPending, isFalse);
    expect(injector.consumedPayloads, [
      'jiumi-sync://v1?host=127.0.0.1&port=12345&code=111111',
      null,
      'jiumi-sync://v1?host=127.0.0.1&port=12345&code=222222',
    ]);

    injector.enqueue('jiumi-sync://v1?host=127.0.0.1&port=12345&code=333333');
    injector.clear();
    expect(injector.hasPending, isFalse);
  });

  test('TestModeRuntime wires TestModePlatformIO and TestQrPayloadInjector into AppSession', () async {
    final runtime = TestModeRuntime();
    final session = await runtime.activateAndBootstrap(
      config: const TestModeConfig(enabled: true),
      fallbackTargetOs: TargetOs.android,
      forwardErrorsToPreviousHandlers: false,
    );
    try {
      expect(runtime.platformIO, isA<TestModePlatformIO>());
      expect(session.platformIO, same(runtime.platformIO));
      expect(session.lanSyncQrScannerOverride, isNotNull);
    } finally {
      await session.database.close();
      await runtime.dispose();
    }
  });

  testWidgets(
    'openLanSyncPage with TestQrPayloadInjector executes real QR parsing and loopback 127.0.0.1 sync',
    (tester) async {
      final previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final hostTemp = await tester.runAsync(
        () => createTempFileTestDatabase(
          deviceId: '11111111-1111-4111-8111-111111111111',
        ),
      );
      final clientTemp = await tester.runAsync(
        () => createTempFileTestDatabase(
          deviceId: '22222222-2222-4222-8222-222222222222',
        ),
      );
      late LanSyncService hostSync;
      late LanSyncService clientSync;
      try {
        await tester.runAsync(() async {
          await hostTemp!.db.listWarehouses();
          await clientTemp!.db.listWarehouses();

          final hostInventory = InventoryService(
            db: hostTemp.db,
            deviceId: '11111111-1111-4111-8111-111111111111',
          );
          await hostInventory.registerStock(
            warehouseId: WarehouseIds.warehouseA,
            itemCode: 'QR-SYNC-100',
            color: '藏青',
            size: 'L',
            quantity: 9,
          );

          hostSync = LanSyncService(
            db: hostTemp.db,
            deviceId: '11111111-1111-4111-8111-111111111111',
            deviceName: 'Loopback-Host',
            peerStore: SyncPeerStore(
              filePath: p.join(hostTemp.directory.path, 'sync_peers.json'),
            ),
            hostBindAddress: InternetAddress.loopbackIPv4,
            hostAdvertisedIp: '127.0.0.1',
            hostPreferredPort: 0,
            discoveryTransport: NoopDiscoveryTransport(),
          );
          clientSync = LanSyncService(
            db: clientTemp.db,
            deviceId: '22222222-2222-4222-8222-222222222222',
            deviceName: 'Loopback-Client',
            peerStore: SyncPeerStore(
              filePath: p.join(clientTemp.directory.path, 'sync_peers.json'),
            ),
            hostBindAddress: InternetAddress.loopbackIPv4,
            hostAdvertisedIp: '127.0.0.1',
            hostPreferredPort: 0,
            discoveryTransport: NoopDiscoveryTransport(),
          );
        });

        final hostSession = (await tester.runAsync(() => hostSync.startHost()))!;
        final encodedQr = hostSession.qrPayload.toJsonString();
        final qrInjector = TestQrPayloadInjector()..enqueue(encodedQr);

        var refreshed = false;
        String? toastMessage;

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const Key('open_sync_btn'),
                    onPressed: () {
                      openLanSyncPage(
                        context: context,
                        lanSyncService: clientSync,
                        enableQrScanner: true,
                        scanQrOverride: qrInjector.scanQr,
                        onRefreshInventory: () async {
                          refreshed = true;
                        },
                        onShowMessage: (msg) {
                          toastMessage = msg;
                        },
                      );
                    },
                    child: const Text('Open Sync'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('open_sync_btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('lan_sync_scan_qr_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('lan_sync_scan_qr_button')));

        // Wait for real loopback HTTP sync to finish and pop back.
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!refreshed && DateTime.now().isBefore(deadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump();
        }

        expect(refreshed, isTrue);
        expect(toastMessage, isNotNull);
        expect(qrInjector.consumedPayloads, [encodedQr]);

        final clientInventory = InventoryService(
          db: clientTemp!.db,
          deviceId: '22222222-2222-4222-8222-222222222222',
        );
        final syncedStyles = (await tester.runAsync(
          () => clientInventory.listWarehouseInventory(
            warehouseId: WarehouseIds.warehouseA,
          ),
        ))!;
        expect(syncedStyles.map((s) => s.style.itemCode), contains('QR-SYNC-100'));
        expect(syncedStyles.single.skus.single.onHandQuantity, 9);
      } finally {
        HttpOverrides.global = previousHttpOverrides;
        await tester.runAsync(() async {
          await hostSync.dispose();
          await clientSync.dispose();
          await hostTemp?.dispose();
          await clientTemp?.dispose();
        });
      }
    },
  );
}
