import 'dart:async';
import 'dart:io';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_event_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_server.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';

/// Facade bundling [LanSyncServer], [LanSyncClient], and [SyncPeerStore]
/// for the dual-platform LAN Sync UI.
class LanSyncService {
  LanSyncService({
    required AppDatabase db,
    required this.deviceId,
    required String deviceName,
    required this.peerStore,
    Clock? clock,
    Future<String?> Function()? localIpResolver,
    this.hostBindAddress,
    this.hostAdvertisedIp,
    this.hostPreferredPort,
    LanDiscoveryTransport? discoveryTransport,
    Duration discoveryTimeout = LanSyncProtocol.defaultDiscoveryTimeout,
    Duration sseDebounce = LanSyncProtocol.defaultSseDebounce,
    Duration sseMaxWait = LanSyncProtocol.defaultSseMaxWait,
    LanSyncEventStreamOpener? eventStreamOpener,
    this._onDataMutated,
  })  : _eventStreamOpener =
            eventStreamOpener ?? const LanSyncEventClient().openEventStream,
        _server = LanSyncServer(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
          localIpResolver: localIpResolver,
          discoveryTransport: discoveryTransport ?? UdpLanDiscoveryTransport(),
          sseDebounce: sseDebounce,
          sseMaxWait: sseMaxWait,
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

  final String deviceId;
  final SyncPeerStore peerStore;
  final InternetAddress? hostBindAddress;
  final String? hostAdvertisedIp;
  final int? hostPreferredPort;
  final void Function()? _onDataMutated;
  final LanSyncEventStreamOpener _eventStreamOpener;
  final LanSyncServer _server;
  final LanSyncClient _client;
  final StreamController<void> _peersChangedController =
      StreamController<void>.broadcast();
  StreamSubscription<LanSyncSummary>? _hostSyncSubscription;
  Future<void>? _clientSyncQueue;
  final Map<String, Future<LanSyncSummary>> _inFlightPeerSyncs = {};

  Stream<LanSyncSummary> get onHostSyncCompleted => _server.onSyncCompleted;

  Stream<LanSyncHostSession?> get onHostSessionChanged =>
      _server.onHostSessionChanged;

  Stream<void> get onPeersChanged => _peersChangedController.stream;

  LanSyncHostSession? get currentHostSession => _server.currentSession;

  bool get isHosting => _server.isRunning;

  int get activeHostSseClientCount => _server.activeSseClientCount;

  void notifyLocalDataChanged() => _server.notifyDataChanged();

  Stream<LanSyncSseEvent> openEventStream(SyncPeerRecord peer) =>
      _eventStreamOpener(peer);

  Future<List<SyncPeerRecord>> listRememberedPeers() => peerStore.listPeers();

  Future<void> removeRememberedPeer(String peerDeviceId) async {
    await peerStore.removePeer(peerDeviceId);
    _emitPeersChanged();
  }

  void _emitPeersChanged() {
    if (!_peersChangedController.isClosed) {
      _peersChangedController.add(null);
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
        _emitPeersChanged();
        resultCompleter.complete(summary);
      } catch (error, stackTrace) {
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
