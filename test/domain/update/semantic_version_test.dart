import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';

void main() {
  group('SemanticVersion', () {
    test('parses major.minor.patch with optional v prefix and ignores build metadata', () {
      expect(SemanticVersion.tryParse('1.2.3'), const SemanticVersion(1, 2, 3));
      expect(SemanticVersion.tryParse('v1.2.3'), const SemanticVersion(1, 2, 3));
      expect(SemanticVersion.tryParse('V2.10.0+42'), const SemanticVersion(2, 10, 0));
      expect(SemanticVersion.tryParse(' 0.9.1+7 '), const SemanticVersion(0, 9, 1));
    });

    test('returns null for prerelease, partial, or non-semver strings', () {
      expect(SemanticVersion.tryParse('1.2.3-rc.1'), isNull);
      expect(SemanticVersion.tryParse('v1.2.3-beta'), isNull);
      expect(SemanticVersion.tryParse('1.2'), isNull);
      expect(SemanticVersion.tryParse('latest'), isNull);
      expect(SemanticVersion.tryParse(''), isNull);
    });

    test('compares versions numerically across major, minor, and patch', () {
      const v120 = SemanticVersion(1, 2, 0);
      const v121 = SemanticVersion(1, 2, 1);
      const v1100 = SemanticVersion(1, 10, 0);
      const v200 = SemanticVersion(2, 0, 0);

      expect(v121 > v120, isTrue);
      expect(v1100 > v121, isTrue);
      expect(v200 > v1100, isTrue);
      expect(v120 > v120, isFalse);
      expect(v120.compareTo(const SemanticVersion(1, 2, 0)), 0);
      expect(v120.normalized, '1.2.0');
    });
  });

  group('selectMatchingAsset', () {
    final release = ReleaseInfo(
      version: const SemanticVersion(1, 3, 0),
      tagName: 'v1.3.0',
      releaseNotes: 'Bug fixes',
      publishedAtUtc: DateTime.utc(2026, 12, 26),
      releasePageUrl: Uri.parse('https://github.com/ZLiLiang/JiuMi-Inventory/releases/tag/v1.3.0'),
      assets: [
        ReleaseAsset(
          name: 'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
          downloadUrl: Uri.parse('https://example.com/setup.exe'),
          sizeBytes: 25 * 1024 * 1024,
        ),
        ReleaseAsset(
          name: 'JiuMi-Inventory-v1.3.0-windows-x64-portable.zip',
          downloadUrl: Uri.parse('https://example.com/portable.zip'),
          sizeBytes: 28 * 1024 * 1024,
        ),
        ReleaseAsset(
          name: 'JiuMi-Inventory-v1.3.0-android-arm64-v8a.apk',
          downloadUrl: Uri.parse('https://example.com/arm64.apk'),
          sizeBytes: 18 * 1024 * 1024,
        ),
        ReleaseAsset(
          name: 'JiuMi-Inventory-v1.3.0-android-armeabi-v7a.apk',
          downloadUrl: Uri.parse('https://example.com/armv7.apk'),
          sizeBytes: 16 * 1024 * 1024,
        ),
      ],
    );

    test('matches deterministic asset per StorageMode', () {
      expect(
        selectMatchingAsset(release, StorageMode.windowsInstalled)?.name,
        'JiuMi-Inventory-v1.3.0-windows-x64-setup.exe',
      );
      expect(
        selectMatchingAsset(release, StorageMode.windowsPortable)?.name,
        'JiuMi-Inventory-v1.3.0-windows-x64-portable.zip',
      );
      expect(
        selectMatchingAsset(
          release,
          StorageMode.androidPrivate,
          supportedAndroidAbis: const ['arm64-v8a', 'armeabi-v7a'],
        )?.name,
        'JiuMi-Inventory-v1.3.0-android-arm64-v8a.apk',
      );
      expect(
        selectMatchingAsset(
          release,
          StorageMode.androidPrivate,
          supportedAndroidAbis: const ['armeabi-v7a'],
        )?.name,
        'JiuMi-Inventory-v1.3.0-android-armeabi-v7a.apk',
      );
      expect(
        selectMatchingAsset(release, StorageMode.iosPrivate),
        isNull,
      );
    });
  });
}
