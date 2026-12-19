import 'dart:convert';

import '../models/network_interface_info.dart';
import '../utils/mac_utils.dart';
import '../utils/subnet.dart';

/// Kumpulan fungsi murni untuk mengurai keluaran perintah sistem Windows.
/// Dipisahkan dari layanan agar mudah diuji.

String? _firstString(dynamic value) {
  if (value == null) return null;
  if (value is String) {
    final t = value.trim();
    return t.isEmpty ? null : t;
  }
  if (value is List) {
    for (final item in value) {
      final s = _firstString(item);
      if (s != null) return s;
    }
  }
  return null;
}

List<String> _stringList(dynamic value) {
  if (value == null) return const [];
  if (value is String) return [value];
  if (value is List) {
    return [
      for (final item in value)
        if (item != null && '$item'.trim().isNotEmpty) '$item'.trim(),
    ];
  }
  return const [];
}

/// Mengurai keluaran JSON dari `Get-NetIPConfiguration` (PowerShell).
List<NetworkInterfaceInfo> parsePowerShellInterfaces(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || !trimmed.startsWith('[') && !trimmed.startsWith('{')) {
    return const [];
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(trimmed);
  } catch (_) {
    return const [];
  }
  final items = decoded is List ? decoded : [decoded];
  final result = <NetworkInterfaceInfo>[];
  for (final raw in items) {
    if (raw is! Map) continue;
    final alias = _firstString(raw['alias']) ?? 'Jaringan';
    final ip = _firstString(raw['ip']);
    if (ip == null || !isValidIpv4(ip) || ip.startsWith('127.')) continue;
    final prefixRaw = raw['prefix'];
    int? prefix;
    if (prefixRaw is int) {
      prefix = prefixRaw;
    } else if (prefixRaw is String) {
      prefix = int.tryParse(prefixRaw);
    } else if (prefixRaw is List && prefixRaw.isNotEmpty) {
      prefix = int.tryParse('${prefixRaw.first}');
    }
    if (prefix == null || prefix < 0 || prefix > 32) continue;
    final gateway = _firstString(raw['gateway']);
    final dns = _stringList(raw['dns'])
        .where((d) => isValidIpv4(d) || d.contains(':'))
        .toList();
    result.add(
      NetworkInterfaceInfo(
        alias: alias,
        description: _firstString(raw['description']) ?? '',
        ip: ip,
        prefixLength: prefix,
        gateway: (gateway != null && isValidIpv4(gateway)) ? gateway : null,
        dnsServers: dns,
        profileName: _firstString(raw['profile']),
      ),
    );
  }
  return result;
}

String? _extractIpv4Value(String value) {
  final cleaned = value.replaceAll(RegExp(r'\(.*?\)'), ' ').trim();
  if (cleaned.isEmpty) return null;
  for (final token in cleaned.split(RegExp(r'\s+'))) {
    if (isValidIpv4(token)) return token;
  }
  return null;
}

/// Mengurai keluaran `ipconfig` (Inggris maupun Indonesia).
List<NetworkInterfaceInfo> parseIpconfig(String text) {
  final result = <NetworkInterfaceInfo>[];
  final lines = const LineSplitter().convert(text);

  var alias = '';
  var ip = '';
  var mask = '';
  String? gateway;
  final dns = <String>[];
  var awaitingGateway = false;
  var awaitingDns = false;

  void flush() {
    if (alias.isNotEmpty &&
        ip.isNotEmpty &&
        !ip.startsWith('169.254.') &&
        !ip.startsWith('127.')) {
      final prefix = mask.isNotEmpty ? prefixFromMask(mask) : 24;
      result.add(
        NetworkInterfaceInfo(
          alias: alias,
          ip: ip,
          prefixLength: prefix,
          gateway: gateway,
          dnsServers: List.unmodifiable(dns),
        ),
      );
    }
    ip = '';
    mask = '';
    gateway = null;
    dns.clear();
    awaitingGateway = false;
    awaitingDns = false;
  }

  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final isHeader = !line.startsWith(' ') &&
        !line.startsWith('\t') &&
        line.trimRight().endsWith(':');
    if (isHeader) {
      flush();
      alias = line.trim().replaceFirst(RegExp(r':\s*$'), '').trim();
      continue;
    }
    if (alias.isEmpty) continue;

    final colon = line.indexOf(':');
    final key = colon > 0 ? line.substring(0, colon).toLowerCase() : '';
    final value = colon > 0 ? line.substring(colon + 1).trim() : line.trim();

    if (awaitingGateway && !key.contains('.')) {
      final candidate = _extractIpv4Value(value);
      if (candidate != null) gateway ??= candidate;
      continue;
    }
    if (awaitingDns && !key.contains('.')) {
      final candidate = _extractIpv4Value(value);
      if (candidate != null) dns.add(candidate);
      continue;
    }
    awaitingGateway = false;
    awaitingDns = false;

    if (colon <= 0) continue;
    final isIpv4Key = RegExp(r'ipv4').hasMatch(key);
    final isMaskKey = RegExp(r'mask').hasMatch(key);
    final isGatewayKey =
        RegExp(r'gateway|gerbang').hasMatch(key) && key.contains('default');
    final isDnsKey = RegExp(r'dns').hasMatch(key);

    if (isIpv4Key && !isMaskKey && ip.isEmpty) {
      final candidate = _extractIpv4Value(value);
      if (candidate != null) ip = candidate;
    } else if (isMaskKey && mask.isEmpty) {
      final candidate = _extractIpv4Value(value);
      if (candidate != null) mask = candidate;
    } else if (isGatewayKey) {
      final candidate = _extractIpv4Value(value);
      if (candidate != null) gateway ??= candidate;
      awaitingGateway = true;
    } else if (isDnsKey) {
      final candidate = _extractIpv4Value(value);
      if (candidate != null) dns.add(candidate);
      awaitingDns = true;
    }
  }
  flush();
  return result;
}

