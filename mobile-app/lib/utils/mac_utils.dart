final RegExp _macSeparators = RegExp(r'[^0-9A-Fa-f]');

/// Menormalkan MAC menjadi format "AA:BB:CC:DD:EE:FF".
/// Mengembalikan null bila bukan MAC yang valid.
String? normalizeMac(String? raw) {
  if (raw == null) return null;
  final hex = raw.replaceAll(_macSeparators, '').toUpperCase();
  if (hex.length != 12) return null;
  final groups = <String>[
    for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2),
  ];
  return groups.join(':');
}

bool isBroadcastMac(String mac) => mac == 'FF:FF:FF:FF:FF:FF';

bool isZeroMac(String mac) => mac == '00:00:00:00:00:00';

/// Bit multicast pada oktet pertama MAC.
bool isMulticastMac(String mac) {
  final first = int.tryParse(mac.substring(0, 2), radix: 16);
  return first != null && (first & 0x01) != 0;
}

/// MAC dengan bit "locally administered" menyala (MAC acak/privat).
bool isLocallyAdministeredMac(String mac) {
  final first = int.tryParse(mac.substring(0, 2), radix: 16);
  return first != null && (first & 0x02) != 0;
}

/// MAC unicast yang bisa menjadi identitas perangkat.
bool isUnicastDeviceMac(String? mac) {
  if (mac == null || mac.length != 17) return false;
  return !isBroadcastMac(mac) && !isZeroMac(mac) && !isMulticastMac(mac);
}
