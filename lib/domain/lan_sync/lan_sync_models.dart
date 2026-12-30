import 'dart:convert';

import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';

class LanSyncProtocol {
  const LanSyncProtocol._();

  static const int protocolVersion = 1;
  static const int defaultHostPort = 45890;
  static const int discoveryPort = 45891;
  static const String discoveryMagic = 'jiumi_lan_sync_discover';
  static const Duration defaultDiscoveryTimeout = Duration(milliseconds: 1200);
  static const Duration defaultTokenTtl = Duration(days: 365);
  static const Duration tokenRenewalThreshold = Duration(days: 30);
  static const Duration defaultSseDebounce = Duration(seconds: 1);
  static const Duration defaultSseMaxWait = Duration(seconds: 3);
  static const Duration defaultSseHeartbeatInterval = Duration(seconds: 25);
  static const Duration defaultSseReadTimeout = Duration(seconds: 45);
  static const Duration defaultSseReconnectBaseDelay = Duration(seconds: 2);
  static const Duration defaultSseReconnectMaxDelay = Duration(seconds: 30);
  static const String sseHeartbeatFrame = ': ping\n\n';
  static const String hostSyncEpochHeader = 'x-jiumi-host-sync-epoch';
  static const String schemaVersionHeader = 'x-jiumi-schema-version';
  static final RegExp pairCodePattern = RegExp(r'^\d{6}$');
}

class LanSyncQrPayload {
  const LanSyncQrPayload({
    required this.protocolVersion,
    required this.host,
    required this.port,
    required this.pairCode,
    required this.deviceName,
  });

  final int protocolVersion;
  final String host;
  final int port;
  final String pairCode;
  final String deviceName;

  Map<String, Object?> toJson() => {
        'v': protocolVersion,
        'host': host,
        'port': port,
        'code': pairCode,
        'name': deviceName,
      };

  String toJsonString() => jsonEncode(toJson());

  static LanSyncQrPayload parse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const LanSyncException(LanSyncErrorCode.invalidQrPayload);
      }
      final v = decoded['v'];
      final host = decoded['host'];
      final port = decoded['port'];
      final code = decoded['code'];
      final name = decoded['name'];

      if (v is! int ||
          v != LanSyncProtocol.protocolVersion ||
          host is! String ||
          host.trim().isEmpty ||
          port is! int ||
          port <= 0 ||
          port > 65535 ||
          code is! String ||
          !LanSyncProtocol.pairCodePattern.hasMatch(code.trim()) ||
          name is! String ||
          name.trim().isEmpty) {
        throw const LanSyncException(LanSyncErrorCode.invalidQrPayload);
      }

      return LanSyncQrPayload(
        protocolVersion: v,
        host: host.trim(),
        port: port,
        pairCode: code.trim(),
        deviceName: name.trim(),
      );
    } on LanSyncException {
      rethrow;
    } on FormatException {
      throw const LanSyncException(LanSyncErrorCode.invalidQrPayload);
    }
  }
}

class SyncPeerRecord {
  const SyncPeerRecord({
    required this.peerDeviceId,
    required this.displayName,
    required this.lastHost,
    required this.lastPort,
    required this.pairToken,
    required this.tokenExpiresAtUtc,
    this.lastSyncedAtUtc,
    this.lastPeerSyncEpoch,
  });

  final String peerDeviceId;
  final String displayName;
  final String lastHost;
  final int lastPort;
  final String pairToken;
  final int tokenExpiresAtUtc;
  final int? lastSyncedAtUtc;
  final String? lastPeerSyncEpoch;

  SyncPeerRecord copyWith({
    String? peerDeviceId,
    String? displayName,
    String? lastHost,
    int? lastPort,
    String? pairToken,
    int? tokenExpiresAtUtc,
    int? lastSyncedAtUtc,
    String? lastPeerSyncEpoch,
  }) {
    return SyncPeerRecord(
      peerDeviceId: peerDeviceId ?? this.peerDeviceId,
      displayName: displayName ?? this.displayName,
      lastHost: lastHost ?? this.lastHost,
      lastPort: lastPort ?? this.lastPort,
      pairToken: pairToken ?? this.pairToken,
      tokenExpiresAtUtc: tokenExpiresAtUtc ?? this.tokenExpiresAtUtc,
      lastSyncedAtUtc: lastSyncedAtUtc ?? this.lastSyncedAtUtc,
      lastPeerSyncEpoch: lastPeerSyncEpoch ?? this.lastPeerSyncEpoch,
    );
  }