/// Mengurai keluaran `netsh wlan show interfaces`.
WifiStatus? parseWifiStatus(String text) {
  final map = <String, String>{};
  final lines = const LineSplitter().convert(text);
  for (final line in lines) {
    final idx = line.indexOf(':');
    if (idx <= 0) continue;
    final key = line.substring(0, idx).trim().toLowerCase();
    final value = line.substring(idx + 1).trim();
    if (key.isNotEmpty && value.isNotEmpty && !map.containsKey(key)) {
      map[key] = value;
    }
  }
  final state = (map['state'] ?? map['status'])?.toLowerCase();
  if (state == null ||
      !(state.contains('connected') || state.contains('terhubung'))) {
    return null;
  }
  final ssid = map['ssid'];
  if (ssid == null || ssid.isEmpty) return null;

  int? signal;
  for (final entry in map.entries) {
    if (entry.key.contains('signal') || entry.key.contains('sinyal')) {
      final m = RegExp(r'(\d{1,3})\s*%').firstMatch(entry.value);
      if (m != null) signal = int.tryParse(m.group(1)!);
      break;
    }
  }
  if (signal == null) {
    for (final value in map.values) {
      final m = RegExp(r'^(\d{1,3})\s*%$').firstMatch(value);
      if (m != null) {
        signal = int.tryParse(m.group(1)!);
        break;
      }
    }
  }

  String? radio;
  for (final entry in map.entries) {
    if (entry.key.contains('radio') || entry.key.contains('jenis')) {
      radio = entry.value;
      break;
    }
  }

  return WifiStatus(
    ssid: ssid,
    signalPercent: signal,
    radioType: radio,
    bssid: normalizeMac(map['bssid']),
  );
}

/// Mengurai keluaran `arp -a` menjadi peta IP → MAC (ternormalisasi).
Map<String, String> parseArpTable(String text) {
  final result = <String, String>{};
  final pattern = RegExp(
    r'^\s*(\d{1,3}(?:\.\d{1,3}){3})\s+([0-9a-fA-F]{2}(?:[-:][0-9a-fA-F]{2}){5})\b',
  );
  final lines = const LineSplitter().convert(text);
  for (final line in lines) {
    final m = pattern.firstMatch(line);
    if (m == null) continue;
    final ip = m.group(1)!;
    final mac = normalizeMac(m.group(2));
    if (!isValidIpv4(ip)) continue;
    if (ip.startsWith('224.') ||
        ip.startsWith('239.') ||
        ip.startsWith('255.') ||
        ip.startsWith('0.') ||
        ip.startsWith('127.')) {
      continue;
    }
    if (!isUnicastDeviceMac(mac)) continue;
    result[ip] = mac!;
  }
  return result;
}

class NetbiosInfo {
  const NetbiosInfo({this.name, this.workgroup, this.mac});

  final String? name;
  final String? workgroup;
  final String? mac;
}

bool _validNetbiosName(String name) {
  final n = name.trim();
  if (n.isEmpty) return false;
  if (n == '*' || n == '-') return false;
  return RegExp(r'^[A-Za-z0-9._\-$]+$').hasMatch(n);
}

/// Mengurai keluaran `nbtstat -A <ip>`.
NetbiosInfo? parseNetbiosOutput(String text) {
  String? unique00;
  String? unique20;
  String? group00;
  String? mac;

  final macMatch =
      RegExp(r'MAC Address\s*=\s*([0-9A-Fa-f]{2}(?:[-:][0-9A-Fa-f]{2}){5})')
          .firstMatch(text);
  if (macMatch != null) mac = normalizeMac(macMatch.group(1));

  final pattern = RegExp(
    r'^\s*(\S+)\s+<([0-9A-Fa-f]{2})>\s+(UNIQUE|GROUP)\s+Registered',
    caseSensitive: false,
  );
  final lines = const LineSplitter().convert(text);
  for (final line in lines) {
    final m = pattern.firstMatch(line);
    if (m == null) continue;
    final name = m.group(1)!;
    final suffix = m.group(2)!.toUpperCase();
    final type = m.group(3)!.toUpperCase();
    if (!_validNetbiosName(name)) continue;
    if (suffix == '00' && type == 'UNIQUE') unique00 ??= name;
    if (suffix == '20' && type == 'UNIQUE') unique20 ??= name;
    if (suffix == '00' && type == 'GROUP') group00 ??= name;
  }
  final name = unique00 ?? unique20;
  if (name == null && group00 == null && mac == null) return null;
  return NetbiosInfo(name: name, workgroup: group00, mac: mac);
}

/// Apakah keluaran `ping` menunjukkan balasan dari host.
bool pingSucceeded(String output) {
  return RegExp(r'\bTTL[=\s]\d+', caseSensitive: false).hasMatch(output);
}
