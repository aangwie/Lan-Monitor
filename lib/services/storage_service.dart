import 'dart:convert';
import 'dart:io';

import '../models/device.dart';
import '../models/port_catalog.dart';
import '../models/port_scan_history.dart';
import '../models/router_settings.dart';
import '../models/scan_settings.dart';
import '../utils/formatters.dart';

/// Penyimpanan lokal (JSON) untuk daftar perangkat, pengaturan, dan ekspor CSV.
class StorageService {
  StorageService(this.directory, {this.exportDirectory});

  final Directory directory;
  final Directory? exportDirectory;

  /// Lokasi bawaan: %APPDATA%\LANMonitor (Windows) atau ~/.lanmonitor.
  factory StorageService.defaultLocation() {
    final env = Platform.environment;
    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return StorageService(Directory('$appData${Platform.pathSeparator}LANMonitor'));
      }
    }
    final home = env['HOME'] ?? env['USERPROFILE'] ?? Directory.current.path;
    return StorageService(Directory('$home${Platform.pathSeparator}.lanmonitor'));
  }

  String get dataPath => directory.path;

  File get _devicesFile => File('${directory.path}${Platform.pathSeparator}devices.json');
  File get _settingsFile => File('${directory.path}${Platform.pathSeparator}settings.json');
  File get _routerFile => File('${directory.path}${Platform.pathSeparator}router.json');
  File get _portScanHistoryFile =>
      File('${directory.path}${Platform.pathSeparator}port_scan_history.json');

  Future<List<Device>> loadDevices() async {
    try {
      if (!await _devicesFile.exists()) return [];
      final decoded = jsonDecode(await _devicesFile.readAsString());
      if (decoded is! Map) return [];
      final raw = decoded['devices'];
      if (raw is! List) return [];
      final devices = <Device>[];
      for (final item in raw) {
        if (item is Map) {
          final device = Device.fromJson(Map<String, dynamic>.from(item));
          if (device != null) devices.add(device);
        }
      }
      return devices;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveDevices(List<Device> devices) async {
    await directory.create(recursive: true);
    final payload = {
      'version': 1,
      'savedAt': DateTime.now().toIso8601String(),
      'devices': [for (final d in devices) d.toJson()],
    };
    await _devicesFile.writeAsString(jsonEncode(payload));
  }

  Future<ScanSettings> loadSettings() async {
    try {
      if (!await _settingsFile.exists()) return const ScanSettings();
      final decoded = jsonDecode(await _settingsFile.readAsString());
      if (decoded is! Map) return const ScanSettings();
      return ScanSettings.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return const ScanSettings();
    }
  }

  Future<void> saveSettings(ScanSettings settings) async {
    await directory.create(recursive: true);
    await _settingsFile.writeAsString(jsonEncode(settings.toJson()));
  }

  /// Memuat akun admin router yang tersimpan (bila ada).
  Future<RouterSettings> loadRouterSettings() async {
    try {
      if (!await _routerFile.exists()) return const RouterSettings();
      final decoded = jsonDecode(await _routerFile.readAsString());
      if (decoded is! Map) return const RouterSettings();
      final settings =
          RouterSettings.fromJson(Map<String, dynamic>.from(decoded));
      if (!settings.rememberPassword) {
        return RouterSettings(
          username: settings.username,
          password: '',
          rememberPassword: false,
        );
      }
      return settings;
    } catch (_) {
      return const RouterSettings();
    }
  }

  /// Menyimpan akun admin router. Kata sandi hanya ditulis bila
  /// [RouterSettings.rememberPassword] bernilai true.
  Future<void> saveRouterSettings(RouterSettings settings) async {
    await directory.create(recursive: true);
    final payload = settings.rememberPassword
        ? settings
        : RouterSettings(
            username: settings.username,
            password: '',
            rememberPassword: false,
          );
    await _routerFile.writeAsString(jsonEncode(payload.toJson()));
  }

  /// Memuat snapshot hasil scan port terakhir untuk [host] (null bila belum ada).
  ///
  /// Sengaja sinkron dan toleran galat: berkasnya kecil dan dipanggil tepat
  /// sebelum/sesudah scan agar baseline UI selalu konsisten.
  PortScanSnapshot? loadPortScanSnapshot(String host) {
    try {
      if (!_portScanHistoryFile.existsSync()) return null;
      final decoded = jsonDecode(_portScanHistoryFile.readAsStringSync());
      if (decoded is! Map) return null;
      final hosts = decoded['hosts'];
      if (hosts is! Map) return null;
      final raw = hosts[host.trim()];
      if (raw is! Map) return null;
      return PortScanSnapshot.fromJson(Map<String, dynamic>.from(raw));
    } catch (_) {
      return null;
    }
  }

  /// Menyimpan snapshot hasil scan port terakhir untuk satu host.
  void savePortScanSnapshot(PortScanSnapshot snapshot) {
    try {
      directory.createSync(recursive: true);
      var hosts = <String, dynamic>{};
      if (_portScanHistoryFile.existsSync()) {
        try {
          final decoded = jsonDecode(_portScanHistoryFile.readAsStringSync());
          if (decoded is Map && decoded['hosts'] is Map) {
            hosts = Map<String, dynamic>.from(decoded['hosts'] as Map);
          }
        } catch (_) {
          hosts = <String, dynamic>{};
        }
      }
      hosts[snapshot.host.trim()] = snapshot.toJson();
      if (hosts.length > 200) {
        final entries = hosts.entries.toList()
          ..sort((a, b) {
            final aTime = _snapshotTime(a.value);
            final bTime = _snapshotTime(b.value);
            return aTime.compareTo(bTime);
          });
        hosts = {
          for (final entry in entries.skip(entries.length - 200))
            entry.key: entry.value,
        };
      }
      final payload = {
        'version': 1,
        'updatedAt': DateTime.now().toIso8601String(),
        'hosts': hosts,
      };
      _portScanHistoryFile.writeAsStringSync(
        jsonEncode(payload),
        encoding: utf8,
        flush: true,
      );
    } catch (_) {
      // Riwayat bersifat tambahan; kegagalan menulis tidak boleh memutus scan.
    }
  }

  static DateTime _snapshotTime(Object? raw) {
    if (raw is Map) {
      return DateTime.tryParse(raw['finishedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  Directory _resolveExportDirectory() {
    final override = Platform.environment['LANMONITOR_EXPORT_DIR'];
    if (exportDirectory != null) return exportDirectory!;
    if (override != null && override.isNotEmpty) return Directory(override);
    if (Platform.isWindows) {
      final profile = Platform.environment['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        return Directory('$profile${Platform.pathSeparator}Documents${Platform.pathSeparator}LAN Monitor');
      }
      return Directory('${directory.path}${Platform.pathSeparator}exports');
    }
    final home = Platform.environment['HOME'] ?? directory.path;
    return Directory('$home${Platform.pathSeparator}LAN Monitor');
  }

  /// Menulis laporan Port Scanner (Markdown/HTML) ke folder ekspor dan
  /// mengembalikan path berkasnya.
  Future<String> exportPortScanReport({
    required String host,
    required String extension,
    required String content,
  }) async {
    final now = DateTime.now();
    final targetDir = _resolveExportDirectory();
    await targetDir.create(recursive: true);
    final stamp = '${now.year}${_two(now.month)}${_two(now.day)}_${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
    final safeHost = host.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final ext = extension.toLowerCase() == 'html' ? 'html' : 'md';
    final file = File(
      '${targetDir.path}${Platform.pathSeparator}laporan_port_${safeHost}_$stamp.$ext',
    );
    await file.writeAsString(content, encoding: utf8, flush: true);
    return file.path;
  }

  /// Menulis daftar perangkat ke berkas CSV dan mengembalikan path-nya.
  Future<String> exportCsv(List<Device> devices) async {
    final now = DateTime.now();
    final targetDir = _resolveExportDirectory();
    await targetDir.create(recursive: true);
    final stamp = '${now.year}${_two(now.month)}${_two(now.day)}_${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
    final file = File('${targetDir.path}${Platform.pathSeparator}perangkat_$stamp.csv');

    final buffer = StringBuffer()
      ..writeln('sep=;')
      ..writeln(
        'Nama;Hostname;IP;MAC;Vendor;Tipe;Status;Port Terbuka;Layanan;Pertama Terlihat;Terakhir Terlihat;Jaringan',
      );
    for (final d in devices) {
      final services = d.openPorts
          .map((p) => serviceForPort(p) == null ? '$p' : '$p ${serviceForPort(p)}')
          .join(', ');
      final row = [
        d.displayName,
        d.hostname ?? '',
        d.ip,
        d.mac ?? '',
        d.vendor ?? '',
        d.kind.label,
        d.online ? 'Online' : 'Offline',
        d.openPorts.join(' '),
        services,
        formatDateTime(d.firstSeen),
        formatDateTime(d.lastSeen),
        d.network,
      ].map(csvEscape).join(';');
      buffer.writeln(row);
    }
    await file.writeAsString(buffer.toString(), encoding: utf8, flush: true);
    return file.path;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}
