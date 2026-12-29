import 'package:jiumi_inventory/services/lan_sync/lan_discovery_transport.dart';

import 'fake_platform_io.dart';

class InMemoryPeerIO extends FakePlatformIO {
  final Map<String, String> _files = {};

  @override
  Future<bool> fileExists(String path) async => _files.containsKey(path);

  @override
  Future<void> ensureDirectory(String path) async {}

  @override
  Future<bool> isDirectoryWritable(String path) async => true;

  @override
  Future<String?> readTextFile(String path) async => _files[path];

  @override
  Future<void> writeTextFileAtomic(String path, String content) async {
    _files[path] = content;
  }
}

class NoopDiscoveryTransport implements LanDiscoveryTransport {
  @override
  bool get isResponderRunning => false;

  @override
  Future<void> startResponder({required LanDiscoveryHostInfo hostInfo}) async {}

  @override
  Future<void> stopResponder() async {}

  @override
  Future<LanDiscoveryAnnouncement?> discoverPeer({
    required String targetDeviceId,
    required Duration timeout,
  }) async {
    return null;
  }
}
