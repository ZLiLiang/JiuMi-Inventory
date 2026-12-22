import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_platform_io.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxIterations = 80,
}) async {
  for (var i = 0; i < maxIterations && !condition(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets(
    'downgrade guard blocks main UI and displays Chinese upgrade notice',
    (tester) async {
      final completer = Completer<AppSession>();

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          sessionFuture: completer.future,
        ),
      );
      completer.completeError(
        const MigrationBlockedException(
          reason: MigrationBlockReason.downgradeUnsupported,
          databaseSchemaVersion: 5,
          appSchemaVersion: 1,
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(WindowsInventoryScreen), findsNothing);
      expect(find.byType(MobileInventoryScreen), findsNothing);
      expect(find.text('无法使用旧版本打开数据'), findsOneWidget);
      expect(find.text('当前本机数据库来自更新版本的JiuMi库存本'), findsOneWidget);
      expect(find.textContaining('v5'), findsOneWidget);
      expect(find.textContaining('v1'), findsOneWidget);
      expect(find.textContaining('安装更新版本'), findsOneWidget);
      expect(find.textContaining('安装包或便携包'), findsOneWidget);
      expect(find.textContaining('APK'), findsNothing);
      expect(
        find.byKey(const Key('migration_export_snapshot_button')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'downgrade guard on Android displays Android-specific APK upgrade guidance',
    (tester) async {
      final completer = Completer<AppSession>();

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.android,
          sessionFuture: completer.future,
        ),
      );
      completer.completeError(
        const MigrationBlockedException(
          reason: MigrationBlockReason.downgradeUnsupported,
          databaseSchemaVersion: 5,
          appSchemaVersion: 1,
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('APK'), findsOneWidget);
      expect(find.textContaining('安装包或便携包'), findsNothing);
    },
  );

  testWidgets(
    'downgrade guard on iOS displays iOS-specific IPA upgrade guidance',
    (tester) async {
      final completer = Completer<AppSession>();

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.iOS,
          sessionFuture: completer.future,
        ),
      );
      completer.completeError(
        const MigrationBlockedException(
          reason: MigrationBlockReason.downgradeUnsupported,
          databaseSchemaVersion: 5,
          appSchemaVersion: 1,
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('IPA'), findsOneWidget);
      expect(find.textContaining('APK'), findsNothing);
      expect(find.textContaining('安装包或便携包'), findsNothing);
    },
  );

  testWidgets(
    'migration recovery page on iOS exports pre-migration .jmbak via OS share sheet',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('jiumi_rec_ios_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final snapshotPath = p.join(
        tempDir.path,
        'pre_migration_20260601_100000.jmbak',
      );
      File(snapshotPath).writeAsBytesSync([0x50, 0x4B, 0x03, 0x04]);

      final fakeIo = FakePlatformIO();
      final completer = Completer<AppSession>();
      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.iOS,
          platformIO: fakeIo,
          sessionFuture: completer.future,
        ),
      );
      completer.completeError(
        MigrationBlockedException(
          reason: MigrationBlockReason.migrationExecutionFailed,
          databaseSchemaVersion: 1,
          appSchemaVersion: 2,
          preMigrationSnapshotPath: snapshotPath,
          databaseRestored: true,
        ),
      );

      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('migration_export_snapshot_button')),
      );
      await _pumpUntil(tester, () => fakeIo.shareFileCalls.isNotEmpty);
      await tester.pumpAndSettle();

      expect(fakeIo.shareFileCalls.map((c) => c.path), [snapshotPath]);
      expect(
        find.textContaining('pre_migration_20260601_100000.jmbak'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'migration recovery page blocks main UI and exports pre-migration .jmbak on Windows via PlatformIO',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('jiumi_rec_win_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final snapshotPath = p.join(
        tempDir.path,
        'pre_migration_20260601_100000.jmbak',
      );
      File(snapshotPath).writeAsBytesSync([0x50, 0x4B, 0x03, 0x04]);

      final fakeIo = FakePlatformIO(
        onSaveFileWithDialog: (suggested, bytes, initialDir) async {
          final exported = p.join(tempDir.path, 'saved_$suggested');
          File(exported).writeAsBytesSync(bytes, flush: true);
          return exported;
        },
      );

      final completer = Completer<AppSession>();
      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          platformIO: fakeIo,
          sessionFuture: completer.future,
        ),
      );
      completer.completeError(
        MigrationBlockedException(
          reason: MigrationBlockReason.migrationExecutionFailed,
          databaseSchemaVersion: 1,
          appSchemaVersion: 2,
          preMigrationSnapshotPath: snapshotPath,
          databaseRestored: true,
          detail: 'Simulated ALTER TABLE failure',
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(WindowsInventoryScreen), findsNothing);
      expect(find.text('数据库升级失败'), findsOneWidget);
      expect(find.textContaining('v1 → v2'), findsOneWidget);
      expect(find.textContaining('已自动从迁移前保护快照完整还原'), findsOneWidget);
      expect(find.textContaining('退回旧版本指引'), findsOneWidget);
      expect(find.textContaining('Simulated ALTER TABLE failure'), findsOneWidget);

      final exportBtn =
          find.byKey(const Key('migration_export_snapshot_button'));
      expect(exportBtn, findsOneWidget);
      await tester.tap(exportBtn);
      await _pumpUntil(
        tester,
        () => find.textContaining('已导出迁移前快照').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(fakeIo.saveDialogCalls, hasLength(1));
      expect(
        fakeIo.saveDialogCalls.single.suggestedFileName,
        'pre_migration_20260601_100000.jmbak',
      );
      expect(find.textContaining('已导出迁移前快照'), findsOneWidget);
    },
  );

  testWidgets(
    'integrity_check failure recovery page exports pre-migration .jmbak via shareFile on Android',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('jiumi_rec_and_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final snapshotPath = p.join(
        tempDir.path,
        'pre_migration_20260601_100500.jmbak',
      );
      File(snapshotPath).writeAsBytesSync([0x50, 0x4B, 0x03, 0x04]);

      final fakeIo = FakePlatformIO();
      final completer = Completer<AppSession>();

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.android,
          platformIO: fakeIo,
          sessionFuture: completer.future,
        ),
      );
      completer.completeError(
        MigrationBlockedException(
          reason: MigrationBlockReason.integrityCheckFailed,
          databaseSchemaVersion: 1,
          appSchemaVersion: 2,
          preMigrationSnapshotPath: snapshotPath,
          databaseRestored: true,
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byType(MobileInventoryScreen), findsNothing);
      expect(find.textContaining('数据库完整性校验未通过'), findsOneWidget);
      expect(find.textContaining('PRAGMA integrity_check'), findsNothing);

      await tester.tap(
        find.byKey(const Key('migration_export_snapshot_button')),
      );
      await _pumpUntil(
        tester,
        () => find.textContaining('已调起分享迁移前快照').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(fakeIo.shareFileCalls.map((c) => c.path), [snapshotPath]);
      expect(find.textContaining('已调起分享迁移前快照'), findsOneWidget);
    },
  );

  testWidgets(
    'pre-migration snapshot failure shows aborted notice without contradictory export guidance',
    (tester) async {
      final completer = Completer<AppSession>();
      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.windows,
          sessionFuture: completer.future,
        ),
      );
      completer.completeError(
        const MigrationBlockedException(
          reason: MigrationBlockReason.preMigrationSnapshotFailed,
          databaseSchemaVersion: 1,
          appSchemaVersion: 2,
          detail: 'Disk full',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('升级前创建保护快照失败，已中止迁移，原数据库未被修改'), findsOneWidget);
      expect(find.textContaining('本次升级已在迁移前安全中止'), findsNothing);
      expect(find.textContaining('已自动从迁移前保护快照完整还原'), findsNothing);
      expect(find.textContaining('请检查本机磁盘剩余空间'), findsOneWidget);
      expect(find.textContaining('Disk full'), findsOneWidget);
      expect(
        find.byKey(const Key('migration_export_snapshot_button')),
        findsNothing,
      );
    },
  );
}
