import 'dart:io';

import 'package:path/path.dart' as p;

/// Thin boundary adapter for filesystem operations used by storage bootstrap and backup flows.
abstract interface class PlatformIO {
  Future<bool> fileExists(String path);

  Future<void> ensureDirectory(String path);

  Future<bool> isDirectoryWritable(String path);

  Future<String?> readTextFile(String path);

  Future<void> writeTextFileAtomic(String path, String content);
}

class DartPlatformIO implements PlatformIO {
  const DartPlatformIO();

  @override
  Future<bool> fileExists(String path) => File(path).exists();

  @override
  Future<void> ensureDirectory(String path) async {
    await Directory(path).create(recursive: true);
  }

  @override
  Future<bool> isDirectoryWritable(String path) async {
    final probePath = p.join(
      path,
      '.jiumi_write_probe_${DateTime.now().microsecondsSinceEpoch}',
    );
    final probeFile = File(probePath);
    try {
      await probeFile.writeAsString('ok', flush: true);
      await probeFile.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<String?> readTextFile(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> writeTextFileAtomic(String path, String content) async {
    final targetFile = File(path);
    await targetFile.parent.create(recursive: true);
    final tempFile = File('$path.tmp');
    await tempFile.writeAsString(content, flush: true);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(path);
  }
}
