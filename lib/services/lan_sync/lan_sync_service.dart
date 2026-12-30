import 'dart:async';
import 'dart:io';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/backup/backup_models.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/backup/backup_restore_service.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_network_utils.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_event_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;

/// Facade bundling [LanSyncServer], [LanSyncClient], and [SyncPeerStore]
/// for the dual-platform LAN Sync UI.
class LanSyncService {
  LanSyncService({
    required AppDatabase db,
    required String deviceId,
    required String deviceName,
    required SyncPeerStore peerStore,
    Clock? clock,
    Future<String?> Function()? localIpResolver,
    InternetAddress? hostBindAddress,
    String? hostAdvertisedIp,
    int? hostPreferredPort,
    LanDiscoveryTransport? discoveryTransport,
    Duration discoveryTimeout = LanSyncProtocol.defaultDiscoveryTimeout,
    Duration sseDebounce = LanSyncProtocol.defaultSseDebounce,
    Duration sseMaxWait = LanSyncProtocol.defaultSseMaxWait,
    Duration sseHeartbeatInterval = LanSyncProtocol.defaultSseHeartbeatInterval,
    Duration sseReadTimeout = LanSyncProtocol.defaultSseReadTimeout,
    LanSyncEventStreamOpener? eventStreamOpener,
    LanSyncBackupSnapshotProducer? backupSnapshotProducer,
    void Function()? onDataMutated,
  }) : this._internal(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
          localIpResolver: localIpResolver,
          hostBindAddress: hostBindAddress,
          hostAdvertisedIp: hostAdvertisedIp,
          hostPreferredPort: hostPreferredPort,
          discoveryTransport: discoveryTransport ?? UdpLanDiscoveryTransport(),
          discoveryTimeout: discoveryTimeout,
          sseDebounce: sseDebounce,
          sseMaxWait: sseMaxWait,
          sseHeartbeatInterval: sseHeartbeatInterval,
          sseReadTimeout: sseReadTimeout,
          eventStreamOpener: eventStreamOpener,
          backupSnapshotProducer: backupSnapshotProducer,
          onDataMutated: onDataMutated,
        );

  LanSyncService._internal({
    required AppDatabase db,
    required this.deviceId,
    required String deviceName,
    required this.peerStore,
    Clock? clock,
    Future<String?> Function()? localIpResolver,
    this.hostBindAddress,
    this.hostAdvertisedIp,
    this.hostPreferredPort,
    required LanDiscoveryTransport discoveryTransport,
    required Duration discoveryTimeout,
    required Duration sseDebounce,
    required Duration sseMaxWait,
    required Duration sseHeartbeatInterval,
    required Duration sseReadTimeout,
    LanSyncEventStreamOpener? eventStreamOpener,
    LanSyncBackupSnapshotProducer? backupSnapshotProducer,
    this._onDataMutated,
  })  : _clock = clock ?? const SystemClock(),
        _discoveryTransport = discoveryTransport,
        _discoveryTimeout = discoveryTimeout,
        _eventStreamOpener = eventStreamOpener ??
            LanSyncEventClient(readTimeout: sseReadTimeout).openEventStream,
        _server = LanSyncServer(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
          localIpResolver: localIpResolver,
          discoveryTransport: discoveryTransport,
          sseDebounce: sseDebounce,
          sseMaxWait: sseMaxWait,
          sseHeartbeatInterval: sseHeartbeatInterval,
          backupSnapshotProducer: backupSnapshotProducer,
        ),
        _client = LanSyncClient(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
          discoveryTransport: discoveryTransport,
          discoveryTimeout: discoveryTimeout,
        ) {
    if (_onDataMutated != null) {
      _hostSyncSubscription = _server.onSyncCompleted.listen((summary) {
        if (summary.receivedCount > 0) {
          _onDataMutated();
        }
      });
    }
  }

