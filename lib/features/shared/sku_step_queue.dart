import 'dart:async';
import 'dart:collection';

import 'package:jiumi_inventory/domain/inventory/inventory_models.dart';

/// Manages immediate optimistic On-Hand Quantity updates and a strictly serial
/// append-only step queue for inline SKU `+` / `−` steppers.
class SkuStepQueue {
  SkuStepQueue({
    required SkuWithQuantity initialEntry,
    required this.onDisplayChanged,
    required this.onError,
  })  : _latestEntry = initialEntry,
        _confirmedQuantity = initialEntry.onHandQuantity;

  static final Set<SkuStepQueue> _activeQueues = <SkuStepQueue>{};

  /// Waits until every currently draining [SkuStepQueue] has finished flushing
  /// all queued steps to persistence.
  static Future<void> waitForAllPending() async {
    while (_activeQueues.isNotEmpty) {
      final snapshot = List<SkuStepQueue>.of(_activeQueues);
      await Future.wait(snapshot.map((queue) => queue.waitForIdle()));
    }
  }

  /// Invoked whenever the displayed quantity changes while the owning widget
  /// is still mounted.
  final void Function(int displayedQuantity) onDisplayChanged;

  /// Invoked when a queued step fails and the displayed quantity has been
  /// rolled back to the last confirmed persisted value.
  final void Function(Object error, int rolledBackQuantity) onError;

  SkuWithQuantity _latestEntry;
  int _confirmedQuantity;
  int? _optimisticQuantity;
  final Queue<int> _pendingSteps = Queue<int>();
  Future<void>? _drainFuture;
  bool _disposed = false;
  bool _receivedSyncDuringCurrentStep = false;

  bool get isDraining => _drainFuture != null;

  bool get hasPendingWork => isDraining || _pendingSteps.isNotEmpty;

  int get displayedQuantity =>
      _optimisticQuantity ?? _latestEntry.onHandQuantity;

  int get confirmedQuantity => _confirmedQuantity;

  /// Reconciles an incoming parent update from `didUpdateWidget`.
  ///
  /// Returns `true` when the queue is idle and the caller should sync its
  /// text field with [nextEntry.onHandQuantity]. Returns `false` while steps
  /// are in flight so mid-queue parent refreshes never overwrite the
  /// optimistic display.
  bool syncFromWidget(SkuWithQuantity nextEntry) {
    final skuChanged = nextEntry.sku.id != _latestEntry.sku.id;
    _latestEntry = nextEntry;

    if (skuChanged) {
      _pendingSteps.clear();
      _receivedSyncDuringCurrentStep = false;
      _optimisticQuantity = null;
      _confirmedQuantity = nextEntry.onHandQuantity;
      return true;
    }

    if (hasPendingWork) {
      _receivedSyncDuringCurrentStep = true;
      return false;
    }

    _confirmedQuantity = nextEntry.onHandQuantity;
    _optimisticQuantity = null;
    return true;
  }

  /// Records a confirmed quantity produced by a direct typed quantity commit
  /// (`onSetQuantity`) so any immediately following step starts from it.
  void recordConfirmedQuantity(int quantity) {
    final clamped = quantity < 0 ? 0 : quantity;
    _confirmedQuantity = clamped;
    _optimisticQuantity =
        clamped == _latestEntry.onHandQuantity ? null : clamped;
  }

  /// Waits for any in-flight step drain to finish.
  Future<void> waitForIdle() async {
    while (_drainFuture != null) {
      await _drainFuture;
    }
  }

  /// Applies [step] optimistically (clamped at `>= 0`) and enqueues it to be
  /// persisted serially as its own append-only movement via [onStep].
  void enqueueStep(
    int step,
    Future<void> Function(SkuWithQuantity skuEntry, int step) onStep,
  ) {
    final current = displayedQuantity;
    final next = current + step < 0 ? 0 : current + step;
    final effectiveStep = next - current;
    if (effectiveStep == 0) {
      return;
    }

    _optimisticQuantity = next;
    if (!_disposed) {
      onDisplayChanged(next);
    }

    _pendingSteps.addLast(effectiveStep);
    if (_drainFuture == null) {
      _activeQueues.add(this);
      _drainFuture = _drain(onStep);
    }
  }

  Future<void> _drain(
    Future<void> Function(SkuWithQuantity skuEntry, int step) onStep,
  ) async {
    try {
      while (_pendingSteps.isNotEmpty) {
        final step = _pendingSteps.removeFirst();
        final entry = _latestEntry;
        _receivedSyncDuringCurrentStep = false;
        await onStep(entry, step);
        final nextConfirmed = _confirmedQuantity + step;
        _confirmedQuantity = nextConfirmed < 0 ? 0 : nextConfirmed;
      }
      if (_receivedSyncDuringCurrentStep) {
        _confirmedQuantity = _latestEntry.onHandQuantity;
        _optimisticQuantity = null;
      } else {
        _optimisticQuantity =
            _latestEntry.onHandQuantity == _confirmedQuantity
                ? null
                : _confirmedQuantity;
      }
      _receivedSyncDuringCurrentStep = false;
      if (!_disposed) {
        onDisplayChanged(displayedQuantity);
      }
    } catch (error) {
      _pendingSteps.clear();
      _receivedSyncDuringCurrentStep = false;
      final rollbackQty = _confirmedQuantity;
      _optimisticQuantity =
          rollbackQty == _latestEntry.onHandQuantity ? null : rollbackQty;
      if (!_disposed) {
        onError(error, rollbackQty);
      }
    } finally {
      _drainFuture = null;
      if (_pendingSteps.isNotEmpty) {
        _drainFuture = _drain(onStep);
      } else {
        _activeQueues.remove(this);
      }
    }
  }

  /// Marks the owning widget as disposed. Already-queued steps continue
  /// draining serially to persistence without invoking UI callbacks.
  void dispose() {
    _disposed = true;
  }
}
