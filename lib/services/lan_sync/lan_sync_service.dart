import 'dart:io';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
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
  })  : _server = LanSyncServer(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
          localIpResolver: localIpResolver,
        ),
        _client = LanSyncClient(
          db: db,
          deviceId: deviceId,
          deviceName: deviceName,
          peerStore: peerStore,
          clock: clock,
        );

  final SyncPeerStore peerStore;
  final InternetAddress? hostBindAddress;
  final String? hostAdvertisedIp;
  final LanSyncServer _server;
  final LanSyncClient _client;

  Stream<LanSyncSummary> get onHostSyncCompleted => _server.onSyncCompleted;

  LanSyncHostSession? get currentHostSession => _server.currentSession;

  bool get isHosting => _server.isRunning;

  Future<List<SyncPeerRecord>> listRememberedPeers() => peerStore.listPeers();

  Future<void> removeRememberedPeer(String peerDeviceId) =>
      peerStore.removePeer(peerDeviceId);

  Future<LanSyncHostSession> startHost() {
    return _server.start(
      bindAddress: hostBindAddress,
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
    return _client.syncWithPairCode(
      host: host,
      port: port,
      pairCode: pairCode,
    );
  }

  Future<LanSyncSummary> syncWithQrPayload(String rawQr) {
    final parsed = LanSyncQrPayload.parse(rawQr);
    return _client.syncWithPairCode(
      host: parsed.host,
      port: parsed.port,
      pairCode: parsed.pairCode,
    );
  }

  Future<LanSyncSummary> syncWithPeer(SyncPeerRecord peer) {
    return _client.syncWithPeer(peer);
  }

  Future<void> dispose() => _server.dispose();

  static String resolveDefaultDeviceName({required bool isAndroid}) {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
        return host;
      }
    } catch (_) {
      // Fall back to localized friendly name below.
    }
    return isAndroid ? 'Android 手机' : 'Windows 电脑';
  }
}
