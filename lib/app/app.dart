import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/core/app_info.dart';
import 'package:jiumi_inventory/core/bootstrap/migration_guard.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/core/testing/ai_test_display_controller.dart';
import 'package:jiumi_inventory/core/theme/app_theme.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/features/migration/migration_blocked_screen.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/update/update_progress_overlay.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/export/export_service.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:jiumi_inventory/services/update/github_release_source.dart';
import 'package:jiumi_inventory/services/update/update_controller.dart';
import 'package:jiumi_inventory/services/update/update_platform_installer.dart';
import 'package:jiumi_inventory/services/update/update_prefs_store.dart';
import 'package:material_ui/material_ui.dart';

/// Cleanly stops local LAN Sync services and closes the active SQLite/Drift
/// database before handing off to an external Windows self-updater and exiting
/// the process, preventing WAL locks and stale open file handles.
Future<void> performPreExitShutdown({
  LanSyncService? lanSyncService,
  AppDatabase? database,
}) async {
  if (lanSyncService != null) {
    try {
      await lanSyncService.dispose();
    } catch (_) {
      // Best-effort LAN Sync shutdown; continue closing SQLite.
    }
  }
  if (database != null) {
    try {
      await database.close();
    } catch (_) {
      // Best-effort database close before process exit.
    }
  }
}

class AppSession {
  const AppSession({
    required this.database,
    required this.storageMode,
    required this.deviceId,
    this.clock = const SystemClock(),
    this.storageLayout,
    this.syncPeersJsonPath,
    this.exportPrefsJsonPath,
    this.exportCacheDir,
    this.platformIO = const DartPlatformIO(),
    this.lanSyncService,
    this.exportService,
    this.backupRestoreService,
    this.updateController,
    this.updatePlatformInstaller,
    this.databaseOpener,
    this.appBuildInfo = AppBuildInfo.current,
    this.disableAutoUpdateCheck = false,
    this.disableBackgroundLanSyncHost = false,
    this.lanSyncQrScannerOverride,
  });

  final AppDatabase database;
  final StorageMode storageMode;
  final String deviceId;
  final Clock clock;
  final StorageLayout? storageLayout;
  final String? syncPeersJsonPath;
  final String? exportPrefsJsonPath;
  final String? exportCacheDir;
  final PlatformIO platformIO;
  final LanSyncService? lanSyncService;
  final ExportService? exportService;
  final BackupRestoreService? backupRestoreService;
  final UpdateController? updateController;
  final UpdatePlatformInstaller? updatePlatformInstaller;
  final Future<AppDatabase> Function(File dbFile)? databaseOpener;
  final AppBuildInfo appBuildInfo;
  final bool disableAutoUpdateCheck;
  final bool disableBackgroundLanSyncHost;
  final Future<String?> Function(BuildContext context)? lanSyncQrScannerOverride;
}

class JiuMiInventoryApp extends StatefulWidget {
  const JiuMiInventoryApp({
    super.key,
    required this.sessionFuture,
    this.targetPlatformOverride,
    this.themeMode = ThemeMode.system,
    this.platformIO = const DartPlatformIO(),
    this.screenshotBoundaryKey,
    this.displayController,
    this.navigatorKey,
    this.onActiveDatabaseChanged,
  });

  final Future<AppSession> sessionFuture;
  final TargetPlatform? targetPlatformOverride;
  final ThemeMode themeMode;
  final PlatformIO platformIO;
  final GlobalKey? screenshotBoundaryKey;
  final AiTestDisplayController? displayController;
  final GlobalKey<NavigatorState>? navigatorKey;
  final ValueChanged<AppDatabase>? onActiveDatabaseChanged;

  @override
  State<JiuMiInventoryApp> createState() => _JiuMiInventoryAppState();
}

class _JiuMiInventoryAppState extends State<JiuMiInventoryApp> {
  final GlobalKey<NavigatorState> _ownedNavigatorKey =
      GlobalKey<NavigatorState>();
  final ValueNotifier<UpdateController?> _updateControllerNotifier =
      ValueNotifier<UpdateController?>(null);

  GlobalKey<NavigatorState> get _navigatorKey =>
      widget.navigatorKey ?? _ownedNavigatorKey;

  @override
  void dispose() {
    _updateControllerNotifier.dispose();
    super.dispose();
  }

  void _handleUpdateControllerChanged(UpdateController? controller) {
    if (_updateControllerNotifier.value == controller) return;
    _updateControllerNotifier.value = controller;
  }

