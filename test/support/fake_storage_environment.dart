import 'package:jiumi_inventory/core/platform/storage_environment.dart';

class FakeStorageEnvironment implements StorageEnvironment {
  FakeStorageEnvironment({
    required this.targetOs,
    this.executableDirPath,
    this.localAppDataPath,
    this._androidAppFilesDir,
    this._iosAppFilesDir,
  });

  @override
  final TargetOs targetOs;

  @override
  final String? executableDirPath;

  @override
  final String? localAppDataPath;

  final String? _androidAppFilesDir;
  final String? _iosAppFilesDir;

  @override
  Future<String> resolveAndroidAppFilesDir() async {
    final dir = _androidAppFilesDir;
    if (dir == null) {
      throw StateError('androidAppFilesDir not configured in FakeStorageEnvironment');
    }
    return dir;
  }

  @override
  Future<String> resolveIosAppFilesDir() async {
    final dir = _iosAppFilesDir;
    if (dir == null) {
      throw StateError('iosAppFilesDir not configured in FakeStorageEnvironment');
    }
    return dir;
  }
}
