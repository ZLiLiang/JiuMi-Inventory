import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/platform/storage_environment.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_clock.dart';
import '../../support/fake_storage_environment.dart';

void main() {
  group('UpdatePrefsStore', () {
    test('returns defaults when update_prefs.json is missing or corrupt', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_update_prefs_');
      addTearDown(() => tempDir.delete(recursive: true));

      final prefsPath = p.join(tempDir.path, 'update_prefs.json');
      final store = UpdatePrefsStore(filePath: prefsPath);

      final initial = await store.load();
      expect(initial.autoCheckOnStartup, isTrue);
      expect(initial.skippedVersion, isNull);
      expect(initial.cachedPackage, isNull);

      await File(prefsPath).writeAsString('{corrupt-json');
      final fallback = await store.load();
      expect(fallback.autoCheckOnStartup, isTrue);
      expect(fallback.skippedVersion, isNull);
      expect(fallback.cachedPackage, isNull);
    });

    test('persists autoCheckOnStartup, skippedVersion, and cachedPackage atomically', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_update_prefs_');
      addTearDown(() => tempDir.delete(recursive: true));

      final prefsPath = p.join(tempDir.path, 'update_prefs.json');
      final store = UpdatePrefsStore(filePath: prefsPath);

      const saved = UpdatePreferences(
        autoCheckOnStartup: false,
        skippedVersion: '1.3.0',
        cachedPackage: CachedUpdatePackage(
          version: '1.3.1',
          fileName: 'JiuMi-Inventory-v1.3.1-windows-x64-setup.exe',
          sha256: 'abc123def456',
        ),
      );
      await store.save(saved);

      final reloaded = await UpdatePrefsStore(filePath: prefsPath).load();
      expect(reloaded, saved);
    });
  });

  group('StorageLayout update paths', () {
    test('StorageBootstrap resolves update_prefs.json and creates updates cache dir', () async {
      final tempDir = await Directory.systemTemp.createTemp('jiumi_storage_update_');
      addTearDown(() => tempDir.delete(recursive: true));

      final bootstrap = StorageBootstrap(
        environment: FakeStorageEnvironment(
          targetOs: TargetOs.windows,
          localAppDataPath: tempDir.path,
        ),
        platformIO: const DartPlatformIO(),
        clock: FakeClock(DateTime.utc(2026, 12, 26)),
      );
      final result = await bootstrap.initialize();

      expect(
        result.layout.updatePrefsJsonPath,
        p.join(result.layout.rootDir, 'update_prefs.json'),
      );
      expect(
        result.layout.updatesCacheDir,
        p.join(result.layout.rootDir, 'updates'),
      );
      expect(Directory(result.layout.updatesCacheDir).existsSync(), isTrue);
    });
  });
}
