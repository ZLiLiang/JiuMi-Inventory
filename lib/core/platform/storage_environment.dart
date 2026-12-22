import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum TargetOs { windows, android, ios, unsupported }

/// Thin boundary adapter exposing host OS and base storage directories.
abstract interface class StorageEnvironment {
  TargetOs get targetOs;

  /// Directory containing the running executable (used on Windows to detect `portable.flag`).
  String? get executableDirPath;

  /// Windows `%LOCALAPPDATA%` directory path.
  String? get localAppDataPath;

  /// Android app-private persistent storage directory.
  Future<String> resolveAndroidAppFilesDir();

  /// iOS app-private persistent storage directory (`ApplicationSupportDirectory`).
  Future<String> resolveIosAppFilesDir();
}

class DefaultStorageEnvironment implements StorageEnvironment {
  const DefaultStorageEnvironment();

  @override
  TargetOs get targetOs {
    if (Platform.isWindows) return TargetOs.windows;
    if (Platform.isAndroid) return TargetOs.android;
    if (Platform.isIOS) return TargetOs.ios;
    return TargetOs.unsupported;
  }

  @override
  String? get executableDirPath => p.dirname(Platform.resolvedExecutable);

  @override
  String? get localAppDataPath => Platform.environment['LOCALAPPDATA'];

  @override
  Future<String> resolveAndroidAppFilesDir() async {
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  }

  @override
  Future<String> resolveIosAppFilesDir() async {
    final dir = await getApplicationSupportDirectory();
    return dir.path;
  }
}
