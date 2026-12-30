import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jiumi_inventory/core/platform/clock.dart';
import 'package:jiumi_inventory/data/database/app_database.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_network_utils.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_merge_engine.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';

/// Local-network-only HTTP client for pairing and bidirectional sync with a
/// peer running [LanSyncServer].
class LanSyncClient {
  LanSyncClient({
    required this.db,
    required this.deviceId,
    required this.deviceName,
    required this.peerStore,
    Clock? clock,
    this.connectionTimeout = const Duration(seconds: 5),
    this.requestTimeout = const Duration(seconds: 15),
    this.snapshotDownloadTimeout = const Duration(seconds: 60),
    this.discoveryTransport,
    this.discoveryTimeout = LanSyncProtocol.defaultDiscoveryTimeout,
  })  : _clock = clock ?? const SystemClock(),
        _mergeEngine = LanSyncMergeEngine(
          db: db,
          deviceId: deviceId,
          clock: clock,
        );

  final AppDatabase db;
  final String deviceId;
  final String deviceName;
  final SyncPeerStore peerStore;
  final Clock _clock;
  final Duration connectionTimeout;
  final Duration requestTimeout;
  final Duration snapshotDownloadTimeout;
  final LanDiscoveryTransport? discoveryTransport;
  final Duration discoveryTimeout;
  final LanSyncMergeEngine _mergeEngine;

  Future<LanSyncSummary> syncWithPairCode({
    required String host,
    required int port,
    required String pairCode,
  }) async {
    final trimmedHost = _validateLanHost(host, port);
    final trimmedCode = pairCode.trim();
    if (!LanSyncProtocol.pairCodePattern.hasMatch(trimmedCode)) {
      throw const LanSyncException(LanSyncErrorCode.invalidPairCode);
    }

    return _performSync(
      host: trimmedHost,
      port: port,
      handshakeBody: {
        'peerDeviceId': deviceId,
        'peerName': deviceName,
        'pairCode': trimmedCode,
      },
      allowConflictOverride: true,
    );
  }

  Future<LanSyncSummary> syncWithPeer(
    SyncPeerRecord peer, {
    bool allowConflictOverride = false,
  }) async {
    if (!allowConflictOverride) {
      final activeGuard = await peerStore.getRestoreConflictGuard();
      if (activeGuard != null) {
        throw const LanSyncException(
          LanSyncErrorCode.restoreConflictGuardActive,
        );
      }
    }

    final effectivePeer =
        await peerStore.findPeer(peer.peerDeviceId) ?? peer;
    final trimmedHost =
        _validateLanHost(effectivePeer.lastHost, effectivePeer.lastPort);
    final handshakeBody = <String, Object?>{
      'peerDeviceId': deviceId,
      'peerName': deviceName,
      'pairToken': effectivePeer.pairToken,
    };

    try {
      return await _performSync(
        host: trimmedHost,
        port: effectivePeer.lastPort,
        handshakeBody: handshakeBody,
        allowConflictOverride: allowConflictOverride,
      );
    } on LanSyncException catch (e) {
      if (e.code != LanSyncErrorCode.serverUnavailable ||
          discoveryTransport == null) {
        rethrow;
      }

      final discovered = await discoveryTransport!.discoverPeer(
        targetDeviceId: effectivePeer.peerDeviceId,
        timeout: discoveryTimeout,
      );
      if (discovered == null) {
        rethrow;
      }

      final String discoveredHost;
      try {
        discoveredHost = _validateLanHost(discovered.host, discovered.port);
      } on LanSyncException {
        throw e;
      }

      if (discoveredHost == trimmedHost &&
          discovered.port == effectivePeer.lastPort) {
        rethrow;
      }

      return _performSync(
        host: discoveredHost,
        port: discovered.port,
        handshakeBody: handshakeBody,
        allowConflictOverride: allowConflictOverride,
      );
    }
  }

