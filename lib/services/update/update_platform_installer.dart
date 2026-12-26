import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:jiumi_inventory/services/update/windows_update_scripts.dart';
import 'package:path/path.dart' as p;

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

typedef DetachedProcessStarter = Future<void> Function(
  String executable,
  List<String> arguments, {
  ProcessStartMode mode,
});

class DefaultUpdatePlatformInstaller implements UpdatePlatformInstaller {
  const DefaultUpdatePlatformInstaller({
    @visibleForTesting this.isAndroidOverride,
    this.isWindowsOverride,
    this.processStarter,
    this.exitProcess,
    this.executablePathResolver,
    this.tempDirResolver,
    this.currentPidResolver,
  });

  final bool? isAndroidOverride;
  @visibleForTesting
  final bool? isWindowsOverride;
  @visibleForTesting
  final DetachedProcessStarter? processStarter;
  @visibleForTesting
  final void Function(int exitCode)? exitProcess;
  @visibleForTesting
  final String Function()? executablePathResolver;
  @visibleForTesting
  final Directory Function()? tempDirResolver;
  @visibleForTesting
  final int Function()? currentPidResolver;

  static const MethodChannel _channel = MethodChannel(
    'com.jiumi.inventory/update_installer',
  );

  bool get _isAndroid => isAndroidOverride ?? Platform.isAndroid;
  bool get _isWindows => isWindowsOverride ?? Platform.isWindows;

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
    if (!_isWindows) {
      return const UpdateInstallResult.unsupported();
    }
    final installerFile = File(installerPath);
    if (!await installerFile.exists()) {
      return UpdateInstallResult.failed(
        'Windows installer not found: $installerPath',
      );
    }

    final tempDir = tempDirResolver?.call() ?? Directory.systemTemp;
    final currentPid = currentPidResolver?.call() ?? pid;
    final appExePath =
        executablePathResolver?.call() ?? Platform.resolvedExecutable;
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final scriptPath = p.join(
      tempDir.path,
      'jiumi_installed_updater_${currentPid}_$stamp.ps1',
    );
    final logPath = p.join(
      tempDir.path,
      'jiumi_installed_update_error_${currentPid}_$stamp.log',
    );

    final scriptContent = WindowsUpdateScripts.buildInstalledUpdaterScript(
      parentPid: currentPid,
      setupExePath: installerFile.path,
      appExePath: appExePath,
      logFilePath: logPath,
      scriptFilePath: scriptPath,
    );

    return _handoffDetachedWindowsScript(
      scriptPath: scriptPath,
      scriptContent: scriptContent,
      onBeforeExit: onBeforeExit,
    );
  }

  @override
  Future<UpdateInstallResult> launchWindowsPortableUpdater({
    required String zipPath,
    Future<void> Function()? onBeforeExit,
  }) async {
    if (!_isWindows) {
      return const UpdateInstallResult.unsupported();
    }
    final zipFile = File(zipPath);
    if (!await zipFile.exists()) {
      return UpdateInstallResult.failed(
        'Windows portable update zip not found: $zipPath',
      );
    }

    final tempDir = tempDirResolver?.call() ?? Directory.systemTemp;
    final currentPid = currentPidResolver?.call() ?? pid;
    final appExePath =
        executablePathResolver?.call() ?? Platform.resolvedExecutable;
    final targetDir = p.dirname(appExePath);
    final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
    final scriptPath = p.join(
      tempDir.path,
      'jiumi_portable_updater_${currentPid}_$stamp.ps1',
    );
    final stagingDir = p.join(
      tempDir.path,
      'jiumi_portable_stage_${currentPid}_$stamp',
    );
    final logPath = p.join(
      tempDir.path,
      'jiumi_portable_update_error_${currentPid}_$stamp.log',
    );

    final scriptContent = WindowsUpdateScripts.buildPortableUpdaterScript(
      parentPid: currentPid,
      zipPath: zipFile.path,
      targetDir: targetDir,
      appExePath: appExePath,
      stagingDir: stagingDir,
      logFilePath: logPath,
      scriptFilePath: scriptPath,
    );

    return _handoffDetachedWindowsScript(
      scriptPath: scriptPath,
      scriptContent: scriptContent,
      onBeforeExit: onBeforeExit,
    );
  }

  Future<UpdateInstallResult> _handoffDetachedWindowsScript({
    required String scriptPath,
    required String scriptContent,
    Future<void> Function()? onBeforeExit,
  }) async {
    final scriptFile = File(scriptPath);
    try {
      await scriptFile.parent.create(recursive: true);
      await scriptFile.writeAsBytes(
        WindowsUpdateScripts.encodeUtf8WithBom(scriptContent),
        flush: true,
      );
    } on FileSystemException catch (error) {
      return UpdateInstallResult.failed(
        'Failed to write Windows updater script: ${error.message}',
      );
    }

    if (onBeforeExit != null) {
      await onBeforeExit();
    }

    final args = WindowsUpdateScripts.buildPowershellArgs(scriptPath);
    try {
      final starter = processStarter ?? _defaultStartProcess;
      await starter(
        WindowsUpdateScripts.powershellExecutable,
        args,
        mode: ProcessStartMode.detached,
      );
    } catch (error) {
      try {
        if (await scriptFile.exists()) {
          await scriptFile.delete();
        }
      } catch (_) {
        // Best-effort cleanup of temp script.
      }
      return UpdateInstallResult.failed(
        'Failed to launch Windows updater: $error',
      );
    }

    final exitFn = exitProcess ?? exit;
    exitFn(0);
    return const UpdateInstallResult.launched();
  }

  static Future<void> _defaultStartProcess(
    String executable,
    List<String> arguments, {
    ProcessStartMode mode = ProcessStartMode.normal,
  }) async {
    await Process.start(executable, arguments, mode: mode);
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
