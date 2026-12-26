import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';

/// Source-agnostic downloadable file attached to a release.
@immutable
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  final String name;
  final Uri downloadUrl;
  final int sizeBytes;
}

/// Source-agnostic release descriptor returned by any [ReleaseSource].
@immutable
class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.tagName,
    required this.releaseNotes,
    required this.publishedAtUtc,
    required this.releasePageUrl,
    required this.assets,
  });

  final SemanticVersion version;
  final String tagName;
  final String releaseNotes;
  final DateTime? publishedAtUtc;
  final Uri releasePageUrl;
  final List<ReleaseAsset> assets;
}

/// Metadata for a locally cached, SHA-256 verified update package stored in
/// `update_prefs.json`.
@immutable
class CachedUpdatePackage {
  const CachedUpdatePackage({
    required this.version,
    required this.fileName,
    required this.sha256,
  });

  final String version;
  final String fileName;
  final String sha256;

  Map<String, Object?> toJson() => {
        'version': version,
        'fileName': fileName,
        'sha256': sha256,
      };

  static CachedUpdatePackage? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final version = raw['version'];
    final fileName = raw['fileName'];
    final sha256 = raw['sha256'];
    if (version is! String ||
        version.isEmpty ||
        fileName is! String ||
        fileName.isEmpty ||
        sha256 is! String ||
        sha256.isEmpty) {
      return null;
    }
    return CachedUpdatePackage(
      version: version,
      fileName: fileName,
      sha256: sha256,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CachedUpdatePackage &&
      other.version == version &&
      other.fileName == fileName &&
      other.sha256 == sha256;

  @override
  int get hashCode => Object.hash(version, fileName, sha256);
}

/// Persisted user preferences and cached package slot stored in
/// `update_prefs.json`.
@immutable
class UpdatePreferences {
  const UpdatePreferences({
    this.autoCheckOnStartup = true,
    this.skippedVersion,
    this.cachedPackage,
  });

  final bool autoCheckOnStartup;
  final String? skippedVersion;
  final CachedUpdatePackage? cachedPackage;

  static const Object _sentinel = Object();

  UpdatePreferences copyWith({
    bool? autoCheckOnStartup,
    Object? skippedVersion = _sentinel,
    Object? cachedPackage = _sentinel,
  }) {
    return UpdatePreferences(
      autoCheckOnStartup: autoCheckOnStartup ?? this.autoCheckOnStartup,
      skippedVersion: identical(skippedVersion, _sentinel)
          ? this.skippedVersion
          : skippedVersion as String?,
      cachedPackage: identical(cachedPackage, _sentinel)
          ? this.cachedPackage
          : cachedPackage as CachedUpdatePackage?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UpdatePreferences &&
      other.autoCheckOnStartup == autoCheckOnStartup &&
      other.skippedVersion == skippedVersion &&
      other.cachedPackage == cachedPackage;

  @override
  int get hashCode =>
      Object.hash(autoCheckOnStartup, skippedVersion, cachedPackage);
}

/// Deterministically selects the matching binary asset for [storageMode], or
/// `null` on iOS / when no matching asset is present in [release].
ReleaseAsset? selectMatchingAsset(
  ReleaseInfo release,
  StorageMode storageMode, {
  List<String> supportedAndroidAbis = const ['arm64-v8a', 'armeabi-v7a'],
}) {
  final semver = release.version.normalized;
  final expectedNames = switch (storageMode) {
    StorageMode.windowsInstalled => [
        'JiuMi-Inventory-v$semver-windows-x64-setup.exe',
      ],
    StorageMode.windowsPortable => [
        'JiuMi-Inventory-v$semver-windows-x64-portable.zip',
      ],
    StorageMode.androidPrivate => [
        if (supportedAndroidAbis.contains('arm64-v8a'))
          'JiuMi-Inventory-v$semver-android-arm64-v8a.apk',
        if (supportedAndroidAbis.contains('armeabi-v7a'))
          'JiuMi-Inventory-v$semver-android-armeabi-v7a.apk',
      ],
    StorageMode.iosPrivate => const <String>[],
  };

  for (final expectedName in expectedNames) {
    for (final asset in release.assets) {
      if (asset.name == expectedName) {
        return asset;
      }
    }
  }
  return null;
}

/// Selects the release checksum manifest (`SHA256SUMS-*.txt`) for [storageMode],
/// or `null` on iOS / when missing from [release].
ReleaseAsset? selectChecksumAsset(
  ReleaseInfo release,
  StorageMode storageMode,
) {
  final expectedName = switch (storageMode) {
    StorageMode.windowsInstalled || StorageMode.windowsPortable =>
      'SHA256SUMS-windows.txt',
    StorageMode.androidPrivate => 'SHA256SUMS-android.txt',
    StorageMode.iosPrivate => null,
  };
  if (expectedName == null) return null;

  for (final asset in release.assets) {
    if (asset.name == expectedName) {
      return asset;
    }
  }
  return null;
}

