/// Pilihan interval pemindaian otomatis (dalam detik; 0 = nonaktif).
const List<int> kIntervalOptions = [0, 15, 30, 60, 120, 300];

/// Pilihan batas waktu ping (ms).
const List<int> kPingTimeoutOptions = [300, 600, 1000, 1500];

const Object _unset = Object();

class ScanSettings {
  const ScanSettings({
    this.intervalSeconds = 30,
    this.pingTimeoutMs = 600,
    this.scanPorts = true,
    this.portTimeoutMs = 350,
    this.resolveNetbios = true,
    this.reverseDns = true,
    this.notifyNewDevices = true,
    this.subnetOverride,
    this.lastInterfaceAlias,
  });

  final int intervalSeconds;
  final int pingTimeoutMs;
  final bool scanPorts;
  final int portTimeoutMs;
  final bool resolveNetbios;
  final bool reverseDns;
  final bool notifyNewDevices;

  /// Override subnet manual, mis. "192.168.1.0/24". Null = otomatis.
  final String? subnetOverride;

  final String? lastInterfaceAlias;

  ScanSettings copyWith({
    int? intervalSeconds,
    int? pingTimeoutMs,
    bool? scanPorts,
    int? portTimeoutMs,
    bool? resolveNetbios,
    bool? reverseDns,
    bool? notifyNewDevices,
    Object? subnetOverride = _unset,
    Object? lastInterfaceAlias = _unset,
  }) {
    return ScanSettings(
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      pingTimeoutMs: pingTimeoutMs ?? this.pingTimeoutMs,
      scanPorts: scanPorts ?? this.scanPorts,
      portTimeoutMs: portTimeoutMs ?? this.portTimeoutMs,
      resolveNetbios: resolveNetbios ?? this.resolveNetbios,
      reverseDns: reverseDns ?? this.reverseDns,
      notifyNewDevices: notifyNewDevices ?? this.notifyNewDevices,
      subnetOverride: identical(subnetOverride, _unset)
          ? this.subnetOverride
          : subnetOverride as String?,
      lastInterfaceAlias: identical(lastInterfaceAlias, _unset)
          ? this.lastInterfaceAlias
          : lastInterfaceAlias as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'intervalSeconds': intervalSeconds,
        'pingTimeoutMs': pingTimeoutMs,
        'scanPorts': scanPorts,
        'portTimeoutMs': portTimeoutMs,
        'resolveNetbios': resolveNetbios,
        'reverseDns': reverseDns,
        'notifyNewDevices': notifyNewDevices,
        'subnetOverride': subnetOverride,
        'lastInterfaceAlias': lastInterfaceAlias,
      };

  factory ScanSettings.fromJson(Map<String, dynamic> json) {
    const defaults = ScanSettings();
    int readInt(String key, int fallback) {
      final v = json[key];
      return v is int && v >= 0 ? v : fallback;
    }

    bool readBool(String key, bool fallback) {
      final v = json[key];
      return v is bool ? v : fallback;
    }

    final subnet = json['subnetOverride'];
    final alias = json['lastInterfaceAlias'];
    return ScanSettings(
      intervalSeconds: readInt('intervalSeconds', defaults.intervalSeconds),
      pingTimeoutMs: readInt('pingTimeoutMs', defaults.pingTimeoutMs),
      scanPorts: readBool('scanPorts', defaults.scanPorts),
      portTimeoutMs: readInt('portTimeoutMs', defaults.portTimeoutMs),
      resolveNetbios: readBool('resolveNetbios', defaults.resolveNetbios),
      reverseDns: readBool('reverseDns', defaults.reverseDns),
      notifyNewDevices: readBool('notifyNewDevices', defaults.notifyNewDevices),
      subnetOverride:
          subnet is String && subnet.trim().isNotEmpty ? subnet.trim() : null,
      lastInterfaceAlias:
          alias is String && alias.isNotEmpty ? alias : null,
    );
  }
}
