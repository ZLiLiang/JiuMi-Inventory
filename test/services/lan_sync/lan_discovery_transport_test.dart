import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_network_utils.dart';

void main() {
  group('UdpLanDiscoveryTransport', () {
    test(
      'answers LAN discovery probes with device identity and active HTTP port without exposing secrets',
      () async {
        // Reserve an ephemeral UDP port for deterministic loopback testing.
        final probe = await RawDatagramSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final testUdpPort = probe.port;
        probe.close();

        final hostTransport = UdpLanDiscoveryTransport(
          discoveryPort: testUdpPort,
          bindAddress: InternetAddress.loopbackIPv4,
          broadcastAddress: InternetAddress.loopbackIPv4,
        );
        final clientTransport = UdpLanDiscoveryTransport(
          discoveryPort: testUdpPort,
          bindAddress: InternetAddress.loopbackIPv4,
          broadcastAddress: InternetAddress.loopbackIPv4,
        );
        addTearDown(() async {
          await hostTransport.stopResponder();
          await clientTransport.stopResponder();
        });

        await hostTransport.startResponder(
          hostInfo: const LanDiscoveryHostInfo(
            deviceId: 'host-uuid-001',
            deviceName: 'Windows-PC',
            port: 45890,
            protocolVersion: LanSyncProtocol.protocolVersion,
          ),
        );

        // Matching targetDeviceId receives announcement.
        final found = await clientTransport.discoverPeer(
          targetDeviceId: 'host-uuid-001',
          timeout: const Duration(milliseconds: 800),
        );
        expect(found, isNotNull);
        expect(found!.deviceId, 'host-uuid-001');
        expect(found.deviceName, 'Windows-PC');
        expect(found.host, '127.0.0.1');
        expect(found.port, 45890);
        expect(found.protocolVersion, LanSyncProtocol.protocolVersion);

        // Non-matching targetDeviceId gets no response and times out cleanly.
        final notFound = await clientTransport.discoverPeer(
          targetDeviceId: 'other-device-999',
          timeout: const Duration(milliseconds: 250),
        );
        expect(notFound, isNull);

        // Raw wire packet inspection: verify response JSON never leaks pairCode or pairToken.
        final rawProbeSocket = await RawDatagramSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        addTearDown(rawProbeSocket.close);

        final probePacket = utf8.encode(
          jsonEncode({
            'magic': LanSyncProtocol.discoveryMagic,
            'type': 'probe',
            'protocolVersion': LanSyncProtocol.protocolVersion,
            'targetDeviceId': 'host-uuid-001',
          }),
        );
        rawProbeSocket.send(
          probePacket,
          InternetAddress.loopbackIPv4,
          testUdpPort,
        );

        Map<String, dynamic>? rawResponse;
        await for (final event in rawProbeSocket
            .timeout(const Duration(milliseconds: 600))) {
          if (event == RawSocketEvent.read) {
            final datagram = rawProbeSocket.receive();
            if (datagram != null) {
              rawResponse =
                  jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
              break;
            }
          }
        }

        expect(rawResponse, isNotNull);
        expect(rawResponse!['deviceId'], 'host-uuid-001');
        expect(rawResponse['deviceName'], 'Windows-PC');
        expect(rawResponse['port'], 45890);
        expect(rawResponse['protocolVersion'], LanSyncProtocol.protocolVersion);
        expect(rawResponse.containsKey('pairCode'), isFalse);
        expect(rawResponse.containsKey('pairToken'), isFalse);
      },
    );

    test('rejects discovery packets from non-private public IP addresses', () {
      final probeBytes = utf8.encode(
        jsonEncode({
          'magic': LanSyncProtocol.discoveryMagic,
          'type': 'probe',
          'protocolVersion': LanSyncProtocol.protocolVersion,
          'targetDeviceId': 'host-uuid-001',
        }),
      );

      final responseForPublic = UdpLanDiscoveryTransport.buildResponseForProbe(
        senderAddress: InternetAddress('8.8.8.8'),
        data: probeBytes,
        hostInfo: const LanDiscoveryHostInfo(
          deviceId: 'host-uuid-001',
          deviceName: 'Windows-PC',
          port: 45890,
          protocolVersion: LanSyncProtocol.protocolVersion,
        ),
      );
      expect(responseForPublic, isNull);

      final responseForPrivate = UdpLanDiscoveryTransport.buildResponseForProbe(
        senderAddress: InternetAddress('192.168.1.25'),
        data: probeBytes,
        hostInfo: const LanDiscoveryHostInfo(
          deviceId: 'host-uuid-001',
          deviceName: 'Windows-PC',
          port: 45890,
          protocolVersion: LanSyncProtocol.protocolVersion,
        ),
      );
      expect(responseForPrivate, isNotNull);
    });

    test('computes RFC1918 /24 subnet-directed broadcast targets alongside limited broadcast',
        () {
      final targets = buildLocalLanBroadcastTargets([
        InternetAddress('192.168.1.23'),
        InternetAddress('192.168.1.99'),
        InternetAddress('10.0.5.42'),
        InternetAddress('172.16.8.9'),
        InternetAddress('127.0.0.1'),
        InternetAddress('8.8.8.8'),
      ]);

      expect(
        targets.map((a) => a.address).toList(),
        [
          '192.168.1.255',
          '10.0.5.255',
          '172.16.8.255',
          '255.255.255.255',
        ],
      );
    });

    test('retransmits probe packets within timeout window and succeeds after initial packet loss',
        () async {
      final responderSocket = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(responderSocket.close);

      var receivedProbes = 0;
      const hostInfo = LanDiscoveryHostInfo(
        deviceId: 'host-retry-001',
        deviceName: 'Windows-Retry',
        port: 45890,
        protocolVersion: LanSyncProtocol.protocolVersion,
      );

      final sub = responderSocket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = responderSocket.receive();
        if (datagram == null) return;
        receivedProbes++;
        // Drop the first probe to simulate Wi-Fi UDP packet loss.
        if (receivedProbes == 1) return;
        final reply = UdpLanDiscoveryTransport.buildResponseForProbe(
          senderAddress: datagram.address,
          data: datagram.data,
          hostInfo: hostInfo,
        );
        if (reply != null) {
          responderSocket.send(reply, datagram.address, datagram.port);
        }
      });
      addTearDown(sub.cancel);

      final clientTransport = UdpLanDiscoveryTransport(
        discoveryPort: responderSocket.port,
        bindAddress: InternetAddress.loopbackIPv4,
        broadcastAddress: InternetAddress.loopbackIPv4,
        probeAttempts: 3,
      );

      final found = await clientTransport.discoverPeer(
        targetDeviceId: 'host-retry-001',
        timeout: const Duration(milliseconds: 600),
      );

      expect(found, isNotNull);
      expect(found!.deviceId, 'host-retry-001');
      expect(found.port, 45890);
      expect(receivedProbes, greaterThanOrEqualTo(2));
    });

    test('fans out probes across multiple resolved broadcast targets and ignores non-private targets',
        () async {
      final probe = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final testUdpPort = probe.port;
      probe.close();

      final hostTransport = UdpLanDiscoveryTransport(
        discoveryPort: testUdpPort,
        bindAddress: InternetAddress.loopbackIPv4,
        broadcastAddress: InternetAddress.loopbackIPv4,
      );
      addTearDown(hostTransport.stopResponder);

      await hostTransport.startResponder(
        hostInfo: const LanDiscoveryHostInfo(
          deviceId: 'host-multi-001',
          deviceName: 'Windows-Multi',
          port: 45890,
          protocolVersion: LanSyncProtocol.protocolVersion,
        ),
      );

      final clientTransport = UdpLanDiscoveryTransport(
        discoveryPort: testUdpPort,
        bindAddress: InternetAddress.loopbackIPv4,
        broadcastTargetsResolver: () async => [
          // Public address must be filtered out; loopback must still receive probe.
          InternetAddress('8.8.8.8'),
          InternetAddress.loopbackIPv4,
        ],
      );

      final found = await clientTransport.discoverPeer(
        targetDeviceId: 'host-multi-001',
        timeout: const Duration(milliseconds: 600),
      );
      expect(found, isNotNull);
      expect(found!.deviceId, 'host-multi-001');
    });

    test('clears responder state when underlying UDP socket closes and allows transparent restart',
        () async {
      final probe = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final testUdpPort = probe.port;
      probe.close();

      RawDatagramSocket? lastBoundSocket;
      final hostTransport = UdpLanDiscoveryTransport(
        discoveryPort: testUdpPort,
        bindAddress: InternetAddress.loopbackIPv4,
        broadcastAddress: InternetAddress.loopbackIPv4,
        responderSocketBinder: (address, port) async {
          final socket = await RawDatagramSocket.bind(
            address,
            port,
            reuseAddress: true,
          );
          lastBoundSocket = socket;
          return socket;
        },
      );
      final clientTransport = UdpLanDiscoveryTransport(
        discoveryPort: testUdpPort,
        bindAddress: InternetAddress.loopbackIPv4,
        broadcastAddress: InternetAddress.loopbackIPv4,
      );
      addTearDown(hostTransport.stopResponder);

      const hostInfo = LanDiscoveryHostInfo(
        deviceId: 'host-recover-001',
        deviceName: 'Windows-Recover',
        port: 45890,
        protocolVersion: LanSyncProtocol.protocolVersion,
      );

      await hostTransport.startResponder(hostInfo: hostInfo);
      expect(hostTransport.isResponderRunning, isTrue);

      // Simulate OS closing the UDP socket after sleep/network reset.
      lastBoundSocket!.close();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(hostTransport.isResponderRunning, isFalse);

      // Transparent restart rebinds and answers probes again.
      await hostTransport.startResponder(hostInfo: hostInfo);
      expect(hostTransport.isResponderRunning, isTrue);

      final found = await clientTransport.discoverPeer(
        targetDeviceId: 'host-recover-001',
        timeout: const Duration(milliseconds: 600),
      );
      expect(found, isNotNull);
      expect(found!.deviceId, 'host-recover-001');
    });
  });
}
