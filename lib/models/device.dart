import '../utils/vendor_utils.dart';

/// Perkiraan jenis perangkat.
enum DeviceKind {
  router('Router / Jaringan'),
  computer('Komputer'),
  mobile('Ponsel / Tablet'),
  printer('Printer'),
  tv('TV / Media'),
  nas('NAS / Penyimpanan'),
  camera('Kamera IP'),
  console('Konsol Game'),
  iot('Perangkat IoT'),
  server('Server'),
  unknown('Perangkat Lain');

  const DeviceKind(this.label);

  final String label;

  static DeviceKind fromName(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return unknown;
  }
}

/// Data satu perangkat yang pernah terdeteksi di jaringan.
class Device {
  const Device({
    required this.id,
    required this.ip,
    this.mac,
    this.hostname,
    this.vendor,
    this.kind = DeviceKind.unknown,
    this.openPorts = const [],
    required this.firstSeen,
    required this.lastSeen,
    this.online = true,
    this.isNew = false,
    this.network = '',
  });

  /// MAC ternormalisasi, atau `ip:<alamat>` bila MAC tidak diketahui.
  final String id;
  final String ip;
  final String? mac;
  final String? hostname;
  final String? vendor;
  final DeviceKind kind;
  final List<int> openPorts;
  final DateTime firstSeen;
  final DateTime lastSeen;
  final bool online;

  /// Perangkat yang baru pertama kali terlihat setelah pemindaian awal.
  final bool isNew;

  /// Kunci jaringan (CIDR) tempat perangkat ini terdeteksi.
  final String network;

  bool get isGatewayLike => kind == DeviceKind.router;

  String get displayName {
    final host = hostname?.trim();
    if (host != null && host.isNotEmpty) return host;
    if (kind == DeviceKind.router) {
      return vendor != null ? 'Router ${shortVendor(vendor)}' : 'Router / Gateway';
    }
    if (vendor != null && kind == DeviceKind.unknown) {
      return shortVendor(vendor);
    }
    return kind.label;
  }

  String get vendorLabel => vendor == null ? 'Tidak diketahui' : shortVendor(vendor);

  Device copyWith({
    String? id,
    String? ip,
    String? mac,
    String? hostname,
    String? vendor,
    DeviceKind? kind,
    List<int>? openPorts,
    DateTime? firstSeen,
    DateTime? lastSeen,
    bool? online,
    bool? isNew,
    String? network,
  }) {
    return Device(
      id: id ?? this.id,
      ip: ip ?? this.ip,
      mac: mac ?? this.mac,
      hostname: hostname ?? this.hostname,
      vendor: vendor ?? this.vendor,
      kind: kind ?? this.kind,
      openPorts: openPorts ?? this.openPorts,
      firstSeen: firstSeen ?? this.firstSeen,
      lastSeen: lastSeen ?? this.lastSeen,
      online: online ?? this.online,
      isNew: isNew ?? this.isNew,
      network: network ?? this.network,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'ip': ip,
        'mac': mac,
        'hostname': hostname,
        'vendor': vendor,
        'kind': kind.name,
        'openPorts': openPorts,
        'firstSeen': firstSeen.toIso8601String(),
        'lastSeen': lastSeen.toIso8601String(),
        'online': online,
        'isNew': isNew,
        'network': network,
      };

  static Device? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final ip = json['ip'];
    if (id is! String || ip is! String) return null;
    final firstSeen = DateTime.tryParse('${json['firstSeen']}');
    final lastSeen = DateTime.tryParse('${json['lastSeen']}');
    if (firstSeen == null || lastSeen == null) return null;
    final ports = <int>[];
    final rawPorts = json['openPorts'];
    if (rawPorts is List) {
      for (final p in rawPorts) {
        if (p is int) ports.add(p);
      }
      ports.sort();
    }
    return Device(
      id: id,
      ip: ip,
      mac: json['mac'] as String?,
      hostname: json['hostname'] as String?,
      vendor: json['vendor'] as String?,
      kind: DeviceKind.fromName(json['kind'] as String?),
      openPorts: ports,
      firstSeen: firstSeen,
      lastSeen: lastSeen,
      online: json['online'] == true,
      isNew: json['isNew'] == true,
      network: json['network'] as String? ?? '',
    );
  }
}