  final String deviceId;
  final SyncPeerStore peerStore;
  final Clock _clock;
  final InternetAddress? hostBindAddress;
  final String? hostAdvertisedIp;
  final int? hostPreferredPort;
  final void Function()? _onDataMutated;
  final LanDiscoveryTransport _discoveryTransport;
  final Duration _discoveryTimeout;
  final LanSyncEventStreamOpener _eventStreamOpener;
  final LanSyncServer _server;
  final LanSyncClient _client;
  final StreamController<void> _peersChangedController =
      StreamController<void>.broadcast();
  final StreamController<SyncRestoreConflictGuard?> _restoreGuardController =
      StreamController<SyncRestoreConflictGuard?>.broadcast();
  StreamSubscription<LanSyncSummary>? _hostSyncSubscription;
  Future<void>? _clientSyncQueue;
  final Map<String, Future<LanSyncSummary>> _inFlightPeerSyncs = {};

  Stream<LanSyncSummary> get onHostSyncCompleted => _server.onSyncCompleted;

  Stream<LanSyncHostSession?> get onHostSessionChanged =>
      _server.onHostSessionChanged;

  Stream<void> get onPeersChanged => _peersChangedController.stream;

  Stream<SyncRestoreConflictGuard?> get onRestoreConflictGuardChanged =>
      _restoreGuardController.stream;

  LanSyncHostSession? get currentHostSession => _server.currentSession;

  bool get isHosting => _server.isRunning;

  int get activeHostSseClientCount => _server.activeSseClientCount;

  void notifyLocalDataChanged() => _server.notifyDataChanged();

  Future<String> rotateHostSyncEpoch() => _server.rotateHostSyncEpoch();

  Future<SyncRestoreConflictGuard?> getRestoreConflictGuard() =>
      peerStore.getRestoreConflictGuard();

  Future<SyncRestoreConflictGuard?> markLocalBackupRestored({
    bool requireRememberedPeer = false,
  }) async {
    final peers = await peerStore.listPeers();
    if (requireRememberedPeer && peers.isEmpty) {
      return null;
    }
    final primaryPeer = peers.isNotEmpty ? peers.first : null;
    final guard = SyncRestoreConflictGuard(
      reason: SyncRestoreConflictReason.localBackupRestored,
      detectedAtUtc: _clock.nowUtcEpochMs(),
      peerDeviceId: primaryPeer?.peerDeviceId,
      peerName: primaryPeer?.displayName,
    );
    await peerStore.setRestoreConflictGuard(guard);
    _emitRestoreGuardChanged(guard);
    return guard;
  }

  Future<SyncRestoreConflictGuard> activateHostEpochMismatchGuard({
    required String peerDeviceId,
    String? peerName,
    String? expectedEpoch,
    required String observedHostEpoch,
  }) async {
    final guard = SyncRestoreConflictGuard(
      reason: SyncRestoreConflictReason.hostEpochMismatch,
      detectedAtUtc: _clock.nowUtcEpochMs(),
      peerDeviceId: peerDeviceId,
      peerName: peerName,
      expectedEpoch: expectedEpoch,
      observedHostEpoch: observedHostEpoch,
    );
    await peerStore.setRestoreConflictGuard(guard);
    _emitRestoreGuardChanged(guard);
    return guard;
  }

  Stream<LanSyncSseEvent> openEventStream(SyncPeerRecord peer) =>
      _eventStreamOpener(peer);

  /// Queries LAN UDP discovery (`45891`) for [peer] and updates its cached
  /// `lastHost`/`lastPort` in [peerStore] when a valid private/loopback
  /// endpoint is discovered at a different address.
  Future<SyncPeerRecord?> rediscoverPeerAddress(SyncPeerRecord peer) async {
    final discovered = await _discoveryTransport.discoverPeer(
      targetDeviceId: peer.peerDeviceId,
      timeout: _discoveryTimeout,
    );
    if (discovered == null) return null;

    final trimmedHost = discovered.host.trim();
    final parsedHost = InternetAddress.tryParse(trimmedHost);
    if (parsedHost == null ||
        !isPrivateOrLoopbackAddress(parsedHost) ||
        discovered.port <= 0 ||
        discovered.port > 65535) {
      return null;
    }

    final latest = await peerStore.findPeer(peer.peerDeviceId) ?? peer;
    if (latest.lastHost.trim() == trimmedHost &&
        latest.lastPort == discovered.port) {
      return null;
    }

    final updated = latest.copyWith(
      lastHost: trimmedHost,
      lastPort: discovered.port,
    );
    await peerStore.upsertPeer(updated);
    return updated;
  }

