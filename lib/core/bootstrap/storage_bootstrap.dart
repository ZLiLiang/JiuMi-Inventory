import 'dart:convert';
import 'dart:io';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

enum StorageMode {
  windowsInstalled,
  windowsPortable,
  androidPrivate,
  iosPrivate,
}

enum StorageBootstrapErrorCode {
  unsupportedPlatform,
  portableDirCreateFailed,
  portableDirNotWritable,
  localAppDataUnavailable,
  androidStorageUnavailable,
  iosStorageUnavailable,
  layoutDirInitFailed,
}

class StorageBootstrapException implements Exception {
  const StorageBootstrapException(
    this.code, {
    this.path,
    this.detail,
  });

  final StorageBootstrapErrorCode code;
  final String? path;
  final String? detail;

  @override
  String toString() {
    final parts = <String>[code.name];
    if (path != null && path!.isNotEmpty) {
      parts.add('path=$path');
    }
    if (detail != null && detail!.isNotEmpty) {
      parts.add('detail=$detail');
    }
    return 'StorageBootstrapException(${parts.join(', ')})';
  }
}

class StorageLayout {
  const StorageLayout({
    required this.mode,
    required this.rootDir,
    required this.dataDir,
    required this.databasePath,
    required this.deviceJsonPath,
    required this.syncPeersJsonPath,
    required this.exportPrefsJsonPath,
    required this.exportCacheDir,
    required this.backupCacheDir,
    required this.updatePrefsJsonPath,
    required this.updatesCacheDir,
    required this.backupsDir,
    required this.autoBackupsDir,
    required this.preRestoreBackupsDir,
    required this.preMigrationBackupsDir,
  });

  factory StorageLayout.fromRoot({
    required StorageMode mode,
    required String rootDir,
    bool nestDataSubdir = true,
  }) {
    final dataDir = nestDataSubdir ? p.join(rootDir, 'data') : rootDir;
    final backupsDir = p.join(rootDir, 'backups');
    return StorageLayout(
      mode: mode,
      rootDir: rootDir,
      dataDir: dataDir,
      databasePath: p.join(dataDir, 'inventory.sqlite'),
      deviceJsonPath: p.join(rootDir, 'device.json'),
      syncPeersJsonPath: p.join(rootDir, 'sync_peers.json'),
      exportPrefsJsonPath: p.join(rootDir, 'export_prefs.json'),
      exportCacheDir: p.join(rootDir, 'export_cache'),
      backupCacheDir: p.join(rootDir, 'backup_cache'),
      updatePrefsJsonPath: p.join(rootDir, 'update_prefs.json'),
      updatesCacheDir: p.join(rootDir, 'updates'),
      backupsDir: backupsDir,
      autoBackupsDir: p.join(backupsDir, 'auto'),
      preRestoreBackupsDir: p.join(backupsDir, 'pre-restore'),
      preMigrationBackupsDir: p.join(backupsDir, 'pre-migration'),
    );
  }

  final StorageMode mode;
  final String rootDir;
  final String dataDir;
  final String databasePath;
  final String deviceJsonPath;
  final String syncPeersJsonPath;
  final String exportPrefsJsonPath;
  final String exportCacheDir;
  final String backupCacheDir;
  final String updatePrefsJsonPath;
  final String updatesCacheDir;
  final String backupsDir;
  final String autoBackupsDir;
  final String preRestoreBackupsDir;
  final String preMigrationBackupsDir;
}

class BootstrapResult {
  const BootstrapResult({
    required this.layout,
    required this.deviceId,
  });

  final StorageLayout layout;
  final String deviceId;
}

class StorageBootstrap {
  StorageBootstrap({
    required this._environment,
    required this._platformIO,
    required this._clock,
  });

  static const String appFolderName = 'JiuMi-Inventory';
  static const String portableFlagFileName = 'portable.flag';
  static const Uuid _uuid = Uuid();
  static final RegExp _uuidV4Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final StorageEnvironment _environment;
  final PlatformIO _platformIO;
  final Clock _clock;

  Future<BootstrapResult> initialize() async {
    final layout = await _resolveAndPrepareLayout();
    final deviceId = await _loadOrCreateDeviceId(layout.deviceJsonPath);
    return BootstrapResult(layout: layout, deviceId: deviceId);
  }

  Future<StorageLayout> _resolveAndPrepareLayout() async {
    switch (_environment.targetOs) {
      case TargetOs.windows:
        return _prepareWindowsLayout();
      case TargetOs.android:
        return _prepareAndroidLayout();
      case TargetOs.ios:
        return _prepareIosLayout();
      case TargetOs.unsupported:
        throw const StorageBootstrapException(
          StorageBootstrapErrorCode.unsupportedPlatform,
        );
    }
  }

