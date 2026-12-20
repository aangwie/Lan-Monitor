import '../models/port_catalog.dart';
import '../services/port_scan_service.dart';

/// Cuplikan hasil pemindaian terakhir satu host yang disimpan lokal.
class PortScanSnapshot {
  const PortScanSnapshot({
    required this.host,
    required this.finishedAt,
    required this.tcpPorts,
    required this.udpPorts,
    required this.openFindings,
  });

  final String host;
  final DateTime finishedAt;

  /// Port TCP yang diperiksa pada pemindaian ini.
  final List<int> tcpPorts;

  /// Port UDP yang diperiksa pada pemindaian ini.
  final List<int> udpPorts;

  /// Temuan yang terkonfirmasi terbuka/merespons (TCP terbuka + UDP membalas).
  final List<OpenPortFinding> openFindings;

  factory PortScanSnapshot.fromResult(PortScanResult result) => PortScanSnapshot(
        host: result.host,
        finishedAt: result.finishedAt,
        tcpPorts: List.unmodifiable(result.ports),
        udpPorts: List.unmodifiable(result.udpPorts),
        openFindings: List.unmodifiable(
          result.findings.where((f) => f.isConfirmedOpen),
        ),
      );

  bool hasProbed(PortProtocol protocol, int port) {
    if (protocol == PortProtocol.tcp) return tcpPorts.contains(port);
    return udpPorts.contains(port);
  }

  bool wasOpen(PortProtocol protocol, int port) => openFindings.any(
        (f) => f.protocol == protocol && f.port == port && f.isConfirmedOpen,
      );

  Map<String, dynamic> toJson() => {
        'host': host,
        'finishedAt': finishedAt.toIso8601String(),
        'tcpPorts': tcpPorts,
        'udpPorts': udpPorts,
        'openFindings': [for (final f in openFindings) f.toJson()],
      };

  static PortScanSnapshot? fromJson(Map<String, dynamic> json) {
    final host = json['host'];
    if (host is! String || host.trim().isEmpty) return null;
    final finishedAt = DateTime.tryParse(json['finishedAt'] as String? ?? '');
    if (finishedAt == null) return null;
    List<int> readPorts(Object? raw) => [
          if (raw is List)
            for (final item in raw)
              if (item is num) item.toInt(),
        ];
    final findings = <OpenPortFinding>[];
    final rawFindings = json['openFindings'];
    if (rawFindings is List) {
      for (final item in rawFindings) {
        if (item is Map) {
          final finding = OpenPortFinding.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (finding.isConfirmedOpen) findings.add(finding);
        }
      }
    }
    return PortScanSnapshot(
      host: host,
      finishedAt: finishedAt,
      tcpPorts: List.unmodifiable(readPorts(json['tcpPorts'])),
      udpPorts: List.unmodifiable(readPorts(json['udpPorts'])),
      openFindings: List.unmodifiable(findings),
    );
  }
}

/// Port berisiko yang sebelumnya terbuka dan sekarang sudah tertutup.
class ClosedPortChange {
  const ClosedPortChange({required this.finding, required this.previousRisk});

  final OpenPortFinding finding;
  final PortRisk previousRisk;
}

/// Perbandingan hasil scan saat ini dengan snapshot terakhir host yang sama.
class PortScanDiff {
  const PortScanDiff({
    this.previousFinishedAt,
    this.newOpen = const [],
    this.nowClosed = const [],
  });

  final DateTime? previousFinishedAt;

  /// Port yang sebelumnya diperiksa dan tertutup, lalu sekarang terbuka.
  final List<OpenPortFinding> newOpen;

  /// Port berisiko yang sebelumnya terbuka dan sekarang sudah tertutup.
  final List<ClosedPortChange> nowClosed;

  bool get isEmpty => newOpen.isEmpty && nowClosed.isEmpty;

  bool isNewOpen(OpenPortFinding finding) => newOpen.any(
        (f) => f.port == finding.port && f.protocol == finding.protocol,
      );

  static PortScanDiff compare({
    required PortScanSnapshot previous,
    required PortScanResult current,
  }) {
    final currentConfirmed =
        current.findings.where((f) => f.isConfirmedOpen).toList();
    final currentOpenKeys = {
      for (final f in currentConfirmed) '${f.protocol.name}:${f.port}',
    };
    final currentProbedKeys = <String>{
      for (final p in current.ports) 'tcp:$p',
      for (final p in current.udpPorts) 'udp:$p',
    };

    final newOpen = <OpenPortFinding>[];
    for (final finding in currentConfirmed) {
      if (previous.hasProbed(finding.protocol, finding.port) &&
          !previous.wasOpen(finding.protocol, finding.port)) {
        newOpen.add(finding);
      }
    }

    final nowClosed = <ClosedPortChange>[];
    for (final old in previous.openFindings) {
      if (!old.isConfirmedOpen) continue;
      if (old.security.risk.rank < PortRisk.medium.rank) continue;
      final key = '${old.protocol.name}:${old.port}';
      if (!currentProbedKeys.contains(key)) continue;
      if (currentOpenKeys.contains(key)) continue;
      nowClosed.add(
        ClosedPortChange(finding: old, previousRisk: old.security.risk),
      );
    }
    nowClosed.sort((a, b) {
      final byRisk = b.previousRisk.rank.compareTo(a.previousRisk.rank);
      if (byRisk != 0) return byRisk;
      final byPort = a.finding.port.compareTo(b.finding.port);
      if (byPort != 0) return byPort;
      return a.finding.protocol.index.compareTo(b.finding.protocol.index);
    });

    return PortScanDiff(
      previousFinishedAt: previous.finishedAt,
      newOpen: List.unmodifiable(newOpen),
      nowClosed: List.unmodifiable(nowClosed),
    );
  }
}