  Widget _buildMaterialApp({
    required TargetPlatform resolvedPlatform,
    required bool isMobile,
    required ThemeMode resolvedThemeMode,
    double? textScaleFactorOverride,
  }) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      themeMode: resolvedThemeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      builder: (context, child) {
        final content = ValueListenableBuilder<UpdateController?>(
          valueListenable: _updateControllerNotifier,
          builder: (context, controller, _) {
            return UpdateGlobalHost(
              controller: controller,
              isMobile: isMobile,
              navigatorKey: _navigatorKey,
              child: child ?? const SizedBox.shrink(),
            );
          },
        );
        if (textScaleFactorOverride == null) {
          return content;
        }
        final mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: TextScaler.linear(textScaleFactorOverride),
          ),
          child: content,
        );
      },
      home: _BootstrapGate(
        sessionFuture: widget.sessionFuture,
        targetPlatform: resolvedPlatform,
        platformIO: widget.platformIO,
        onUpdateControllerChanged: _handleUpdateControllerChanged,
        onActiveDatabaseChanged: widget.onActiveDatabaseChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolvedPlatform =
        widget.targetPlatformOverride ?? defaultTargetPlatform;
    final isMobile = resolvedPlatform == TargetPlatform.android ||
        resolvedPlatform == TargetPlatform.iOS;
    final displayController = widget.displayController;

    Widget app = displayController == null
        ? _buildMaterialApp(
            resolvedPlatform: resolvedPlatform,
            isMobile: isMobile,
            resolvedThemeMode: widget.themeMode,
          )
        : ListenableBuilder(
            listenable: displayController,
            builder: (context, _) => _buildMaterialApp(
              resolvedPlatform: resolvedPlatform,
              isMobile: isMobile,
              resolvedThemeMode: displayController.themeMode,
              textScaleFactorOverride: displayController.textScaleFactor,
            ),
          );

    if (widget.screenshotBoundaryKey != null) {
      app = RepaintBoundary(
        key: widget.screenshotBoundaryKey,
        child: app,
      );
    }
    return app;
  }
}

class _BootstrapGate extends StatefulWidget {
  const _BootstrapGate({
    required this.sessionFuture,
    required this.targetPlatform,
    required this.platformIO,
    required this.onUpdateControllerChanged,
    this.onActiveDatabaseChanged,
  });

  final Future<AppSession> sessionFuture;
  final TargetPlatform targetPlatform;
  final PlatformIO platformIO;
  final ValueChanged<UpdateController?> onUpdateControllerChanged;
  final ValueChanged<AppDatabase>? onActiveDatabaseChanged;

  @override
  State<_BootstrapGate> createState() => _BootstrapGateState();
}

