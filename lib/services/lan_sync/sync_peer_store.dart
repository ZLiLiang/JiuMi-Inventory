import 'dart:async';
import 'dart:convert';

import 'package:jiumi_inventory/core/platform/platform_io.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:uuid/uuid.dart';

/// Result of looking up a host-issued pairing token for a peer device.
class IssuedTokenLookup {
  const IssuedTokenLookup({
    required this.peerDeviceId,
    required this.displayName,
    required this.activeToken,
    required this.activeExpiresAtUtc,
    required this.matchedPreviousToken,
  });

  final String peerDeviceId;
  final String displayName;
  final String activeToken;
  final int activeExpiresAtUtc;
  final bool matchedPreviousToken;
}

class _IssuedTokenRecord {
  const _IssuedTokenRecord({
    required this.peerDeviceId,
    required this.displayName,
    required this.token,
    required this.expiresAtUtc,
    this.previousToken,
    this.previousTokenExpiresAtUtc,
  });

  final String peerDeviceId;
  final String displayName;
  final String token;
  final int expiresAtUtc;
  final String? previousToken;
  final int? previousTokenExpiresAtUtc;

  bool matchesActiveToken(String candidate, int nowUtcMs) =>
      token == candidate && nowUtcMs <= expiresAtUtc;

  bool matchesPreviousToken(String candidate, int nowUtcMs) =>
      previousToken == candidate &&
      previousTokenExpiresAtUtc != null &&
      nowUtcMs <= previousTokenExpiresAtUtc!;

  _IssuedTokenRecord withoutPreviousToken() => _IssuedTokenRecord(
        peerDeviceId: peerDeviceId,
        displayName: displayName,
        token: token,
        expiresAtUtc: expiresAtUtc,
      );

  Map<String, Object?> toJson() => {
        'peerDeviceId': peerDeviceId,
        'displayName': displayName,
        'token': token,
        'expiresAtUtc': expiresAtUtc,
        if (previousToken != null && previousTokenExpiresAtUtc != null) ...{
          'previousToken': previousToken,
          'previousTokenExpiresAtUtc': previousTokenExpiresAtUtc,
        },
      };

  static _IssuedTokenRecord? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final peerDeviceId = raw['peerDeviceId'];
    final displayName = raw['displayName'];
    final token = raw['token'];
    final expiresAtUtc = raw['expiresAtUtc'];
    final rawPreviousToken = raw['previousToken'];
    final rawPreviousExpires = raw['previousTokenExpiresAtUtc'];
    if (peerDeviceId is! String ||
        peerDeviceId.isEmpty ||
        displayName is! String ||
        token is! String ||
        token.isEmpty ||
        expiresAtUtc is! int) {
      return null;
    }
    final hasValidPrevious = rawPreviousToken is String &&
        rawPreviousToken.isNotEmpty &&
        rawPreviousExpires is int;
    return _IssuedTokenRecord(
      peerDeviceId: peerDeviceId,
      displayName: displayName,
      token: token,
      expiresAtUtc: expiresAtUtc,
      previousToken: hasValidPrevious ? rawPreviousToken : null,
      previousTokenExpiresAtUtc: hasValidPrevious ? rawPreviousExpires : null,
    );
  }
}

class _PeerStoreState {
  const _PeerStoreState({
    required this.peers,
    required this.issuedTokens,
    this.hostSyncEpoch,
    this.restoreConflictGuard,
  });

  final List<SyncPeerRecord> peers;
  final List<_IssuedTokenRecord> issuedTokens;
  final String? hostSyncEpoch;
  final SyncRestoreConflictGuard? restoreConflictGuard;
}

/// Persists remembered LAN sync peers, host-issued pairing tokens,
/// host sync epoch, and client restore conflict guard in `sync_peers.json`
/// outside the business SQLite database.
class SyncPeerStore {
  SyncPeerStore({
    required this.filePath,
    this.platformIO = const DartPlatformIO(),
  });

  static const Uuid _uuid = Uuid();

  final String filePath;
  final PlatformIO platformIO;

  Future<void>? _lockTail;

