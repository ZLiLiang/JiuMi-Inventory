/// Build metadata for JiuMi-Inventory displayed in Settings → About and
/// embedded into backup manifests.
class AppBuildInfo {
  const AppBuildInfo({
    required this.semver,
    required this.buildNumber,
  });

  /// Canonical Phase 1 build version matching `pubspec.yaml` (`1.0.0+1`).
  static const String currentSemver = '1.0.0';
  static const String currentBuildNumber = '1';

  static const AppBuildInfo current = AppBuildInfo(
    semver: currentSemver,
    buildNumber: currentBuildNumber,
  );

  final String semver;
  final String buildNumber;

  /// Canonical display format per ADR 0003: `v<semver> (<build>)`.
  String get formattedVersion => 'v$semver ($buildNumber)';
}
