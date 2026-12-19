import '../utils/mac_utils.dart';

/// Satu SSID/AP virtual pada router (mis. `DEV.WIFI.AP1`).
class RouterApInfo {
  const RouterApInfo({
    required this.id,
    required this.essid,
    required this.enabled,
    this.band,
    this.aclPolicy = 'Disabled',
  });

  /// ID internal router, mis. `DEV.WIFI.AP1`.
  final String id;
  final String essid;
  final bool enabled;

  /// Pita frekuensi, mis. `2.4GHz` atau `5GHz` (bila diketahui).
  final String? band;

  /// Kebijakan Access Control saat ini: `Disabled`, `Ban`, atau `Allow`.
  final String aclPolicy;

  bool get isBan => aclPolicy == 'Ban';
  bool get isAllow => aclPolicy == 'Allow';

  String get bandLabel {
    final value = band;
    if (value == null || value.isEmpty) return '';
    if (value.endsWith('GHz')) {
      return '${value.substring(0, value.length - 3)} GHz';
    }
    return value;
  }

  String get ssidLabel {
    final name = essid.trim().isEmpty ? '(tanpa nama)' : essid.trim();
    final b = bandLabel;
    return b.isEmpty ? name : '$name · $b';
  }

  RouterApInfo copyWith({bool? enabled, String? aclPolicy}) {
    return RouterApInfo(
      id: id,
      essid: essid,
      enabled: enabled ?? this.enabled,
      band: band,
      aclPolicy: aclPolicy ?? this.aclPolicy,
    );
  }
}

/// Satu aturan Access Control (MAC yang diizinkan/diblokir) di router.
class RouterAclRule {
  const RouterAclRule({
    required this.instId,
    required this.name,
    required this.interfaceId,
    required this.mac,
  });

  final String instId;
  final String name;

  /// ID AP tempat aturan berlaku, mis. `DEV.WIFI.AP1`.
  final String interfaceId;
  final String mac;
}

/// Status blokir satu perangkat berdasarkan aturan + kebijakan AP di router.
class RouterBlockStatus {
  const RouterBlockStatus({
    required this.activeAps,
    required this.blockedAps,
    required this.rules,
  });

  final List<RouterApInfo> activeAps;

  /// AP aktif yang berstatus `Ban` dan memiliki aturan untuk MAC tsb.
  final List<RouterApInfo> blockedAps;

  /// Semua aturan yang cocok dengan MAC tsb (termasuk di AP nonaktif).
  final List<RouterAclRule> rules;

  bool get hasRule => rules.isNotEmpty;
  bool get isBlocked => blockedAps.isNotEmpty;
  bool get isFullyBlocked =>
      activeAps.isNotEmpty && blockedAps.length == activeAps.length;
}

/// Cuplikan konfigurasi Wi-Fi / Access Control router pada satu waktu.
class RouterSnapshot {
  const RouterSnapshot({
    required this.accessPoints,
    required this.rules,
    required this.fetchedAt,
  });

  final List<RouterApInfo> accessPoints;
  final List<RouterAclRule> rules;
  final DateTime fetchedAt;

  List<RouterApInfo> get activeAps =>
      accessPoints.where((ap) => ap.enabled).toList(growable: false);

  /// Kebijakan Access Control yang sedang aktif pada AP yang aktif.
  List<RouterApInfo> get apsWithActivePolicy => accessPoints
      .where((ap) => ap.aclPolicy != 'Disabled')
      .toList(growable: false);

  RouterBlockStatus blockStatusFor(String? rawMac) {
    final mac = normalizeMac(rawMac);
    final active = activeAps;
    if (mac == null) {
      return RouterBlockStatus(
        activeAps: active,
        blockedAps: const [],
        rules: const [],
      );
    }
    final matching =
        rules.where((r) => normalizeMac(r.mac) == mac).toList(growable: false);
    final blocked = active.where((ap) {
      return ap.aclPolicy == 'Ban' &&
          matching.any((r) => r.interfaceId == ap.id);
    }).toList(growable: false);
    return RouterBlockStatus(
      activeAps: active,
      blockedAps: blocked,
      rules: matching,
    );
  }

  bool isMacBlocked(String? mac) => blockStatusFor(mac).isBlocked;
}
