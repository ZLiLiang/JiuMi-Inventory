import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/features/lan_sync/lan_sync_page.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/test_database.dart';

class _MemoryPlatformIO implements PlatformIO {
  final Map<String, String> _files = {};

  @override
  Future<bool> fileExists(String path) async => _files.containsKey(path);

  @override
  Future<void> ensureDirectory(String path) async {}

  @override
  Future<bool> isDirectoryWritable(String path) async => true;

  @override
  Future<String?> readTextFile(String path) async => _files[path];

  @override
  Future<void> writeTextFileAtomic(String path, String content) async {
    _files[path] = content;
  }
}

Widget _wrapWithApp(Widget home) {
  return MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: home,
  );
}

void main() {
  late AppDatabase dbHost;
  late AppDatabase dbClient;
  late FakeClock clockHost;
  late FakeClock clockClient;
  late InventoryService inventoryHost;
  late InventoryService inventoryClient;
  late LanSyncService hostSyncService;
  late LanSyncService clientSyncService;
  HttpOverrides? previousHttpOverrides;

  setUp(() async {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    clockHost = FakeClock(DateTime.utc(2026, 12, 15, 11, 0, 0));
    clockClient = FakeClock(DateTime.utc(2026, 12, 15, 11, 0, 0));
    dbHost = createInMemoryTestDatabase(
      deviceId: 'host-device-1',
      clock: clockHost,
    );
    dbClient = createInMemoryTestDatabase(
      deviceId: 'client-device-2',
      clock: clockClient,
    );
    await dbHost.listWarehouses();
    await dbClient.listWarehouses();

    inventoryHost = InventoryService(
      db: dbHost,
      deviceId: 'host-device-1',
      clock: clockHost,
    );
    inventoryClient = InventoryService(
      db: dbClient,
      deviceId: 'client-device-2',
      clock: clockClient,
    );

    hostSyncService = LanSyncService(
      db: dbHost,
      deviceId: 'host-device-1',
      deviceName: 'Windows-收银台',
      peerStore: SyncPeerStore(
        filePath: '/mem/host_sync_peers.json',
        platformIO: _MemoryPlatformIO(),
      ),
      clock: clockHost,
      hostBindAddress: InternetAddress.loopbackIPv4,
      hostAdvertisedIp: '127.0.0.1',
    );

    clientSyncService = LanSyncService(
      db: dbClient,
      deviceId: 'client-device-2',
      deviceName: 'Android-门店手机',
      peerStore: SyncPeerStore(
        filePath: '/mem/client_sync_peers.json',
        platformIO: _MemoryPlatformIO(),
      ),
      clock: clockClient,
      hostBindAddress: InternetAddress.loopbackIPv4,
      hostAdvertisedIp: '127.0.0.1',
    );
  });

  tearDown(() async {
    HttpOverrides.global = previousHttpOverrides;
    await hostSyncService.dispose();
    await clientSyncService.dispose();
    await dbHost.close();
    await dbClient.close();
  });

  testWidgets('host tab displays QR code, IP, port, 6-digit pair code and refreshes code',
      (tester) async {
    await tester.pumpWidget(
      _wrapWithApp(
        LanSyncPage(
          lanSyncService: hostSyncService,
          enableQrScanner: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Windows mode hides QR scanner button.
    expect(find.byKey(const Key('lan_sync_scan_qr_button')), findsNothing);

    // Switch to Host tab.
    await tester.tap(find.text('作为被连接端'));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('lan_sync_start_host_button')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lan_sync_host_qr')), findsOneWidget);
    expect(find.text('127.0.0.1'), findsOneWidget);
    expect(find.text('Windows-收银台'), findsOneWidget);

    final initialCode = hostSyncService.currentHostSession!.pairCode;
    expect(find.text(initialCode), findsOneWidget);

    // Refresh pair code updates displayed code.
    final refreshBtn = find.byKey(const Key('lan_sync_refresh_code_button'));
    await tester.ensureVisible(refreshBtn);
    await tester.pumpAndSettle();
    await tester.tap(refreshBtn);
    await tester.pumpAndSettle();
    final updatedCode = hostSyncService.currentHostSession!.pairCode;
    expect(find.text(updatedCode), findsOneWidget);
  });

  testWidgets(
      'mobile screen manual sync pulls host inventory, refreshes list, and shows result snackbar',
      (tester) async {
    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '9988',
      color: '酒红',
      size: 'M',
      quantity: 12,
    );

    final session = await tester.runAsync(() => hostSyncService.startHost());

    await tester.pumpWidget(
      _wrapWithApp(
        MobileInventoryScreen(
          inventoryService: inventoryClient,
          storageMode: StorageMode.androidPrivate,
          deviceId: 'client-device-2',
          lanSyncService: clientSyncService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially empty on client.
    expect(find.text('9988'), findsNothing);

    // Open LAN sync page from Mobile top bar.
    await tester.tap(find.byKey(const Key('mobile_lan_sync_button')));
    await tester.pumpAndSettle();

    // Android mode shows QR scan button + manual form.
    expect(find.byKey(const Key('lan_sync_scan_qr_button')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('lan_sync_host_field')),
      session!.host,
    );
    await tester.enterText(
      find.byKey(const Key('lan_sync_port_field')),
      '${session.port}',
    );
    await tester.enterText(
      find.byKey(const Key('lan_sync_pair_code_field')),
      session.pairCode,
    );

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('lan_sync_start_manual_button')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    // Returned to main mobile screen with refreshed inventory & summary SnackBar!
    expect(find.text('9988'), findsOneWidget);
    expect(find.textContaining('酒红'), findsOneWidget);
    expect(find.textContaining('同步完成：发送'), findsOneWidget);
  });

  testWidgets(
      'remembered peer shows pinned one-tap sync button and clear error fallback when host is offline',
      (tester) async {
    final session = await tester.runAsync(() => hostSyncService.startHost());
    await tester.runAsync(
      () => clientSyncService.syncWithPairCode(
        host: session!.host,
        port: session.port,
        pairCode: session.pairCode,
      ),
    );

    // Stop host so one-tap reconnect triggers unreachable error + fallback hint.
    await tester.runAsync(() => hostSyncService.stopHost());

    await tester.pumpWidget(
      _wrapWithApp(
        LanSyncPage(
          lanSyncService: clientSyncService,
          enableQrScanner: true,
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    final oneTapBtn = find.byKey(const Key('lan_sync_one_tap_host-device-1'));
    expect(oneTapBtn, findsOneWidget);
    expect(find.text('一键同步 Windows-收银台'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(oneTapBtn);
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        if (find
            .byKey(const Key('lan_sync_reconnect_fallback_hint'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
    });
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('lan_sync_reconnect_fallback_hint')),
      findsOneWidget,
    );
    // Manual form and QR button remain immediately accessible for fallback.
    expect(find.byKey(const Key('lan_sync_host_field')), findsOneWidget);
    expect(find.byKey(const Key('lan_sync_scan_qr_button')), findsOneWidget);
  });

  testWidgets('Windows screen opens LanSyncPage and refreshes after sync',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '7700',
      color: '卡其',
      size: 'XL',
      quantity: 9,
    );
    final session = await tester.runAsync(() => hostSyncService.startHost());

    await tester.pumpWidget(
      _wrapWithApp(
        WindowsInventoryScreen(
          inventoryService: inventoryClient,
          storageMode: StorageMode.windowsInstalled,
          deviceId: 'client-device-2',
          lanSyncService: clientSyncService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('局域网同步'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('lan_sync_host_field')),
      session!.host,
    );
    await tester.enterText(
      find.byKey(const Key('lan_sync_port_field')),
      '${session.port}',
    );
    await tester.enterText(
      find.byKey(const Key('lan_sync_pair_code_field')),
      session.pairCode,
    );

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('lan_sync_start_manual_button')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('7700'), findsOneWidget);
    expect(find.textContaining('同步完成：发送'), findsOneWidget);
  });

  testWidgets('Android QR scan callback parses QR payload and completes sync',
      (tester) async {
    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '5511',
      color: '杏色',
      size: 'S',
      quantity: 6,
    );
    final session = await tester.runAsync(() => hostSyncService.startHost());

    LanSyncSummary? completed;
    await tester.pumpWidget(
      _wrapWithApp(
        LanSyncPage(
          lanSyncService: clientSyncService,
          enableQrScanner: true,
          scanQrOverride: (_) async => session!.qrPayload.toJsonString(),
          onSyncCompleted: (summary) => completed = summary,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('lan_sync_scan_qr_button')));
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (completed == null && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();

    expect(completed, isNotNull);
    expect(completed!.receivedCount, greaterThan(0));
    final invClient = await tester.runAsync(
      () => inventoryClient.listWarehouseInventory(
        warehouseId: WarehouseIds.warehouseA,
      ),
    );
    expect(invClient!.single.style.itemCode, '5511');
  });
}
