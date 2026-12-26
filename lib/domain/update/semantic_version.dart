import 'package:flutter/foundation.dart';

/// Normalized `major.minor.patch` semantic version for stable releases.
///
/// Optional leading `v`/`V` and trailing `+build` metadata are stripped during
/// parsing. Prerelease tags (such as `1.2.3-rc.1`) are intentionally rejected
/// by [tryParse] so prereleases are never treated as stable updates.
@immutable
class SemanticVersion implements Comparable<SemanticVersion> {
  const SemanticVersion(this.major, this.minor, this.patch);

  static final RegExp _pattern = RegExp(r'^[vV]?(\d+)\.(\d+)\.(\d+)$');

  final int major;
  final int minor;
  final int patch;

  /// Canonical `major.minor.patch` representation without a `v` prefix.
  String get normalized => '$major.$minor.$patch';

  /// Display string with a leading `v` (for example `v1.2.0`).
  String get tag => 'v$normalized';

  static SemanticVersion? tryParse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final withoutBuild = trimmed.split('+').first;
    final match = _pattern.firstMatch(withoutBuild);
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) return null;
    return SemanticVersion(major, minor, patch);
  }

  static SemanticVersion parse(String raw) {
    final parsed = tryParse(raw);
    if (parsed == null) {
      throw FormatException('Invalid semantic version: "$raw"');
    }
    return parsed;
  }

  @override
  int compareTo(SemanticVersion other) {
    final majorDiff = major.compareTo(other.major);
    if (majorDiff != 0) return majorDiff;
    final minorDiff = minor.compareTo(other.minor);
    if (minorDiff != 0) return minorDiff;
    return patch.compareTo(other.patch);
  }

  bool operator >(SemanticVersion other) => compareTo(other) > 0;
  bool operator >=(SemanticVersion other) => compareTo(other) >= 0;
  bool operator <(SemanticVersion other) => compareTo(other) < 0;
  bool operator <=(SemanticVersion other) => compareTo(other) <= 0;

  @override
  bool operator ==(Object other) =>
      other is SemanticVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => normalized;
}