  Future<List<SyncPeerRecord>> listRememberedPeers() => peerStore.listPeers();

  Future<({List<SyncPeerRecord> peers, SyncRestoreConflictGuard? guard})>
      loadClientSyncState() => peerStore.loadClientState();

  Future<void> removeRememberedPeer(String peerDeviceId) async {
    final result = await peerStore.removePeer(peerDeviceId);
    if (result.guardChanged) {
      _emitRestoreGuardChanged(result.guard);
    }
    _emitPeersChanged();
  }

  void _emitPeersChanged() {
    if (!_peersChangedController.isClosed) {
      _peersChangedController.add(null);
    }
  }

  void _emitRestoreGuardChanged(SyncRestoreConflictGuard? guard) {
    if (!_restoreGuardController.isClosed) {
      _restoreGuardController.add(guard);
    }
  }

  Future<LanSyncHostSession> startHost({int? port, int? preferredPort}) {
    return _server.start(
      bindAddress: hostBindAddress,
      port: port,
      preferredPort: preferredPort ?? hostPreferredPort,
      advertisedHost: hostAdvertisedIp,
    );
  }

  Future<LanSyncHostSession> ensureHostRunning({int? port, int? preferredPort}) {
    return _server.ensureHostRunning(
      bindAddress: hostBindAddress,
      port: port,
      preferredPort: preferredPort ?? hostPreferredPort,
      advertisedHost: hostAdvertisedIp,
    );
  }

  LanSyncHostSession? regeneratePairCode() => _server.regeneratePairCode();

  Future<void> stopHost() => _server.stop();

  Future<LanSyncSummary> syncWithPairCode({
    required String host,
    required int port,
    required String pairCode,
  }) {
    return _enqueueClientSync(
      () => _client.syncWithPairCode(
        host: host,
        port: port,
        pairCode: pairCode,
      ),
      emitGuardOnSuccess: true,
    );
  }

  Future<LanSyncSummary> syncWithQrPayload(String rawQr) {
    final parsed = LanSyncQrPayload.parse(rawQr);
    return _enqueueClientSync(
      () => _client.syncWithPairCode(
        host: parsed.host,
        port: parsed.port,
        pairCode: parsed.pairCode,
      ),
      emitGuardOnSuccess: true,
    );
  }

  Future<LanSyncSummary> syncWithPeer(
    SyncPeerRecord peer, {
    bool allowConflictOverride = false,
  }) {
    return _enqueueClientSync(
      () => _client.syncWithPeer(
        peer,
        allowConflictOverride: allowConflictOverride,
      ),
      coalescePeerDeviceId: allowConflictOverride ? null : peer.peerDeviceId,
      emitGuardOnSuccess: allowConflictOverride,
    );
  }

  Future<LanSyncSummary> resolveRestoreConflictWithBidirectionalMerge(
    SyncPeerRecord peer,
  ) {
    return syncWithPeer(peer, allowConflictOverride: true);
  }

  /// Downloads a standard `.jmbak` snapshot from [peer] into [destinationPath].
  Future<LanSyncBackupSnapshotDownload> downloadBackupSnapshot(
    SyncPeerRecord peer, {
    required String destinationPath,
  }) {
    return _client.downloadBackupSnapshot(
      peer,
      destinationPath: destinationPath,
    );
  }

