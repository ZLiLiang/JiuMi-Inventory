import 'dart:collection';

import 'package:material_ui/material_ui.dart';

/// Test-only QR payload injector at the physical camera scanner boundary.
///
/// Substitutes only the raw string returned by `QrScanPage` (physical camera)
/// when running in Test Mode or unattended E2E tests. The returned payload
/// still flows through real `LanSyncService.syncWithQrPayload(...)` parsing,
/// HTTP handshake, and idempotent Stock Movement merge logic.
class TestQrPayloadInjector {
  final Queue<String?> _pendingPayloads = Queue<String?>();
  final List<String?> consumedPayloads = <String?>[];

  bool get hasPending => _pendingPayloads.isNotEmpty;

  void enqueue(String? payload) {
    _pendingPayloads.addLast(payload);
  }

  void clear() {
    _pendingPayloads.clear();
  }

  Future<String?> nextPayload() async {
    if (_pendingPayloads.isEmpty) {
      return null;
    }
    final next = _pendingPayloads.removeFirst();
    consumedPayloads.add(next);
    return next;
  }

  /// Adapter matching `LanSyncPage.scanQrOverride`.
  Future<String?> scanQr(BuildContext context) => nextPayload();
}