  Map<String, Object?> toJson() => {
        'peerDeviceId': peerDeviceId,
        'displayName': displayName,
        'lastHost': lastHost,
        'lastPort': lastPort,
        'pairToken': pairToken,
        'tokenExpiresAtUtc': tokenExpiresAtUtc,
        'lastSyncedAtUtc': lastSyncedAtUtc,
        if (lastPeerSyncEpoch != null && lastPeerSyncEpoch!.isNotEmpty)
          'lastPeerSyncEpoch': lastPeerSyncEpoch,
      };

  static SyncPeerRecord? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final peerDeviceId = raw['peerDeviceId'];
    final displayName = raw['displayName'];
    final lastHost = raw['lastHost'];
    final lastPort = raw['lastPort'];
    final pairToken = raw['pairToken'];
    final tokenExpiresAtUtc = raw['tokenExpiresAtUtc'];
    final lastSyncedAtUtc = raw['lastSyncedAtUtc'];
    final rawLastPeerSyncEpoch = raw['lastPeerSyncEpoch'];
    if (peerDeviceId is! String ||
        peerDeviceId.isEmpty ||
        displayName is! String ||
        displayName.isEmpty ||
        lastHost is! String ||
        lastHost.isEmpty ||
        lastPort is! int ||
        pairToken is! String ||
        pairToken.isEmpty ||
        tokenExpiresAtUtc is! int) {
      return null;
    }
    return SyncPeerRecord(
      peerDeviceId: peerDeviceId,
      displayName: displayName,
      lastHost: lastHost,
      lastPort: lastPort,
      pairToken: pairToken,
      tokenExpiresAtUtc: tokenExpiresAtUtc,
      lastSyncedAtUtc: lastSyncedAtUtc is int ? lastSyncedAtUtc : null,
      lastPeerSyncEpoch: rawLastPeerSyncEpoch is String &&
              rawLastPeerSyncEpoch.trim().isNotEmpty
          ? rawLastPeerSyncEpoch.trim()
          : null,
    );
  }
}

enum SyncRestoreConflictReason {
  hostEpochMismatch,
  localBackupRestored,
}

/// Persisted client-side restore conflict guard state stored in `sync_peers.json`.
///
/// While active, all automatic LAN sync (launch, foreground resume, and SSE)
/// is paused until the user explicitly resolves the conflict.
class SyncRestoreConflictGuard {
  const SyncRestoreConflictGuard({
    required this.reason,
    required this.detectedAtUtc,
    this.peerDeviceId,
    this.peerName,
    this.expectedEpoch,
    this.observedHostEpoch,
  });

  final SyncRestoreConflictReason reason;
  final int detectedAtUtc;
  final String? peerDeviceId;
  final String? peerName;
  final String? expectedEpoch;
  final String? observedHostEpoch;

  String get _reasonWireValue => switch (reason) {
        SyncRestoreConflictReason.hostEpochMismatch => 'host_epoch_mismatch',
        SyncRestoreConflictReason.localBackupRestored =>
          'local_backup_restored',
      };

  Map<String, Object?> toJson() => {
        'reason': _reasonWireValue,
        'detectedAtUtc': detectedAtUtc,
        if (peerDeviceId != null && peerDeviceId!.isNotEmpty)
          'peerDeviceId': peerDeviceId,
        if (peerName != null && peerName!.isNotEmpty) 'peerName': peerName,
        if (expectedEpoch != null && expectedEpoch!.isNotEmpty)
          'expectedEpoch': expectedEpoch,
        if (observedHostEpoch != null && observedHostEpoch!.isNotEmpty)
          'observedHostEpoch': observedHostEpoch,
      };

  static SyncRestoreConflictGuard? fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final rawReason = raw['reason'];
    final detectedAtUtc = raw['detectedAtUtc'];
    if (rawReason is! String || detectedAtUtc is! int) return null;
    final SyncRestoreConflictReason reason;
    switch (rawReason.trim()) {
      case 'host_epoch_mismatch':
        reason = SyncRestoreConflictReason.hostEpochMismatch;
      case 'local_backup_restored':
        reason = SyncRestoreConflictReason.localBackupRestored;
      default:
        return null;
    }
    String? readOptionalString(String key) {
      final value = raw[key];
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
      return null;
    }

    return SyncRestoreConflictGuard(
      reason: reason,
      detectedAtUtc: detectedAtUtc,
      peerDeviceId: readOptionalString('peerDeviceId'),
      peerName: readOptionalString('peerName'),
      expectedEpoch: readOptionalString('expectedEpoch'),
      observedHostEpoch: readOptionalString('observedHostEpoch'),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SyncRestoreConflictGuard &&
        other.reason == reason &&
        other.detectedAtUtc == detectedAtUtc &&
        other.peerDeviceId == peerDeviceId &&
        other.peerName == peerName &&
        other.expectedEpoch == expectedEpoch &&
        other.observedHostEpoch == observedHostEpoch;
  }

