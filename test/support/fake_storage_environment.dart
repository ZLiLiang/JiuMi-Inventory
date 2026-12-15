import 'package:jiumi_inventory/core/platform/storage_environment.dart';

class FakeStorageEnvironment implements StorageEnvironment {
  FakeStorageEnvironment({
    required this.targetOs,
    this.executableDirPath,
    this.localAppDataPath,
    this._androidAppFilesDir,
  });

  @override
  final TargetOs targetOs;

  @override
  final String? executableDirPath;

  @override
  final String? localAppDataPath;

  final String? _androidAppFilesDir;

  @override
  Future<String> resolveAndroidAppFilesDir() async {
    final dir = _androidAppFilesDir;
    if (dir == null || dir.isEmpty) {
      throw StateError('androidAppFilesDir not configured in FakeStorageEnvironment');
    }
    return dir;
  }
}
