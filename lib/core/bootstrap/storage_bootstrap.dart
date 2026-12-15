import 'dart:convert';
import 'dart:io';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

enum StorageMode { windowsInstalled, windowsPortable, androidPrivate }

class StorageBootstrapException implements Exception {
  const StorageBootstrapException(this.message);

  final String message;

  @override
  String toString() => 'StorageBootstrapException: $message';
}

class StorageLayout {
  const StorageLayout({
    required this.mode,
    required this.rootDir,
    required this.dataDir,
    required this.databasePath,
    required this.deviceJsonPath,
    required this.syncPeersJsonPath,
    required this.backupsDir,
    required this.autoBackupsDir,
    required this.preRestoreBackupsDir,
    required this.preMigrationBackupsDir,
  });

  factory StorageLayout.fromRoot({
    required StorageMode mode,
    required String rootDir,
  }) {
    final dataDir = p.join(rootDir, 'data');
    final backupsDir = p.join(rootDir, 'backups');
    return StorageLayout(
      mode: mode,
      rootDir: rootDir,
      dataDir: dataDir,
      databasePath: p.join(dataDir, 'inventory.sqlite'),
      deviceJsonPath: p.join(rootDir, 'device.json'),
      syncPeersJsonPath: p.join(rootDir, 'sync_peers.json'),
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
    String Function()? uuidV4Generator,
  }) : _uuidV4Generator = uuidV4Generator ?? _defaultUuidV4;

  static const String appFolderName = 'JiuMi-Inventory';
  static const String portableFlagFileName = 'portable.flag';
  static const Uuid _uuid = Uuid();
  static final RegExp _uuidV4Pattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  final StorageEnvironment _environment;
  final PlatformIO _platformIO;
  final Clock _clock;
  final String Function() _uuidV4Generator;

  static String _defaultUuidV4() => _uuid.v4().toLowerCase();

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
      case TargetOs.unsupported:
        throw const StorageBootstrapException('当前操作系统不受支持，仅支持 Windows 与 Android。');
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
            '便携模式数据目录无法创建（$portableRoot）：${e.message}。请检查目录写入权限。',
          );
        }
        final writable = await _platformIO.isDirectoryWritable(portableRoot);
        if (!writable) {
          throw StorageBootstrapException(
            '便携模式数据目录不可写（$portableRoot）。请将程序放到有写入权限的目录后重试。',
          );
        }
        final layout = StorageLayout.fromRoot(
          mode: StorageMode.windowsPortable,
          rootDir: portableRoot,
        );
        await _ensureLayoutDirectories(layout);
        return layout;
      }
    }

    final localAppData = _environment.localAppDataPath;
    if (localAppData == null || localAppData.isEmpty) {
      throw const StorageBootstrapException('无法获取 Windows 本地应用数据目录（%LOCALAPPDATA%）。');
    }
    final installedRoot = p.join(localAppData, appFolderName);
    final layout = StorageLayout.fromRoot(
      mode: StorageMode.windowsInstalled,
      rootDir: installedRoot,
    );
    await _ensureLayoutDirectories(layout);
    return layout;
  }

  Future<StorageLayout> _prepareAndroidLayout() async {
    final androidRoot = await _environment.resolveAndroidAppFilesDir();
    if (androidRoot.isEmpty) {
      throw const StorageBootstrapException('无法获取 Android 应用私有存储目录。');
    }
    final layout = StorageLayout.fromRoot(
      mode: StorageMode.androidPrivate,
      rootDir: androidRoot,
    );
    await _ensureLayoutDirectories(layout);
    return layout;
  }

  Future<void> _ensureLayoutDirectories(StorageLayout layout) async {
    final dirs = [
      layout.rootDir,
      layout.dataDir,
      layout.backupsDir,
      layout.autoBackupsDir,
      layout.preRestoreBackupsDir,
      layout.preMigrationBackupsDir,
    ];
    for (final dir in dirs) {
      try {
        await _platformIO.ensureDirectory(dir);
      } on FileSystemException catch (e) {
        throw StorageBootstrapException('无法初始化数据目录（$dir）：${e.message}');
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

    final newDeviceId = _uuidV4Generator().trim().toLowerCase();
    final payload = const JsonEncoder.withIndent('  ').convert({
      'device_id': newDeviceId,
      'created_at': _clock.nowUtcEpochMs(),
    });
    await _platformIO.writeTextFileAtomic(deviceJsonPath, '$payload\n');
    return newDeviceId;
  }
}