  /// Downloads a standard `.jmbak` snapshot from [peer] via
  /// `GET /sync/backup-snapshot` into [destinationPath], falling back to LAN
  /// UDP discovery when the cached host endpoint is unreachable.
  Future<LanSyncBackupSnapshotDownload> downloadBackupSnapshot(
    SyncPeerRecord peer, {
    required String destinationPath,
  }) async {
    final effectivePeer =
        await peerStore.findPeer(peer.peerDeviceId) ?? peer;
    final trimmedHost =
        _validateLanHost(effectivePeer.lastHost, effectivePeer.lastPort);

    try {
      return await _performBackupSnapshotDownload(
        host: trimmedHost,
        port: effectivePeer.lastPort,
        peer: effectivePeer,
        destinationPath: destinationPath,
      );
    } on LanSyncException catch (e) {
      if (e.code != LanSyncErrorCode.serverUnavailable ||
          discoveryTransport == null) {
        rethrow;
      }

      final discovered = await discoveryTransport!.discoverPeer(
        targetDeviceId: effectivePeer.peerDeviceId,
        timeout: discoveryTimeout,
      );
      if (discovered == null) {
        rethrow;
      }

      final String discoveredHost;
      try {
        discoveredHost = _validateLanHost(discovered.host, discovered.port);
      } on LanSyncException {
        throw e;
      }

      if (discoveredHost == trimmedHost &&
          discovered.port == effectivePeer.lastPort) {
        rethrow;
      }

      return _performBackupSnapshotDownload(
        host: discoveredHost,
        port: discovered.port,
        peer: effectivePeer,
        destinationPath: destinationPath,
      );
    }
  }

