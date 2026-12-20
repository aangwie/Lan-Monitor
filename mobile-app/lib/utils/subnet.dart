import 'dart:math' as math;

/// Utilitas alamat IPv4 & subnet.
int ipToInt(String ip) {
  final parts = ip.split('.');
  if (parts.length != 4) {
    throw FormatException('Alamat IPv4 tidak valid: $ip');
  }
  var value = 0;
  for (final part in parts) {
    final octet = int.tryParse(part);
    if (octet == null || octet < 0 || octet > 255) {
      throw FormatException('Alamat IPv4 tidak valid: $ip');
    }
    value = (value << 8) | octet;
  }
  return value;
}

String intToIp(int value) {
  final v = value & 0xFFFFFFFF;
  return '${(v >> 24) & 0xFF}.${(v >> 16) & 0xFF}.${(v >> 8) & 0xFF}.${v & 0xFF}';
}

bool isValidIpv4(String ip) {
  try {
    ipToInt(ip);
    return true;
  } on FormatException {
    return false;
  }
}

int maskFromPrefix(int prefix) {
  if (prefix <= 0) return 0;
  if (prefix >= 32) return 0xFFFFFFFF;
  return (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
}

int prefixFromMask(String mask) {
  final value = ipToInt(mask);
  var count = 0;
  for (var bit = 31; bit >= 0; bit--) {
    if ((value >> bit) & 1 == 1) {
      count++;
    } else {
      break;
    }
  }
  return count;
}

int networkAddress(int ip, int prefix) => ip & maskFromPrefix(prefix);

int broadcastAddress(int ip, int prefix) =>
    (networkAddress(ip, prefix) | (~maskFromPrefix(prefix) & 0xFFFFFFFF)) &
    0xFFFFFFFF;

/// Rentang alamat host yang akan dipindai.
class ScanRange {
  const ScanRange({
    required this.network,
    required this.prefixLength,
    required this.start,
    required this.end,
  });

  final int network;
  final int prefixLength;
  final int start;
  final int end;

  int get total => end >= start ? end - start + 1 : 0;

  List<String> hosts() =>
      [for (var v = start; v <= end; v++) intToIp(v)];

  String get cidr => '${intToIp(network)}/$prefixLength';

  bool contains(int ip) => ip >= start && ip <= end;
}

/// Menghitung rentang pindai dari IP lokal dan panjang prefix.
///
/// Prefix yang lebih lebar dari /24 (mis. /16) dibatasi ke /24 yang memuat
/// IP lokal agar pemindaian tetap cepat (maksimal 254 host).
ScanRange scanRangeFor(String localIp, int prefixLength) {
  final effectivePrefix = math.max(24, prefixLength.clamp(0, 32));
  final ip = ipToInt(localIp);
  final network = networkAddress(ip, effectivePrefix);
  if (effectivePrefix >= 31) {
    // /31 (point-to-point) dan /32: semua alamat adalah host.
    final end = broadcastAddress(ip, effectivePrefix);
    return ScanRange(
      network: network,
      prefixLength: effectivePrefix,
      start: network,
      end: end,
    );
  }
  final broadcast = broadcastAddress(ip, effectivePrefix);
  return ScanRange(
    network: network,
    prefixLength: effectivePrefix,
    start: network + 1,
    end: broadcast - 1,
  );
}

/// Tujuan pemindaian: rentang host utama + host tambahan (mis. gateway).
class ScanTarget {
  const ScanTarget({
    required this.localIp,
    required this.range,
    required this.extraHosts,
    required this.gateway,
    required this.networkKey,
  });

  final String localIp;
  final ScanRange range;
  final List<String> extraHosts;
  final String? gateway;

  /// Kunci unik jaringan, dipakai untuk memisahkan riwayat antarjaringan.
  final String networkKey;

  List<String> get allHosts => [...range.hosts(), ...extraHosts];
}

/// Menentukan target pemindaian. [subnetOverride] berformat "IP/prefix",
/// mis. "192.168.1.0/24". Jika tidak valid, nilai ini diabaikan.
ScanTarget resolveScanTarget({
  required String localIp,
  required int prefixLength,
  String? gateway,
  String? subnetOverride,
}) {
  var scanIp = localIp;
  var prefix = prefixLength;
  final override = subnetOverride?.trim();
  if (override != null && override.isNotEmpty) {
    final parsed = parseCidr(override);
    if (parsed != null) {
      scanIp = parsed.ip;
      prefix = parsed.prefix;
    }
  }
  final range = scanRangeFor(scanIp, prefix);
  final extras = <String>[];
  final gw = (gateway == null || gateway.isEmpty) ? null : gateway;
  if (gw != null && isValidIpv4(gw)) {
    final gwInt = ipToInt(gw);
    final localInt = ipToInt(localIp);
    if (gwInt != localInt && !range.contains(gwInt)) {
      extras.add(gw);
    }
  }
  return ScanTarget(
    localIp: localIp,
    range: range,
    extraHosts: extras,
    gateway: gw,
    networkKey: range.cidr,
  );
}

/// Mengurai "192.168.1.0/24" menjadi pasangan IP dan prefix.
({String ip, int prefix})? parseCidr(String input) {
  final parts = input.trim().split('/');
  if (parts.length != 2) return null;
  final ip = parts[0].trim();
  final prefix = int.tryParse(parts[1].trim());
  if (prefix == null || prefix < 0 || prefix > 32) return null;
  if (!isValidIpv4(ip)) return null;
  return (ip: ip, prefix: prefix);
}