  Future<T> _synchronized<T>(Future<T> Function() action) async {
    final previous = _lockTail;
    final completer = Completer<void>();
    _lockTail = completer.future;
    try {
      if (previous != null) {
        await previous;
      }
      return await action();
    } finally {
      if (identical(_lockTail, completer.future)) {
        _lockTail = null;
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<List<SyncPeerRecord>> listPeers() {
    return _synchronized(() async {
      final state = await _load();
      final sorted = List<SyncPeerRecord>.of(state.peers)
        ..sort(
          (a, b) => (b.lastSyncedAtUtc ?? 0).compareTo(a.lastSyncedAtUtc ?? 0),
        );
      return sorted;
    });
  }

  Future<SyncPeerRecord?> findPeer(String peerDeviceId) {
    return _synchronized(() async {
      final state = await _load();
      for (final peer in state.peers) {
        if (peer.peerDeviceId == peerDeviceId) {
          return peer;
        }
      }
      return null;
    });
  }

  Future<void> upsertPeer(SyncPeerRecord record) {
    return _synchronized(() async {
      final state = await _load();
      final updatedPeers = state.peers
          .where((p) => p.peerDeviceId != record.peerDeviceId)
          .toList(growable: true)
        ..add(record);
      await _save(
        _PeerStoreState(
          peers: updatedPeers,
          issuedTokens: state.issuedTokens,
          hostSyncEpoch: state.hostSyncEpoch,
          restoreConflictGuard: state.restoreConflictGuard,
        ),
      );
    });
  }

  Future<({bool guardChanged, SyncRestoreConflictGuard? guard})> removePeer(
    String peerDeviceId,
  ) {
    return _synchronized(() async {
      final state = await _load();
      final updatedPeers = state.peers
          .where((p) => p.peerDeviceId != peerDeviceId)
          .toList(growable: false);
      final currentGuard = state.restoreConflictGuard;
      final nextGuard = currentGuard != null &&
              (updatedPeers.isEmpty ||
                  currentGuard.peerDeviceId == peerDeviceId)
          ? null
          : currentGuard;
      await _save(
        _PeerStoreState(
          peers: updatedPeers,
          issuedTokens: state.issuedTokens,
          hostSyncEpoch: state.hostSyncEpoch,
          restoreConflictGuard: nextGuard,
        ),
      );
      return (guardChanged: currentGuard != nextGuard, guard: nextGuard);
    });
  }

  Future<({List<SyncPeerRecord> peers, SyncRestoreConflictGuard? guard})>
      loadClientState() {
    return _synchronized(() async {
      final state = await _load();
      final sorted = List<SyncPeerRecord>.of(state.peers)
        ..sort(
          (a, b) => (b.lastSyncedAtUtc ?? 0).compareTo(a.lastSyncedAtUtc ?? 0),
        );
      return (peers: sorted, guard: state.restoreConflictGuard);
    });
  }

  Future<String> getOrCreateHostSyncEpoch() {
    return _synchronized(() async {
      final state = await _load();
      final existing = state.hostSyncEpoch;
      if (existing != null && existing.isNotEmpty) {
        return existing;
      }
      final generated = _uuid.v4();
      await _save(
        _PeerStoreState(
          peers: state.peers,
          issuedTokens: state.issuedTokens,
          hostSyncEpoch: generated,
          restoreConflictGuard: state.restoreConflictGuard,
        ),
      );
      return generated;
    });
  }

  Future<String> rotateHostSyncEpoch() {
    return _synchronized(() async {
      final state = await _load();
      String nextEpoch = _uuid.v4();
      while (nextEpoch == state.hostSyncEpoch) {
        nextEpoch = _uuid.v4();
      }
      await _save(
        _PeerStoreState(
          peers: state.peers,
          issuedTokens: state.issuedTokens,
          hostSyncEpoch: nextEpoch,
          restoreConflictGuard: state.restoreConflictGuard,
        ),
      );
      return nextEpoch;
    });
  }

  Future<SyncRestoreConflictGuard?> getRestoreConflictGuard() {
    return _synchronized(() async {
      final state = await _load();
      return state.restoreConflictGuard;
    });
  }

  Future<void> setRestoreConflictGuard(SyncRestoreConflictGuard guard) {
    return _synchronized(() async {
      final state = await _load();
      await _save(
        _PeerStoreState(
          peers: state.peers,
          issuedTokens: state.issuedTokens,
          hostSyncEpoch: state.hostSyncEpoch,
          restoreConflictGuard: guard,
        ),
      );
    });
  }

  Future<void> clearRestoreConflictGuard() {
    return _synchronized(() async {
      final state = await _load();
      if (state.restoreConflictGuard == null) return;
      await _save(
        _PeerStoreState(
          peers: state.peers,
          issuedTokens: state.issuedTokens,
          hostSyncEpoch: state.hostSyncEpoch,
        ),
      );
    });
  }

  Future<void> saveIssuedToken({
    required String peerDeviceId,
    required String displayName,
    required String token,
    required int expiresAtUtc,
    int? nowUtcMs,
    bool retainPreviousAsGrace = false,
  }) {
    return _synchronized(() async {
      final state = await _load();
      _IssuedTokenRecord? existing;
      for (final entry in state.issuedTokens) {
        if (entry.peerDeviceId == peerDeviceId) {
          existing = entry;
          break;
        }
      }

      String? previousToken;
      int? previousTokenExpiresAtUtc;
      if (retainPreviousAsGrace && existing != null) {
        if (existing.token != token) {
          final previousStillValid =
              nowUtcMs == null || nowUtcMs <= existing.expiresAtUtc;
          if (previousStillValid) {
            previousToken = existing.token;
            previousTokenExpiresAtUtc = existing.expiresAtUtc;
          }
        } else if (existing.previousToken != null &&
            existing.previousTokenExpiresAtUtc != null) {
          final previousStillValid = nowUtcMs == null ||
              nowUtcMs <= existing.previousTokenExpiresAtUtc!;
          if (previousStillValid) {
            previousToken = existing.previousToken;
            previousTokenExpiresAtUtc = existing.previousTokenExpiresAtUtc;
          }
        }
      }

      final updatedTokens = state.issuedTokens
          .where((t) => t.peerDeviceId != peerDeviceId)
          .toList(growable: true)
        ..add(
          _IssuedTokenRecord(
            peerDeviceId: peerDeviceId,
            displayName: displayName,
            token: token,
            expiresAtUtc: expiresAtUtc,
            previousToken: previousToken,
            previousTokenExpiresAtUtc: previousTokenExpiresAtUtc,
          ),
        );
      await _save(
        _PeerStoreState(
          peers: state.peers,
          issuedTokens: updatedTokens,
          hostSyncEpoch: state.hostSyncEpoch,
          restoreConflictGuard: state.restoreConflictGuard,
        ),
      );
    });
  }

  Future<IssuedTokenLookup?> lookupIssuedToken({
    required String peerDeviceId,
    required String token,
    required int nowUtcMs,
  }) {
    return _synchronized(() async {
      final state = await _load();
      for (final entry in state.issuedTokens) {
        if (entry.peerDeviceId != peerDeviceId) continue;
        if (entry.matchesActiveToken(token, nowUtcMs)) {
          return IssuedTokenLookup(
            peerDeviceId: entry.peerDeviceId,
            displayName: entry.displayName,
            activeToken: entry.token,
            activeExpiresAtUtc: entry.expiresAtUtc,
            matchedPreviousToken: false,
          );
        }
        if (entry.matchesPreviousToken(token, nowUtcMs)) {
          return IssuedTokenLookup(
            peerDeviceId: entry.peerDeviceId,
            displayName: entry.displayName,
            activeToken: entry.token,
            activeExpiresAtUtc: entry.expiresAtUtc,
            matchedPreviousToken: true,
          );
        }
      }
      return null;
    });
  }

  Future<bool> verifyIssuedToken({
    required String peerDeviceId,
    required String token,
    required int nowUtcMs,
  }) async {
    final lookup = await lookupIssuedToken(
      peerDeviceId: peerDeviceId,
      token: token,
      nowUtcMs: nowUtcMs,
    );
    return lookup != null;
  }

  Future<void> confirmIssuedToken({
    required String peerDeviceId,
    required String token,
  }) {
    return _synchronized(() async {
      final state = await _load();
      var changed = false;
      final updatedTokens = state.issuedTokens.map((entry) {
        if (entry.peerDeviceId == peerDeviceId &&
            entry.token == token &&
            entry.previousToken != null) {
          changed = true;
          return entry.withoutPreviousToken();
        }
        return entry;
      }).toList(growable: false);

      if (changed) {
        await _save(
          _PeerStoreState(
            peers: state.peers,
            issuedTokens: updatedTokens,
            hostSyncEpoch: state.hostSyncEpoch,
            restoreConflictGuard: state.restoreConflictGuard,
          ),
        );
      }
    });
  }

  Future<String?> findPeerByIssuedToken({
    required String token,
    required int nowUtcMs,
  }) {
    return _synchronized(() async {
      final state = await _load();
      for (final entry in state.issuedTokens) {
        if (entry.matchesActiveToken(token, nowUtcMs) ||
            entry.matchesPreviousToken(token, nowUtcMs)) {
          return entry.peerDeviceId;
        }
      }
      return null;
    });
  }

  Future<String?> findPeerDisplayName(String peerDeviceId) {
    return _synchronized(() async {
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
    });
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
      final rawHostSyncEpoch = decoded['hostSyncEpoch'];
      final hostSyncEpoch =
          rawHostSyncEpoch is String && rawHostSyncEpoch.trim().isNotEmpty
              ? rawHostSyncEpoch.trim()
              : null;
      final restoreConflictGuard =
          SyncRestoreConflictGuard.fromJson(decoded['restoreConflictGuard']);
      return _PeerStoreState(
        peers: peers,
        issuedTokens: tokens,
        hostSyncEpoch: hostSyncEpoch,
        restoreConflictGuard: restoreConflictGuard,
      );
    } on FormatException {
      return const _PeerStoreState(peers: [], issuedTokens: []);
    }
  }

  Future<void> _save(_PeerStoreState state) async {
    final encoded = const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      if (state.hostSyncEpoch != null && state.hostSyncEpoch!.isNotEmpty)
        'hostSyncEpoch': state.hostSyncEpoch,
      if (state.restoreConflictGuard != null)
        'restoreConflictGuard': state.restoreConflictGuard!.toJson(),
      'peers': state.peers.map((e) => e.toJson()).toList(growable: false),
      'issuedTokens':
          state.issuedTokens.map((e) => e.toJson()).toList(growable: false),
    });
    await platformIO.writeTextFileAtomic(filePath, '$encoded\n');
  }
}