  Future<StorageLayout> _prepareWindowsLayout() async {
    final exeDir = _environment.executableDirPath;
    if (exeDir != null && exeDir.isNotEmpty) {
      final portableFlagPath = p.join(exeDir, portableFlagFileName);
      if (await _platformIO.fileExists(portableFlagPath)) {
        final portableRoot = p.join(exeDir, 'data');
        try {
          await _platformIO.ensureDirectory(portableRoot);
        } on FileSystemException catch (e) {
          throw StorageBootstrapException(
            StorageBootstrapErrorCode.portableDirCreateFailed,
            path: portableRoot,
            detail: e.message,
          );
        }
        final writable = await _platformIO.isDirectoryWritable(portableRoot);
        if (!writable) {
          throw StorageBootstrapException(
            StorageBootstrapErrorCode.portableDirNotWritable,
            path: portableRoot,
          );
        }
        final layout = StorageLayout.fromRoot(
          mode: StorageMode.windowsPortable,
          rootDir: portableRoot,
          nestDataSubdir: false,
        );
        await _ensureLayoutDirectories(layout);
        return layout;
      }
    }

    final localAppData = _environment.localAppDataPath;
    if (localAppData == null || localAppData.isEmpty) {
      throw const StorageBootstrapException(
        StorageBootstrapErrorCode.localAppDataUnavailable,
      );
    }
    final installedRoot = p.join(localAppData, appFolderName);
    final layout = StorageLayout.fromRoot(
      mode: StorageMode.windowsInstalled,
      rootDir: installedRoot,
    );
    await _ensureLayoutDirectories(layout);
    return layout;
  }

  Future<StorageLayout> _prepareAndroidLayout() => _preparePrivateLayout(
        resolveDir: _environment.resolveAndroidAppFilesDir,
        unavailableError: StorageBootstrapErrorCode.androidStorageUnavailable,
        mode: StorageMode.androidPrivate,
      );

  Future<StorageLayout> _prepareIosLayout() => _preparePrivateLayout(
        resolveDir: _environment.resolveIosAppFilesDir,
        unavailableError: StorageBootstrapErrorCode.iosStorageUnavailable,
        mode: StorageMode.iosPrivate,
      );

  Future<StorageLayout> _preparePrivateLayout({
    required Future<String> Function() resolveDir,
    required StorageBootstrapErrorCode unavailableError,
    required StorageMode mode,
  }) async {
    final rootDir = await resolveDir();
    if (rootDir.isEmpty) {
      throw StorageBootstrapException(unavailableError);
    }
    final layout = StorageLayout.fromRoot(
      mode: mode,
      rootDir: rootDir,
    );
    await _ensureLayoutDirectories(layout);
    return layout;
  }

  Future<void> _ensureLayoutDirectories(StorageLayout layout) async {
    final dirs = [
      layout.rootDir,
      layout.dataDir,
      layout.exportCacheDir,
      layout.backupCacheDir,
      layout.updatesCacheDir,
      layout.backupsDir,
      layout.autoBackupsDir,
      layout.preRestoreBackupsDir,
      layout.preMigrationBackupsDir,
    ];
    for (final dir in dirs) {
      try {
        await _platformIO.ensureDirectory(dir);
      } on FileSystemException catch (e) {
        throw StorageBootstrapException(
          StorageBootstrapErrorCode.layoutDirInitFailed,
          path: dir,
          detail: e.message,
        );
      }
    }
  }

  Future<String> _loadOrCreateDeviceId(String deviceJsonPath) async {
    final existing = await _platformIO.readTextFile(deviceJsonPath);
    if (existing != null && existing.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(existing);
        if (decoded is Map<String, dynamic>) {
          final rawId = decoded['device_id'];
          if (rawId is String) {
            final normalized = rawId.trim().toLowerCase();
            if (_uuidV4Pattern.hasMatch(normalized)) {
              return normalized;
            }
          }
        }
      } on FormatException {
        // Corrupted device.json falls through to regenerate a clean UUID v4.
      }
    }

    final newDeviceId = _uuid.v4().toLowerCase();
    final payload = const JsonEncoder.withIndent('  ').convert({
      'device_id': newDeviceId,
      'created_at': _clock.nowUtcEpochMs(),
    });
    await _platformIO.writeTextFileAtomic(deviceJsonPath, '$payload\n');
    return newDeviceId;
  }
}
