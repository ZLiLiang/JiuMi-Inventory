import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';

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
  });
}
