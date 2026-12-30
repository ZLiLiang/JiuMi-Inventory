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

    test('retains previous valid token as grace fallback until new token is confirmed',
        () async {
      final io = FakePlatformIO();
      final path = p.join(tempDir.path, 'sync_peers.json');
      final store = SyncPeerStore(filePath: path, platformIO: io);

      await store.saveIssuedToken(
        peerDeviceId: 'peer-android-1',
        displayName: '门店手机',
        token: 'tok-v1',
        expiresAtUtc: 5000000,
        nowUtcMs: 1000000,
        retainPreviousAsGrace: true,
      );

      // Rotating to tok-v2 retains tok-v1 as a valid grace fallback.
      await store.saveIssuedToken(
        peerDeviceId: 'peer-android-1',
        displayName: '门店手机',
        token: 'tok-v2',
        expiresAtUtc: 8000000,
        nowUtcMs: 4900000,
        retainPreviousAsGrace: true,
      );

      // Re-instantiate to verify grace token survives disk persistence.
      final reloaded = SyncPeerStore(filePath: path, platformIO: io);

      final v1Match = await reloaded.lookupIssuedToken(
        peerDeviceId: 'peer-android-1',
        token: 'tok-v1',
        nowUtcMs: 4950000,
      );
      expect(v1Match, isNotNull);
      expect(v1Match!.matchedPreviousToken, isTrue);
      expect(v1Match.activeToken, 'tok-v2');
      expect(v1Match.activeExpiresAtUtc, 8000000);
      expect(
        await reloaded.findPeerByIssuedToken(
          token: 'tok-v1',
          nowUtcMs: 4950000,
        ),
        'peer-android-1',
      );

      // Grace token is rejected once its own expiry passes.
      expect(
        await reloaded.lookupIssuedToken(
          peerDeviceId: 'peer-android-1',
          token: 'tok-v1',
          nowUtcMs: 5000001,
        ),
        isNull,
      );

      // Confirming tok-v2 clears the previous grace token.
      await reloaded.confirmIssuedToken(
        peerDeviceId: 'peer-android-1',
        token: 'tok-v2',
      );
      expect(
        await reloaded.lookupIssuedToken(
          peerDeviceId: 'peer-android-1',
          token: 'tok-v1',
          nowUtcMs: 4950000,
        ),
        isNull,
      );
      final v2Match = await reloaded.lookupIssuedToken(
        peerDeviceId: 'peer-android-1',
        token: 'tok-v2',
        nowUtcMs: 4950000,
      );
      expect(v2Match, isNotNull);
      expect(v2Match!.matchedPreviousToken, isFalse);
    });

    test('serializes concurrent read-modify-write operations without losing updates',
        () async {
      final io = _DelayedWritePlatformIO();
      final path = p.join(tempDir.path, 'sync_peers.json');
      final store = SyncPeerStore(filePath: path, platformIO: io);

      await Future.wait([
        for (var i = 0; i < 6; i++)
          store.saveIssuedToken(
            peerDeviceId: 'device-$i',
            displayName: '手机-$i',
            token: 'token-$i',
            expiresAtUtc: 9000000,
          ),
        for (var i = 0; i < 4; i++)
          store.upsertPeer(
            SyncPeerRecord(
              peerDeviceId: 'host-$i',
              displayName: '电脑-$i',
              lastHost: '192.168.1.${10 + i}',
              lastPort: 45890,
              pairToken: 'host-tok-$i',
              tokenExpiresAtUtc: 9000000,
              lastSyncedAtUtc: 1000 + i,
            ),
          ),
      ]);

      final peers = await store.listPeers();
      expect(peers.map((p) => p.peerDeviceId).toSet(), {
        'host-0',
        'host-1',
        'host-2',
        'host-3',
      });
      for (var i = 0; i < 6; i++) {
        expect(
          await store.verifyIssuedToken(
            peerDeviceId: 'device-$i',
            token: 'token-$i',
            nowUtcMs: 5000000,
          ),
          isTrue,
        );
      }
      expect((await store.findPeer('host-2'))?.lastHost, '192.168.1.12');
    });

    test('reads legacy sync_peers.json without grace token fields cleanly',
        () async {
      final io = FakePlatformIO();
      final path = p.join(tempDir.path, 'sync_peers.json');
      await io.writeTextFileAtomic(
        path,
        '''
{
  "version": 1,
  "peers": [
    {
      "peerDeviceId": "legacy-host",
      "displayName": "旧版电脑",
      "lastHost": "192.168.1.20",
      "lastPort": 45890,
      "pairToken": "legacy-peer-tok",
      "tokenExpiresAtUtc": 5000000,
      "lastSyncedAtUtc": 1000000
    }
  ],
  "issuedTokens": [
    {
      "peerDeviceId": "legacy-phone",
      "displayName": "旧版手机",
      "token": "legacy-issued-tok",
      "expiresAtUtc": 5000000
    }
  ]
}
''',
      );

      final store = SyncPeerStore(filePath: path, platformIO: io);
      final peer = await store.findPeer('legacy-host');
      expect(peer, isNotNull);
      expect(peer!.pairToken, 'legacy-peer-tok');
      expect(peer.lastPeerSyncEpoch, isNull);
      expect(await store.getRestoreConflictGuard(), isNull);
      expect(
        await store.verifyIssuedToken(
          peerDeviceId: 'legacy-phone',
          token: 'legacy-issued-tok',
          nowUtcMs: 2000000,
        ),
        isTrue,
      );
    });

    test('initializes hostSyncEpoch once and rotates it across reloads without losing peers',
        () async {
      final io = FakePlatformIO();
      final path = p.join(tempDir.path, 'sync_peers.json');
      final store = SyncPeerStore(filePath: path, platformIO: io);

      await store.upsertPeer(
        const SyncPeerRecord(
          peerDeviceId: 'peer-win-1',
          displayName: '收银台电脑',
          lastHost: '192.168.1.50',
          lastPort: 45890,
          pairToken: 'tok-abc',
          tokenExpiresAtUtc: 2000000,
          lastSyncedAtUtc: 1000000,
          lastPeerSyncEpoch: 'epoch-host-1',
        ),
      );

      final firstEpoch = await store.getOrCreateHostSyncEpoch();
      expect(firstEpoch, isNotEmpty);
      expect(await store.getOrCreateHostSyncEpoch(), firstEpoch);

      final reloaded = SyncPeerStore(filePath: path, platformIO: io);
      expect(await reloaded.getOrCreateHostSyncEpoch(), firstEpoch);
      final peerBeforeRotate = await reloaded.findPeer('peer-win-1');
      expect(peerBeforeRotate?.lastPeerSyncEpoch, 'epoch-host-1');

      final rotatedEpoch = await reloaded.rotateHostSyncEpoch();
      expect(rotatedEpoch, isNotEmpty);
      expect(rotatedEpoch, isNot(firstEpoch));

      final reloadedAfterRotate = SyncPeerStore(filePath: path, platformIO: io);
      expect(await reloadedAfterRotate.getOrCreateHostSyncEpoch(), rotatedEpoch);
      final peerAfterRotate = await reloadedAfterRotate.findPeer('peer-win-1');
      expect(peerAfterRotate?.lastPeerSyncEpoch, 'epoch-host-1');
    });

    test('persists and clears restore conflict guard across reloads and peer removal',
        () async {
      final io = FakePlatformIO();
      final path = p.join(tempDir.path, 'sync_peers.json');
      final store = SyncPeerStore(filePath: path, platformIO: io);

      await store.upsertPeer(
        const SyncPeerRecord(
          peerDeviceId: 'peer-win-1',
          displayName: '收银台电脑',
          lastHost: '192.168.1.50',
          lastPort: 45890,
          pairToken: 'tok-abc',
          tokenExpiresAtUtc: 2000000,
          lastSyncedAtUtc: 1000000,
          lastPeerSyncEpoch: 'epoch-v1',
        ),
      );

      const hostGuard = SyncRestoreConflictGuard(
        reason: SyncRestoreConflictReason.hostEpochMismatch,
        detectedAtUtc: 1700000001000,
        peerDeviceId: 'peer-win-1',
        peerName: '收银台电脑',
        expectedEpoch: 'epoch-v1',
        observedHostEpoch: 'epoch-v2',
      );
      await store.setRestoreConflictGuard(hostGuard);

      final reloaded = SyncPeerStore(filePath: path, platformIO: io);
      final loadedHostGuard = await reloaded.getRestoreConflictGuard();
      expect(loadedHostGuard, isNotNull);
      expect(
        loadedHostGuard!.reason,
        SyncRestoreConflictReason.hostEpochMismatch,
      );
      expect(loadedHostGuard.detectedAtUtc, 1700000001000);
      expect(loadedHostGuard.peerDeviceId, 'peer-win-1');
      expect(loadedHostGuard.peerName, '收银台电脑');
      expect(loadedHostGuard.expectedEpoch, 'epoch-v1');
      expect(loadedHostGuard.observedHostEpoch, 'epoch-v2');

      const localGuard = SyncRestoreConflictGuard(
        reason: SyncRestoreConflictReason.localBackupRestored,
        detectedAtUtc: 1700000002000,
        peerDeviceId: 'peer-win-1',
        peerName: '收银台电脑',
      );
      await reloaded.setRestoreConflictGuard(localGuard);
      final loadedLocalGuard =
          await SyncPeerStore(filePath: path, platformIO: io)
              .getRestoreConflictGuard();
      expect(
        loadedLocalGuard?.reason,
        SyncRestoreConflictReason.localBackupRestored,
      );

      await reloaded.clearRestoreConflictGuard();
      expect(
        await SyncPeerStore(filePath: path, platformIO: io)
            .getRestoreConflictGuard(),
        isNull,
      );

      // Removing the conflicting peer clears its guard automatically.
      await reloaded.setRestoreConflictGuard(hostGuard);
      await reloaded.removePeer('peer-win-1');
      expect(await reloaded.getRestoreConflictGuard(), isNull);
    });
  });
}

class _DelayedWritePlatformIO extends FakePlatformIO {
  final Map<String, String> _files = {};

  @override
  Future<String?> readTextFile(String path) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return _files[path];
  }

  @override
  Future<void> writeTextFileAtomic(String path, String content) async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    _files[path] = content;
  }
}
