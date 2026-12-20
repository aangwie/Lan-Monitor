import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import '../models/network_interface_info.dart';

/// Jembatan ke kode native Android (Kotlin) lewat [MethodChannel].
///
/// Di platform lain (mis. saat unit test dijalankan di Windows) semua method
/// mengembalikan nilai kosong/netral sehingga logika Dart tetap bisa diuji.
class NativeBridge {
  const NativeBridge._();

  static const MethodChannel _channel =
      MethodChannel('id.aangwie.lanmonitor/native');

  static bool get isAndroid => Platform.isAndroid;

  static int _asInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  static String? _asString(dynamic value) {
    if (value == null) return null;
    final text = '$value'.trim();
    if (text.isEmpty || text == '<unknown ssid>') return null;
    return text;
  }

  /// Daftar antarmuka jaringan aktif dari ConnectivityManager/LinkProperties.
  static Future<List<NetworkInterfaceInfo>> networkInterfaces() async {
    if (!isAndroid) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('getNetworkInfo');
      if (raw == null) return const [];
      final result = <NetworkInterfaceInfo>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final ip = _asString(item['ip']);
        if (ip == null) continue;
        final dnsRaw = item['dns'];
        final dns = <String>[
          if (dnsRaw is List)
            for (final d in dnsRaw)
              if (_asString(d) != null) _asString(d)!,
        ];
        result.add(
          NetworkInterfaceInfo(
            alias: _asString(item['alias']) ?? 'Jaringan',
            description: _asString(item['description']) ?? '',
            ip: ip,
            prefixLength: _asInt(item['prefixLength'], 24).clamp(0, 32),
            gateway: _asString(item['gateway']),
            dnsServers: dns,
            profileName: _asString(item['profileName']),
          ),
        );
      }
      return result;
    } catch (_) {
      return const [];
    }
  }

  /// Status Wi-Fi aktif (SSID, sinyal, tipe radio, BSSID).
  static Future<WifiStatus?> wifiStatus() async {
    if (!isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getWifiStatus',
      );
      if (raw == null) return null;
      final ssid = _asString(raw['ssid']) ?? 'Wi-Fi';
      final signal = raw['signalPercent'] == null
          ? null
          : _asInt(raw['signalPercent'], 0).clamp(0, 100);
      return WifiStatus(
        ssid: ssid,
        signalPercent: signal,
        radioType: _asString(raw['radioType']),
        bssid: _asString(raw['bssid']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Tabel ARP dari `/proc/net/arp` (bila dapat dibaca di perangkat).
  static Future<Map<String, String>> arpTable() async {
    if (!isAndroid) return const {};
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getArpTable',
      );
      if (raw == null) return const {};
      return {
        for (final entry in raw.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return const {};
    }
  }

  /// Membuka URL di peramban bawaan Android.
  static Future<bool> openUrl(String url) async {
    if (!isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', {'url': url});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Folder data aplikasi dan folder ekspor di penyimpanan Android.
  static Future<({String dataDir, String exportDir})?> appDirs() async {
    if (!isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getAppDirs',
      );
      if (raw == null) return null;
      final dataDir = _asString(raw['dataDir']);
      if (dataDir == null) return null;
      return (
        dataDir: dataDir,
        exportDir: _asString(raw['exportDir']) ?? dataDir,
      );
    } catch (_) {
      return null;
    }
  }
}
