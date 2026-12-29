import 'dart:io';

/// Returns `true` if [address] is a loopback address (`127.0.0.0/8`, `::1`)
/// or an RFC1918 private IPv4 address (`10.0.0.0/8`, `172.16.0.0/12`,
/// `192.168.0.0/16`), including IPv4-mapped IPv6 forms (`::ffff:x.x.x.x`).
bool isPrivateOrLoopbackAddress(InternetAddress address) {
  if (address.isLoopback) {
    return true;
  }

  final raw = address.rawAddress;
  if (address.type == InternetAddressType.IPv4 && raw.length == 4) {
    return _isPrivateOrLoopbackIpv4Bytes(raw[0], raw[1]);
  }

  if (address.type == InternetAddressType.IPv6 && raw.length == 16) {
    // ::1
    final isV6Loopback = raw.take(15).every((b) => b == 0) && raw[15] == 1;
    if (isV6Loopback) {
      return true;
    }
    // IPv4-mapped IPv6: ::ffff:a.b.c.d
    final isV4Mapped = raw.take(10).every((b) => b == 0) &&
        raw[10] == 0xff &&
        raw[11] == 0xff;
    if (isV4Mapped) {
      return _isPrivateOrLoopbackIpv4Bytes(raw[12], raw[13]);
    }
  }

  return false;
}

bool _isPrivateOrLoopbackIpv4Bytes(int b0, int b1) {
  // 127.0.0.0/8 (loopback)
  if (b0 == 127) return true;
  // 10.0.0.0/8
  if (b0 == 10) return true;
  // 172.16.0.0/12
  if (b0 == 172 && b1 >= 16 && b1 <= 31) return true;
  // 192.168.0.0/16
  if (b0 == 192 && b1 == 168) return true;
  return false;
}

/// Discovers the preferred local RFC1918 IPv4 address for LAN sync hosting.
/// Prefers `192.168.x.x`, then `10.x.x.x`, then `172.16-31.x.x`.
Future<String?> discoverLocalLanIpv4() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final candidates = <InternetAddress>[];
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!addr.isLoopback && isPrivateOrLoopbackAddress(addr)) {
          candidates.add(addr);
        }
      }
    }
    if (candidates.isEmpty) return null;

    candidates.sort((a, b) => _ipv4Priority(a).compareTo(_ipv4Priority(b)));
    return candidates.first.address;
  } on SocketException {
    return null;
  }
}

int _ipv4Priority(InternetAddress addr) {
  final raw = addr.rawAddress;
  if (raw.length != 4) return 99;
  if (raw[0] == 192 && raw[1] == 168) return 0;
  if (raw[0] == 10) return 1;
  if (raw[0] == 172 && raw[1] >= 16 && raw[1] <= 31) return 2;
  return 10;
}

/// Computes deduplicated `/24` directed broadcast addresses for active RFC1918
/// IPv4 addresses alongside the limited broadcast fallback (`255.255.255.255`).
List<InternetAddress> buildLocalLanBroadcastTargets(
  Iterable<InternetAddress> localAddresses,
) {
  final seen = <String>{};
  final targets = <InternetAddress>[];
  for (final addr in localAddresses) {
    if (addr.type != InternetAddressType.IPv4 || addr.isLoopback) continue;
    if (!isPrivateOrLoopbackAddress(addr)) continue;
    final raw = addr.rawAddress;
    if (raw.length != 4) continue;
    final directed = '${raw[0]}.${raw[1]}.${raw[2]}.255';
    if (seen.add(directed)) {
      targets.add(InternetAddress(directed));
    }
  }
  const limitedBroadcast = '255.255.255.255';
  if (seen.add(limitedBroadcast)) {
    targets.add(InternetAddress(limitedBroadcast));
  }
  return targets;
}

/// Discovers active RFC1918 subnet-directed broadcast targets plus limited
/// broadcast (`255.255.255.255`) for LAN UDP peer discovery.
Future<List<InternetAddress>> discoverLocalLanBroadcastAddresses() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final localAddresses = <InternetAddress>[
      for (final iface in interfaces) ...iface.addresses,
    ];
    return buildLocalLanBroadcastTargets(localAddresses);
  } on SocketException {
    return [InternetAddress('255.255.255.255')];
  }
}
