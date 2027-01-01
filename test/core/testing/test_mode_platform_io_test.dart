import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/testing/test_mode_platform_io.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late Directory ioDir;
  late TestModePlatformIO platformIO;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('jiumi_test_io_');
    ioDir = Directory(p.join(tempDir.path, 'preset_io'));
    platformIO = TestModePlatformIO(defaultOutputDir: ioDir.path);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('delegates real filesystem read/write/list/delete to disk', () async {
    final nestedDir = p.join(tempDir.path, 'nested');
    await platformIO.ensureDirectory(nestedDir);
    expect(await platformIO.isDirectoryWritable(nestedDir), isTrue);

    final textPath = p.join(nestedDir, 'note.txt');
    await platformIO.writeTextFileAtomic(textPath, 'hello-jiumi');
    expect(await platformIO.fileExists(textPath), isTrue);
    expect(await platformIO.readTextFile(textPath), 'hello-jiumi');

    final binPath = p.join(nestedDir, 'payload.bin');
    await platformIO.writeBytesFileAtomic(
      binPath,
      Uint8List.fromList([1, 2, 3, 4]),
    );
    expect(await File(binPath).readAsBytes(), [1, 2, 3, 4]);

    final entries = await platformIO.listFiles(nestedDir);
    expect(entries.map((e) => p.basename(e.path)), containsAll(['note.txt', 'payload.bin']));

    await platformIO.deleteFile(textPath);
    expect(await platformIO.fileExists(textPath), isFalse);
  });

  test(
    'saveFileWithDialog writes real bytes to defaultOutputDir when no preset path is queued',
    () async {
      final bytes = Uint8List.fromList([80, 75, 3, 4, 1, 2, 3]);
      final savedPath = await platformIO.saveFileWithDialog(
        suggestedFileName: 'export_sample.xlsx',
        bytes: bytes,
        allowedExtensions: const ['xlsx'],
      );

      expect(savedPath, p.join(ioDir.path, 'export_sample.xlsx'));
      expect(await File(savedPath!).exists(), isTrue);
      expect(await File(savedPath).readAsBytes(), bytes);
      expect(platformIO.savedFiles, [savedPath]);
      expect(platformIO.lastSavedPath, savedPath);
    },
  );

  test(
    'saveFileWithDialog uses queued preset paths FIFO and supports simulated cancellation',
    () async {
      final customPath = p.join(tempDir.path, 'custom', 'backup.jmbak');
      platformIO.enqueueSavePath(customPath);
      platformIO.enqueueCancelledSave();

      final firstBytes = Uint8List.fromList([9, 8, 7]);
      final firstResult = await platformIO.saveFileWithDialog(
        suggestedFileName: 'ignored.jmbak',
        bytes: firstBytes,
      );
      expect(firstResult, customPath);
      expect(await File(customPath).readAsBytes(), firstBytes);

      final secondResult = await platformIO.saveFileWithDialog(
        suggestedFileName: 'cancelled.jmbak',
        bytes: Uint8List.fromList([1]),
      );
      expect(secondResult, isNull);
      expect(platformIO.savedFiles, [customPath]);
    },
  );

  test(
    'pickFile returns queued preset paths FIFO and falls back to null when empty',
    () async {
      final backupA = p.join(tempDir.path, 'a.jmbak');
      final backupB = p.join(tempDir.path, 'b.jmbak');
      platformIO.enqueuePickPath(backupA);
      platformIO.enqueuePickPath(backupB);

      expect(
        await platformIO.pickFile(allowedExtensions: const ['jmbak']),
        backupA,
      );
      expect(
        await platformIO.pickFile(allowedExtensions: const ['jmbak']),
        backupB,
      );
      expect(
        await platformIO.pickFile(allowedExtensions: const ['jmbak']),
        isNull,
      );
      expect(platformIO.pickedFiles, [backupA, backupB]);
    },
  );

  test(
    'shareFile, openFile, and openContainingFolder record calls without invoking native OS dialogs',
    () async {
      final sharedPath = p.join(tempDir.path, 'share.xlsx');
      await platformIO.writeBytesFileAtomic(
        sharedPath,
        Uint8List.fromList([1, 2, 3]),
      );

      await platformIO.shareFile(
        path: sharedPath,
        mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        subject: '库存导出',
      );
      expect(platformIO.sharedFiles, hasLength(1));
      expect(platformIO.sharedFiles.single.path, sharedPath);
      expect(platformIO.lastSharedPath, sharedPath);

      expect(await platformIO.openFile(sharedPath), isTrue);
      expect(await platformIO.openContainingFolder(sharedPath), isTrue);
      expect(platformIO.openedFiles, [sharedPath]);
      expect(platformIO.openedFolders, [sharedPath]);
    },
  );
}
