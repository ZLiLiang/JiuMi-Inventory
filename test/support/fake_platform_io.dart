import 'package:jiumi_inventory/core/platform/platform_io.dart';

/// Wraps [DartPlatformIO] while allowing tests to simulate unwritable directories.
class ControllablePlatformIO implements PlatformIO {
  ControllablePlatformIO({
    PlatformIO? delegate,
    Set<String>? unwritablePaths,
  })  : _delegate = delegate ?? const DartPlatformIO(),
        _unwritablePaths = unwritablePaths ?? {};

  final PlatformIO _delegate;
  final Set<String> _unwritablePaths;

  @override
  Future<bool> fileExists(String path) => _delegate.fileExists(path);

  @override
  Future<void> ensureDirectory(String path) => _delegate.ensureDirectory(path);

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