class _BootstrapGateState extends State<_BootstrapGate>
    with WidgetsBindingObserver {
  AppSession? _boundSession;
  AppDatabase? _activeDatabase;
  InventoryService? _inventoryService;
  LanSyncService? _ownedLanSyncService;
  ExportService? _ownedExportService;
  BackupRestoreService? _ownedBackupRestoreService;
  UpdateController? _ownedUpdateController;
  UpdateController? _publishedUpdateController;
  AppLocalizations? _lastL10n;
  int _sessionEpoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ownedLanSyncService?.dispose();
    _ownedUpdateController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_isMobile &&
        !(_boundSession?.disableBackgroundLanSyncHost ?? false)) {
      final service = _boundSession?.lanSyncService ?? _ownedLanSyncService;
      if (service != null) {
        unawaited(_ensureBackgroundHostRunning(service));
      }
    }
  }

  void _publishUpdateController(UpdateController? controller) {
    if (_publishedUpdateController == controller) return;
    _publishedUpdateController = controller;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onUpdateControllerChanged(_publishedUpdateController);
    });
  }

  bool get _isMobile =>
      widget.targetPlatform == TargetPlatform.android ||
      widget.targetPlatform == TargetPlatform.iOS;

  void _ensureServices(AppSession session, AppLocalizations l10n) {
    _lastL10n = l10n;
    if (identical(_boundSession, session)) return;
    _boundSession = session;
    _activeDatabase = session.database;
    widget.onActiveDatabaseChanged?.call(session.database);

    if (session.backupRestoreService == null && session.storageLayout != null) {
      _ownedBackupRestoreService = BackupRestoreService(
        layout: session.storageLayout!,
        platformIO: session.platformIO,
        clock: session.clock,
        getDatabase: () => _activeDatabase!,
        openDatabase: session.databaseOpener ??
            (file) async => AppDatabase.forFile(
                  file,
                  deviceId: session.deviceId,
                  clock: session.clock,
                ),
        onBeforeDatabaseClose: () async {
          await (session.lanSyncService ?? _ownedLanSyncService)?.stopHost();
        },
        onRestoreCompleted: () async {
          final injectedLanSync = session.lanSyncService;
          if (!_isMobile) {
            if (injectedLanSync != null) {
              await injectedLanSync.rotateHostSyncEpoch();
            } else if (session.syncPeersJsonPath != null) {
              final store = SyncPeerStore(
                filePath: session.syncPeersJsonPath!,
                platformIO: session.platformIO,
              );
              await store.rotateHostSyncEpoch();
            }
          } else {
            if (injectedLanSync != null) {
              await injectedLanSync.markLocalBackupRestored(
                requireRememberedPeer: true,
              );
            } else if (session.syncPeersJsonPath != null) {
              final store = SyncPeerStore(
                filePath: session.syncPeersJsonPath!,
                platformIO: session.platformIO,
              );
              final peers = await store.listPeers();
              if (peers.isNotEmpty) {
                final primaryPeer = peers.first;
                await store.setRestoreConflictGuard(
                  SyncRestoreConflictGuard(
                    reason: SyncRestoreConflictReason.localBackupRestored,
                    detectedAtUtc: session.clock.nowUtcEpochMs(),
                    peerDeviceId: primaryPeer.peerDeviceId,
                    peerName: primaryPeer.displayName,
                  ),
                );
              }
            }
          }
        },
        onDatabaseReplaced: (newDb) async {
          _replaceActiveDatabase(newDb);
        },
      );
    } else {
      _ownedBackupRestoreService = null;
    }

    _ownedUpdateController?.dispose();
    if (!session.disableAutoUpdateCheck &&
        session.updateController == null &&
        session.storageLayout != null) {
      _ownedUpdateController = UpdateController(
        releaseSource: GitHubReleaseSource(),
        prefsStore: UpdatePrefsStore(
          filePath: session.storageLayout!.updatePrefsJsonPath,
          platformIO: session.platformIO,
        ),
        updatesCacheDir: session.storageLayout!.updatesCacheDir,
        platformInstaller: session.updatePlatformInstaller ??
            const DefaultUpdatePlatformInstaller(),
        storageMode: session.storageMode,
        onBeforeAppExit: () => performPreExitShutdown(
          lanSyncService: session.lanSyncService ?? _ownedLanSyncService,
          database: _activeDatabase,
        ),
        appBuildInfo: session.appBuildInfo,
      );
    } else {
      _ownedUpdateController = null;
    }

    _rebuildDbBoundServices(session, l10n);

    final resolvedExportService = session.exportService ?? _ownedExportService;
    if (resolvedExportService != null) {
      unawaited(
        resolvedExportService.cleanupExpiredCache().catchError((_) => 0),
      );
    }
    final resolvedBackupService =
        session.backupRestoreService ?? _ownedBackupRestoreService;
    if (resolvedBackupService != null) {
      unawaited(
        resolvedBackupService.cleanupExpiredBackupCache().catchError((_) => 0),
      );
    }
    final resolvedUpdateController =
        session.updateController ?? _ownedUpdateController;
    if (!session.disableAutoUpdateCheck && resolvedUpdateController != null) {
      unawaited(
        resolvedUpdateController.initializeAndAutoCheck().catchError((_) {}),
      );
    }
  }

  void _rebuildDbBoundServices(AppSession session, AppLocalizations l10n) {
    _ownedLanSyncService?.dispose();
    _ownedLanSyncService = null;
    _ownedExportService = null;

    final db = _activeDatabase!;
    final resolvedBackupService =
        session.backupRestoreService ?? _ownedBackupRestoreService;
    final backupOnDataMutated = resolvedBackupService?.notifyDataMutated;

    if (session.lanSyncService == null && session.syncPeersJsonPath != null) {
      final fallbackName = switch (widget.targetPlatform) {
        TargetPlatform.android => l10n.lanSyncDefaultAndroidDeviceName,
        TargetPlatform.iOS => l10n.lanSyncDefaultIosDeviceName,
        _ => l10n.lanSyncDefaultWindowsDeviceName,
      };
      _ownedLanSyncService = LanSyncService(
        db: db,
        deviceId: session.deviceId,
        deviceName: LanSyncService.resolveDefaultDeviceName(
          fallbackName: fallbackName,
        ),
        peerStore: SyncPeerStore(
          filePath: session.syncPeersJsonPath!,
          platformIO: session.platformIO,
        ),
        clock: session.clock,
        onDataMutated: backupOnDataMutated,
        backupSnapshotProducer: resolvedBackupService != null
            ? (outputPath) async {
                await resolvedBackupService.createBackupArchiveToPath(
                  outputPath,
                );
              }
            : null,
      );
    }
    final resolvedLanSyncService =
        session.lanSyncService ?? _ownedLanSyncService;
    final onInventoryMutated =
        (backupOnDataMutated != null || (!_isMobile && resolvedLanSyncService != null))
            ? () {
                backupOnDataMutated?.call();
                if (!_isMobile) {
                  resolvedLanSyncService?.notifyLocalDataChanged();
                }
              }
            : null;
    _inventoryService = InventoryService(
      db: db,
      deviceId: session.deviceId,
      clock: session.clock,
      onDataMutated: onInventoryMutated,
    );
    if (!_isMobile &&
        !session.disableBackgroundLanSyncHost &&
        resolvedLanSyncService != null) {
      unawaited(_ensureBackgroundHostRunning(resolvedLanSyncService));
    }
    if (session.exportService == null) {
      _ownedExportService = ExportService(
        inventoryService: _inventoryService!,
        platformIO: session.platformIO,
        clock: session.clock,
        exportPrefsJsonPath: session.exportPrefsJsonPath,
        exportCacheDir: session.exportCacheDir,
      );
    }
  }

  Future<void> _ensureBackgroundHostRunning(LanSyncService service) async {
    try {
      await service.ensureHostRunning();
    } catch (_) {
      // Offline or unavailable local LAN must never block Windows app startup or resume.
    }
  }

  void _replaceActiveDatabase(AppDatabase newDb) {
    final session = _boundSession;
    final l10n = _lastL10n;
    if (session == null || l10n == null) return;
    _activeDatabase = newDb;
    widget.onActiveDatabaseChanged?.call(newDb);
    _rebuildDbBoundServices(session, l10n);
    if (mounted) {
      setState(() {
        _sessionEpoch++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return FutureBuilder<AppSession>(
      future: widget.sessionFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(l10n.bootstrapInitializing),
                ],
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          final error = snapshot.error!;
          if (error is MigrationBlockedException) {
            return MigrationBlockedScreen(
              error: error,
              isAndroid: widget.targetPlatform == TargetPlatform.android,
              isIOS: widget.targetPlatform == TargetPlatform.iOS,
              platformIO: widget.platformIO,
            );
          }
          final message = l10n.localizeBootstrapError(error);
          return Scaffold(
            appBar: AppBar(title: Text(l10n.bootstrapFailedTitle)),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(message, textAlign: TextAlign.center),
              ),
            ),
          );
        }

        final session = snapshot.requireData;
        _ensureServices(session, l10n);
        final lanSyncService = session.lanSyncService ?? _ownedLanSyncService;
        final exportService = session.exportService ?? _ownedExportService;
        final backupRestoreService =
            session.backupRestoreService ?? _ownedBackupRestoreService;
        final updateController =
            session.updateController ?? _ownedUpdateController;
        _publishUpdateController(updateController);

        if (_isMobile) {
          return MobileInventoryScreen(
            key: ValueKey('mobile_session_$_sessionEpoch'),
            inventoryService: _inventoryService!,
            storageMode: session.storageMode,
            deviceId: session.deviceId,
            clock: session.clock,
            appBuildInfo: session.appBuildInfo,
            schemaVersion: _activeDatabase!.schemaVersion,
            lanSyncService: lanSyncService,
            lanSyncQrScannerOverride: session.lanSyncQrScannerOverride,
            exportService: exportService,
            backupRestoreService: backupRestoreService,
            updateController: updateController,
          );
        }
        return WindowsInventoryScreen(
          key: ValueKey('windows_session_$_sessionEpoch'),
          inventoryService: _inventoryService!,
          storageMode: session.storageMode,
          deviceId: session.deviceId,
          appBuildInfo: session.appBuildInfo,
          schemaVersion: _activeDatabase!.schemaVersion,
          lanSyncService: lanSyncService,
          lanSyncQrScannerOverride: session.lanSyncQrScannerOverride,
          exportService: exportService,
          backupRestoreService: backupRestoreService,
          updateController: updateController,
        );
      },
    );
  }
}