  Future<LanSyncBackupSnapshotDownload> _performBackupSnapshotDownload({
    required String host,
    required int port,
    required SyncPeerRecord peer,
    required String destinationPath,
  }) async {
    final httpClient = HttpClient()..connectionTimeout = connectionTimeout;
    final targetFile = File(destinationPath);
    try {
      final uri = Uri(
        scheme: 'http',
        host: host,
        port: port,
        path: '/sync/backup-snapshot',
        queryParameters: {'schemaVersion': '${db.schemaVersion}'},
      );
      final request = await httpClient.getUrl(uri).timeout(requestTimeout);
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${peer.pairToken}',
      );
      request.headers.set(
        LanSyncProtocol.schemaVersionHeader,
        '${db.schemaVersion}',
      );

      final response = await request.close().timeout(snapshotDownloadTimeout);

      if (response.statusCode == HttpStatus.ok) {
        final rawEpoch =
            response.headers.value(LanSyncProtocol.hostSyncEpochHeader);
        final hostSyncEpoch = rawEpoch?.trim();
        if (hostSyncEpoch == null || hostSyncEpoch.isEmpty) {
          await response.drain<void>();
          throw const LanSyncException(
            LanSyncErrorCode.protocolError,
            detail: 'Missing host sync epoch header',
          );
        }

        await targetFile.parent.create(recursive: true);
        final sink = targetFile.openWrite();
        try {
          await response.pipe(sink).timeout(snapshotDownloadTimeout);
        } catch (_) {
          try {
            await sink.close();
          } catch (_) {}
          if (await targetFile.exists()) {
            await targetFile.delete();
          }
          rethrow;
        }

        return LanSyncBackupSnapshotDownload(
          archivePath: destinationPath,
          peerDeviceId: peer.peerDeviceId,
          peerName: peer.displayName,
          host: host,
          port: port,
          pairToken: peer.pairToken,
          tokenExpiresAtUtc: peer.tokenExpiresAtUtc,
          hostSyncEpoch: hostSyncEpoch,
        );
      }

      final rawBody =
          await response.transform(utf8.decoder).join().timeout(requestTimeout);
      Map<String, dynamic>? decoded;
      try {
        final parsed = jsonDecode(rawBody);
        if (parsed is Map<String, dynamic>) {
          decoded = parsed;
        }
      } on FormatException {
        decoded = null;
      }

      if (response.statusCode == HttpStatus.unauthorized) {
        throw const LanSyncException(LanSyncErrorCode.unauthorized);
      }
      if (response.statusCode == HttpStatus.forbidden) {
        throw const LanSyncException(LanSyncErrorCode.nonPrivateNetwork);
      }
      if (response.statusCode == HttpStatus.conflict) {
        throw LanSyncException(
          LanSyncErrorCode.schemaVersionMismatch,
          localSchemaVersion: db.schemaVersion,
          remoteSchemaVersion: decoded?['hostSchemaVersion'] as int?,
        );
      }

      throw LanSyncException(
        LanSyncErrorCode.protocolError,
        detail: 'HTTP ${response.statusCode}',
      );
    } on LanSyncException {
      rethrow;
    } on SocketException catch (e) {
      throw LanSyncException(
        LanSyncErrorCode.serverUnavailable,
        detail: e.message,
      );
    } on TimeoutException {
      throw const LanSyncException(LanSyncErrorCode.serverUnavailable);
    } on HttpException catch (e) {
      throw LanSyncException(
        LanSyncErrorCode.serverUnavailable,
        detail: e.message,
      );
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<LanSyncSummary> _performSync({
    required String host,
    required int port,
    required Map<String, Object?> handshakeBody,
    bool allowConflictOverride = false,
  }) async {
    final httpClient = HttpClient()..connectionTimeout = connectionTimeout;
    try {
      // 1. Handshake
      final handshakeResp = await _postJson(
        httpClient: httpClient,
        host: host,
        port: port,
        path: '/sync/handshake',
        body: handshakeBody,
      );

      final hostDeviceId = handshakeResp['hostDeviceId'] as String?;
      final hostName = handshakeResp['hostName'] as String?;
      final remoteSchemaVersion = handshakeResp['schemaVersion'] as int?;
      final pairToken = handshakeResp['pairToken'] as String?;
      final tokenExpiresAtUtc = handshakeResp['tokenExpiresAtUtc'] as int?;
      final rawHostSyncEpoch = handshakeResp['hostSyncEpoch'];
      final remoteHostSyncEpoch =
          rawHostSyncEpoch is String && rawHostSyncEpoch.trim().isNotEmpty
              ? rawHostSyncEpoch.trim()
              : null;

      if (hostDeviceId == null ||
          hostName == null ||
          remoteSchemaVersion == null ||
          pairToken == null ||
          tokenExpiresAtUtc == null) {
        throw const LanSyncException(
          LanSyncErrorCode.protocolError,
          detail: 'Incomplete handshake response',
        );
      }

      if (remoteSchemaVersion != db.schemaVersion) {
        throw LanSyncException(
          LanSyncErrorCode.schemaVersionMismatch,
          localSchemaVersion: db.schemaVersion,
          remoteSchemaVersion: remoteSchemaVersion,
        );
      }

      // Persist the freshly negotiated token and host endpoint immediately after
      // handshake so an interruption during /sync/exchange never leaves the
      // client with a stale token. Preserve lastSyncedAtUtc and lastPeerSyncEpoch
      // until exchange succeeds.
      final existingPeer = await peerStore.findPeer(hostDeviceId);
      await peerStore.upsertPeer(
        SyncPeerRecord(
          peerDeviceId: hostDeviceId,
          displayName: hostName,
          lastHost: host,
          lastPort: port,
          pairToken: pairToken,
          tokenExpiresAtUtc: tokenExpiresAtUtc,
          lastSyncedAtUtc: existingPeer?.lastSyncedAtUtc,
          lastPeerSyncEpoch: existingPeer?.lastPeerSyncEpoch,
        ),
      );

      final previousEpoch = existingPeer?.lastPeerSyncEpoch;
      final epochMismatched = previousEpoch != null &&
          remoteHostSyncEpoch != null &&
          previousEpoch != remoteHostSyncEpoch;
      if (epochMismatched && !allowConflictOverride) {
        await peerStore.setRestoreConflictGuard(
          SyncRestoreConflictGuard(
            reason: SyncRestoreConflictReason.hostEpochMismatch,
            detectedAtUtc: _clock.nowUtcEpochMs(),
            peerDeviceId: hostDeviceId,
            peerName: hostName,
            expectedEpoch: previousEpoch,
            observedHostEpoch: remoteHostSyncEpoch,
          ),
        );
        throw const LanSyncException(
          LanSyncErrorCode.restoreConflictGuardActive,
        );
      }

      // 2. Export local snapshot and exchange
      final localSnapshot = await _mergeEngine.exportSnapshot();
      final exchangeResp = await _postJson(
        httpClient: httpClient,
        host: host,
        port: port,
        path: '/sync/exchange',
        bearerToken: pairToken,
        body: localSnapshot.toJson(),
      );

      final hostReceivedCount = exchangeResp['receivedCount'] as int? ?? 0;
      final payloadJson = exchangeResp['payload'];
      if (payloadJson is! Map<String, dynamic>) {
        throw const LanSyncException(
          LanSyncErrorCode.protocolError,
          detail: 'Missing payload in exchange response',
        );
      }

      final hostPayload = SyncPayload.fromJson(payloadJson);
      final localMerge = await _mergeEngine.mergeIncoming(hostPayload);

      final now = _clock.nowUtcEpochMs();
      await peerStore.upsertPeer(
        SyncPeerRecord(
          peerDeviceId: hostDeviceId,
          displayName: hostName,
          lastHost: host,
          lastPort: port,
          pairToken: pairToken,
          tokenExpiresAtUtc: tokenExpiresAtUtc,
          lastSyncedAtUtc: now,
          lastPeerSyncEpoch:
              remoteHostSyncEpoch ?? existingPeer?.lastPeerSyncEpoch,
        ),
      );
      if (allowConflictOverride) {
        await peerStore.clearRestoreConflictGuard();
      }

      return LanSyncSummary(
        peerDeviceId: hostDeviceId,
        peerName: hostName,
        sentCount: hostReceivedCount,
        receivedCount: localMerge.receivedCount,
        syncedAtUtc: now,
      );
    } finally {
      httpClient.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _postJson({
    required HttpClient httpClient,
    required String host,
    required int port,
    required String path,
    required Map<String, Object?> body,
    String? bearerToken,
  }) async {
    try {
      final uri = Uri(scheme: 'http', host: host, port: port, path: path);
      final request = await httpClient.postUrl(uri).timeout(requestTimeout);
      request.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/json; charset=utf-8',
      );
      if (bearerToken != null) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $bearerToken',
        );
      }
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(requestTimeout);
      final rawBody =
          await response.transform(utf8.decoder).join().timeout(requestTimeout);

      Map<String, dynamic>? decoded;
      try {
        final parsed = jsonDecode(rawBody);
        if (parsed is Map<String, dynamic>) {
          decoded = parsed;
        }
      } on FormatException {
        decoded = null;
      }

      if (response.statusCode == HttpStatus.ok) {
        if (decoded == null) {
          throw const LanSyncException(LanSyncErrorCode.protocolError);
        }
        return decoded;
      }
      if (response.statusCode == HttpStatus.unauthorized) {
        throw const LanSyncException(LanSyncErrorCode.unauthorized);
      }
      if (response.statusCode == HttpStatus.forbidden) {
        throw const LanSyncException(LanSyncErrorCode.nonPrivateNetwork);
      }
      if (response.statusCode == HttpStatus.conflict) {
        throw LanSyncException(
          LanSyncErrorCode.schemaVersionMismatch,
          localSchemaVersion: db.schemaVersion,
          remoteSchemaVersion: decoded?['hostSchemaVersion'] as int?,
        );
      }

      throw LanSyncException(
        LanSyncErrorCode.protocolError,
        detail: 'HTTP ${response.statusCode}',
      );
    } on LanSyncException {
      rethrow;
    } on SocketException catch (e) {
      throw LanSyncException(
        LanSyncErrorCode.serverUnavailable,
        detail: e.message,
      );
    } on TimeoutException {
      throw const LanSyncException(LanSyncErrorCode.serverUnavailable);
    } on HttpException catch (e) {
      throw LanSyncException(
        LanSyncErrorCode.serverUnavailable,
        detail: e.message,
      );
    }
  }

  static String _validateLanHost(String host, int port) {
    final trimmed = host.trim();
    if (trimmed.isEmpty || port <= 0 || port > 65535) {
      throw const LanSyncException(LanSyncErrorCode.invalidHostOrPort);
    }
    final parsed = InternetAddress.tryParse(trimmed);
    if (parsed == null) {
      throw const LanSyncException(LanSyncErrorCode.invalidHostOrPort);
    }
    if (!isPrivateOrLoopbackAddress(parsed)) {
      throw const LanSyncException(LanSyncErrorCode.nonPrivateNetwork);
    }
    return trimmed;
  }
}
