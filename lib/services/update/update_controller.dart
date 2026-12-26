import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/domain/update/release_models.dart';
import 'package:jiumi_inventory/domain/update/release_source.dart';
import 'package:jiumi_inventory/domain/update/semantic_version.dart';
import 'package:jiumi_inventory/domain/update/sha256_sums_parser.dart';
import 'package:jiumi_inventory/domain/update/update_exceptions.dart';
import 'package:jiumi_inventory/services/update/update_downloader.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:path/path.dart' as p;

enum UpdateStatus {
  idle,
  checking,
  available,
  downloading,
  verifying,
  readyToInstall,
  installing,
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
/// update checks, background streaming downloads, SHA-256 verification,
/// verified package cache lifecycle, and installer handoff.
class UpdateController extends ChangeNotifier {
  UpdateController({
    required this.releaseSource,
    required this.platformInstaller,
    required this.storageMode,
    this.prefsStore,
    this.updatesCacheDir,
    UpdateDownloader? downloader,
    this.onBeforeAppExit,
    this.appBuildInfo = AppBuildInfo.current,
  })  : _downloader = downloader ?? UpdateDownloader(),
        _currentVersion = SemanticVersion.tryParse(appBuildInfo.semver) ??
            const SemanticVersion(0, 0, 0);

  final ReleaseSource releaseSource;
  final UpdatePrefsStore? prefsStore;
  final UpdatePlatformInstaller platformInstaller;
  final StorageMode storageMode;
  final String? updatesCacheDir;
  final Future<void> Function()? onBeforeAppExit;
  final AppBuildInfo appBuildInfo;

  final UpdateDownloader _downloader;
  final SemanticVersion _currentVersion;

  UpdateStatus _status = UpdateStatus.idle;
  UpdatePreferences _preferences = const UpdatePreferences();
  ReleaseInfo? _availableRelease;
  ReleaseInfo? _pendingPromptRelease;
  CachedUpdatePackage? _verifiedCachedPackage;
  UpdateDownloadProgress? _downloadProgress;
  String? _downloadingVersion;
  bool _pendingInstallPrompt = false;
  Object? _lastError;
  bool _lastErrorFromDownload = false;
  List<String> _supportedAndroidAbis = const <String>[];

  bool _prefsLoaded = false;
  bool _startupCheckTriggered = false;
  bool _disposed = false;
  Future<UpdateCheckOutcome>? _inFlightCheck;
  Future<bool>? _inFlightDownload;
  Future<UpdateInstallResult>? _inFlightInstall;
  UpdateDownloadToken? _activeDownloadToken;

  SemanticVersion get currentVersion => _currentVersion;
  UpdateStatus get status => _status;
  UpdatePreferences get preferences => _preferences;
  ReleaseInfo? get availableRelease => _availableRelease;
  ReleaseInfo? get pendingPromptRelease => _pendingPromptRelease;
  CachedUpdatePackage? get verifiedCachedPackage => _verifiedCachedPackage;
  UpdateDownloadProgress? get downloadProgress => _downloadProgress;
  String? get downloadingVersion => _downloadingVersion;
  bool get hasPendingInstallPrompt => _pendingInstallPrompt;
  Object? get lastError => _lastError;
  bool get hasDownloadError =>
      _lastError != null && _lastErrorFromDownload && _status == UpdateStatus.error;
  List<String> get supportedAndroidAbis =>
      List<String>.unmodifiable(_supportedAndroidAbis);
  Uri get fallbackReleasePageUrl => releaseSource.fallbackReleasePageUrl;

  String? get verifiedCachedFilePath {
    final cached = _verifiedCachedPackage;
    final dir = updatesCacheDir;
    if (cached == null || dir == null) return null;
    return p.join(dir, cached.fileName);
  }

  ReleaseAsset? get matchedAsset {
    final release = _availableRelease;
    if (release == null) return null;
    return selectMatchingAsset(
      release,
      storageMode,
      supportedAndroidAbis: _supportedAndroidAbis,
    );
  }

