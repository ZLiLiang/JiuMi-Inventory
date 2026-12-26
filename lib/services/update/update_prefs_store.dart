import 'dart:convert';

import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';

/// Persists update checking preferences and cached verified package metadata
/// in `update_prefs.json` outside the business SQLite database.
class UpdatePrefsStore {
  const UpdatePrefsStore({
    required this.filePath,
    this.platformIO = const DartPlatformIO(),
  });

  final String filePath;
  final PlatformIO platformIO;

  Future<UpdatePreferences> load() async {
    final raw = await platformIO.readTextFile(filePath);
    if (raw == null || raw.trim().isEmpty) {
      return const UpdatePreferences();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const UpdatePreferences();
      }
      final autoCheck = decoded['autoCheckOnStartup'];
      final skippedVersion = decoded['skippedVersion'];
      final cachedPackage = CachedUpdatePackage.fromJson(
        decoded['cachedPackage'],
      );
      return UpdatePreferences(
        autoCheckOnStartup: autoCheck is bool ? autoCheck : true,
        skippedVersion: skippedVersion is String && skippedVersion.trim().isNotEmpty
            ? skippedVersion.trim()
            : null,
        cachedPackage: cachedPackage,
      );
    } on FormatException {
      return const UpdatePreferences();
    }
  }

  Future<void> save(UpdatePreferences prefs) async {
    final encoded = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'autoCheckOnStartup': prefs.autoCheckOnStartup,
      'skippedVersion': prefs.skippedVersion,
      'cachedPackage': prefs.cachedPackage?.toJson(),
    });
    await platformIO.writeTextFileAtomic(filePath, '$encoded\n');
  }
}
