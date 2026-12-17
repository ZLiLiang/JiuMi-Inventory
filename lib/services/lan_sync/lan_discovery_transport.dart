import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_network_utils.dart';

/// Public host metadata shared over local-network discovery.
/// Intentionally excludes secrets (`pairCode`, `pairToken`).
class LanDiscoveryHostInfo {
  const LanDiscoveryHostInfo({
    required this.deviceId,
    required this.deviceName,
    required this.port,
    required this.protocolVersion,
    this.host,
  });

  final String deviceId;
  final String deviceName;
  final int port;
  final int protocolVersion;
  final String? host;
}

/// Discovered host endpoint returned by a [LanDiscoveryTransport] probe.
class LanDiscoveryAnnouncement {
  const LanDiscoveryAnnouncement({
    required this.deviceId,
    required this.deviceName,
    required this.host,
    required this.port,
    required this.protocolVersion,
  });

  final String deviceId;
  final String deviceName;
  final String host;
  final int port;
  final int protocolVersion;
}

/// Injectable local-network discovery seam for finding a paired host when its
/// LAN IP or fallback HTTP port changes after a restart.
abstract class LanDiscoveryTransport {
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo});

  Future<void> stopResponder();

  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  });
}

/// Real UDP broadcast/unicast implementation of [LanDiscoveryTransport] using
/// [RawDatagramSocket]. Strictly enforces private/loopback IP filtering and
/// never transmits pairing codes or tokens.
class UdpLanDiscoveryTransport implements LanDiscoveryTransport {
  UdpLanDiscoveryTransport({
    this.discoveryPort = LanSyncProtocol.discoveryPort,
    this.bindAddress,
    this.broadcastAddress,
  });

  final int discoveryPort;
  final InternetAddress? bindAddress;
  final InternetAddress? broadcastAddress;

  RawDatagramSocket? _responderSocket;
  StreamSubscription<RawSocketEvent>? _responderSub;
  LanDiscoveryHostInfo? _activeHostInfo;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {
    _activeHostInfo = hostInfo;
    if (_responderSocket != null) {
      return;
    }

    final socket = await RawDatagramSocket.bind(
      bindAddress ?? InternetAddress.anyIPv4,
      discoveryPort,
      reuseAddress: true,
    );
    _responderSocket = socket;
    _responderSub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      final currentHost = _activeHostInfo;
      if (datagram == null || currentHost == null) return;

      final responseBytes = buildResponseForProbe(
        senderAddress: datagram.address,
        data: datagram.data,
        hostInfo: currentHost,
      );
      if (responseBytes == null) return;

      try {
        socket.send(responseBytes, datagram.address, datagram.port);
      } on SocketException {
        // Ignore transient send errors on flaky Wi-Fi interfaces.
      }
    });
  }

  @override
  Future<void> stopResponder() async {
    _activeHostInfo = null;
    final sub = _responderSub;
    _responderSub = null;
    await sub?.cancel();
    final socket = _responderSocket;
    _responderSocket = null;
    socket?.close();
  }

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  }) async {
    if (targetDeviceId.trim().isEmpty) return null;

    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? subscription;
    Timer? timer;

    try {
      socket = await RawDatagramSocket.bind(
        bindAddress ?? InternetAddress.anyIPv4,
        0,
      );
      socket.broadcastEnabled = true;

      final completer = Completer<LanDiscoveryAnnouncement?>();
      subscription = socket.listen(
        (event) {
          if (event != RawSocketEvent.read || completer.isCompleted) return;
          final datagram = socket?.receive();
          if (datagram == null) return;

          final announcement = parseAnnouncement(
            senderAddress: datagram.address,
            data: datagram.data,
            targetDeviceId: targetDeviceId,
          );
          if (announcement != null && !completer.isCompleted) {
            completer.complete(announcement);
          }
        },
        onError: (_) {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        },
        onDone: () {
          if (!completer.isCompleted) {
            completer.complete(null);
          }
        },
      );

      final probeBytes = utf8.encode(
        jsonEncode({
          'magic': LanSyncProtocol.discoveryMagic,
          'type': 'probe',
          'protocolVersion': LanSyncProtocol.protocolVersion,
          'targetDeviceId': targetDeviceId,
        }),
      );

      final targetAddress =
          broadcastAddress ?? InternetAddress('255.255.255.255');
      try {
        socket.send(probeBytes, targetAddress, discoveryPort);
      } on SocketException {
        return null;
      }

      timer = Timer(timeout, () {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      });

      return await completer.future;
    } on SocketException {
      return null;
    } finally {
      timer?.cancel();
      await subscription?.cancel();
      socket?.close();
    }
  }

  /// Validates an incoming discovery probe datagram and returns the encoded
  /// announcement payload if the sender is on a private/loopback network and
  /// the probe matches [hostInfo].
  static List<int>? buildResponseForProbe({
    required InternetAddress senderAddress,
    required List<int> data,
    required LanDiscoveryHostInfo hostInfo,
  }) {
    if (!isPrivateOrLoopbackAddress(senderAddress)) {
      return null;
    }

    final decoded = _decodeJsonMap(data);
    if (decoded == null) return null;
    if (decoded['magic'] != LanSyncProtocol.discoveryMagic ||
        decoded['type'] != 'probe' ||
        decoded['protocolVersion'] != hostInfo.protocolVersion) {
      return null;
    }

    final requestedDeviceId = decoded['targetDeviceId'];
    if (requestedDeviceId is String &&
        requestedDeviceId.trim().isNotEmpty &&
        requestedDeviceId.trim() != hostInfo.deviceId) {
      return null;
    }

    return utf8.encode(
      jsonEncode({
        'magic': LanSyncProtocol.discoveryMagic,
        'type': 'announce',
        'protocolVersion': hostInfo.protocolVersion,
        'deviceId': hostInfo.deviceId,
        'deviceName': hostInfo.deviceName,
        'port': hostInfo.port,
      }),
    );
  }

  /// Validates an incoming announcement datagram from a responding host.
  static LanDiscoveryAnnouncement? parseAnnouncement({
    required InternetAddress senderAddress,
    required List<int> data,
    required String targetDeviceId,
  }) {
    if (!isPrivateOrLoopbackAddress(senderAddress)) {
      return null;
    }

    final decoded = _decodeJsonMap(data);
    if (decoded == null) return null;
    if (decoded['magic'] != LanSyncProtocol.discoveryMagic ||
        decoded['type'] != 'announce') {
      return null;
    }

    final protocolVersion = decoded['protocolVersion'];
    final deviceId = decoded['deviceId'];
    final deviceName = decoded['deviceName'];
    final port = decoded['port'];

    if (protocolVersion is! int ||
        protocolVersion != LanSyncProtocol.protocolVersion ||
        deviceId is! String ||
        deviceId.trim() != targetDeviceId ||
        deviceName is! String ||
        deviceName.trim().isEmpty ||
        port is! int ||
        port <= 0 ||
        port > 65535) {
      return null;
    }

    return LanDiscoveryAnnouncement(
      deviceId: deviceId.trim(),
      deviceName: deviceName.trim(),
      host: senderAddress.address,
      port: port,
      protocolVersion: protocolVersion,
    );
  }

  static Map<String, dynamic>? _decodeJsonMap(List<int> data) {
    try {
      final parsed = jsonDecode(utf8.decode(data));
      return parsed is Map<String, dynamic> ? parsed : null;
    } on FormatException {
      return null;
    }
  }
}
