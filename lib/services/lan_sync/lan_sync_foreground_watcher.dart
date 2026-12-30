import 'dart:async';
import 'dart:io';

import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_event_client.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_sync_service.dart';

/// Manages the foreground SSE subscription to the most recently synced host
/// (`peers.first`), tracking host session baseline, revision monotonicity,
/// self-echo suppression, and peer target changes.
///
/// Designed as a self-contained coordinator so follow-up tickets (heartbeat
/// timeout, exponential backoff, UDP rediscovery, 404/401 degradation, and
/// `hostSyncEpoch` inspection) can extend this class without bloating UI state.
class LanSyncForegroundWatcher {
  LanSyncForegroundWatcher({
    required this.lanSyncService,
    required this.onRemoteChangeDetected,
    this.onEvent,
    this.reconnectBaseDelay = LanSyncProtocol.defaultSseReconnectBaseDelay,
    this.reconnectMaxDelay = LanSyncProtocol.defaultSseReconnectMaxDelay,
    this.onReconnectScheduled,
  });

  final LanSyncService lanSyncService;
  final void Function(int revision) onRemoteChangeDetected;
  final void Function(LanSyncSseEvent event)? onEvent;
  final Duration reconnectBaseDelay;
  final Duration reconnectMaxDelay;
  final void Function(Duration delay, int attempt)? onReconnectScheduled;

  StreamSubscription<void>? _peersChangedSubscription;
  StreamSubscription<SyncRestoreConflictGuard?>? _guardChangedSubscription;
  StreamSubscription<LanSyncSseEvent>? _sseSubscription;
  Timer? _reconnectTimer;
  final Set<String> _unsupportedSsePeers = <String>{};
  final Map<String, String> _authStoppedTokens = <String, String>{};
  final Set<String> _authRenewalAttemptedPeers = <String>{};
  SyncPeerRecord? _activeTarget;
  String? _lastSessionPeerDeviceId;
  String? _hostSessionId;
  int? _lastSeenRevision;
  int _reconcileSeq = 0;
  int _streamEpoch = 0;
  int _reconnectAttempt = 0;
  bool _lastFailureWasUnreachable = false;
  bool _isRecoveringAuth = false;
  bool _isActive = false;
  bool _pausedByGuard = false;
  bool _disposed = false;

  bool get isActive => _isActive;

  int get reconnectAttempt => _reconnectAttempt;

  bool get hasScheduledReconnect => _reconnectTimer != null;

  bool isPeerSseUnsupported(String peerDeviceId) =>
      _unsupportedSsePeers.contains(peerDeviceId);

  bool isPeerAuthStopped(String peerDeviceId) =>
      _authStoppedTokens.containsKey(peerDeviceId);

  void start() {
    if (_disposed) return;
    _isActive = true;
    _stopRetrying();
    _peersChangedSubscription ??= lanSyncService.onPeersChanged.listen((_) {
      if (_isActive && !_disposed && !_isRecoveringAuth) {
        _stopRetrying();
        unawaited(_reconcile());
      }
    });
    _guardChangedSubscription ??=
        lanSyncService.onRestoreConflictGuardChanged.listen((guard) {
      if (_disposed) return;
      if (guard != null) {
        _pausedByGuard = true;
        _reconcileSeq++;
        _stopRetrying(disconnect: true);
        _clearSessionBaseline();
      } else if (_pausedByGuard && _isActive) {
        _pausedByGuard = false;
        _stopRetrying();
        unawaited(_reconcile());
      }
    });
    unawaited(_reconcile());
  }

  /// Resets the exponential backoff counter and triggers an immediate reconnect
  /// if the watcher is currently active (e.g. after a manual sync succeeds).
  void resetBackoff() {
    if (_disposed) return;
    _stopRetrying();
    _authStoppedTokens.clear();
    _authRenewalAttemptedPeers.clear();
    if (_isActive) {
      unawaited(_reconcile());
    }
  }

  void stop() {
    _isActive = false;
    _reconcileSeq++;
    _stopRetrying(disconnect: true);
    _clearSessionBaseline();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stop();
    final peerSub = _peersChangedSubscription;
    _peersChangedSubscription = null;
    if (peerSub != null) {
      unawaited(peerSub.cancel());
    }
    final guardSub = _guardChangedSubscription;
    _guardChangedSubscription = null;
    if (guardSub != null) {
      unawaited(guardSub.cancel());
    }
  }

