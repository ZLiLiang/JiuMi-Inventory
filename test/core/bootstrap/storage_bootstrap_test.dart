import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_clock.dart';
import '../../support/fake_platform_io.dart';
import '../../support/fake_storage_environment.dart';

void main() {
  late Directory tempRoot;
  late FakeClock clock;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('jiumi_bootstrap_test_');
    clock = FakeClock(DateTime.utc(2026, 12, 15, 12, 0, 0));
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('StorageBootstrap', () {
    test(
      'Windows installed mode resolves %LOCALAPPDATA%\\JiuMi-Inventory, creates layout dirs, and persists UUID v4 device.json',
      () async {
        final exeDir = p.join(tempRoot.path, 'app_bin');
        final localAppData = p.join(tempRoot.path, 'local_app_data');
        await Directory(exeDir).create(recursive: true);
        await Directory(localAppData).create(recursive: true);

        final bootstrap = StorageBootstrap(
          environment: FakeStorageEnvironment(
            targetOs: TargetOs.windows,
            executableDirPath: exeDir,
            localAppDataPath: localAppData,
          ),
          platformIO: const DartPlatformIO(),
          clock: clock,
        );

        final result = await bootstrap.initialize();

        final expectedRoot = p.join(localAppData, 'JiuMi-Inventory');
        expect(result.layout.mode, StorageMode.windowsInstalled);
        expect(result.layout.rootDir, expectedRoot);
        expect(
          result.layout.databasePath,
          p.join(expectedRoot, 'data', 'inventory.sqlite'),
        );
        expect(
          result.layout.deviceJsonPath,
          p.join(expectedRoot, 'device.json'),
        );
        expect(
          result.layout.syncPeersJsonPath,
          p.join(expectedRoot, 'sync_peers.json'),
        );
        expect(await Directory(result.layout.dataDir).exists(), isTrue);
        expect(await Directory(result.layout.autoBackupsDir).exists(), isTrue);
        expect(
          await Directory(result.layout.preRestoreBackupsDir).exists(),
          isTrue,
        );
        expect(
          await Directory(result.layout.preMigrationBackupsDir).exists(),
          isTrue,
        );

        // Validate UUID v4 format and persisted device.json outside SQLite.
        final uuidV4Pattern = RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        );
        expect(uuidV4Pattern.hasMatch(result.deviceId), isTrue);

        final deviceFile = File(result.layout.deviceJsonPath);
        expect(await deviceFile.exists(), isTrue);
        final decoded =
            jsonDecode(await deviceFile.readAsString()) as Map<String, dynamic>;
        expect(decoded['device_id'], result.deviceId);
        expect(decoded['created_at'], clock.nowUtcEpochMs());

        // Subsequent launch reuses the exact same device_id.
        clock.advance(const Duration(hours: 2));
        final secondResult = await bootstrap.initialize();
        expect(secondResult.deviceId, result.deviceId);
      },
    );

    test(
      'Windows portable mode uses ./data next to executable when portable.flag exists and stays isolated from %LOCALAPPDATA%',
      () async {
        final exeDir = p.join(tempRoot.path, 'portable_app');
        final localAppData = p.join(tempRoot.path, 'local_app_data');
        await Directory(exeDir).create(recursive: true);
        await Directory(localAppData).create(recursive: true);
        await File(p.join(exeDir, 'portable.flag')).writeAsString('');

        final bootstrap = StorageBootstrap(
          environment: FakeStorageEnvironment(
            targetOs: TargetOs.windows,
            executableDirPath: exeDir,
            localAppDataPath: localAppData,
          ),
          platformIO: const DartPlatformIO(),
          clock: clock,
        );

        final result = await bootstrap.initialize();

        final expectedRoot = p.join(exeDir, 'data');
        expect(result.layout.mode, StorageMode.windowsPortable);
        expect(result.layout.rootDir, expectedRoot);
        expect(
          result.layout.databasePath,
          p.join(expectedRoot, 'data', 'inventory.sqlite'),
        );
        expect(
          await Directory(p.join(localAppData, 'JiuMi-Inventory')).exists(),
          isFalse,
        );
      },
    );

    test(
      'Windows portable mode fails fast with a clear Chinese error when ./data is not writable instead of falling back to %LOCALAPPDATA%',
      () async {
        final exeDir = p.join(tempRoot.path, 'readonly_portable');
        final localAppData = p.join(tempRoot.path, 'local_app_data');
        final portableRoot = p.join(exeDir, 'data');
        await Directory(exeDir).create(recursive: true);
        await Directory(localAppData).create(recursive: true);
        await File(p.join(exeDir, 'portable.flag')).writeAsString('');

        final bootstrap = StorageBootstrap(
          environment: FakeStorageEnvironment(
            targetOs: TargetOs.windows,
            executableDirPath: exeDir,
            localAppDataPath: localAppData,
          ),
          platformIO: ControllablePlatformIO(
            unwritablePaths: {portableRoot},
          ),
          clock: clock,
        );

        await expectLater(
          bootstrap.initialize(),
          throwsA(
            isA<StorageBootstrapException>().having(
              (e) => e.message,
              'message',
              contains('便携模式'),
            ),
          ),
        );
        expect(
          await Directory(p.join(localAppData, 'JiuMi-Inventory')).exists(),
          isFalse,
        );
      },
    );

    test(
      'Android mode uses app-private directory and persists device.json',
      () async {
        final androidDir = p.join(tempRoot.path, 'android_files');
        await Directory(androidDir).create(recursive: true);

        final bootstrap = StorageBootstrap(
          environment: FakeStorageEnvironment(
            targetOs: TargetOs.android,
            androidAppFilesDir: androidDir,
          ),
          platformIO: const DartPlatformIO(),
          clock: clock,
        );

        final result = await bootstrap.initialize();

        expect(result.layout.mode, StorageMode.androidPrivate);
        expect(result.layout.rootDir, androidDir);
        expect(
          result.layout.databasePath,
          p.join(androidDir, 'data', 'inventory.sqlite'),
        );
        expect(await File(result.layout.deviceJsonPath).exists(), isTrue);
      },
    );
  });
}