  @override
  int get hashCode => Object.hash(
        reason,
        detectedAtUtc,
        peerDeviceId,
        peerName,
        expectedEpoch,
        observedHostEpoch,
      );
}

/// Metadata returned after downloading a `.jmbak` snapshot from a paired host.
class LanSyncBackupSnapshotDownload {
  const LanSyncBackupSnapshotDownload({
    required this.archivePath,
    required this.peerDeviceId,
    required this.peerName,
    required this.host,
    required this.port,
    required this.pairToken,
    required this.tokenExpiresAtUtc,
    required this.hostSyncEpoch,
  });

  final String archivePath;
  final String peerDeviceId;
  final String peerName;
  final String host;
  final int port;
  final String pairToken;
  final int tokenExpiresAtUtc;
  final String hostSyncEpoch;
}

class SyncWarehouseDto {
  const SyncWarehouseDto({
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.isDefault,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedByDeviceId,
    this.deletedAt,
  });

  final String id;
  final String name;
  final int sortOrder;
  final int isDefault;
  final int createdAt;
  final int updatedAt;
  final String updatedByDeviceId;
  final int? deletedAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'sortOrder': sortOrder,
        'isDefault': isDefault,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'updatedByDeviceId': updatedByDeviceId,
        'deletedAt': deletedAt,
      };

  factory SyncWarehouseDto.fromJson(Map<String, dynamic> json) {
    return SyncWarehouseDto(
      id: json['id'] as String,
      name: json['name'] as String,
      sortOrder: json['sortOrder'] as int,
      isDefault: json['isDefault'] as int,
      createdAt: json['createdAt'] as int,
      updatedAt: json['updatedAt'] as int,
      updatedByDeviceId: json['updatedByDeviceId'] as String,
      deletedAt: json['deletedAt'] as int?,
    );
  }
}

class SyncStyleDto {
  const SyncStyleDto({
    required this.id,
    required this.warehouseId,
    required this.itemCode,
    required this.itemCodeNorm,
    required this.note,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedByDeviceId,
    required this.deletedAt,
  });

  final String id;
  final String warehouseId;
  final String itemCode;
  final String itemCodeNorm;
  final String? note;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;
  final String updatedByDeviceId;
  final int? deletedAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'warehouseId': warehouseId,
        'itemCode': itemCode,
        'itemCodeNorm': itemCodeNorm,
        'note': note,
        'sortOrder': sortOrder,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'updatedByDeviceId': updatedByDeviceId,
        'deletedAt': deletedAt,
      };

  factory SyncStyleDto.fromJson(Map<String, dynamic> json) {
    return SyncStyleDto(
      id: json['id'] as String,
      warehouseId: json['warehouseId'] as String,
      itemCode: json['itemCode'] as String,
      itemCodeNorm: json['itemCodeNorm'] as String,
      note: json['note'] as String?,
      sortOrder: (json['sortOrder'] as int?) ?? 0,
      createdAt: json['createdAt'] as int,
      updatedAt: json['updatedAt'] as int,
      updatedByDeviceId: json['updatedByDeviceId'] as String,
      deletedAt: json['deletedAt'] as int?,
    );
  }
}

class SyncSkuDto {
  const SyncSkuDto({
    required this.id,
    required this.styleId,
    required this.color,
    required this.colorNorm,
    required this.size,
    required this.sizeNorm,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedByDeviceId,
    required this.deletedAt,
  });

  final String id;
  final String styleId;
  final String color;
  final String colorNorm;
  final String size;
  final String sizeNorm;
  final int createdAt;
  final int updatedAt;
  final String updatedByDeviceId;
  final int? deletedAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'styleId': styleId,
        'color': color,
        'colorNorm': colorNorm,
        'size': size,
        'sizeNorm': sizeNorm,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'updatedByDeviceId': updatedByDeviceId,
        'deletedAt': deletedAt,
      };

  factory SyncSkuDto.fromJson(Map<String, dynamic> json) {
    return SyncSkuDto(
      id: json['id'] as String,
      styleId: json['styleId'] as String,
      color: json['color'] as String,
      colorNorm: json['colorNorm'] as String,
      size: json['size'] as String,
      sizeNorm: json['sizeNorm'] as String,
      createdAt: json['createdAt'] as int,
      updatedAt: json['updatedAt'] as int,
      updatedByDeviceId: json['updatedByDeviceId'] as String,
      deletedAt: json['deletedAt'] as int?,
    );
  }
}

class SyncStockMovementDto {
  const SyncStockMovementDto({
    required this.id,
    required this.skuId,
    required this.delta,
    required this.deviceId,
    required this.createdAt,
  });

  final String id;
  final String skuId;
  final int delta;
  final String deviceId;
  final int createdAt;