  Future<void> _reconcile({bool allowDiscoveryFallback = false}) async {
    if (!_isActive || _disposed) return;
    final seq = ++_reconcileSeq;
    final SyncRestoreConflictGuard? activeGuard;
    final List<SyncPeerRecord> peers;
    try {
      final state = await lanSyncService.loadClientSyncState();
      activeGuard = state.guard;
      peers = state.peers;
    } catch (_) {
      return;
    }
    if (!_isActive || _disposed || seq != _reconcileSeq) return;
    if (activeGuard != null) {
      _pausedByGuard = true;
      _stopRetrying(disconnect: true);
      _clearSessionBaseline();
      return;
    }
    _pausedByGuard = false;

    if (peers.isEmpty) {
      _stopRetrying(disconnect: true);
      _clearSessionBaseline();
      return;
    }

    var target = peers.first;
    if (_unsupportedSsePeers.contains(target.peerDeviceId)) {
      _stopRetrying(disconnect: true);
      _clearSessionBaseline();
      return;
    }

    final stoppedToken = _authStoppedTokens[target.peerDeviceId];
    if (stoppedToken != null) {
      if (stoppedToken == target.pairToken) {
        _stopRetrying(disconnect: true);
        _clearSessionBaseline();
        return;
      }
      // Token changed (e.g. manual re-pair): resume SSE for this peer.
      _authStoppedTokens.remove(target.peerDeviceId);
      _authRenewalAttemptedPeers.remove(target.peerDeviceId);
    }

    final current = _activeTarget;
    if (current != null &&
        _sseSubscription != null &&
        _isSameConnectionTarget(current, target)) {
      return;
    }

    if (allowDiscoveryFallback && _lastFailureWasUnreachable) {
      try {
        final rediscovered = await lanSyncService.rediscoverPeerAddress(target);
        if (!_isActive || _disposed || seq != _reconcileSeq) return;
        if (rediscovered != null) {
          target = rediscovered;
          _lastFailureWasUnreachable = false;
        }
      } catch (_) {
        // Discovery errors must never block scheduled backoff retries.
      }
    }

    _cancelReconnectTimer();
    _disconnectCurrentStream();
    if (_lastSessionPeerDeviceId != target.peerDeviceId) {
      _clearSessionBaseline();
      _lastSessionPeerDeviceId = target.peerDeviceId;
    }
    final streamEpoch = ++_streamEpoch;
    _activeTarget = target;

    _sseSubscription = lanSyncService.openEventStream(target).listen(
      (event) {
        if (!_isActive || _disposed || streamEpoch != _streamEpoch) return;
        _handleEvent(event);
      },
      onError: (Object error) {
        if (streamEpoch != _streamEpoch) return;
        _sseSubscription = null;
        _activeTarget = null;
        if (error is LanSyncSseHttpException &&
            error.statusCode == HttpStatus.notFound) {
          _unsupportedSsePeers.add(target.peerDeviceId);
          _stopRetrying();
          return;
        }
        if (error is LanSyncSseHttpException &&
            error.statusCode == HttpStatus.unauthorized) {
          unawaited(_handleUnauthorized(target, streamEpoch));
          return;
        }
        if (_isUnreachableError(error)) {
          _lastFailureWasUnreachable = true;
        }
        _scheduleReconnect();
      },
      onDone: () {
        if (streamEpoch != _streamEpoch) return;
        _sseSubscription = null;
        _activeTarget = null;
        _scheduleReconnect();
      },
      cancelOnError: true,
    );
  }

  Future<void> _handleUnauthorized(
    SyncPeerRecord target,
    int streamEpoch,
  ) async {
    if (!_isActive || _disposed || streamEpoch != _streamEpoch) return;

    if (_authRenewalAttemptedPeers.contains(target.peerDeviceId)) {
      _authStoppedTokens[target.peerDeviceId] = target.pairToken;
      _stopRetrying();
      return;
    }

    _authRenewalAttemptedPeers.add(target.peerDeviceId);
    _isRecoveringAuth = true;
    try {
      await lanSyncService.syncWithPeer(target);
      if (!_isActive || _disposed || streamEpoch != _streamEpoch) return;
      _authStoppedTokens.remove(target.peerDeviceId);
      _reconnectAttempt = 0;
      _lastFailureWasUnreachable = false;
      unawaited(_reconcile());
    } on LanSyncException catch (e) {
      if (!_isActive || _disposed || streamEpoch != _streamEpoch) return;
      if (e.code == LanSyncErrorCode.unauthorized) {
        _authStoppedTokens[target.peerDeviceId] = target.pairToken;
        _stopRetrying();
        return;
      }
      _authRenewalAttemptedPeers.remove(target.peerDeviceId);
      if (e.code == LanSyncErrorCode.serverUnavailable) {
        _lastFailureWasUnreachable = true;
      }
      _scheduleReconnect();
    } catch (_) {
      if (!_isActive || _disposed || streamEpoch != _streamEpoch) return;
      _authRenewalAttemptedPeers.remove(target.peerDeviceId);
      _scheduleReconnect();
    } finally {
      _isRecoveringAuth = false;
    }
  }

