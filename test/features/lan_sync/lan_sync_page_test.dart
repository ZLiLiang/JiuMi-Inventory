import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/features/lan_sync/lan_sync_page.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/windows_inventory/widgets/dialog_components.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';
import '../../support/test_database.dart';

class _MemoryPlatformIO extends FakePlatformIO {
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
    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrapWithApp(
          LanSyncPage(
            lanSyncService: hostSyncService,
            enableQrScanner: false,
          ),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (!hostSyncService.isHosting && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    // Windows mode defaults directly to the Host tab (hides QR scanner) and auto-starts host.
    expect(find.byKey(const Key('lan_sync_scan_qr_button')), findsNothing);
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
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (find.byType(LanSyncPage).evaluate().isNotEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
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
            .textContaining('无法连接，请确认在同一 Wi-Fi')
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
    });
    await tester.pumpAndSettle();

    expect(find.textContaining('免服务器双向同步'), findsNothing);
    expect(
      find.text('无法连接，请确认在同一 Wi-Fi 且对方已开启服务，或重新扫码配对'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('lan_sync_reconnect_fallback_hint')),
      findsNothing,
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

    await tester.runAsync(() async {
      await tester.tap(find.text('局域网同步'));
      await tester.pump();
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (!clientSyncService.isHosting && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    // Windows defaults to Host tab; switch to Connect tab for manual client sync.
    await tester.tap(find.text('连接另一端'));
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

  testWidgets(
      'Windows LanSyncPage defaults to Host tab showing live background status and keeps host running after closing',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '8822',
      color: '藏青',
      size: 'M',
      quantity: 15,
    );
    final session = await tester.runAsync(() => hostSyncService.startHost());

    await tester.pumpWidget(
      _wrapWithApp(
        WindowsInventoryScreen(
          inventoryService: inventoryHost,
          storageMode: StorageMode.windowsInstalled,
          deviceId: 'host-device-1',
          lanSyncService: hostSyncService,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.text('局域网同步'));
      await tester.pump();
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (!clientSyncService.isHosting && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    // Immediately shows Host / QR tab with live running background status.
    expect(find.byKey(const Key('lan_sync_host_qr')), findsOneWidget);
    expect(find.text('后台运行中（关闭此页保持开启）'), findsOneWidget);
    expect(find.text('127.0.0.1'), findsOneWidget);
    expect(find.text('${session!.port}'), findsOneWidget);

    // Navigate back to Windows main screen.
    await tester.tap(find.byKey(const Key('lan_sync_back_button')));
    await tester.pumpAndSettle();

    // Host must remain running and continue accepting sync requests.
    expect(hostSyncService.isHosting, isTrue);
    final summary = await tester.runAsync(
      () => clientSyncService.syncWithPairCode(
        host: session.host,
        port: session.port,
        pairCode: session.pairCode,
      ),
    );
    expect(summary!.receivedCount, greaterThan(0));
  });

  testWidgets(
      'Windows app bootstrap automatically starts LAN Sync host in the background without opening LanSyncPage',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: '3030',
      color: '墨绿',
      size: 'L',
      quantity: 4,
    );

    await tester.runAsync(() async {
      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          sessionFuture: Future.value(
            AppSession(
              database: dbHost,
              storageMode: StorageMode.windowsInstalled,
              deviceId: 'host-device-1',
              clock: clockHost,
              lanSyncService: hostSyncService,
            ),
          ),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while ((!hostSyncService.isHosting ||
              find.text('3030').evaluate().isEmpty) &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pump();

    expect(find.byType(WindowsInventoryScreen), findsOneWidget);
    expect(hostSyncService.isHosting, isTrue);

    final session = hostSyncService.currentHostSession!;
    final summary = await tester.runAsync(
      () => clientSyncService.syncWithPairCode(
        host: session.host,
        port: session.port,
        pairCode: session.pairCode,
      ),
    );
    expect(summary!.receivedCount, greaterThan(0));
  });

  testWidgets(
      'Windows app bootstrap handles offline local network non-fatally without blocking startup',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final offlineSyncService = LanSyncService(
      db: dbHost,
      deviceId: 'host-device-1',
      deviceName: 'Windows-离线',
      peerStore: SyncPeerStore(
        filePath: '/mem/offline_sync_peers.json',
        platformIO: _MemoryPlatformIO(),
      ),
      clock: clockHost,
      localIpResolver: () async => null,
    );
    addTearDown(offlineSyncService.dispose);

    await tester.pumpWidget(
      JiuMiInventoryApp(
        targetPlatformOverride: TargetPlatform.windows,
        sessionFuture: Future.value(
          AppSession(
            database: dbHost,
            storageMode: StorageMode.windowsInstalled,
            deviceId: 'host-device-1',
            clock: clockHost,
            lanSyncService: offlineSyncService,
          ),
        ),
      ),
    );

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(find.byType(WindowsInventoryScreen), findsOneWidget);
    expect(find.text('仓库 A'), findsOneWidget);
    expect(offlineSyncService.isHosting, isFalse);
  });

  testWidgets(
      'Android app bootstrap does not auto-start LAN Sync host in the background',
      (tester) async {
    await tester.pumpWidget(
      JiuMiInventoryApp(
        targetPlatformOverride: TargetPlatform.android,
        sessionFuture: Future.value(
          AppSession(
            database: dbClient,
            storageMode: StorageMode.androidPrivate,
            deviceId: 'client-device-2',
            clock: clockClient,
            lanSyncService: clientSyncService,
          ),
        ),
      ),
    );

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(find.byType(MobileInventoryScreen), findsOneWidget);
    expect(clientSyncService.isHosting, isFalse);
  });

  testWidgets(
      'Windows LanSyncPage auto-retries startHost on open when host was not running after offline launch',
      (tester) async {
    var online = false;
    final recoveringSyncService = LanSyncService(
      db: dbHost,
      deviceId: 'host-device-1',
      deviceName: 'Windows-恢复上线',
      peerStore: SyncPeerStore(
        filePath: '/mem/recovering_sync_peers.json',
        platformIO: _MemoryPlatformIO(),
      ),
      clock: clockHost,
      hostBindAddress: InternetAddress.loopbackIPv4,
      localIpResolver: () async => online ? '127.0.0.1' : null,
    );
    addTearDown(recoveringSyncService.dispose);

    // Simulate offline launch: auto-start fails non-fatally.
    expect(recoveringSyncService.currentHostSession, isNull);

    // Network comes back online before user opens LanSyncPage.
    online = true;

    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrapWithApp(
          LanSyncPage(
            lanSyncService: recoveringSyncService,
            enableQrScanner: false,
            defaultToHostTab: true,
            stopHostOnDispose: false,
          ),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (!recoveringSyncService.isHosting &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(recoveringSyncService.isHosting, isTrue);
    expect(find.byKey(const Key('lan_sync_host_qr')), findsOneWidget);
    expect(find.text('127.0.0.1'), findsOneWidget);
  });

  testWidgets(
      'Windows LanSyncPage auto-retry shows non-fatal error state when still offline',
      (tester) async {
    final offlineSyncService = LanSyncService(
      db: dbHost,
      deviceId: 'host-device-1',
      deviceName: 'Windows-持续离线',
      peerStore: SyncPeerStore(
        filePath: '/mem/still_offline_sync_peers.json',
        platformIO: _MemoryPlatformIO(),
      ),
      clock: clockHost,
      localIpResolver: () async => null,
    );
    addTearDown(offlineSyncService.dispose);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrapWithApp(
          LanSyncPage(
            lanSyncService: offlineSyncService,
            enableQrScanner: false,
            defaultToHostTab: true,
            stopHostOnDispose: false,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(offlineSyncService.isHosting, isFalse);
    expect(find.byKey(const Key('lan_sync_start_host_button')), findsOneWidget);
    expect(find.byType(DialogErrorBanner), findsOneWidget);
  });

  testWidgets(
      'Windows app automatically recovers background LAN Sync host on lifecycle resume after offline launch',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var online = false;
    final recoveringSyncService = LanSyncService(
      db: dbHost,
      deviceId: 'host-device-1',
      deviceName: 'Windows-唤醒恢复',
      peerStore: SyncPeerStore(
        filePath: '/mem/resume_recover_sync_peers.json',
        platformIO: _MemoryPlatformIO(),
      ),
      clock: clockHost,
      hostBindAddress: InternetAddress.loopbackIPv4,
      hostPreferredPort: 0,
      localIpResolver: () async => online ? '127.0.0.1' : null,
    );
    addTearDown(recoveringSyncService.dispose);

    await tester.pumpWidget(
      JiuMiInventoryApp(
        targetPlatformOverride: TargetPlatform.windows,
        sessionFuture: Future.value(
          AppSession(
            database: dbHost,
            storageMode: StorageMode.windowsInstalled,
            deviceId: 'host-device-1',
            clock: clockHost,
            lanSyncService: recoveringSyncService,
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(recoveringSyncService.isHosting, isFalse);

    // Network comes back online and desktop app resumes from sleep/background.
    online = true;
    await tester.runAsync(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (!recoveringSyncService.isHosting &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pump();

    expect(recoveringSyncService.isHosting, isTrue);
    expect(recoveringSyncService.currentHostSession?.host, '127.0.0.1');
  });

  testWidgets(
      'Windows LanSyncPage refreshes displayed host IP and QR when local IP changed before opening',
      (tester) async {
    var currentIp = '127.0.0.1';
    final ipChangingService = LanSyncService(
      db: dbHost,
      deviceId: 'host-device-1',
      deviceName: 'Windows-切网刷新',
      peerStore: SyncPeerStore(
        filePath: '/mem/ip_change_sync_peers.json',
        platformIO: _MemoryPlatformIO(),
      ),
      clock: clockHost,
      hostBindAddress: InternetAddress.loopbackIPv4,
      hostPreferredPort: 0,
      localIpResolver: () async => currentIp,
    );
    addTearDown(ipChangingService.dispose);

    await tester.runAsync(() => ipChangingService.startHost());
    expect(ipChangingService.currentHostSession?.host, '127.0.0.1');

    // Simulate DHCP / Wi-Fi reconnect changing the local IPv4 address.
    currentIp = '127.0.0.2';

    await tester.runAsync(() async {
      await tester.pumpWidget(
        _wrapWithApp(
          LanSyncPage(
            lanSyncService: ipChangingService,
            enableQrScanner: false,
            defaultToHostTab: true,
            stopHostOnDispose: false,
          ),
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (ipChangingService.currentHostSession?.host != '127.0.0.2' &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(ipChangingService.currentHostSession?.host, '127.0.0.2');
    expect(find.text('127.0.0.2'), findsOneWidget);
  });

  testWidgets(
      'Mobile silent auto-sync on resume and overlapping manual sync coordinate cleanly without token desync',
      (tester) async {
    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'COORD-1',
      color: '藏青',
      size: 'M',
      quantity: 9,
    );

    final session = await tester.runAsync(() => hostSyncService.startHost());
    // Pair once so client remembers host.
    await tester.runAsync(
      () => clientSyncService.syncWithPairCode(
        host: session!.host,
        port: session.port,
        pairCode: session.pairCode,
      ),
    );

    // Add a new item on host after pairing.
    clockHost.advance(const Duration(minutes: 2));
    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'COORD-2',
      color: '卡其',
      size: 'L',
      quantity: 5,
    );

    await tester.pumpWidget(
      _wrapWithApp(
        MobileInventoryScreen(
          inventoryService: inventoryClient,
          storageMode: StorageMode.androidPrivate,
          deviceId: 'client-device-2',
          clock: clockClient,
          lanSyncService: clientSyncService,
        ),
      ),
    );
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (find.text('COORD-2').evaluate().isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('COORD-2'), findsOneWidget);

    // Add another item on host, trigger lifecycle resume silent auto-sync AND
    // immediately invoke syncWithPeer concurrently to simulate overlapping triggers.
    clockHost.advance(const Duration(minutes: 2));
    clockClient.advance(const Duration(seconds: 10));
    await inventoryHost.registerStock(
      warehouseId: WarehouseIds.warehouseA,
      itemCode: 'COORD-3',
      color: '米白',
      size: 'S',
      quantity: 3,
    );
    final peer =
        (await tester.runAsync(() => clientSyncService.listRememberedPeers()))!
            .single;

    await tester.runAsync(() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final manualSummary = await clientSyncService.syncWithPeer(peer);
      expect(manualSummary.peerDeviceId, 'host-device-1');
      final deadline = DateTime.now().add(const Duration(seconds: 4));
      while (find.text('COORD-3').evaluate().isEmpty &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(find.text('COORD-3'), findsOneWidget);
    // Pairing remains intact for follow-up syncs without 401.
    final followUp = await tester.runAsync(
      () => clientSyncService.syncWithPeer(peer),
    );
    expect(followUp!.sentCount, 0);
    expect(followUp.receivedCount, 0);
  });
}
