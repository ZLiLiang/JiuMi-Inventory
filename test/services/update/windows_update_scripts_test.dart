import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/services/update/windows_update_scripts.dart';
import 'package:path/path.dart' as p;

Future<void> _writeZip(String zipPath, Map<String, List<int>> entries) async {
  final archive = Archive();
  for (final entry in entries.entries) {
    archive.addFile(
      ArchiveFile(entry.key, entry.value.length, entry.value),
    );
  }
  final encoded = ZipEncoder().encode(archive);
  await File(zipPath).writeAsBytes(encoded!, flush: true);
}

void main() {
  group('WindowsUpdateScripts portable preservation policy', () {
    test('preserves portable.flag, backups/, user data/, and *.json files', () {
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('portable.flag'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('PORTABLE.FLAG'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('backups/auto.sqlite'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          r'Backups\pre-restore\snap.sqlite',
        ),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('device.json'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('update_prefs.json'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('sub/config.JSON'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('data/inventory.sqlite'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          'data/inventory.sqlite-wal',
        ),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('data/device.json'),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          'data/backups/auto/snap.sqlite',
        ),
        isTrue,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          'data/updates/JiuMi-Inventory-v1.3.0-windows-x64-portable.zip',
        ),
        isTrue,
      );
    });

    test('allows overwriting binaries, DLLs, and Flutter runtime artifacts', () {
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          'jiumi_inventory.exe',
        ),
        isFalse,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          'flutter_windows.dll',
        ),
        isFalse,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('vcruntime140.dll'),
        isFalse,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('data/app.so'),
        isFalse,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath('data/icudtl.dat'),
        isFalse,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          'data/flutter_assets/FontManifest.json',
        ),
        isFalse,
      );
      expect(
        WindowsUpdateScripts.isPreservedPortableRelativePath(
          'data/flutter_assets/shaders/ink_sparkle.frag',
        ),
        isFalse,
      );
    });

    test(
      'applyPortableZipReplacement updates program files while strictly preserving data/, backups/, portable.flag, and *.json',
      () async {
        final root = await Directory.systemTemp.createTemp('jiumi_portable_');
        addTearDown(() => root.delete(recursive: true));

        final portableDir = Directory(p.join(root.path, 'portable_app'));
        final stagingDir = Directory(p.join(root.path, 'staging'));
        final zipPath = p.join(root.path, 'update-v1.3.0-portable.zip');

        // Seed existing portable installation with user data + old program files.
        Future<void> seedFile(String rel, String content) async {
          final file = File(p.join(portableDir.path, rel));
          await file.parent.create(recursive: true);
          await file.writeAsString(content);
        }

        await seedFile('jiumi_inventory.exe', 'old-exe-v1.2.0');
        await seedFile('flutter_windows.dll', 'old-dll-v1.2.0');
        await seedFile('portable.flag', 'user-custom-portable-flag');
        await seedFile('device.json', '{"deviceId":"user-device-123"}');
        await seedFile('update_prefs.json', '{"autoCheckOnStartup":true}');
        await seedFile('backups/manual.sqlite', 'user-manual-backup-bytes');
        await seedFile('data/inventory.sqlite', 'user-sqlite-database-bytes');
        await seedFile('data/device.json', '{"deviceId":"portable-data-device"}');
        await seedFile(
          'data/backups/auto/snap.sqlite',
          'user-auto-backup-bytes',
        );
        await seedFile('data/app.so', 'old-app-so-v1.2.0');
        await seedFile('data/icudtl.dat', 'old-icu-v1.2.0');
        await seedFile(
          'data/flutter_assets/AssetManifest.bin',
          'old-manifest-v1.2.0',
        );

        // Create a real portable zip containing updated binaries/runtime AND
        // conflicting protected files that MUST NOT overwrite user files.
        await _writeZip(zipPath, {
          'jiumi_inventory.exe': utf8.encode('new-exe-v1.3.0'),
          'flutter_windows.dll': utf8.encode('new-dll-v1.3.0'),
          'vcruntime140.dll': utf8.encode('new-vc-dll-v1.3.0'),
          'portable.flag': utf8.encode('zip-default-portable-flag'),
          'device.json': utf8.encode('{"deviceId":"evil-overwrite"}'),
          'backups/manual.sqlite': utf8.encode('overwrite-backup'),
          'data/inventory.sqlite': utf8.encode('overwrite-db'),
          'data/device.json': utf8.encode('{"deviceId":"overwrite-data-json"}'),
          'data/app.so': utf8.encode('new-app-so-v1.3.0'),
          'data/icudtl.dat': utf8.encode('new-icu-v1.3.0'),
          'data/flutter_assets/AssetManifest.bin':
              utf8.encode('new-manifest-v1.3.0'),
          'data/flutter_assets/FontManifest.json':
              utf8.encode('{"fonts":["new"]}'),
        });

        final report = await WindowsUpdateScripts.applyPortableZipReplacement(
          zipPath: zipPath,
          targetDir: portableDir.path,
          stagingDir: stagingDir.path,
        );

        // Program & Flutter runtime files were updated.
        expect(
          await File(p.join(portableDir.path, 'jiumi_inventory.exe'))
              .readAsString(),
          'new-exe-v1.3.0',
        );
        expect(
          await File(p.join(portableDir.path, 'flutter_windows.dll'))
              .readAsString(),
          'new-dll-v1.3.0',
        );
        expect(
          await File(p.join(portableDir.path, 'vcruntime140.dll'))
              .readAsString(),
          'new-vc-dll-v1.3.0',
        );
        expect(
          await File(p.join(portableDir.path, 'data/app.so')).readAsString(),
          'new-app-so-v1.3.0',
        );
        expect(
          await File(p.join(portableDir.path, 'data/icudtl.dat')).readAsString(),
          'new-icu-v1.3.0',
        );
        expect(
          await File(
            p.join(portableDir.path, 'data/flutter_assets/AssetManifest.bin'),
          ).readAsString(),
          'new-manifest-v1.3.0',
        );
        expect(
          await File(
            p.join(portableDir.path, 'data/flutter_assets/FontManifest.json'),
          ).readAsString(),
          '{"fonts":["new"]}',
        );

        // Protected user files were strictly preserved untouched.
        expect(
          await File(p.join(portableDir.path, 'portable.flag')).readAsString(),
          'user-custom-portable-flag',
        );
        expect(
          await File(p.join(portableDir.path, 'device.json')).readAsString(),
          '{"deviceId":"user-device-123"}',
        );
        expect(
          await File(p.join(portableDir.path, 'update_prefs.json'))
              .readAsString(),
          '{"autoCheckOnStartup":true}',
        );
        expect(
          await File(p.join(portableDir.path, 'backups/manual.sqlite'))
              .readAsString(),
          'user-manual-backup-bytes',
        );
        expect(
          await File(p.join(portableDir.path, 'data/inventory.sqlite'))
              .readAsString(),
          'user-sqlite-database-bytes',
        );
        expect(
          await File(p.join(portableDir.path, 'data/device.json'))
              .readAsString(),
          '{"deviceId":"portable-data-device"}',
        );
        expect(
          await File(p.join(portableDir.path, 'data/backups/auto/snap.sqlite'))
              .readAsString(),
          'user-auto-backup-bytes',
        );

        expect(
          report.updatedRelativePaths,
          containsAll([
            'jiumi_inventory.exe',
            'flutter_windows.dll',
            'vcruntime140.dll',
            'data/app.so',
            'data/icudtl.dat',
            'data/flutter_assets/AssetManifest.bin',
            'data/flutter_assets/FontManifest.json',
          ]),
        );
        expect(
          report.skippedRelativePaths,
          containsAll([
            'portable.flag',
            'device.json',
            'backups/manual.sqlite',
            'data/inventory.sqlite',
            'data/device.json',
          ]),
        );

        // Staging dir was cleaned up.
        expect(stagingDir.existsSync(), isFalse);
      },
    );
  });

  group('WindowsUpdateScripts PowerShell script generation', () {
    test('encodeUtf8WithBom prepends UTF-8 BOM for PowerShell 5.1 Chinese text',
        () {
      final bytes = WindowsUpdateScripts.encodeUtf8WithBom('更新失败');
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), '更新失败');
    });

    test('buildPowershellArgs configures hidden bypassed non-interactive run',
        () {
      final args = WindowsUpdateScripts.buildPowershellArgs(
        r'C:\Temp\updater.ps1',
      );
      expect(
        args,
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-WindowStyle',
          'Hidden',
          '-File',
          r'C:\Temp\updater.ps1',
        ],
      );
    });

    test(
      'buildInstalledUpdaterScript waits for PID, runs /SILENT, relaunches app, and shows Chinese error dialog on failure',
      () {
        final script = WindowsUpdateScripts.buildInstalledUpdaterScript(
          parentPid: 4242,
          setupExePath:
              r"C:\Users\O'Neil\AppData\Local\JiuMi-Inventory\updates\JiuMi-Inventory-v1.3.0-windows-x64-setup.exe",
          appExePath:
              r"C:\Users\O'Neil\AppData\Local\Programs\JiuMi-Inventory\jiumi_inventory.exe",
          logFilePath: r'C:\Temp\jiumi_update_error.log',
          scriptFilePath: r'C:\Temp\jiumi_installed_updater.ps1',
        );

        expect(script, contains('4242'));
        expect(script, contains("O''Neil"));
        expect(script, contains("'/SILENT'"));
        expect(script, contains('Start-Process'));
        expect(script, contains('-Wait'));
        expect(script, contains('ExitCode'));
        expect(script, contains('jiumi_inventory.exe'));
        expect(script, contains('System.Windows.Forms.MessageBox'));
        expect(script, contains('自动更新失败'));
        expect(script, contains(r'C:\Temp\jiumi_update_error.log'));
        expect(script, contains('Remove-Item'));
      },
    );

    test(
      'buildPortableUpdaterScript waits for PID, extracts zip, preserves protected paths, relaunches, cleans up, and logs/notifies in Chinese on failure',
      () {
        final script = WindowsUpdateScripts.buildPortableUpdaterScript(
          parentPid: 9001,
          zipPath: r'C:\Portable\data\updates\JiuMi-Inventory-v1.3.0-windows-x64-portable.zip',
          targetDir: r'C:\Portable',
          appExePath: r'C:\Portable\jiumi_inventory.exe',
          stagingDir: r'C:\Temp\jiumi_stage_9001',
          logFilePath: r'C:\Temp\jiumi_portable_update_error.log',
          scriptFilePath: r'C:\Temp\jiumi_portable_updater.ps1',
        );

        expect(script, contains('9001'));
        expect(script, contains('ExtractToDirectory'));
        expect(script, contains('portable.flag'));
        expect(script, contains('backups'));
        expect(script, contains('.json'));
        expect(script, contains('data/app.so'));
        expect(script, contains('data/icudtl.dat'));
        expect(script, contains('data/flutter_assets/'));
        expect(script, contains(r'C:\Portable\jiumi_inventory.exe'));
        expect(script, contains(r'C:\Temp\jiumi_stage_9001'));
        expect(script, contains(r'C:\Temp\jiumi_portable_update_error.log'));
        expect(script, contains('System.Windows.Forms.MessageBox'));
        expect(script, contains('便携版自动更新失败'));
        expect(script, contains('手动解压'));
      },
    );
  });
}
