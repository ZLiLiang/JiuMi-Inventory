enum LanSyncErrorCode {
  invalidQrPayload,
  invalidHostOrPort,
  invalidPairCode,
  nonPrivateNetwork,
  unauthorized,
  schemaVersionMismatch,
  serverUnavailable,
  protocolError,
  localNetworkUnavailable,
  restoreConflictGuardActive,
}

class LanSyncException implements Exception {
  const LanSyncException(
    this.code, {
    this.detail,
    this.localSchemaVersion,
    this.remoteSchemaVersion,
  });

  final LanSyncErrorCode code;
  final String? detail;
  final int? localSchemaVersion;
  final int? remoteSchemaVersion;

  @override
  String toString() {
    final parts = <String>[code.name];
    if (localSchemaVersion != null) {
      parts.add('localSchema=$localSchemaVersion');
    }
    if (remoteSchemaVersion != null) {
      parts.add('remoteSchema=$remoteSchemaVersion');
    }
    if (detail != null && detail!.isNotEmpty) {
      parts.add('detail=$detail');
    }
    return 'LanSyncException(${parts.join(', ')})';
  }
}
