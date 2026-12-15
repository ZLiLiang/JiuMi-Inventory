import 'package:flutter/foundation.dart';
import 'package:jiumi_inventory/core/bootstrap/storage_bootstrap.dart';
import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/features/mobile_inventory/mobile_inventory_screen.dart';
import 'package:jiumi_inventory/features/windows_inventory/windows_inventory_screen.dart';
import 'package:jiumi_inventory/l10n/error_localizer.dart';
import 'package:jiumi_inventory/l10n/generated/app_localizations.dart';
import 'package:jiumi_inventory/services/inventory_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:material_ui/material_ui.dart';

class AppSession {
  const AppSession({
    required this.database,
    required this.storageMode,
    required this.deviceId,
    this.clock = const SystemClock(),
    this.syncPeersJsonPath,
    this.platformIO = const DartPlatformIO(),
    this.lanSyncService,
  });

  final AppDatabase database;
  final StorageMode storageMode;
  final String deviceId;
  final Clock clock;
  final String? syncPeersJsonPath;
  final PlatformIO platformIO;
  final LanSyncService? lanSyncService;
}

class JiuMiInventoryApp extends StatelessWidget {
  const JiuMiInventoryApp({
    super.key,
    required this.sessionFuture,
    this.targetPlatformOverride,
    this.themeMode = ThemeMode.system,
  });

  final Future<AppSession> sessionFuture;
  final TargetPlatform? targetPlatformOverride;
  final ThemeMode themeMode;

  static const _seedColor = Color(0xFF1F6F5F);

  @override
  Widget build(BuildContext context) {
    final resolvedPlatform = targetPlatformOverride ?? defaultTargetPlatform;

    return MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      themeMode: themeMode,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seedColor,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: _BootstrapGate(
        sessionFuture: sessionFuture,
        targetPlatform: resolvedPlatform,
      ),
    );
  }
}

class _BootstrapGate extends StatefulWidget {
  const _BootstrapGate({
    required this.sessionFuture,
    required this.targetPlatform,
  });

  final Future<AppSession> sessionFuture;
  final TargetPlatform targetPlatform;

  @override
  State<_BootstrapGate> createState() => _BootstrapGateState();
}

class _BootstrapGateState extends State<_BootstrapGate> {
  AppSession? _boundSession;
  InventoryService? _inventoryService;
  LanSyncService? _ownedLanSyncService;

  @override
  void dispose() {
    _ownedLanSyncService?.dispose();
    super.dispose();
  }

  void _ensureServices(AppSession session, AppLocalizations l10n) {
    if (identical(_boundSession, session)) return;
    _ownedLanSyncService?.dispose();
    _ownedLanSyncService = null;
    _boundSession = session;
    _inventoryService = InventoryService(
      db: session.database,
      deviceId: session.deviceId,
      clock: session.clock,
    );
    if (session.lanSyncService == null && session.syncPeersJsonPath != null) {
      final isAndroid = widget.targetPlatform == TargetPlatform.android;
      _ownedLanSyncService = LanSyncService(
        db: session.database,
        deviceId: session.deviceId,
        deviceName: LanSyncService.resolveDefaultDeviceName(
          fallbackName: isAndroid
              ? l10n.lanSyncDefaultAndroidDeviceName
              : l10n.lanSyncDefaultWindowsDeviceName,
        ),
        peerStore: SyncPeerStore(
          filePath: session.syncPeersJsonPath!,
          platformIO: session.platformIO,
        ),
        clock: session.clock,
      );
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
          final message = l10n.localizeBootstrapError(snapshot.error!);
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

        if (widget.targetPlatform == TargetPlatform.android) {
          return MobileInventoryScreen(
            inventoryService: _inventoryService!,
            storageMode: session.storageMode,
            deviceId: session.deviceId,
            lanSyncService: lanSyncService,
          );
        }

        return WindowsInventoryScreen(
          inventoryService: _inventoryService!,
          storageMode: session.storageMode,
          deviceId: session.deviceId,
          lanSyncService: lanSyncService,
        );
      },
    );
  }
}
