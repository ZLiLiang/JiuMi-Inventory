import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum UpdateInstallOutcomeKind {
  launched,
  needsUnknownSourcesPermission,
  unsupported,
  failed,
}

/// Outcome of handing off a verified local update package to the OS installer.
@immutable
class UpdateInstallResult {
  const UpdateInstallResult._({
    required this.kind,
    this.detail,
  });

  const UpdateInstallResult.launched()
      : this._(kind: UpdateInstallOutcomeKind.launched);

  const UpdateInstallResult.needsUnknownSourcesPermission()
      : this._(kind: UpdateInstallOutcomeKind.needsUnknownSourcesPermission);

  const UpdateInstallResult.unsupported()
      : this._(kind: UpdateInstallOutcomeKind.unsupported);

  const UpdateInstallResult.failed([String? detail])
      : this._(kind: UpdateInstallOutcomeKind.failed, detail: detail);

  final UpdateInstallOutcomeKind kind;
  final String? detail;
}

/// Single OS boundary seam for platform-specific update operations (opening
/// external browser URLs, querying Android ABIs, and invoking Windows/Android
/// installers).
abstract interface class UpdatePlatformInstaller {
  /// Opens [url] in the system external browser.
  ///
  /// Returns `true` if the OS accepted the launch request.
  Future<bool> openExternalUrl(Uri url);

  /// Queries the device's supported Android ABIs in preference order (e.g.
  /// `['arm64-v8a', 'armeabi-v7a']`). Returns an empty list on non-Android
  /// platforms or when unavailable.
  Future<List<String>> getSupportedAndroidAbis();

  /// Launches the Windows Inno Setup installer at [installerPath].
  ///
  /// Invokes [onBeforeExit] (if provided) to cleanly stop local services and
  /// close the SQLite database before handing off / exiting.
  Future<UpdateInstallResult> launchWindowsInstaller({
    required String installerPath,
    Future<void> Function()? onBeforeExit,
  });

  /// Launches the detached Windows portable updater for [zipPath].
  ///
  /// Invokes [onBeforeExit] (if provided) before exiting so the detached script
  /// can replace program files while preserving `data/`, `backups/`,
  /// `portable.flag`, and `*.json`.
  Future<UpdateInstallResult> launchWindowsPortableUpdater({
    required String zipPath,
    Future<void> Function()? onBeforeExit,
  });

  /// Hands off the verified APK at [apkPath] to the Android package installer.
  Future<UpdateInstallResult> installAndroidApk({
    required String apkPath,
  });

  /// Checks whether the Android app currently holds permission to install
  /// packages from unknown sources (`canRequestPackageInstalls`).
  Future<bool> canRequestPackageInstalls();

  /// Opens the Android system "Install unknown apps" settings screen for this
  /// package.
  Future<bool> openUnknownSourcesSettings();
}

class DefaultUpdatePlatformInstaller implements UpdatePlatformInstaller {
  const DefaultUpdatePlatformInstaller({
    @visibleForTesting this.isAndroidOverride,
  });

  final bool? isAndroidOverride;

  bool get _isAndroid => isAndroidOverride ?? Platform.isAndroid;

  static const MethodChannel _channel = MethodChannel(
    'com.jiumi.inventory/update_installer',
  );

  @override
  Future<bool> openExternalUrl(Uri url) async {
    final target = url.toString();
    try {
      if (Platform.isWindows) {
        await Process.start(
          'rundll32.exe',
          ['url.dll,FileProtocolHandler', target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start(
          'open',
          [target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isLinux) {
        await Process.start(
          'xdg-open',
          [target],
          mode: ProcessStartMode.detached,
        );
        return true;
      }
      if (Platform.isAndroid || Platform.isIOS) {
        final result = await _channel.invokeMethod<bool>(
          'openExternalUrl',
          {'url': target},
        );
        return result ?? false;
      }
      return false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on ProcessException {
      return false;
    }
  }

  @override
  Future<List<String>> getSupportedAndroidAbis() async {
    if (!_isAndroid) {
      return const <String>[];
    }
    try {
      final abis = await _channel.invokeListMethod<String>('getSupportedAbis');
      return abis ?? const <String>[];
    } on MissingPluginException {
      return const <String>[];
    } on PlatformException {
      return const <String>[];
    }
  }

  @override
  Future<UpdateInstallResult> launchWindowsInstaller({
    required String installerPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    // Wired in Ticket #85 (Windows overwrite installer & portable updater).
    return const UpdateInstallResult.unsupported();
  }

  @override
  Future<UpdateInstallResult> launchWindowsPortableUpdater({
    required String zipPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    // Wired in Ticket #85 (Windows overwrite installer & portable updater).
    return const UpdateInstallResult.unsupported();
  }

  @override
  Future<UpdateInstallResult> installAndroidApk({
    required String apkPath,
  }) async {
    if (!_isAndroid) {
      return const UpdateInstallResult.unsupported();
    }
    try {
      final outcome = await _channel.invokeMethod<String>(
        'installApk',
        {'apkPath': apkPath},
      );
      return switch (outcome) {
        'launched' => const UpdateInstallResult.launched(),
        'permissionRequired' =>
          const UpdateInstallResult.needsUnknownSourcesPermission(),
        'unsupported' => const UpdateInstallResult.unsupported(),
        _ => UpdateInstallResult.failed(
            'Unexpected installApk outcome: $outcome',
          ),
      };
    } on MissingPluginException {
      return const UpdateInstallResult.unsupported();
    } on PlatformException catch (error) {
      if (error.code == 'PERMISSION_REQUIRED') {
        return const UpdateInstallResult.needsUnknownSourcesPermission();
      }
      return UpdateInstallResult.failed(error.message ?? error.code);
    }
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    if (!_isAndroid) {
      return false;
    }
    try {
      final granted = await _channel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return granted ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> openUnknownSourcesSettings() async {
    if (!_isAndroid) {
      return false;
    }
    try {
      final result = await _channel.invokeMethod<bool>(
        'openUnknownSourcesSettings',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
