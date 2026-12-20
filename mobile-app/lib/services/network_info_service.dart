import 'dart:io';

import '../models/network_interface_info.dart';
import 'native_bridge.dart';
import 'network_parser.dart';
import 'platform_shell.dart';

/// Mendeteksi antarmuka jaringan aktif, gateway, dan status Wi-Fi.
class NetworkInfoService {
  const NetworkInfoService({this.runner = const SystemProcessRunner()});

  final ProcessRunner runner;

  // String mentah (raw) agar tanda $ tidak dianggap interpolasi Dart.
  static const String _powerShellCommand = r"""
$ErrorActionPreference='SilentlyContinue';
$items = @(Get-NetIPConfiguration | Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4Address -and ($_.IPv4Address.IPAddress -ne '127.0.0.1') } | ForEach-Object {
  [pscustomobject]@{
    alias=$_.InterfaceAlias;
    description=$_.InterfaceDescription;
    ip=@($_.IPv4Address.IPAddress)[0];
    prefix=[int]@($_.IPv4Address.PrefixLength)[0];
    gateway=@($_.IPv4DefaultGateway.NextHop)[0];
    dns=@($_.DNSServer.ServerAddresses);
    profile=$_.NetProfile.Name
  }
});
$items | ConvertTo-Json -Compress -Depth 4
""";

  /// Mendeteksi semua antarmuka jaringan aktif, terurut dari yang paling
  /// mungkin menjadi jaringan utama.
  Future<List<NetworkInterfaceInfo>> detectInterfaces() async {
    if (Platform.isWindows) {
      final viaPs = await _detectViaPowerShell();
      if (viaPs.isNotEmpty) return _sorted(viaPs);

      final viaIpconfig = await _detectViaIpconfig();
      if (viaIpconfig.isNotEmpty) return _sorted(viaIpconfig);
    }
    if (Platform.isAndroid) {
      final native = await NativeBridge.networkInterfaces();
      if (native.isNotEmpty) return _sorted(native);
    }
    return _sorted(await _detectViaDart());
  }

  Future<List<NetworkInterfaceInfo>> _detectViaPowerShell() async {
    try {
      final result = await runner.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-Command',
          _powerShellCommand,
        ],
        timeout: const Duration(seconds: 12),
      );
      if (result.stdout.trim().isEmpty) return const [];
      return parsePowerShellInterfaces(result.stdout);
    } catch (_) {
      return const [];
    }
  }

  Future<List<NetworkInterfaceInfo>> _detectViaIpconfig() async {
    try {
      final result = await runner.run(
        'ipconfig',
        const [],
        timeout: const Duration(seconds: 8),
      );
      if (result.stdout.trim().isEmpty) return const [];
      return parseIpconfig(result.stdout);
    } catch (_) {
      return const [];
    }
  }

  Future<List<NetworkInterfaceInfo>> _detectViaDart() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final result = <NetworkInterfaceInfo>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.isLoopback || addr.isLinkLocal) continue;
          final ip = addr.address;
          String? gateway;
          final isCgnat =
              ip.startsWith('100.64.') || ip.startsWith('100.65.');
          if (!isCgnat) {
            final octets = ip.split('.');
            if (octets.length == 4) gateway = '${octets[0]}.${octets[1]}.${octets[2]}.1';
          }
          result.add(
            NetworkInterfaceInfo(
              alias: iface.name,
              ip: ip,
              prefixLength: 24,
              gateway: gateway,
            ),
          );
        }
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  List<NetworkInterfaceInfo> _sorted(List<NetworkInterfaceInfo> items) {
    final copy = [...items];
    copy.sort((a, b) => _score(b).compareTo(_score(a)));
    return copy;
  }

  static bool _isPrivateLan(String ip) {
    if (ip.startsWith('192.168.') || ip.startsWith('10.')) return true;
    final parts = ip.split('.');
    if (parts.length == 4 && parts[0] == '172') {
      final second = int.tryParse(parts[1]) ?? -1;
      return second >= 16 && second <= 31;
    }
    return false;
  }

  static int _score(NetworkInterfaceInfo info) {
    var score = 0;
    if (info.isTailscale) {
      score -= 60;
    } else {
      score += 40;
    }
    if (info.gateway != null && info.gateway!.isNotEmpty) score += 40;
    if (_isPrivateLan(info.ip)) score += 25;
    if (info.ip.startsWith('169.254.')) score -= 60;
    final alias = info.alias.toLowerCase();
    if (alias.contains('wi-fi') ||
        alias.contains('wifi') ||
        alias.contains('wireless') ||
        alias.contains('wlan')) {
      score += 12;
    } else if (alias.contains('ethernet')) {
      score += 10;
    }
    return score;
  }

  /// Memilih antarmuka yang paling mungkin terhubung ke router utama.
  static NetworkInterfaceInfo? pickPreferred(
    List<NetworkInterfaceInfo> interfaces,
  ) {
    if (interfaces.isEmpty) return null;
    var best = interfaces.first;
    var bestScore = _score(best);
    for (final item in interfaces.skip(1)) {
      final s = _score(item);
      if (s > bestScore) {
        best = item;
        bestScore = s;
      }
    }
    return best;
  }

  /// Status Wi-Fi saat ini (SSID, sinyal, tipe radio), atau null bila tidak
  /// terhubung lewat Wi-Fi.
  Future<WifiStatus?> wifiStatus() async {
    if (Platform.isAndroid) return NativeBridge.wifiStatus();
    if (!Platform.isWindows) return null;
    try {
      final result = await runner.run(
        'netsh',
        const ['wlan', 'show', 'interfaces'],
        timeout: const Duration(seconds: 6),
      );
      if (result.stdout.trim().isEmpty) return null;
      return parseWifiStatus(result.stdout);
    } catch (_) {
      return null;
    }
  }
}
