import 'package:jiumi_inventory/services/update/update_platform_installer.dart';

class FakeUpdatePlatformInstaller implements UpdatePlatformInstaller {
  FakeUpdatePlatformInstaller({
    this.openExternalUrlResult = true,
    this.supportedAndroidAbis = const ['arm64-v8a', 'armeabi-v7a'],
    this.windowsInstallerResult = const UpdateInstallResult.launched(),
    this.windowsPortableResult = const UpdateInstallResult.launched(),
    this.androidInstallResult = const UpdateInstallResult.launched(),
    this.canRequestPackageInstallsResult = true,
    this.openUnknownSourcesResult = true,
  });

  bool openExternalUrlResult;
  List<String> supportedAndroidAbis;
  UpdateInstallResult windowsInstallerResult;
  UpdateInstallResult windowsPortableResult;
  UpdateInstallResult androidInstallResult;
  bool canRequestPackageInstallsResult;
  bool openUnknownSourcesResult;

  final List<Uri> openedUrls = <Uri>[];
  final List<String> launchedWindowsInstallers = <String>[];
  final List<String> launchedWindowsPortableZips = <String>[];
  final List<String> installedAndroidApks = <String>[];
  int canRequestPackageInstallsCalls = 0;
  int openUnknownSourcesSettingsCalls = 0;

  @override
  Future<bool> openExternalUrl(Uri url) async {
    openedUrls.add(url);
    return openExternalUrlResult;
  }

  @override
  Future<List<String>> getSupportedAndroidAbis() async {
    return List<String>.of(supportedAndroidAbis);
  }

  @override
  Future<UpdateInstallResult> launchWindowsInstaller({
    required String installerPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    if (onBeforeExit != null) {
      await onBeforeExit();
    }
    launchedWindowsInstallers.add(installerPath);
    return windowsInstallerResult;
  }

  @override
  Future<UpdateInstallResult> launchWindowsPortableUpdater({
    required String zipPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    if (onBeforeExit != null) {
      await onBeforeExit();
    }
    launchedWindowsPortableZips.add(zipPath);
    return windowsPortableResult;
  }

  @override
  Future<UpdateInstallResult> installAndroidApk({
    required String apkPath,
  }) async {
    installedAndroidApks.add(apkPath);
    return androidInstallResult;
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    canRequestPackageInstallsCalls++;
    return canRequestPackageInstallsResult;
  }

  @override
  Future<bool> openUnknownSourcesSettings() async {
    openUnknownSourcesSettingsCalls++;
    return openUnknownSourcesResult;
  }
}
