import 'dart:io';
import 'dart:typed_data';

import 'package:jiumi_inventory/core/platform/platform_io.dart';

class SaveDialogCall {
  const SaveDialogCall({
    required this.suggestedFileName,
    required this.initialDirectory,
    required this.dialogTitle,
    required this.allowedExtensions,
    required this.byteLength,
  });

  final String suggestedFileName;
  final String? initialDirectory;
  final String? dialogTitle;
  final List<String> allowedExtensions;
  final int byteLength;
}

class ShareFileCall {
  const ShareFileCall({
    required this.path,
    required this.mimeType,
    required this.subject,
  });

  final String path;
  final String? mimeType;
  final String? subject;
}

/// Wraps [DartPlatformIO] while allowing tests to simulate unwritable
/// directories, directory creation failures, and OS file-delivery actions.
class FakePlatformIO implements PlatformIO {
  FakePlatformIO({
    PlatformIO? delegate,
    Set<String>? unwritablePaths,
    Map<String, String>? failEnsureDirPaths,
    this.onSaveFileWithDialog,
    this.onPickFile,
    this.openFileResult = true,
    this.openContainingFolderResult = true,
    this.throwOnShare,
    Map<String, DateTime>? fileModifiedOverridesUtc,
  })  : _delegate = delegate ?? const DartPlatformIO(),
        _unwritablePaths = unwritablePaths ?? {},
        _failEnsureDirPaths = failEnsureDirPaths ?? {},
        _fileModifiedOverridesUtc = fileModifiedOverridesUtc ?? {};

  final PlatformIO _delegate;
  final Set<String> _unwritablePaths;
  final Map<String, String> _failEnsureDirPaths;
  Future<String?> Function(
    String suggestedFileName,
    Uint8List bytes,
    String? initialDirectory,
  )? onSaveFileWithDialog;
  Future<String?> Function(
    String? dialogTitle,
    List<String> allowedExtensions,
  )? onPickFile;
  bool openFileResult;
  bool openContainingFolderResult;
  Object? throwOnShare;
  final Map<String, DateTime> _fileModifiedOverridesUtc;

  final List<SaveDialogCall> saveDialogCalls = [];
  final List<List<String>> pickFileCalls = [];
  final List<ShareFileCall> shareFileCalls = [];
  final List<String> openedFiles = [];
  final List<String> openedFolders = [];
  final List<String> deletedFiles = [];

  void setFileModifiedAtUtc(String path, DateTime utc) {
    _fileModifiedOverridesUtc[path] = utc.toUtc();
  }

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

  @override
  Future<void> writeBytesFileAtomic(String path, Uint8List bytes) =>
      _delegate.writeBytesFileAtomic(path, bytes);

  @override
  Future<List<PlatformFileEntry>> listFiles(String dirPath) async {
    final entries = await _delegate.listFiles(dirPath);
    return entries
        .map(
          (entry) => PlatformFileEntry(
            path: entry.path,
            modifiedAtUtc:
                _fileModifiedOverridesUtc[entry.path] ?? entry.modifiedAtUtc,
          ),
        )
        .toList();
  }

  @override
  Future<void> deleteFile(String path) async {
    deletedFiles.add(path);
    await _delegate.deleteFile(path);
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
    saveDialogCalls.add(
      SaveDialogCall(
        suggestedFileName: suggestedFileName,
        initialDirectory: initialDirectory,
        dialogTitle: dialogTitle,
        allowedExtensions: List.unmodifiable(allowedExtensions),
        byteLength: bytes.length,
      ),
    );
    final handler = onSaveFileWithDialog;
    if (handler == null) return null;
    final savedPath = await handler(suggestedFileName, bytes, initialDirectory);
    if (savedPath != null) {
      await _delegate.writeBytesFileAtomic(savedPath, bytes);
    }
    return savedPath;
  }

  @override
  Future<String?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    List<String> allowedExtensions = const [],
  }) async {
    pickFileCalls.add(List.unmodifiable(allowedExtensions));
    final handler = onPickFile;
    if (handler == null) return null;
    return handler(dialogTitle, allowedExtensions);
  }

  @override
  Future<void> shareFile({
    required String path,
    String? mimeType,
    String? subject,
  }) async {
    shareFileCalls.add(
      ShareFileCall(path: path, mimeType: mimeType, subject: subject),
    );
    if (throwOnShare != null) {
      throw throwOnShare!;
    }
  }

  @override
  Future<bool> openFile(String path) async {
    openedFiles.add(path);
    return openFileResult;
  }

  @override
  Future<bool> openContainingFolder(String filePath) async {
    openedFolders.add(filePath);
    return openContainingFolderResult;
  }
}