  bool get isDownloadInProgress =>
      _status == UpdateStatus.downloading || _status == UpdateStatus.verifying;

  /// True when a newer release or verified cached package than the running app
  /// is known and has not been skipped by the user.
  bool get hasUnreadUpdateBadge {
    final cached = _verifiedCachedPackage;
    if (cached != null) {
      final cachedVersion = SemanticVersion.tryParse(cached.version);
      if (cachedVersion != null &&
          cachedVersion > _currentVersion &&
          cachedVersion.normalized != _preferences.skippedVersion) {
        return true;
      }
    }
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

  Future<void> _refreshAndroidAbis() async {
    if (storageMode != StorageMode.androidPrivate) return;
    try {
      final abis = await platformInstaller.getSupportedAndroidAbis();
      if (!_disposed) {
        _supportedAndroidAbis = List<String>.unmodifiable(abis);
      }
    } catch (_) {
      if (!_disposed) {
        _supportedAndroidAbis = const <String>[];
      }
    }
  }

  /// Cleans up stale `.part` files and cached packages whose version is `<=`
  /// the currently running app version, and restores any valid cached package.
  Future<void> _cleanupStaleCacheOnStartup() async {
    final dirPath = updatesCacheDir;
    final cached = _preferences.cachedPackage;
    String? keepFileName;
    var prefsChanged = false;

    if (cached != null) {
      final cachedVersion = SemanticVersion.tryParse(cached.version);
      final isNewer = cachedVersion != null && cachedVersion > _currentVersion;
      final cachedPath = dirPath != null ? p.join(dirPath, cached.fileName) : null;
      final existsOnDisk =
          cachedPath != null && await File(cachedPath).exists();

      if (isNewer && existsOnDisk) {
        _verifiedCachedPackage = cached;
        keepFileName = cached.fileName;
        if (_status == UpdateStatus.idle) {
          _status = UpdateStatus.readyToInstall;
        }
      } else {
        _verifiedCachedPackage = null;
        _preferences = _preferences.copyWith(cachedPackage: null);
        prefsChanged = true;
        if (cachedPath != null && existsOnDisk) {
          try {
            await File(cachedPath).delete();
          } catch (_) {
            // Best-effort cleanup.
          }
        }
      }
    }

    if (dirPath != null) {
      final dir = Directory(dirPath);
      if (await dir.exists()) {
        try {
          await for (final entity in dir.list(followLinks: false)) {
            if (entity is! File) continue;
            final name = p.basename(entity.path);
            if (name.endsWith('.part') || name != keepFileName) {
              try {
                await entity.delete();
              } catch (_) {
                // Best-effort cleanup.
              }
            }
          }
        } catch (_) {
          // Best-effort cleanup.
        }
      }
    }

    if (prefsChanged) {
      try {
        await prefsStore?.save(_preferences);
      } catch (_) {
        // Never block startup on cache cleanup persistence.
      }
    }
    _notifySafely();
  }

  /// Loads persisted preferences, prunes stale cache files, and if
  /// `autoCheckOnStartup` is enabled, executes a single silent background
  /// update check.
  Future<void> initializeAndAutoCheck() async {
    await _ensurePrefsLoaded();
    if (_startupCheckTriggered || _disposed) return;
    _startupCheckTriggered = true;
    await _refreshAndroidAbis();
    await _cleanupStaleCacheOnStartup();
    if (_disposed || !_preferences.autoCheckOnStartup) return;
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
    if (isDownloadInProgress) {
      final current = _availableRelease;
      if (current != null) {
        return UpdateCheckOutcome.updateAvailable(current);
      }
      return const UpdateCheckOutcome.upToDate();
    }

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
    await _refreshAndroidAbis();
    if (_disposed) return const UpdateCheckOutcome.upToDate();

    final previousStatus = _status;
    _status = UpdateStatus.checking;
    if (manual) {
      _lastError = null;
      _lastErrorFromDownload = false;
    }
    _notifySafely();

    try {
      final latest = await releaseSource.fetchLatestRelease();
      if (_disposed) return const UpdateCheckOutcome.upToDate();

      if (latest != null && latest.version > _currentVersion) {
        _availableRelease = latest;
        _lastError = null;
        _lastErrorFromDownload = false;

        final cachedMatchesLatest = _verifiedCachedPackage != null &&
            _verifiedCachedPackage!.version == latest.version.normalized &&
            verifiedCachedFilePath != null &&
            await File(verifiedCachedFilePath!).exists();

        if (cachedMatchesLatest) {
          _status = UpdateStatus.readyToInstall;
        } else {
          _status = UpdateStatus.available;
          final isSkipped =
              latest.version.normalized == _preferences.skippedVersion;
          if (!manual && !isSkipped) {
            _pendingPromptRelease = latest;
          }
        }
        _notifySafely();
        return UpdateCheckOutcome.updateAvailable(latest);
      }

      _availableRelease = null;
      _pendingPromptRelease = null;
      _lastError = null;
      _lastErrorFromDownload = false;
      _status = _verifiedCachedPackage != null
          ? UpdateStatus.readyToInstall
          : UpdateStatus.idle;
      _notifySafely();
      return const UpdateCheckOutcome.upToDate();
    } catch (error) {
      if (_disposed) return UpdateCheckOutcome.error(error);
      if (manual) {
        _lastError = error;
        _lastErrorFromDownload = false;
        _status = UpdateStatus.error;
        _notifySafely();
      } else {
        // Automatic startup checks must stay completely silent on offline/errors.
        _lastError = null;
        _lastErrorFromDownload = false;
        _status = _verifiedCachedPackage != null
            ? UpdateStatus.readyToInstall
            : (_availableRelease != null
                ? UpdateStatus.available
                : (previousStatus == UpdateStatus.readyToInstall
                    ? UpdateStatus.readyToInstall
                    : UpdateStatus.idle));
        _notifySafely();
      }
      return UpdateCheckOutcome.error(error);
    }
  }

  /// Starts (or joins an in-flight) background download + SHA-256 verification
  /// for [release] (defaults to [availableRelease]).
  ///
  /// Returns `true` when the verified package is ready to install, or `false`
  /// if it fell back to the browser, was cancelled, or encountered an error.
  Future<bool> startUpdateDownload([ReleaseInfo? release]) async {
    await _ensurePrefsLoaded();
    if (_inFlightCheck != null || _status == UpdateStatus.installing) {
      return false;
    }
    final existing = _inFlightDownload;
    if (existing != null) {
      return existing;
    }

    final future = _runDownload(release ?? _availableRelease);
    _inFlightDownload = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightDownload, future)) {
        _inFlightDownload = null;
      }
    }
  }

  Future<bool> _runDownload(ReleaseInfo? target) async {
    if (target == null || _disposed) return false;

    _availableRelease = target;
    _pendingPromptRelease = null;

    if (storageMode == StorageMode.iosPrivate) {
      final opened = await openReleasePageInBrowser(target.releasePageUrl);
      if (!opened && !_disposed) {
        _setDownloadError(
          const UpdateException(UpdateErrorCode.openBrowserFailed),
        );
      }
      return false;
    }

    // Reuse already verified cached package if it matches the target version.
    final cached = _verifiedCachedPackage;
    if (cached != null &&
        cached.version == target.version.normalized &&
        verifiedCachedFilePath != null &&
        await File(verifiedCachedFilePath!).exists()) {
      _lastError = null;
      _lastErrorFromDownload = false;
      _status = UpdateStatus.readyToInstall;
      _pendingInstallPrompt = true;
      _notifySafely();
      return true;
    }

    await _refreshAndroidAbis();
    if (_disposed) return false;

    final asset = selectMatchingAsset(
      target,
      storageMode,
      supportedAndroidAbis: _supportedAndroidAbis,
    );
    if (asset == null) {
      // Cleanly degrade to browser open when no compatible asset exists.
      final opened = await openReleasePageInBrowser(target.releasePageUrl);
      if (!opened && !_disposed) {
        _setDownloadError(
          const UpdateException(UpdateErrorCode.openBrowserFailed),
        );
      }
      return false;
    }

    final checksumAsset = selectChecksumAsset(target, storageMode);
    if (checksumAsset == null) {
      _setDownloadError(const UpdateException(UpdateErrorCode.checksumMissing));
      return false;
    }

    final dirPath = updatesCacheDir;
    if (dirPath == null || dirPath.trim().isEmpty) {
      _setDownloadError(const UpdateException(UpdateErrorCode.storageError));
      return false;
    }

    final partPath = p.join(dirPath, '${asset.name}.part');
    final finalPath = p.join(dirPath, asset.name);
    final token = UpdateDownloadToken();
    _activeDownloadToken = token;

    _lastError = null;
    _lastErrorFromDownload = false;
    _downloadingVersion = target.version.normalized;
    _downloadProgress = UpdateDownloadProgress(
      bytesReceived: 0,
      totalBytes: asset.sizeBytes > 0 ? asset.sizeBytes : null,
    );
    _status = UpdateStatus.downloading;
    _notifySafely();

    try {
      final partFile = await _downloader.downloadToPartFile(
        url: asset.downloadUrl,
        partFilePath: partPath,
        expectedSizeBytes: asset.sizeBytes > 0 ? asset.sizeBytes : null,
        cancelToken: token,
        onProgress: (progress) {
          if (_disposed) return;
          _downloadProgress = progress;
          _notifySafely();
        },
      );

      if (_disposed) {
        await _deleteFileQuietly(partFile);
        return false;
      }

      _status = UpdateStatus.verifying;
      _notifySafely();

      final sumsContent = await _downloader.fetchText(
        checksumAsset.downloadUrl,
        cancelToken: token,
      );
      final checksums = parseSha256Sums(sumsContent);
      final expectedSha256 = checksums[asset.name];
      if (expectedSha256 == null) {
        await _deleteFileQuietly(partFile);
        throw const UpdateException(UpdateErrorCode.checksumMissing);
      }

      final actualSha256 = await _downloader.computeFileSha256(partFile);
      if (token.isCancelled) {
        await _deleteFileQuietly(partFile);
        throw const UpdateException(UpdateErrorCode.downloadCancelled);
      }
      if (actualSha256 != expectedSha256) {
        await _deleteFileQuietly(partFile);
        throw const UpdateException(UpdateErrorCode.checksumMismatch);
      }

      // Atomically move verified .part file to its final cached filename.
      final finalFile = File(finalPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);

      // Remove any previously cached package file with a different name.
      final previousCached = _verifiedCachedPackage;
      if (previousCached != null && previousCached.fileName != asset.name) {
        await _deleteFileQuietly(File(p.join(dirPath, previousCached.fileName)));
      }

      final verifiedPackage = CachedUpdatePackage(
        version: target.version.normalized,
        fileName: asset.name,
        sha256: actualSha256,
      );
      _verifiedCachedPackage = verifiedPackage;
      final clearSkipped = _preferences.skippedVersion == verifiedPackage.version;
      _preferences = _preferences.copyWith(
        cachedPackage: verifiedPackage,
        skippedVersion: clearSkipped ? null : _preferences.skippedVersion,
      );
      await prefsStore?.save(_preferences);

      if (_disposed) return false;
      _downloadProgress = null;
      _downloadingVersion = null;
      _lastError = null;
      _lastErrorFromDownload = false;
      _status = UpdateStatus.readyToInstall;
      _pendingInstallPrompt = true;
      _notifySafely();
      return true;
    } catch (error) {
      await _deleteFileQuietly(File(partPath));
      if (_disposed) return false;
      _setDownloadError(error);
      return false;
    } finally {
      if (identical(_activeDownloadToken, token)) {
        _activeDownloadToken = null;
      }
    }
  }

  void _setDownloadError(Object error) {
    _downloadProgress = null;
    _downloadingVersion = null;
    _lastError = error;
    _lastErrorFromDownload = true;
    _status = UpdateStatus.error;
    _notifySafely();
  }

  /// Aborts the active download or verification and triggers immediate `.part`
  /// file deletion.
  void cancelDownload() {
    _activeDownloadToken?.cancel();
  }

  /// Dismisses the floating download error state while keeping any discovered
  /// release or verified cache intact.
  void dismissDownloadError() {
    if (!_lastErrorFromDownload && _lastError == null) return;
    _lastError = null;
    _lastErrorFromDownload = false;
    if (_verifiedCachedPackage != null) {
      _status = UpdateStatus.readyToInstall;
    } else if (_availableRelease != null) {
      _status = UpdateStatus.available;
    } else {
      _status = UpdateStatus.idle;
    }
    _notifySafely();
  }

  /// Dismisses the "下载完成，是否立即替换更新" modal ("稍后安装") while
  /// retaining the verified local package so Settings → About offers one-tap
  /// install and the main screen badge remains active.
  void deferInstall() {
    if (!_pendingInstallPrompt) return;
    _pendingInstallPrompt = false;
    if (_verifiedCachedPackage != null) {
      _status = UpdateStatus.readyToInstall;
    }
    _notifySafely();
  }

  /// Hands off the verified cached package to [platformInstaller].
  ///
  /// Enforces single-flight execution so concurrent calls share one handoff.
  Future<UpdateInstallResult> installVerifiedUpdate() async {
    final existing = _inFlightInstall;
    if (existing != null) {
      return existing;
    }
    if (_status == UpdateStatus.installing) {
      return const UpdateInstallResult.failed('Install already in progress');
    }

    final future = _runInstallVerifiedUpdate();
    _inFlightInstall = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightInstall, future)) {
        _inFlightInstall = null;
      }
    }
  }

  Future<UpdateInstallResult> _runInstallVerifiedUpdate() async {
    final cached = _verifiedCachedPackage;
    final path = verifiedCachedFilePath;
    if (cached == null || path == null || !await File(path).exists()) {
      _verifiedCachedPackage = null;
      _pendingInstallPrompt = false;
      _preferences = _preferences.copyWith(cachedPackage: null);
      await prefsStore?.save(_preferences);
      _setDownloadError(const UpdateException(UpdateErrorCode.installFailed));
      return const UpdateInstallResult.failed('Cached package missing');
    }

    _pendingInstallPrompt = false;
    _lastError = null;
    _lastErrorFromDownload = false;
    _status = UpdateStatus.installing;
    _notifySafely();

    final UpdateInstallResult result;
    switch (storageMode) {
      case StorageMode.windowsInstalled:
        result = await platformInstaller.launchWindowsInstaller(
          installerPath: path,
          onBeforeExit: onBeforeAppExit,
        );
      case StorageMode.windowsPortable:
        result = await platformInstaller.launchWindowsPortableUpdater(
          zipPath: path,
          onBeforeExit: onBeforeAppExit,
        );
      case StorageMode.androidPrivate:
        result = await platformInstaller.installAndroidApk(apkPath: path);
      case StorageMode.iosPrivate:
        result = const UpdateInstallResult.unsupported();
    }

    if (_disposed) return result;
    switch (result.kind) {
      case UpdateInstallOutcomeKind.launched:
      case UpdateInstallOutcomeKind.needsUnknownSourcesPermission:
        _status = UpdateStatus.readyToInstall;
        _notifySafely();
      case UpdateInstallOutcomeKind.unsupported:
      case UpdateInstallOutcomeKind.failed:
        _setDownloadError(
          UpdateException(
            UpdateErrorCode.installFailed,
            detail: result.detail,
          ),
        );
    }
    return result;
  }

  Future<bool> canRequestPackageInstalls() {
    return platformInstaller.canRequestPackageInstalls();
  }

  Future<bool> openUnknownSourcesSettings() {
    return platformInstaller.openUnknownSourcesSettings();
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

  Future<void> _deleteFileQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup.
    }
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _activeDownloadToken?.cancel();
    super.dispose();
  }
}
