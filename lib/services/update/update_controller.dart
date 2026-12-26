import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/domain/update/release_source.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';

enum UpdateStatus {
  idle,
  checking,
  available,
  error,
}

enum UpdateCheckOutcomeKind {
  updateAvailable,
  upToDate,
  error,
}

@immutable
class UpdateCheckOutcome {
  const UpdateCheckOutcome._({
    required this.kind,
    this.release,
    this.error,
  });

  const UpdateCheckOutcome.updateAvailable(ReleaseInfo release)
      : this._(kind: UpdateCheckOutcomeKind.updateAvailable, release: release);

  const UpdateCheckOutcome.upToDate()
      : this._(kind: UpdateCheckOutcomeKind.upToDate);

  const UpdateCheckOutcome.error(Object error)
      : this._(kind: UpdateCheckOutcomeKind.error, error: error);

  final UpdateCheckOutcomeKind kind;
  final ReleaseInfo? release;
  final Object? error;
}

/// Application-scoped state holder coordinating startup auto-checks, manual
/// update checks, preference persistence, badge visibility, and browser
/// fallback / primary update actions.
class UpdateController extends ChangeNotifier {
  UpdateController({
    required this.releaseSource,
    required this.platformInstaller,
    required this.storageMode,
    this.prefsStore,
    this.appBuildInfo = AppBuildInfo.current,
  }) : _currentVersion = SemanticVersion.tryParse(appBuildInfo.semver) ??
            const SemanticVersion(0, 0, 0);

  final ReleaseSource releaseSource;
  final UpdatePrefsStore? prefsStore;
  final UpdatePlatformInstaller platformInstaller;
  final StorageMode storageMode;
  final AppBuildInfo appBuildInfo;

  final SemanticVersion _currentVersion;
  UpdateStatus _status = UpdateStatus.idle;
  UpdatePreferences _preferences = const UpdatePreferences();
  ReleaseInfo? _availableRelease;
  ReleaseInfo? _pendingPromptRelease;
  Object? _lastError;
  bool _prefsLoaded = false;
  bool _startupCheckTriggered = false;
  bool _disposed = false;
  Future<UpdateCheckOutcome>? _inFlightCheck;

  SemanticVersion get currentVersion => _currentVersion;
  UpdateStatus get status => _status;
  UpdatePreferences get preferences => _preferences;
  ReleaseInfo? get availableRelease => _availableRelease;
  ReleaseInfo? get pendingPromptRelease => _pendingPromptRelease;
  Object? get lastError => _lastError;
  Uri get fallbackReleasePageUrl => releaseSource.fallbackReleasePageUrl;

  ReleaseAsset? get matchedAsset {
    final release = _availableRelease;
    if (release == null) return null;
    return selectMatchingAsset(release, storageMode);
  }

  /// True when a newer release than the running app is known and has not been
  /// skipped by the user.
  bool get hasUnreadUpdateBadge {
    final release = _availableRelease;
    if (release == null) return false;
    if (!(release.version > _currentVersion)) return false;
    return release.version.normalized != _preferences.skippedVersion;
  }

  Future<void> _ensurePrefsLoaded() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    final store = prefsStore;
    if (store == null) return;
    try {
      _preferences = await store.load();
      _notifySafely();
    } catch (_) {
      // Fall back to defaults without blocking startup.
    }
  }

  /// Loads persisted preferences and, if `autoCheckOnStartup` is enabled,
  /// executes a single silent background update check.
  Future<void> initializeAndAutoCheck() async {
    await _ensurePrefsLoaded();
    if (_startupCheckTriggered || _disposed) return;
    _startupCheckTriggered = true;
    if (!_preferences.autoCheckOnStartup) return;
    await checkForUpdates(manual: false);
  }

  /// Checks [releaseSource] for a newer stable release.
  ///
  /// Enforces single-flight execution so concurrent calls share one request.
  /// When [manual] is `false`, errors are swallowed silently and skipped
  /// versions do not trigger a prompt. When [manual] is `true`, skipped
  /// versions are still surfaced to the caller and errors are reported.
  Future<UpdateCheckOutcome> checkForUpdates({bool manual = true}) async {
    await _ensurePrefsLoaded();
    final existing = _inFlightCheck;
    if (existing != null) {
      return existing;
    }

    final future = _runCheck(manual: manual);
    _inFlightCheck = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightCheck, future)) {
        _inFlightCheck = null;
      }
    }
  }

  Future<UpdateCheckOutcome> _runCheck({required bool manual}) async {
    _status = UpdateStatus.checking;
    if (manual) {
      _lastError = null;
    }
    _notifySafely();

    try {
      final latest = await releaseSource.fetchLatestRelease();
      if (_disposed) return const UpdateCheckOutcome.upToDate();

      if (latest != null && latest.version > _currentVersion) {
        _availableRelease = latest;
        _lastError = null;
        _status = UpdateStatus.available;
        final isSkipped =
            latest.version.normalized == _preferences.skippedVersion;
        if (!manual && !isSkipped) {
          _pendingPromptRelease = latest;
        }
        _notifySafely();
        return UpdateCheckOutcome.updateAvailable(latest);
      }

      _availableRelease = null;
      _pendingPromptRelease = null;
      _lastError = null;
      _status = UpdateStatus.idle;
      _notifySafely();
      return const UpdateCheckOutcome.upToDate();
    } catch (error) {
      if (_disposed) return UpdateCheckOutcome.error(error);
      if (manual) {
        _lastError = error;
        _status = UpdateStatus.error;
        _notifySafely();
      } else {
        // Automatic startup checks must stay completely silent on offline/errors.
        _lastError = null;
        _status = _availableRelease != null
            ? UpdateStatus.available
            : UpdateStatus.idle;
        _notifySafely();
      }
      return UpdateCheckOutcome.error(error);
    }
  }

  Future<void> setAutoCheckOnStartup(bool enabled) async {
    await _ensurePrefsLoaded();
    _preferences = _preferences.copyWith(autoCheckOnStartup: enabled);
    _notifySafely();
    await prefsStore?.save(_preferences);
  }

  Future<void> skipVersion(SemanticVersion version) async {
    await _ensurePrefsLoaded();
    _preferences = _preferences.copyWith(skippedVersion: version.normalized);
    _pendingPromptRelease = null;
    await prefsStore?.save(_preferences);
    _notifySafely();
  }

  /// Dismisses the automatic startup prompt for this session ("稍后再说")
  /// without suppressing the next startup check or clearing the badge dot.
  void dismissPromptForSession() {
    if (_pendingPromptRelease == null) return;
    _pendingPromptRelease = null;
    _notifySafely();
  }

  /// Opens [url] (or the discovered release page / fallback URL) in the
  /// external browser via [platformInstaller].
  Future<bool> openReleasePageInBrowser([Uri? url]) {
    final target = url ??
        _availableRelease?.releasePageUrl ??
        releaseSource.fallbackReleasePageUrl;
    return platformInstaller.openExternalUrl(target);
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
