import 'dart:async';

import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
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
  });

  final LanSyncService lanSyncService;
  final void Function(int revision) onRemoteChangeDetected;
  final void Function(LanSyncSseEvent event)? onEvent;

  StreamSubscription<void>? _peersChangedSubscription;
  StreamSubscription<SyncRestoreConflictGuard?>? _guardChangedSubscription;
  StreamSubscription<LanSyncSseEvent>? _sseSubscription;
  SyncPeerRecord? _activeTarget;
  String? _hostSessionId;
  int? _lastSeenRevision;
  int _reconcileSeq = 0;
  int _streamEpoch = 0;
  bool _isActive = false;
  bool _pausedByGuard = false;
  bool _disposed = false;

  bool get isActive => _isActive;

  void start() {
    if (_disposed) return;
    _isActive = true;
    _peersChangedSubscription ??= lanSyncService.onPeersChanged.listen((_) {
      if (_isActive && !_disposed) {
        unawaited(_reconcile());
      }
    });
    _guardChangedSubscription ??=
        lanSyncService.onRestoreConflictGuardChanged.listen((guard) {
      if (_disposed) return;
      if (guard != null) {
        _pausedByGuard = true;
        _reconcileSeq++;
        _disconnectCurrentStream();
      } else if (_pausedByGuard && _isActive) {
        _pausedByGuard = false;
        unawaited(_reconcile());
      }
    });
    unawaited(_reconcile());
  }

  void stop() {
    _isActive = false;
    _reconcileSeq++;
    _disconnectCurrentStream();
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

  Future<void> _reconcile() async {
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
      _disconnectCurrentStream();
      return;
    }
    _pausedByGuard = false;

    if (peers.isEmpty) {
      _disconnectCurrentStream();
      return;
    }

    final target = peers.first;
    final current = _activeTarget;
    if (current != null &&
        _sseSubscription != null &&
        _isSameConnectionTarget(current, target)) {
      return;
    }

    _disconnectCurrentStream();
    final streamEpoch = ++_streamEpoch;
    _activeTarget = target;
    _hostSessionId = null;
    _lastSeenRevision = null;

    _sseSubscription = lanSyncService.openEventStream(target).listen(
      (event) {
        if (!_isActive || _disposed || streamEpoch != _streamEpoch) return;
        _handleEvent(event);
      },
      onError: (_) {
        if (streamEpoch != _streamEpoch) return;
        _sseSubscription = null;
        _activeTarget = null;
      },
      onDone: () {
        if (streamEpoch != _streamEpoch) return;
        _sseSubscription = null;
        _activeTarget = null;
      },
      cancelOnError: true,
    );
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
      _disconnectCurrentStream();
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
        _hostSessionId = event.hostSessionId;
        _lastSeenRevision = event.revision;
      case LanSyncSseEventType.change:
        if (_hostSessionId == null || event.hostSessionId != _hostSessionId) {
          // New host session (e.g. after restart or restore): establish
          // baseline only and do not trigger an immediate auto-sync.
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
    _hostSessionId = null;
    _lastSeenRevision = null;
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
