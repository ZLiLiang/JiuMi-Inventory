import 'dart:async';
import 'dart:io';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';

/// Facade bundling [LanSyncServer], [LanSyncClient], and [SyncPeerStore]
/// for the dual-platform LAN Sync UI.
class LanSyncService {
  LanSyncService({
    required AppDatabase db,
    required String deviceId,
    required String deviceName,
    required this.peerStore,
    Clock? clock,
    Future<String?> Function()? localIpResolver,
    this.hostBindAddress,
    this.hostAdvertisedIp,
    this.hostPreferredPort,
    LanDiscoveryTransport? discoveryTransport,
    Duration discoveryTimeout = LanSyncProtocol.defaultDiscoveryTimeout,
    this._onDataMutated,
  })  : _server = LanSyncServer(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
          localIpResolver: localIpResolver,
          discoveryTransport: discoveryTransport ?? UdpLanDiscoveryTransport(),
        ),
        _client = LanSyncClient(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
          discoveryTransport: discoveryTransport ?? UdpLanDiscoveryTransport(),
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

  final SyncPeerStore peerStore;
  final InternetAddress? hostBindAddress;
  final String? hostAdvertisedIp;
  final int? hostPreferredPort;
  final void Function()? _onDataMutated;
  final LanSyncServer _server;
  final LanSyncClient _client;
  StreamSubscription<LanSyncSummary>? _hostSyncSubscription;
  Future<void>? _clientSyncQueue;
  String? _activePeerSyncId;
  Future<LanSyncSummary>? _activePeerSyncFuture;

  Stream<LanSyncSummary> get onHostSyncCompleted => _server.onSyncCompleted;

  Stream<LanSyncHostSession?> get onHostSessionChanged =>
      _server.onHostSessionChanged;

  LanSyncHostSession? get currentHostSession => _server.currentSession;

  bool get isHosting => _server.isRunning;

  Future<List<SyncPeerRecord>> listRememberedPeers() => peerStore.listPeers();

  Future<void> removeRememberedPeer(String peerDeviceId) =>
      peerStore.removePeer(peerDeviceId);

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
    );
  }

  Future<LanSyncSummary> syncWithPeer(SyncPeerRecord peer) {
    return _enqueueClientSync(
      () => _client.syncWithPeer(peer),
      coalescePeerDeviceId: peer.peerDeviceId,
    );
  }

  Future<LanSyncSummary> _enqueueClientSync(
    Future<LanSyncSummary> Function() action, {
    String? coalescePeerDeviceId,
  }) {
    if (coalescePeerDeviceId != null &&
        _activePeerSyncId == coalescePeerDeviceId &&
        _activePeerSyncFuture != null) {
      return _activePeerSyncFuture!;
    }

    final previous = _clientSyncQueue;
    final queueDone = Completer<void>();
    _clientSyncQueue = queueDone.future;

    late final Future<LanSyncSummary> managedFuture;
    Future<LanSyncSummary> run() async {
      try {
        if (previous != null) {
          await previous;
        }
        final summary = await action();
        if (summary.receivedCount > 0) {
          _onDataMutated?.call();
        }
        return summary;
      } finally {
        if (coalescePeerDeviceId != null &&
            identical(_activePeerSyncFuture, managedFuture)) {
          _activePeerSyncId = null;
          _activePeerSyncFuture = null;
        }
        if (identical(_clientSyncQueue, queueDone.future)) {
          _clientSyncQueue = null;
        }
        if (!queueDone.isCompleted) {
          queueDone.complete();
        }
      }
    }

    managedFuture = run();

    if (coalescePeerDeviceId != null) {
      _activePeerSyncId = coalescePeerDeviceId;
      _activePeerSyncFuture = managedFuture;
    }

    return managedFuture;
  }

  Future<void> dispose() async {
    await _hostSyncSubscription?.cancel();
    _hostSyncSubscription = null;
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
