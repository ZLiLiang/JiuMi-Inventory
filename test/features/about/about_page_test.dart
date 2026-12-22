import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/app/app.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/features/about/about_page.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/test_database.dart';

Widget _wrapLocalized(Widget home) {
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
  testWidgets(
    'AboutPage renders version, schema_version, storage mode, offline guidance, and copies device_id with toast',
    (tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedText = args['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await tester.pumpWidget(
        _wrapLocalized(
          const AboutPage(
            appBuildInfo: AppBuildInfo(semver: '1.2.3', buildNumber: '42'),
            schemaVersion: 1,
            deviceId: kTestDeviceId,
            storageMode: StorageMode.windowsPortable,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('关于JiuMi库存本'), findsOneWidget);
      expect(find.text('v1.2.3 (42)'), findsOneWidget);
      expect(find.text('v1'), findsOneWidget);
      expect(find.text('Windows 便携版'), findsOneWidget);
      expect(find.text(kTestDeviceId), findsOneWidget);
      expect(find.text('纯离线运行 · 零公网请求'), findsNothing);
      expect(find.textContaining('离线优先极简服装库存本'), findsNothing);
      expect(find.text('离线升级指引'), findsOneWidget);
      expect(find.textContaining('portable.flag'), findsOneWidget);
      expect(find.textContaining('APK'), findsNothing);
      expect(find.textContaining('backups/pre-migration/'), findsNothing);

      await tester.tap(find.byKey(const Key('about_copy_device_id_button')));
      await tester.pumpAndSettle();

      expect(copiedText, kTestDeviceId);
      expect(find.text('已复制'), findsOneWidget);
    },
  );

  testWidgets(
    'Windows Settings → About opens AboutPage with Windows 安装版 metadata',
    (tester) async {
      final db = createInMemoryTestDatabase();
      addTearDown(db.close);

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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

      // Open Settings dialog on Windows.
      await tester.tap(find.byKey(const Key('top_settings_button')));
      await tester.pumpAndSettle();

      // Tap About tile.
      final aboutTile = find.byKey(const Key('windows_settings_about_tile'));
      expect(aboutTile, findsOneWidget);
      await tester.tap(aboutTile);
      await tester.pumpAndSettle();

      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text(AppBuildInfo.current.formattedVersion), findsOneWidget);
      expect(find.text('Windows 安装版'), findsOneWidget);
      expect(find.textContaining('新版安装包'), findsOneWidget);
      expect(find.textContaining('portable.flag'), findsNothing);
      expect(find.text(kTestDeviceId), findsOneWidget);
    },
  );

  testWidgets(
    'Android Settings → About opens AboutPage with Android 私有目录 metadata',
    (tester) async {
      final db = createInMemoryTestDatabase();
      addTearDown(db.close);

      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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

      // Open overflow menu → Settings on Android.
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_menu_settings')));
      await tester.pumpAndSettle();

      // Tap About card.
      final aboutCard = find.byKey(const Key('mobile_settings_about_card'));
      expect(aboutCard, findsOneWidget);
      await tester.tap(aboutCard);
      await tester.pumpAndSettle();

      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text(AppBuildInfo.current.formattedVersion), findsOneWidget);
      expect(find.text('Android 私有目录'), findsOneWidget);
      expect(find.textContaining('新版 APK'), findsOneWidget);
      expect(find.textContaining('portable.flag'), findsNothing);
      expect(find.text(kTestDeviceId), findsOneWidget);
    },
  );

  testWidgets(
    'iOS Settings → About opens AboutPage with iOS 私有目录 metadata and IPA guidance',
    (tester) async {
      final db = createInMemoryTestDatabase();
      addTearDown(db.close);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        JiuMiInventoryApp(
          targetPlatformOverride: TargetPlatform.iOS,
          sessionFuture: Future.value(
            AppSession(
              database: db,
              storageMode: StorageMode.iosPrivate,
              deviceId: kTestDeviceId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open overflow menu → Settings on iOS.
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mobile_menu_settings')));
      await tester.pumpAndSettle();

      // Tap About card.
      final aboutCard = find.byKey(const Key('mobile_settings_about_card'));
      expect(aboutCard, findsOneWidget);
      await tester.tap(aboutCard);
      await tester.pumpAndSettle();

      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text(AppBuildInfo.current.formattedVersion), findsOneWidget);
      expect(find.text('iOS 私有目录'), findsOneWidget);
      expect(find.textContaining('新版 IPA'), findsOneWidget);
      expect(find.textContaining('APK'), findsNothing);
      expect(find.textContaining('portable.flag'), findsNothing);
      expect(find.text(kTestDeviceId), findsOneWidget);
    },
  );
}
