import 'package:jiumi_inventory/domain/update/release_models.dart';

/// Pluggable release hosting abstraction (for example GitHub Releases today,
/// Gitee Releases or a custom mirror in the future).
abstract interface class ReleaseSource {
  /// Public web page URL used as a manual browser fallback when checking fails.
  Uri get fallbackReleasePageUrl;

  /// Fetches the latest stable release, ignoring drafts and prereleases.
  ///
  /// Returns `null` when the source has no published stable release with a
  /// valid semantic version.
  Future<ReleaseInfo?> fetchLatestRelease();
}
