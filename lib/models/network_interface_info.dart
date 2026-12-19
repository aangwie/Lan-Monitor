/// Informasi satu antarmuka jaringan (kartu jaringan) yang aktif.
class NetworkInterfaceInfo {
  const NetworkInterfaceInfo({
    required this.alias,
    this.description = '',
    required this.ip,
    required this.prefixLength,
    this.gateway,
    this.dnsServers = const [],
    this.profileName,
  });

  /// Nama koneksi, mis. "Wi-Fi" atau "Ethernet".
  final String alias;

  /// Nama/deskripsi perangkat keras, mis. "Intel(R) Wireless-AC 9560".
  final String description;

  /// Alamat IPv4 milik komputer ini.
  final String ip;

  /// Panjang prefix subnet (0–32), mis. 24 untuk 255.255.255.0.
  final int prefixLength;

  /// Alamat gateway/default route, jika ada.
  final String? gateway;

  final List<String> dnsServers;

  /// Nama profil jaringan (biasanya SSID untuk Wi-Fi).
  final String? profileName;

  bool get isTailscale =>
      alias.toLowerCase().contains('tailscale') ||
      description.toLowerCase().contains('tailscale');

  bool get isLoopback => ip.startsWith('127.');

  /// Label ringkas untuk pemilih antarmuka.
  String get displayLabel {
    final buffer = StringBuffer(alias);
    if (profileName != null &&
        profileName!.isNotEmpty &&
        profileName!.toLowerCase() != alias.toLowerCase()) {
      buffer.write(' · $profileName');
    }
    return buffer.toString();
  }

  @override
  String toString() =>
      'NetworkInterfaceInfo($alias, $ip/$prefixLength, gw: $gateway)';
}

/// Status koneksi Wi-Fi dari `netsh wlan show interfaces`.
class WifiStatus {
  const WifiStatus({
    required this.ssid,
    this.signalPercent,
    this.radioType,
    this.bssid,
  });

  final String ssid;
  final int? signalPercent;
  final String? radioType;
  final String? bssid;
}
