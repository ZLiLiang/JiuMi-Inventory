import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/core/testing/isolated_test_bootstrap.dart';
import 'package:jiumi_inventory/data/database/warehouse_ids.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('bootstrapIsolatedTestSession', () {
    test(
      'creates real on-disk SQLite database via StorageBootstrap + MigrationGuard and persists across reopen',
      () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'jiumi_isolated_bootstrap_test_',
        );
        addTearDown(() async {
          if (await tempRoot.exists()) {
            await tempRoot.delete(recursive: true);
          }
        });

        final session1 = await bootstrapIsolatedTestSession(
          rootDir: tempRoot.path,
          targetOs: TargetOs.windows,
          disableBackgroundLanSyncHost: true,
        );

        expect(session1.storageMode, StorageMode.windowsInstalled);
        expect(session1.disableAutoUpdateCheck, isTrue);
        expect(session1.disableBackgroundLanSyncHost, isTrue);
        expect(session1.storageLayout, isNotNull);

        final dbFile = File(session1.storageLayout!.databasePath);
        final deviceJsonFile = File(session1.storageLayout!.deviceJsonPath);
        expect(await dbFile.exists(), isTrue);
        expect(await dbFile.length(), greaterThan(0));
        expect(await deviceJsonFile.exists(), isTrue);

        final service1 = InventoryService(
          db: session1.database,
          deviceId: session1.deviceId,
        );
        await service1.registerStock(
          warehouseId: WarehouseIds.warehouseA,
          itemCode: 'ISO-001',
          color: '黑色',
          size: 'L',
          quantity: 7,
        );
        final persistedDeviceId = session1.deviceId;
        await session1.database.close();

        // Re-bootstrap against the exact same on-disk directory.
        final session2 = await bootstrapIsolatedTestSession(
          rootDir: tempRoot.path,
          targetOs: TargetOs.windows,
          disableBackgroundLanSyncHost: true,
        );
        addTearDown(session2.database.close);

        expect(session2.deviceId, persistedDeviceId);
        expect(
          session2.storageLayout!.databasePath,
          session1.storageLayout!.databasePath,
        );

        final service2 = InventoryService(
          db: session2.database,
          deviceId: session2.deviceId,
        );
        final styles = await service2.listWarehouseInventory(
          warehouseId: WarehouseIds.warehouseA,
        );
        expect(styles, hasLength(1));
        expect(styles.single.style.itemCode, 'ISO-001');
        expect(styles.single.skus.single.onHandQuantity, 7);
      },
    );

    test('supports Android isolated storage layout on disk', () async {
      final tempRoot = await Directory.systemTemp.createTemp(
        'jiumi_isolated_android_test_',
      );
      addTearDown(() async {
        if (await tempRoot.exists()) {
          await tempRoot.delete(recursive: true);
        }
      });

      final session = await bootstrapIsolatedTestSession(
        rootDir: tempRoot.path,
        targetOs: TargetOs.android,
      );
      addTearDown(session.database.close);

      expect(session.storageMode, StorageMode.androidPrivate);
      expect(await File(session.storageLayout!.databasePath).exists(), isTrue);
    });

    testWidgets(
      'suppresses background network update check when disableAutoUpdateCheck is true',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final tempRoot = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('jiumi_isolated_widget_test_'),
        ))!;
        final session = (await tester.runAsync(
          () => bootstrapIsolatedTestSession(
            rootDir: tempRoot.path,
            targetOs: TargetOs.windows,
            disableBackgroundLanSyncHost: true,
          ),
        ))!;

        try {
          await tester.pumpWidget(
            JiuMiInventoryApp(
              targetPlatformOverride: TargetPlatform.windows,
              sessionFuture: Future.value(session),
            ),
          );
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (find.text('仓库 A').evaluate().isEmpty &&
              DateTime.now().isBefore(deadline)) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
            await tester.pump();
          }
          await tester.pump();

          expect(find.text('仓库 A'), findsOneWidget);
          final screen = tester.widget<WindowsInventoryScreen>(
            find.byType(WindowsInventoryScreen),
          );
          expect(screen.updateController, isNull);
          expect(screen.lanSyncService?.isHosting ?? false, isFalse);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(() async {
            await session.database.close();
            if (await tempRoot.exists()) {
              await tempRoot.delete(recursive: true);
            }
          });
        }
      },
    );
  });
}
