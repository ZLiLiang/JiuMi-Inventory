import 'dart:convert';

import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';

class _IssuedTokenRecord {
  const _IssuedTokenRecord({
    required this.peerDeviceId,
    required this.displayName,
    required this.token,
    required this.expiresAtUtc,
  });

  final String peerDeviceId;
  final String displayName;
  final String token;
  final int expiresAtUtc;

  Map<String, Object?> toJson() => {
        'peerDeviceId': peerDeviceId,
        'displayName': displayName,
        'token': token,
        'expiresAtUtc': expiresAtUtc,
      };

  static _IssuedTokenRecord? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final peerDeviceId = raw['peerDeviceId'];
    final displayName = raw['displayName'];
    final token = raw['token'];
    final expiresAtUtc = raw['expiresAtUtc'];
    if (peerDeviceId is! String ||
        peerDeviceId.isEmpty ||
        displayName is! String ||
        token is! String ||
        token.isEmpty ||
        expiresAtUtc is! int) {
      return null;
    }
    return _IssuedTokenRecord(
      peerDeviceId: peerDeviceId,
      displayName: displayName,
      token: token,
      expiresAtUtc: expiresAtUtc,
    );
  }
}

class _PeerStoreState {
  const _PeerStoreState({
    required this.peers,
    required this.issuedTokens,
  });

  final List<SyncPeerRecord> peers;
  final List<_IssuedTokenRecord> issuedTokens;
}

/// Persists remembered LAN sync peers and host-issued pairing tokens in
/// `sync_peers.json` outside the business SQLite database.
class SyncPeerStore {
  SyncPeerStore({
    required this.filePath,
    this.platformIO = const DartPlatformIO(),
  });

  final String filePath;
  final PlatformIO platformIO;

  Future<List<SyncPeerRecord>> listPeers() async {
    final state = await _load();
    final sorted = List<SyncPeerRecord>.of(state.peers)
      ..sort((a, b) => (b.lastSyncedAtUtc ?? 0).compareTo(a.lastSyncedAtUtc ?? 0));
    return sorted;
  }

  Future<void> upsertPeer(SyncPeerRecord record) async {
    final state = await _load();
    final updatedPeers = state.peers
        .where((p) => p.peerDeviceId != record.peerDeviceId)
        .toList(growable: true)
      ..add(record);
    await _save(
      _PeerStoreState(
        peers: updatedPeers,
        issuedTokens: state.issuedTokens,
      ),
    );
  }

  Future<void> removePeer(String peerDeviceId) async {
    final state = await _load();
    final updatedPeers = state.peers
        .where((p) => p.peerDeviceId != peerDeviceId)
        .toList(growable: false);
    await _save(
      _PeerStoreState(
        peers: updatedPeers,
        issuedTokens: state.issuedTokens,
      ),
    );
  }

  Future<void> saveIssuedToken({
    required String peerDeviceId,
    required String displayName,
    required String token,
    required int expiresAtUtc,
  }) async {
    final state = await _load();
    final updatedTokens = state.issuedTokens
        .where((t) => t.peerDeviceId != peerDeviceId)
        .toList(growable: true)
      ..add(
        _IssuedTokenRecord(
          peerDeviceId: peerDeviceId,
          displayName: displayName,
          token: token,
          expiresAtUtc: expiresAtUtc,
        ),
      );
    await _save(
      _PeerStoreState(
        peers: state.peers,
        issuedTokens: updatedTokens,
      ),
    );
  }

  Future<bool> verifyIssuedToken({
    required String peerDeviceId,
    required String token,
    required int nowUtcMs,
  }) async {
    final state = await _load();
    for (final entry in state.issuedTokens) {
      if (entry.peerDeviceId == peerDeviceId &&
          entry.token == token &&
          nowUtcMs <= entry.expiresAtUtc) {
        return true;
      }
    }
    return false;
  }

  Future<String?> findPeerByIssuedToken({
    required String token,
    required int nowUtcMs,
  }) async {
    final state = await _load();
    for (final entry in state.issuedTokens) {
      if (entry.token == token && nowUtcMs <= entry.expiresAtUtc) {
        return entry.peerDeviceId;
      }
    }
    return null;
  }

  Future<String?> findPeerDisplayName(String peerDeviceId) async {
    final state = await _load();
    for (final entry in state.issuedTokens) {
      if (entry.peerDeviceId == peerDeviceId) {
        return entry.displayName;
      }
    }
    for (final peer in state.peers) {
      if (peer.peerDeviceId == peerDeviceId) {
        return peer.displayName;
      }
    }
    return null;
  }

  Future<_PeerStoreState> _load() async {
    final raw = await platformIO.readTextFile(filePath);
    if (raw == null || raw.trim().isEmpty) {
      return const _PeerStoreState(peers: [], issuedTokens: []);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const _PeerStoreState(peers: [], issuedTokens: []);
      }
      final peersJson = decoded['peers'];
      final tokensJson = decoded['issuedTokens'];
      final peers = peersJson is List<dynamic>
          ? peersJson
              .map(SyncPeerRecord.fromJson)
              .whereType<SyncPeerRecord>()
              .toList(growable: false)
          : const <SyncPeerRecord>[];
      final tokens = tokensJson is List<dynamic>
          ? tokensJson
              .map(_IssuedTokenRecord.fromJson)
              .whereType<_IssuedTokenRecord>()
              .toList(growable: false)
          : const <_IssuedTokenRecord>[];
      return _PeerStoreState(peers: peers, issuedTokens: tokens);
    } on FormatException {
      return const _PeerStoreState(peers: [], issuedTokens: []);
    }
  }

  Future<void> _save(_PeerStoreState state) async {
    final encoded = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'peers': state.peers.map((e) => e.toJson()).toList(growable: false),
      'issuedTokens':
          state.issuedTokens.map((e) => e.toJson()).toList(growable: false),
    });
    await platformIO.writeTextFileAtomic(filePath, '$encoded\n');
  }
}
