import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.jiumi.inventory/update_installer');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('DefaultUpdatePlatformInstaller Android MethodChannel', () {
    test('getSupportedAndroidAbis returns ABI list from native channel',
        () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'getSupportedAbis') {
          return <String>['arm64-v8a', 'armeabi-v7a'];
        }
        return null;
      });

      const installer = DefaultUpdatePlatformInstaller(isAndroidOverride: true);
      final abis = await installer.getSupportedAndroidAbis();

      expect(abis, ['arm64-v8a', 'armeabi-v7a']);
      expect(calls.map((c) => c.method), ['getSupportedAbis']);
    });

    test('getSupportedAndroidAbis returns empty list on non-Android', () async {
      const installer =
          DefaultUpdatePlatformInstaller(isAndroidOverride: false);
      final abis = await installer.getSupportedAndroidAbis();

      expect(abis, isEmpty);
    });

    test('canRequestPackageInstalls queries native channel on Android',
        () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'canRequestPackageInstalls') {
          return true;
        }
        return null;
      });

      const installer = DefaultUpdatePlatformInstaller(isAndroidOverride: true);
      expect(await installer.canRequestPackageInstalls(), isTrue);
      expect(calls.map((c) => c.method), ['canRequestPackageInstalls']);
    });

    test('openUnknownSourcesSettings invokes native channel on Android',
        () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'openUnknownSourcesSettings') {
          return true;
        }
        return null;
      });

      const installer = DefaultUpdatePlatformInstaller(isAndroidOverride: true);
      expect(await installer.openUnknownSourcesSettings(), isTrue);
      expect(calls.map((c) => c.method), ['openUnknownSourcesSettings']);
    });

    test('installAndroidApk maps launched outcome and passes apkPath',
        () async {
      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        captured = call;
        return 'launched';
      });

      const installer = DefaultUpdatePlatformInstaller(isAndroidOverride: true);
      final result = await installer.installAndroidApk(
        apkPath: '/data/user/0/com.jiumi.inventory/files/updates/app.apk',
      );

      expect(result.kind, UpdateInstallOutcomeKind.launched);
      expect(captured?.method, 'installApk');
      expect(
        captured?.arguments,
        {'apkPath': '/data/user/0/com.jiumi.inventory/files/updates/app.apk'},
      );
    });

    test('installAndroidApk maps permissionRequired outcome', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        return 'permissionRequired';
      });

      const installer = DefaultUpdatePlatformInstaller(isAndroidOverride: true);
      final result = await installer.installAndroidApk(
        apkPath: '/data/user/0/com.jiumi.inventory/files/updates/app.apk',
      );

      expect(
        result.kind,
        UpdateInstallOutcomeKind.needsUnknownSourcesPermission,
      );
    });

    test('installAndroidApk maps PlatformException to failed outcome',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'INSTALL_FAILED',
          message: 'No package installer activity found',
        );
      });

      const installer = DefaultUpdatePlatformInstaller(isAndroidOverride: true);
      final result = await installer.installAndroidApk(
        apkPath: '/data/user/0/com.jiumi.inventory/files/updates/app.apk',
      );

      expect(result.kind, UpdateInstallOutcomeKind.failed);
      expect(result.detail, contains('No package installer activity found'));
    });

    test('installAndroidApk returns unsupported when plugin missing or non-Android',
        () async {
      const androidInstaller =
          DefaultUpdatePlatformInstaller(isAndroidOverride: true);
      final missingResult = await androidInstaller.installAndroidApk(
        apkPath: '/tmp/app.apk',
      );
      expect(missingResult.kind, UpdateInstallOutcomeKind.unsupported);

      const nonAndroidInstaller =
          DefaultUpdatePlatformInstaller(isAndroidOverride: false);
      final nonAndroidResult = await nonAndroidInstaller.installAndroidApk(
        apkPath: '/tmp/app.apk',
      );
      expect(nonAndroidResult.kind, UpdateInstallOutcomeKind.unsupported);
    });
  });
}