  static bool _isUnreachableError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is HttpException) {
      return true;
    }
    if (error is LanSyncException &&
        error.code == LanSyncErrorCode.serverUnavailable) {
      return true;
    }
    return false;
  }

  void _scheduleReconnect() {
    if (!_isActive || _disposed) return;
    _cancelReconnectTimer();
    final attempt = _reconnectAttempt;
    final delay = _computeBackoffDelay(attempt);
    _reconnectAttempt = attempt + 1;
    onReconnectScheduled?.call(delay, attempt);
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!_isActive || _disposed) return;
      unawaited(_reconcile(allowDiscoveryFallback: true));
    });
  }

  Duration _computeBackoffDelay(int attempt) {
    if (reconnectBaseDelay <= Duration.zero) {
      return Duration.zero;
    }
    var delayUs = reconnectBaseDelay.inMicroseconds;
    final maxUs = reconnectMaxDelay.inMicroseconds;
    for (var i = 0; i < attempt; i++) {
      if (delayUs >= maxUs) {
        return reconnectMaxDelay;
      }
      delayUs *= 2;
    }
    if (delayUs >= maxUs) {
      return reconnectMaxDelay;
    }
    return Duration(microseconds: delayUs);
  }

  void _stopRetrying({bool disconnect = false}) {
    _cancelReconnectTimer();
    _reconnectAttempt = 0;
    _lastFailureWasUnreachable = false;
    if (disconnect) {
      _disconnectCurrentStream();
    }
  }

  void _clearSessionBaseline() {
    _lastSessionPeerDeviceId = null;
    _hostSessionId = null;
    _lastSeenRevision = null;
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _handleEvent(LanSyncSseEvent event) {
    onEvent?.call(event);

    final target = _activeTarget;
    final expectedEpoch = target?.lastPeerSyncEpoch;
    final observedEpoch = event.hostSyncEpoch;
    if (target != null &&
        expectedEpoch != null &&
        observedEpoch != null &&
        expectedEpoch != observedEpoch) {
      _reconcileSeq++;
      _stopRetrying(disconnect: true);
      _clearSessionBaseline();
      unawaited(
        lanSyncService.activateHostEpochMismatchGuard(
          peerDeviceId: target.peerDeviceId,
          peerName: target.displayName,
          expectedEpoch: expectedEpoch,
          observedHostEpoch: observedEpoch,
        ),
      );
      return;
    }

    switch (event.type) {
      case LanSyncSseEventType.hello:
        _stopRetrying();
        final peerId = _activeTarget?.peerDeviceId;
        if (peerId != null) {
          _authRenewalAttemptedPeers.remove(peerId);
          _authStoppedTokens.remove(peerId);
        }
        final previousPeerId = _lastSessionPeerDeviceId;
        final previousSessionId = _hostSessionId;
        final previousRevision = _lastSeenRevision;
        _lastSessionPeerDeviceId = peerId;
        _hostSessionId = event.hostSessionId;
        _lastSeenRevision = event.revision;
        if (peerId != null &&
            previousPeerId == peerId &&
            previousSessionId == event.hostSessionId &&
            previousRevision != null &&
            event.revision > previousRevision) {
          onRemoteChangeDetected(event.revision);
        }
      case LanSyncSseEventType.change:
        if (_hostSessionId == null || event.hostSessionId != _hostSessionId) {
          // New host session (e.g. after restart or restore): establish
          // baseline only and do not trigger an immediate auto-sync.
          _lastSessionPeerDeviceId = _activeTarget?.peerDeviceId;
          _hostSessionId = event.hostSessionId;
          _lastSeenRevision = event.revision;
          return;
        }
        final lastRevision = _lastSeenRevision;
        if (lastRevision != null && event.revision <= lastRevision) {
          return;
        }
        _lastSeenRevision = event.revision;
        if (event.originDeviceId != null &&
            event.originDeviceId == lanSyncService.deviceId) {
          return;
        }
        onRemoteChangeDetected(event.revision);
    }
  }

  void _disconnectCurrentStream() {
    _streamEpoch++;
    final sub = _sseSubscription;
    _sseSubscription = null;
    _activeTarget = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
  }

  static bool _isSameConnectionTarget(SyncPeerRecord a, SyncPeerRecord b) {
    return a.peerDeviceId == b.peerDeviceId &&
        a.lastHost == b.lastHost &&
        a.lastPort == b.lastPort &&
        a.pairToken == b.pairToken &&
        a.lastPeerSyncEpoch == b.lastPeerSyncEpoch;
  }
}