  Map<String, Object?> toJson() => {
        'id': id,
        'skuId': skuId,
        'delta': delta,
        'deviceId': deviceId,
        'createdAt': createdAt,
      };

  factory SyncStockMovementDto.fromJson(Map<String, dynamic> json) {
    return SyncStockMovementDto(
      id: json['id'] as String,
      skuId: json['skuId'] as String,
      delta: json['delta'] as int,
      deviceId: json['deviceId'] as String,
      createdAt: json['createdAt'] as int,
    );
  }
}

class SyncPayload {
  const SyncPayload({
    required this.schemaVersion,
    required this.deviceId,
    required this.warehouses,
    required this.styles,
    required this.skus,
    required this.stockMovements,
  });

  final int schemaVersion;
  final String deviceId;
  final List<SyncWarehouseDto> warehouses;
  final List<SyncStyleDto> styles;
  final List<SyncSkuDto> skus;
  final List<SyncStockMovementDto> stockMovements;

  int get totalRecords =>
      warehouses.length + styles.length + skus.length + stockMovements.length;

  Map<String, Object?> toJson() => {
        'schemaVersion': schemaVersion,
        'deviceId': deviceId,
        'warehouses': warehouses.map((e) => e.toJson()).toList(growable: false),
        'styles': styles.map((e) => e.toJson()).toList(growable: false),
        'skus': skus.map((e) => e.toJson()).toList(growable: false),
        'stockMovements':
            stockMovements.map((e) => e.toJson()).toList(growable: false),
      };

  factory SyncPayload.fromJson(Map<String, dynamic> json) {
    return SyncPayload(
      schemaVersion: json['schemaVersion'] as int,
      deviceId: json['deviceId'] as String,
      warehouses: (json['warehouses'] as List<dynamic>)
          .map((e) => SyncWarehouseDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      styles: (json['styles'] as List<dynamic>)
          .map((e) => SyncStyleDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      skus: (json['skus'] as List<dynamic>)
          .map((e) => SyncSkuDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      stockMovements: (json['stockMovements'] as List<dynamic>)
          .map((e) => SyncStockMovementDto.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }
}

class LanSyncSummary {
  const LanSyncSummary({
    required this.peerDeviceId,
    required this.peerName,
    required this.sentCount,
    required this.receivedCount,
    required this.syncedAtUtc,
  });

  final String peerDeviceId;
  final String peerName;
  final int sentCount;
  final int receivedCount;
  final int syncedAtUtc;
}

enum LanSyncSseEventType {
  hello,
  change,
}

class LanSyncSseEvent {
  const LanSyncSseEvent({
    required this.type,
    required this.hostSessionId,
    required this.revision,
    this.originDeviceId,
    this.hostSyncEpoch,
  });

  final LanSyncSseEventType type;
  final String hostSessionId;
  final int revision;
  final String? originDeviceId;
  final String? hostSyncEpoch;

  String get eventName => switch (type) {
        LanSyncSseEventType.hello => 'hello',
        LanSyncSseEventType.change => 'change',
      };

  Map<String, Object?> toJson() => {
        'hostSessionId': hostSessionId,
        'revision': revision,
        if (originDeviceId != null) 'originDeviceId': originDeviceId,
        if (hostSyncEpoch != null && hostSyncEpoch!.isNotEmpty)
          'hostSyncEpoch': hostSyncEpoch,
      };

  String toSseFrame() => 'event: $eventName\ndata: ${jsonEncode(toJson())}\n\n';

  static LanSyncSseEvent? fromSseData({
    required String eventName,
    required String rawData,
  }) {
    final LanSyncSseEventType type;
    switch (eventName.trim()) {
      case 'hello':
        type = LanSyncSseEventType.hello;
      case 'change':
        type = LanSyncSseEventType.change;
      default:
        return null;
    }

    try {
      final decoded = jsonDecode(rawData);
      if (decoded is! Map<String, dynamic>) return null;
      final hostSessionId = decoded['hostSessionId'];
      final revision = decoded['revision'];
      final originDeviceId = decoded['originDeviceId'];
      final hostSyncEpoch = decoded['hostSyncEpoch'];
      if (hostSessionId is! String ||
          hostSessionId.trim().isEmpty ||
          revision is! int ||
          revision < 0) {
        return null;
      }
      return LanSyncSseEvent(
        type: type,
        hostSessionId: hostSessionId.trim(),
        revision: revision,
        originDeviceId:
            originDeviceId is String && originDeviceId.trim().isNotEmpty
                ? originDeviceId.trim()
                : null,
        hostSyncEpoch:
            hostSyncEpoch is String && hostSyncEpoch.trim().isNotEmpty
                ? hostSyncEpoch.trim()
                : null,
      );
    } on FormatException {
      return null;
    }
  }
}

