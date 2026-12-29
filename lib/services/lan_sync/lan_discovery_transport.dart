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
  bool get isResponderRunning;

  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo});

  Future<void> stopResponder();

  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  });
}

typedef ResponderSocketBinder = Future<RawDatagramSocket> Function(
  InternetAddress address,
  int port,
);

/// Real UDP broadcast/unicast implementation of [LanDiscoveryTransport] using
/// [RawDatagramSocket]. Strictly enforces private/loopback IP filtering and
/// never transmits pairing codes or tokens.
class UdpLanDiscoveryTransport implements LanDiscoveryTransport {
  UdpLanDiscoveryTransport({
    this.discoveryPort = LanSyncProtocol.discoveryPort,
    this.bindAddress,
    this.broadcastAddress,
    this.broadcastTargetsResolver,
    this.probeAttempts = 3,
    this.responderSocketBinder,
  }) : assert(probeAttempts >= 1, 'probeAttempts must be at least 1');

  final int discoveryPort;
  final InternetAddress? bindAddress;
  final InternetAddress? broadcastAddress;
  final Future<List<InternetAddress>> Function()? broadcastTargetsResolver;
  final int probeAttempts;
  final ResponderSocketBinder? responderSocketBinder;

  RawDatagramSocket? _responderSocket;
  StreamSubscription<RawSocketEvent>? _responderSub;
  LanDiscoveryHostInfo? _activeHostInfo;
  Future<void>? _startingResponderFuture;
  int _responderEpoch = 0;

  @override
  bool get isResponderRunning => _responderSocket != null;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {
    _activeHostInfo = hostInfo;
    if (_responderSocket != null) {
      return;
    }
    if (_startingResponderFuture != null) {
      return _startingResponderFuture!;
    }

    final epoch = _responderEpoch;
    final future = _bindResponder(epoch);
    _startingResponderFuture = future;
    try {
      await future;
    } finally {
      if (identical(_startingResponderFuture, future)) {
        _startingResponderFuture = null;
      }
    }
  }

  Future<void> _bindResponder(int epoch) async {
    final bindAddr = bindAddress ?? InternetAddress.anyIPv4;
    final socket = responderSocketBinder != null
        ? await responderSocketBinder!(bindAddr, discoveryPort)
        : await RawDatagramSocket.bind(
            bindAddr,
            discoveryPort,
            reuseAddress: true,
          );
    if (epoch != _responderEpoch || _activeHostInfo == null) {
      socket.close();
      return;
    }

    _responderSocket = socket;
    _responderSub = socket.listen(
      (event) {
        if (event == RawSocketEvent.closed) {
          _handleResponderSocketClosed(socket);
          return;
        }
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
      },
      onError: (_) => _handleResponderSocketClosed(socket),
      onDone: () => _handleResponderSocketClosed(socket),
    );
  }

  void _handleResponderSocketClosed(RawDatagramSocket closedSocket) {
    if (!identical(_responderSocket, closedSocket)) return;
    _responderSocket = null;
    final sub = _responderSub;
    _responderSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    try {
      closedSocket.close();
    } catch (_) {
      // Socket already closed.
    }
  }

  @override
  Future<void> stopResponder() async {
    _responderEpoch++;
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
    Timer? timeoutTimer;
    final retryTimers = <Timer>[];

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

      final targets = await _resolveProbeTargets();
      if (targets.isEmpty) {
        return null;
      }

      void sendProbeWave() {
        if (completer.isCompleted) return;
        for (final target in targets) {
          try {
            socket?.send(probeBytes, target, discoveryPort);
          } on SocketException {
            // Ignore per-interface send failures and continue to other targets.
          }
        }
      }

      sendProbeWave();

      if (probeAttempts > 1 && timeout > Duration.zero) {
        final intervalMs = timeout.inMilliseconds ~/ probeAttempts;
        if (intervalMs > 0) {
          for (var attempt = 1; attempt < probeAttempts; attempt++) {
            retryTimers.add(
              Timer(
                Duration(milliseconds: intervalMs * attempt),
                sendProbeWave,
              ),
            );
          }
        }
      }

      timeoutTimer = Timer(timeout, () {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      });

      return await completer.future;
    } on SocketException {
      return null;
    } finally {
      timeoutTimer?.cancel();
      for (final retryTimer in retryTimers) {
        retryTimer.cancel();
      }
      await subscription?.cancel();
      socket?.close();
    }
  }

  Future<List<InternetAddress>> _resolveProbeTargets() async {
    final List<InternetAddress> rawTargets;
    if (broadcastTargetsResolver != null) {
      rawTargets = await broadcastTargetsResolver!();
    } else if (broadcastAddress != null) {
      rawTargets = [broadcastAddress!];
    } else {
      rawTargets = await discoverLocalLanBroadcastAddresses();
    }

    final seen = <String>{};
    final allowed = <InternetAddress>[];
    for (final target in rawTargets) {
      final isLimitedBroadcast = target.address == '255.255.255.255';
      if (!isLimitedBroadcast && !isPrivateOrLoopbackAddress(target)) {
        continue;
      }
      if (seen.add(target.address)) {
        allowed.add(target);
      }
    }
    return allowed;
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
