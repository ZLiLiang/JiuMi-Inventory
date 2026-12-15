import 'dart:io';

import 'package:jiumi_inventory/core/platform/platform_io.dart';

/// Wraps [DartPlatformIO] while allowing tests to simulate unwritable
/// directories or directory creation failures.
class FakePlatformIO implements PlatformIO {
  FakePlatformIO({
    PlatformIO? delegate,
    Set<String>? unwritablePaths,
    Map<String, String>? failEnsureDirPaths,
  })  : _delegate = delegate ?? const DartPlatformIO(),
        _unwritablePaths = unwritablePaths ?? {},
        _failEnsureDirPaths = failEnsureDirPaths ?? {};

  final PlatformIO _delegate;
  final Set<String> _unwritablePaths;
  final Map<String, String> _failEnsureDirPaths;

  @override
  Future<bool> fileExists(String path) => _delegate.fileExists(path);

  @override
  Future<void> ensureDirectory(String path) async {
    final failureDetail = _failEnsureDirPaths[path];
    if (failureDetail != null) {
      throw FileSystemException(failureDetail, path);
    }
    return _delegate.ensureDirectory(path);
  }

  @override
  Future<bool> isDirectoryWritable(String path) async {
    if (_unwritablePaths.contains(path)) return false;
    return _delegate.isDirectoryWritable(path);
  }

  @override
  Future<String?> readTextFile(String path) => _delegate.readTextFile(path);

  @override
  Future<void> writeTextFileAtomic(String path, String content) =>
      _delegate.writeTextFileAtomic(path, content);
}
