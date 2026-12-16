import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_database.dart';

void main() {
  testWidgets(
    'cold start renders Simplified Chinese UI with seeded Warehouse A and Warehouse B',
    (tester) async {
      final db = createInMemoryTestDatabase();
      addTearDown(db.close);

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: StorageMode.windowsInstalled,
              deviceId: kTestDeviceId,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('JiuMi库存本'), findsOneWidget);
      expect(find.text('仓库 A'), findsOneWidget);
      expect(find.text('仓库 B'), findsOneWidget);
      expect(find.text('当前仓库暂无库存记录'), findsOneWidget);
    },
  );

  testWidgets(
    'shows clear Chinese error screen when StorageBootstrap fails',
    (tester) async {
      final completer = Completer<AppSession>();

      await tester.pumpWidget(
        JiuMiInventoryApp(sessionFuture: completer.future),
      );
      completer.completeError(
        const StorageBootstrapException(
          StorageBootstrapErrorCode.portableDirNotWritable,
          path: r'D:\portable\data',
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('启动失败'), findsOneWidget);
      expect(
        find.textContaining('便携模式数据目录不可写（D:\\portable\\data）'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'dispatches to MobileInventoryScreen when targetPlatformOverride is android',
    (tester) async {
      final db = createInMemoryTestDatabase();
      addTearDown(db.close);

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.android,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: StorageMode.androidPrivate,
              deviceId: kTestDeviceId,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(MobileInventoryScreen), findsOneWidget);
      expect(find.byType(WindowsInventoryScreen), findsNothing);
      final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(materialApp.darkTheme, isNotNull);
    },
  );

  testWidgets(
    'dispatches to WindowsInventoryScreen when targetPlatformOverride is windows',
    (tester) async {
      final db = createInMemoryTestDatabase();
      addTearDown(db.close);

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: StorageMode.windowsInstalled,
              deviceId: kTestDeviceId,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(WindowsInventoryScreen), findsOneWidget);
      expect(find.byType(MobileInventoryScreen), findsNothing);
    },
  );
}
