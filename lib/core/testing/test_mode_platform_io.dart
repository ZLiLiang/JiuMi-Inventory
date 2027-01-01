import 'dart:collection';
import 'dart:typed_data';

import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:path/path.dart' as p;

/// Recorded invocation of [PlatformIO.shareFile] captured by [TestModePlatformIO].
class TestSharedFileRecord {
  const TestSharedFileRecord({
    required this.path,
    this.mimeType,
    this.subject,
  });

  final String path;
  final String? mimeType;
  final String? subject;
}

/// Real-file-backed [PlatformIO] adapter for Test Mode and unattended E2E runs.
///
/// All filesystem reads/writes delegate 100% to real disk I/O ([DartPlatformIO]).
/// Only native OS modal dialogs (`saveFileWithDialog`, `pickFile`, `shareFile`,
/// `openFile`, `openContainingFolder`) are substituted with deterministic paths
/// inside an isolated test directory so `.xlsx` generation, `.jmbak` archive
/// creation/verification, and atomic SQLite restore run real production code.
class TestModePlatformIO implements PlatformIO {
  TestModePlatformIO({
    required this.defaultOutputDir,
    PlatformIO? delegate,
  }) : _delegate = delegate ?? const DartPlatformIO();

  final String defaultOutputDir;
  final PlatformIO _delegate;

  final Queue<String?> _queuedSavePaths = Queue<String?>();
  final Queue<String?> _queuedPickPaths = Queue<String?>();

  final List<String> savedFiles = <String>[];
  final List<String> pickedFiles = <String>[];
  final List<TestSharedFileRecord> sharedFiles = <TestSharedFileRecord>[];
  final List<String> openedFiles = <String>[];
  final List<String> openedFolders = <String>[];

  String? get lastSavedPath => savedFiles.isEmpty ? null : savedFiles.last;
  String? get lastSharedPath =>
      sharedFiles.isEmpty ? null : sharedFiles.last.path;

  void enqueueSavePath(String path) => _queuedSavePaths.addLast(path);

  void enqueueCancelledSave() => _queuedSavePaths.addLast(null);

  void enqueuePickPath(String path) => _queuedPickPaths.addLast(path);

  void enqueueCancelledPick() => _queuedPickPaths.addLast(null);

  void clearQueues() {
    _queuedSavePaths.clear();
    _queuedPickPaths.clear();
  }

  @override
  Future<bool> fileExists(String path) => _delegate.fileExists(path);

  @override
  Future<void> ensureDirectory(String path) => _delegate.ensureDirectory(path);

  @override
  Future<bool> isDirectoryWritable(String path) =>
      _delegate.isDirectoryWritable(path);

  @override
  Future<String?> readTextFile(String path) => _delegate.readTextFile(path);

  @override
  Future<void> writeTextFileAtomic(String path, String content) =>
      _delegate.writeTextFileAtomic(path, content);

  @override
  Future<void> writeBytesFileAtomic(String path, Uint8List bytes) =>
      _delegate.writeBytesFileAtomic(path, bytes);

  @override
  Future<List<PlatformFileEntry>> listFiles(String dirPath) =>
      _delegate.listFiles(dirPath);

  @override
  Future<void> deleteFile(String path) => _delegate.deleteFile(path);

  @override
  Future<String?> saveFileWithDialog({
    required String suggestedFileName,
    required Uint8List bytes,
    String? initialDirectory,
    String? dialogTitle,
    List<String> allowedExtensions = const [],
    String mimeType = 'application/octet-stream',
  }) async {
    final String? targetPath;
    if (_queuedSavePaths.isNotEmpty) {
      targetPath = _queuedSavePaths.removeFirst();
    } else {
      targetPath = p.join(defaultOutputDir, suggestedFileName);
    }
    if (targetPath == null) {
      return null;
    }
    await _delegate.writeBytesFileAtomic(targetPath, bytes);
    savedFiles.add(targetPath);
    return targetPath;
  }

  @override
  Future<String?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    List<String> allowedExtensions = const [],
  }) async {
    if (_queuedPickPaths.isEmpty) {
      return null;
    }
    final pickedPath = _queuedPickPaths.removeFirst();
    if (pickedPath != null) {
      pickedFiles.add(pickedPath);
    }
    return pickedPath;
  }

  @override
  Future<void> shareFile({
    required String path,
    String? mimeType,
    String? subject,
  }) async {
    sharedFiles.add(
      TestSharedFileRecord(
        path: path,
        mimeType: mimeType,
        subject: subject,
      ),
    );
  }

  @override
  Future<bool> openFile(String path) async {
    openedFiles.add(path);
    return true;
  }

  @override
  Future<bool> openContainingFolder(String filePath) async {
    openedFolders.add(filePath);
    return true;
  }
}