  /// Downloads the current `.jmbak` snapshot from [peer] and safely replaces
  /// the local Android database via [backupRestoreService] (creating a
  /// `pre-restore` safety snapshot, preserving `device.json` and
  /// `sync_peers.json`, aligning `lastPeerSyncEpoch`, and clearing the restore
  /// conflict guard before hot-reloading the UI).
  Future<BackupRestoreResult> resolveRestoreConflictWithHostOverwrite({
    required SyncPeerRecord peer,
    required BackupRestoreService backupRestoreService,
  }) async {
    final tempDir = await Directory.systemTemp.createTemp(
      'jiumi_remote_overwrite_',
    );
    final archivePath = p.join(
      tempDir.path,
      'host_snapshot.${BackupConstants.fileExtension}',
    );
    try {
      final download = await _client.downloadBackupSnapshot(
        peer,
        destinationPath: archivePath,
      );
      return await backupRestoreService.restoreFromBackup(
        download.archivePath,
        onRestoreCompletedOverride: () async {
          final existingPeer = await peerStore.findPeer(download.peerDeviceId);
          final now = _clock.nowUtcEpochMs();
          await peerStore.upsertPeer(
            existingPeer?.copyWith(
                  lastHost: download.host,
                  lastPort: download.port,
                  lastSyncedAtUtc: now,
                  lastPeerSyncEpoch: download.hostSyncEpoch,
                ) ??
                SyncPeerRecord(
                  peerDeviceId: download.peerDeviceId,
                  displayName: download.peerName,
                  lastHost: download.host,
                  lastPort: download.port,
                  pairToken: download.pairToken,
                  tokenExpiresAtUtc: download.tokenExpiresAtUtc,
                  lastSyncedAtUtc: now,
                  lastPeerSyncEpoch: download.hostSyncEpoch,
                ),
          );
          await peerStore.clearRestoreConflictGuard();
          _emitRestoreGuardChanged(null);
          _emitPeersChanged();
        },
      );
    } finally {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {
        // Best-effort cleanup of downloaded temporary .jmbak archive.
      }
    }
  }

  Future<LanSyncSummary> _enqueueClientSync(
    Future<LanSyncSummary> Function() action, {
    String? coalescePeerDeviceId,
    bool emitGuardOnSuccess = false,
  }) {
    if (coalescePeerDeviceId != null) {
      final existing = _inFlightPeerSyncs[coalescePeerDeviceId];
      if (existing != null) {
        return existing;
      }
    }

    final previous = _clientSyncQueue;
    final queueDone = Completer<void>();
    _clientSyncQueue = queueDone.future;

    final resultCompleter = Completer<LanSyncSummary>();
    if (coalescePeerDeviceId != null) {
      _inFlightPeerSyncs[coalescePeerDeviceId] = resultCompleter.future;
    }

    Future<void> run() async {
      try {
        if (previous != null) {
          await previous;
        }
        final summary = await action();
        if (summary.receivedCount > 0) {
          _onDataMutated?.call();
        }
        if (emitGuardOnSuccess) {
          final nextGuard = await peerStore.getRestoreConflictGuard();
          _emitRestoreGuardChanged(nextGuard);
        }
        _emitPeersChanged();
        resultCompleter.complete(summary);
      } catch (error, stackTrace) {
        if (error is LanSyncException &&
            error.code == LanSyncErrorCode.restoreConflictGuardActive) {
          final activeGuard = await peerStore.getRestoreConflictGuard();
          _emitRestoreGuardChanged(activeGuard);
        }
        resultCompleter.completeError(error, stackTrace);
      } finally {
        if (coalescePeerDeviceId != null &&
            identical(
              _inFlightPeerSyncs[coalescePeerDeviceId],
              resultCompleter.future,
            )) {
          _inFlightPeerSyncs.remove(coalescePeerDeviceId);
        }
        if (identical(_clientSyncQueue, queueDone.future)) {
          _clientSyncQueue = null;
        }
        if (!queueDone.isCompleted) {
          queueDone.complete();
        }
      }
    }

    unawaited(run());
    return resultCompleter.future;
  }

  Future<void> dispose() async {
    await _hostSyncSubscription?.cancel();
    _hostSyncSubscription = null;
    await _peersChangedController.close();
    await _restoreGuardController.close();
    await _server.dispose();
  }

  static String resolveDefaultDeviceName({required String fallbackName}) {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
        return host;
      }
    } catch (_) {
      // Fall back to localized name provided by caller.
    }
    return fallbackName;
  }
}
