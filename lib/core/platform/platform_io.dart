import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

/// Metadata for a regular file discovered via [PlatformIO.listFiles].
class PlatformFileEntry {
  const PlatformFileEntry({
    required this.path,
    required this.modifiedAtUtc,
  });

  final String path;
  final DateTime modifiedAtUtc;
}

/// Thin boundary adapter for filesystem and OS file-delivery operations used by
/// storage bootstrap, export, and backup flows.
abstract interface class PlatformIO {
  Future<bool> fileExists(String path);

  Future<void> ensureDirectory(String path);

  Future<bool> isDirectoryWritable(String path);

  Future<String?> readTextFile(String path);

  Future<void> writeTextFileAtomic(String path, String content);

  Future<void> writeBytesFileAtomic(String path, Uint8List bytes);

  Future<List<PlatformFileEntry>> listFiles(String dirPath);

  Future<void> deleteFile(String path);

  /// Opens the platform "Save As" dialog and writes [bytes] to the chosen path.
  ///
  /// Returns the saved local file path, or `null` if the user cancelled.
  Future<String?> saveFileWithDialog({
    required String suggestedFileName,
    required Uint8List bytes,
    String? initialDirectory,
    String? dialogTitle,
    List<String> allowedExtensions = const [],
    String mimeType = 'application/octet-stream',
  });

  /// Opens the platform file picker and returns the chosen local file path,
  /// or `null` if the user cancelled.
  Future<String?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    List<String> allowedExtensions = const [],
  });

  /// Invokes the OS share sheet for [path] (used on Android).
  Future<void> shareFile({
    required String path,
    String? mimeType,
    String? subject,
  });

  /// Opens [path] with the OS default application.
  Future<bool> openFile(String path);

  /// Opens the folder containing [filePath] in the OS file manager (Windows).
  Future<bool> openContainingFolder(String filePath);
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

  Future<void> _writeFileAtomic(
    String path,
    Future<void> Function(File tempFile) writeTemp,
  ) async {
    final targetFile = File(path);
    await targetFile.parent.create(recursive: true);
    final tempFile = File('$path.tmp');
    await writeTemp(tempFile);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tempFile.rename(path);
  }

  @override
  Future<void> writeTextFileAtomic(String path, String content) =>
      _writeFileAtomic(
        path,
        (tempFile) => tempFile.writeAsString(content, flush: true),
      );

  @override
  Future<void> writeBytesFileAtomic(String path, Uint8List bytes) =>
      _writeFileAtomic(
        path,
        (tempFile) => tempFile.writeAsBytes(bytes, flush: true),
      );

  @override
  Future<List<PlatformFileEntry>> listFiles(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return const [];
    final entries = <PlatformFileEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) {
        final stat = await entity.stat();
        entries.add(
          PlatformFileEntry(
            path: entity.path,
            modifiedAtUtc: stat.modified.toUtc(),
          ),
        );
      }
    }
    return entries;
  }

  @override
  Future<void> deleteFile(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<String?> saveFileWithDialog({
    required String suggestedFileName,
    required Uint8List bytes,
    String? initialDirectory,
    String? dialogTitle,
    List<String> allowedExtensions = const [],
    String mimeType = 'application/octet-stream',
  }) async {
    final effectiveInitialDir =
        (initialDirectory != null && await Directory(initialDirectory).exists())
            ? initialDirectory
            : null;
    final savedUri = await FilePicker.saveFile(
      fileName: suggestedFileName,
      bytes: bytes,
      mimeType: mimeType,
      dialogTitle: dialogTitle,
      initialDirectory: effectiveInitialDir,
      windowsOptions: WindowsOptions(saveExtensions: allowedExtensions),
    );
    if (savedUri == null) return null;
    if (savedUri.scheme == 'file') {
      return savedUri.toFilePath();
    }
    return savedUri.path;
  }

  /// Determines whether [pickFile] should apply strict [FileType.custom]
  /// extension filtering.
  ///
  /// Both Android SAF and iOS Files picker reject or grey out unregistered
  /// custom extensions like `.jmbak`, so mobile platforms allow any file and
  /// let the backup container validator verify the chosen file.
  static bool shouldUseCustomExtensionFilter({
    required List<String> allowedExtensions,
    required bool isAndroid,
    required bool isIOS,
  }) {
    return allowedExtensions.isNotEmpty && !isAndroid && !isIOS;
  }

  @override
  Future<String?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    List<String> allowedExtensions = const [],
  }) async {
    final effectiveInitialDir =
        (initialDirectory != null && await Directory(initialDirectory).exists())
            ? initialDirectory
            : null;
    final useCustomFilter = shouldUseCustomExtensionFilter(
      allowedExtensions: allowedExtensions,
      isAndroid: Platform.isAndroid,
      isIOS: Platform.isIOS,
    );
    final picked = await FilePicker.pickFile(
      dialogTitle: dialogTitle,
      initialDirectory: effectiveInitialDir,
      type: useCustomFilter ? FileType.custom : FileType.any,
      allowedExtensions: useCustomFilter ? allowedExtensions : null,
    );
    return picked?.path;
  }

  @override
  Future<void> shareFile({
    required String path,
    String? mimeType,
    String? subject,
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: mimeType)],
        subject: subject,
      ),
    );
  }

  @override
  Future<bool> openFile(String path) async {
    final result = await OpenFilex.open(path);
    return result.type == ResultType.done;
  }

  @override
  Future<bool> openContainingFolder(String filePath) async {
    if (Platform.isWindows) {
      final normalized = p.normalize(filePath);
      final processResult = await Process.run(
        'explorer.exe',
        ['/select,$normalized'],
      );
      // explorer.exe often exits with 1 even when opening the folder succeeds.
      return processResult.exitCode == 0 || processResult.exitCode == 1;
    }
    final parentDir = p.dirname(filePath);
    return openFile(parentDir);
  }
}
