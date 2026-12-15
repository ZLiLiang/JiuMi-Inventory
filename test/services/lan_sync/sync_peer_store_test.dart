import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_exceptions.dart';
import 'package:jiumi_inventory/domain/lan_sync/lan_sync_models.dart';
import 'package:jiumi_inventory/services/lan_sync/lan_network_utils.dart';
import 'package:jiumi_inventory/services/lan_sync/sync_peer_store.dart';
import 'package:path/path.dart' as p;

import '../../support/fake_platform_io.dart';

void main() {
  group('isPrivateOrLoopbackAddress', () {
    test('accepts RFC1918 private IPv4 and loopback addresses', () {
      expect(isPrivateOrLoopbackAddress(InternetAddress('10.0.0.1')), isTrue);
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('10.255.255.254')),
        isTrue,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('172.16.0.1')),
        isTrue,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('172.31.255.254')),
        isTrue,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('192.168.1.100')),
        isTrue,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('127.0.0.1')),
        isTrue,
      );
      expect(isPrivateOrLoopbackAddress(InternetAddress('::1')), isTrue);
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('::ffff:192.168.1.5')),
        isTrue,
      );
    });

    test('rejects public IPv4 and IPv6 addresses', () {
      expect(isPrivateOrLoopbackAddress(InternetAddress('8.8.8.8')), isFalse);
      expect(isPrivateOrLoopbackAddress(InternetAddress('1.1.1.1')), isFalse);
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('172.15.255.255')),
        isFalse,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('172.32.0.1')),
        isFalse,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('192.169.0.1')),
        isFalse,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('2001:4860:4860::8888')),
        isFalse,
      );
      expect(
        isPrivateOrLoopbackAddress(InternetAddress('::ffff:8.8.8.8')),
        isFalse,
      );
    });
  });

  group('LanSyncQrPayload', () {
    test('round-trips JSON payload cleanly', () {
      const payload = LanSyncQrPayload(
        protocolVersion: LanSyncProtocol.protocolVersion,
        host: '192.168.1.20',
        port: 45890,
        pairCode: '048291',
        deviceName: 'Windows-Store-PC',
      );

      final encoded = payload.toJsonString();
      final decoded = LanSyncQrPayload.parse(encoded);

      expect(decoded.protocolVersion, LanSyncProtocol.protocolVersion);
      expect(decoded.host, '192.168.1.20');
      expect(decoded.port, 45890);
      expect(decoded.pairCode, '048291');
      expect(decoded.deviceName, 'Windows-Store-PC');
    });

    test('rejects invalid JSON or non-6-digit pair code', () {
      expect(
        () => LanSyncQrPayload.parse('not-json'),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.code,
            'code',
            LanSyncErrorCode.invalidQrPayload,
          ),
        ),
      );

      expect(
        () => LanSyncQrPayload.parse(
          '{"v":1,"host":"192.168.1.2","port":8080,"code":"123","name":"PC"}',
        ),
        throwsA(
          isA<LanSyncException>().having(
            (e) => e.code,
            'code',
            LanSyncErrorCode.invalidQrPayload,
          ),
        ),
      );
    });
  });

  group('SyncPeerStore', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('jiumi_peer_store_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('persists remembered peers and issued tokens to sync_peers.json',
        () async {
      final io = FakePlatformIO();
      final path = p.join(tempDir.path, 'sync_peers.json');
      final store = SyncPeerStore(filePath: path, platformIO: io);

      expect(await store.listPeers(), isEmpty);

      await store.upsertPeer(
        const SyncPeerRecord(
          peerDeviceId: 'peer-win-1',
          displayName: '收银台电脑',
          lastHost: '192.168.1.50',
          lastPort: 45123,
          pairToken: 'tok-abc',
          tokenExpiresAtUtc: 2000000,
          lastSyncedAtUtc: 1000000,
        ),
      );

      await store.saveIssuedToken(
        peerDeviceId: 'peer-android-1',
        displayName: '小美手机',
        token: 'issued-xyz',
        expiresAtUtc: 3000000,
      );

      // Re-instantiate store against the same file to verify disk persistence.
      final reloaded = SyncPeerStore(filePath: path, platformIO: io);
      final peers = await reloaded.listPeers();
      expect(peers, hasLength(1));
      expect(peers.first.peerDeviceId, 'peer-win-1');
      expect(peers.first.displayName, '收银台电脑');
      expect(peers.first.pairToken, 'tok-abc');

      expect(
        await reloaded.verifyIssuedToken(
          peerDeviceId: 'peer-android-1',
          token: 'issued-xyz',
          nowUtcMs: 2500000,
        ),
        isTrue,
      );
      expect(
        await reloaded.verifyIssuedToken(
          peerDeviceId: 'peer-android-1',
          token: 'issued-xyz',
          nowUtcMs: 3000001,
        ),
        isFalse,
      );
      expect(
        await reloaded.findPeerByIssuedToken(
          token: 'issued-xyz',
          nowUtcMs: 2500000,
        ),
        'peer-android-1',
      );
    });

    test('recovers gracefully from corrupted sync_peers.json', () async {
      final io = FakePlatformIO();
      final path = p.join(tempDir.path, 'sync_peers.json');
      await io.writeTextFileAtomic(path, '{corrupted json');

      final store = SyncPeerStore(filePath: path, platformIO: io);
      expect(await store.listPeers(), isEmpty);
    });
  });
}
