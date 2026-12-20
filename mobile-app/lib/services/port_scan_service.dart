import 'dart:io' show Platform;

import '../models/port_catalog.dart';
import '../utils/pool.dart';
import 'dart_tls_inspector.dart';
import 'port_scanner.dart';
import 'tls_inspector.dart';
import 'udp_port_scanner.dart';

/// Protokol transport yang dipindai.
enum PortProtocol { tcp, udp }

/// Status teknis sebuah temuan port.
enum PortStatus {
  /// Port TCP menerima koneksi.
  open,

  /// Port UDP membalas paket probe dalam batas waktu.
  udpResponding,

  /// Port UDP tidak membalas (bisa terbuka tetapi terfilter, atau tidak aktif).
  udpNoResponse,
}

/// Satu temuan port beserta data teknis, nama layanan, dan analisis risikonya.
class OpenPortFinding {
  const OpenPortFinding({
    required this.port,
    required this.service,
    required this.security,
    this.protocol = PortProtocol.tcp,
    this.status = PortStatus.open,
    this.banner,
    this.latencyMs,
    this.tls,
  });

  final int port;
  final String service;
  final PortSecurity security;
  final PortProtocol protocol;
  final PortStatus status;

  /// Banner/versi layanan yang terdeteksi (bila ada).
  final String? banner;

  /// Waktu respons koneksi/probe dalam milidetik (bila terukur).
  final int? latencyMs;

  /// Hasil pengecekan TLS (khusus port TLS yang terbuka).
  final TlsInfo? tls;

  String get riskLabel => security.risk.label;

  String get protocolLabel => protocol == PortProtocol.tcp ? 'TCP' : 'UDP';

  bool get isConfirmedOpen =>
      status == PortStatus.open || status == PortStatus.udpResponding;

  String get statusLabel {
    switch (status) {
      case PortStatus.open:
        return 'Terbuka';
      case PortStatus.udpResponding:
        return 'Merespons';
      case PortStatus.udpNoResponse:
        return 'Tidak ada respons (terbuka/terfilter)';
    }
  }

  /// Judul potensi celah: dari rule bila ada, atau judul bawaan port.
  String get title {
    final custom = security.title?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    return 'Port $port · $service';
  }

  Map<String, dynamic> toJson() => {
        'port': port,
        'service': service,
        'protocol': protocol.name,
        'status': status.name,
        'risk': security.risk.name,
        if (security.title != null) 'title': security.title,
        'issue': security.issue,
        'advice': security.advice,
        'cves': security.cves,
        if (banner != null) 'banner': banner,
        if (latencyMs != null) 'latencyMs': latencyMs,
        if (tls != null) 'tls': tls!.toJson(),
      };

  factory OpenPortFinding.fromJson(Map<String, dynamic> json) {
    final port = (json['port'] as num?)?.toInt() ?? 0;
    final riskName = json['risk'] as String?;
    final risk = PortRisk.values.firstWhere(
      (r) => r.name == riskName,
      orElse: () => securityForPort(port).risk,
    );
    final protocolName = json['protocol'] as String?;
    final protocol = PortProtocol.values.firstWhere(
      (p) => p.name == protocolName,
      orElse: () => PortProtocol.tcp,
    );
    final statusName = json['status'] as String?;
    final status = PortStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => PortStatus.open,
    );
    final rawCves = json['cves'];
    final tlsRaw = json['tls'];
    return OpenPortFinding(
      port: port,
      service: json['service'] as String? ?? portServiceLabel(port),
      security: PortSecurity(
        risk: risk,
        title: json['title'] as String?,
        issue: json['issue'] as String? ?? securityForPort(port).issue,
        advice: json['advice'] as String? ?? securityForPort(port).advice,
        cves: [
          if (rawCves is List)
            for (final cve in rawCves)
              if (cve is String) cve,
        ],
      ),
      protocol: protocol,
      status: status,
      banner: json['banner'] as String?,
      latencyMs: (json['latencyMs'] as num?)?.toInt(),
      tls: tlsRaw is Map
          ? TlsInfo.fromJson(Map<String, dynamic>.from(tlsRaw))
          : null,
    );
  }
}

/// Hasil pemindaian port pada satu host.
class PortScanResult {
  PortScanResult({
    required this.host,
    required this.ports,
    required this.openPorts,
    required this.checkedCount,
    required this.startedAt,
    required this.finishedAt,
    this.cancelled = false,
    List<int> udpPorts = const [],
    List<OpenPortFinding>? tcpFindings,
    List<OpenPortFinding>? udpFindings,
  })  : udpPorts = List.unmodifiable(udpPorts),
        _tcpFindings = List.unmodifiable(
          tcpFindings ??
              [
                for (final port in openPorts)
                  OpenPortFinding(
                    port: port,
                    service: portServiceLabel(port),
                    security: securityForPort(port),
                  ),
              ],
        ),
        _udpFindings = List.unmodifiable(udpFindings ?? const []);

  final String host;

  /// Daftar port TCP yang diperiksa (sudah unik & terurut).
  final List<int> ports;

  /// Daftar port UDP penting yang diperiksa (bila opsi UDP aktif).
  final List<int> udpPorts;

  /// Daftar port TCP yang terbuka (terurut menaik).
  final List<int> openPorts;

  /// Jumlah probe yang selesai diperiksa (TCP + UDP; bisa kurang dari
  /// [totalCount] bila dibatalkan).
  final int checkedCount;

  final DateTime startedAt;
  final DateTime finishedAt;
  final bool cancelled;

  final List<OpenPortFinding> _tcpFindings;
  final List<OpenPortFinding> _udpFindings;

  int get scannedCount => checkedCount;
  int get totalCount => ports.length + udpPorts.length;
  int get openCount => openPorts.length;

  /// Jumlah temuan yang terkonfirmasi terbuka/m merespons (TCP terbuka +
  /// UDP yang membalas). Status UDP tanpa respons tidak ikut dihitung.
  int get confirmedOpenCount =>
      findings.where((f) => f.isConfirmedOpen).length;

  int get udpCheckedCount => _udpFindings.length;

  int get udpRespondingCount => _udpFindings
      .where((f) => f.status == PortStatus.udpResponding)
      .length;

  /// Semua temuan (TCP terbuka + hasil UDP) diurutkan dari risiko tertinggi.
  List<OpenPortFinding> get findings {
    final list = [..._tcpFindings, ..._udpFindings];
    list.sort((a, b) {
      final byRisk = b.security.risk.rank.compareTo(a.security.risk.rank);
      if (byRisk != 0) return byRisk;
      final byPort = a.port.compareTo(b.port);
      if (byPort != 0) return byPort;
      return a.protocol.index.compareTo(b.protocol.index);
    });
    return List.unmodifiable(list);
  }

  /// Potensi celah keamanan yang perlu perhatian (risiko sedang ke atas dan
  /// port terkonfirmasi terbuka/merespons).
  List<OpenPortFinding> get potentialVulnerabilities => findings
      .where(
        (f) =>
            f.isConfirmedOpen &&
            f.security.risk.rank >= PortRisk.medium.rank,
      )
      .toList(growable: false);

  /// Tingkat risiko tertinggi dari port yang terkonfirmasi terbuka.
  PortRisk? get highestRisk {
    PortRisk? highest;
    for (final f in findings) {
      if (!f.isConfirmedOpen) continue;
      if (highest == null || f.security.risk.rank > highest.rank) {
        highest = f.security.risk;
      }
    }
    return highest;
  }
}

/// Memindai sekumpulan port TCP (dan opsional port UDP penting) pada satu host
/// secara paralel dengan batas konkurensi, mengembalikan temuan beserta
/// banner, latency, status TLS, dan analisis risikonya.
class PortScanService {
  const PortScanService({
    this.portScanner = const PortScanner(),
    this.udpScanner = const UdpPortScanner(),
    this.tlsInspector,
    this.enableTlsCheck = true,
  });

  final PortScanner portScanner;
  final UdpPortScanner udpScanner;

  /// Opsional untuk pengujian; default memakai [PowerShellTlsInspector] bila
  /// [portScanner] adalah scanner nyata.
  final TlsInspector? tlsInspector;
  final bool enableTlsCheck;

  TlsInspector? _resolveTlsInspector() {
    if (!enableTlsCheck) return null;
    final injected = tlsInspector;
    if (injected != null) return injected;
    if (portScanner.runtimeType == PortScanner) {
      if (Platform.isAndroid) return const DartTlsInspector();
      return const PowerShellTlsInspector();
    }
    return null;
  }

  Future<PortScanResult> scan({
    required String host,
    required List<int> ports,
    List<int> udpPorts = const [],
    Duration timeout = const Duration(milliseconds: 350),
    int concurrency = 64,
    void Function(int done, int total, List<int> openPorts)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final target = host.trim();
    if (target.isEmpty) {
      throw ArgumentError('Host tidak boleh kosong.');
    }
    final uniquePorts = ports.toSet().toList()..sort();
    final uniqueUdpPorts = udpPorts.toSet().toList()..sort();
    final totalProbes = uniquePorts.length + uniqueUdpPorts.length;
    final startedAt = DateTime.now();
    final tcpFindings = <OpenPortFinding>[];
    final udpFindings = <OpenPortFinding>[];
    final progressOpen = <int>{};
    var done = 0;

    bool cancelled() => isCancelled?.call() ?? false;

    void report() {
      final open = progressOpen.toList()..sort();
      onProgress?.call(done, totalProbes, List.unmodifiable(open));
    }

    report();

    await runPool<int>(
      uniquePorts,
      concurrency,
      (port, _) async {
        if (cancelled()) return;
        PortProbeResult probe;
        try {
          probe = await portScanner.probe(
            target,
            port,
            timeout: timeout,
            isCancelled: isCancelled,
          );
        } catch (_) {
          probe = const PortProbeResult(open: false);
        }
        if (cancelled()) return;
        done++;
        if (probe.open) {
          var security = securityForPort(port);
          TlsInfo? tls;
          if (kTlsPorts.contains(port)) {
            final inspector = _resolveTlsInspector();
            if (inspector != null && !cancelled()) {
              try {
                tls = await inspector.inspect(target, port);
              } catch (_) {
                tls = null;
              }
              if (tls != null) {
                security = _securityWithTls(port, security, tls);
              }
            }
          }
          if (cancelled()) return;
          tcpFindings.add(
            OpenPortFinding(
              port: port,
              service: portServiceLabel(port),
              security: security,
              protocol: PortProtocol.tcp,
              status: PortStatus.open,
              banner: _normalizeBanner(probe.banner),
              latencyMs: probe.latencyMs,
              tls: tls,
            ),
          );
          progressOpen.add(port);
        }
        if (probe.open ||
            done == uniquePorts.length ||
            done == totalProbes ||
            done % 8 == 0) {
          report();
        }
      },
      isCancelled: isCancelled,
    );

    if (!cancelled() && uniqueUdpPorts.isNotEmpty) {
      final udpTimeout = Duration(
        milliseconds: timeout.inMilliseconds.clamp(600, 1500),
      );
      await runPool<int>(
        uniqueUdpPorts,
        4,
        (port, _) async {
          if (cancelled()) return;
          UdpProbeResult probe;
          try {
            probe = await udpScanner.probe(
              target,
              port,
              timeout: udpTimeout,
              isCancelled: isCancelled,
            );
          } catch (_) {
            probe = const UdpProbeResult(responding: false);
          }
          if (cancelled()) return;
          done++;
          final service = portServiceLabel(port);
          if (probe.responding) {
            udpFindings.add(
              OpenPortFinding(
                port: port,
                service: service,
                security: securityForPort(port),
                protocol: PortProtocol.udp,
                status: PortStatus.udpResponding,
                banner: _normalizeBanner(probe.banner),
                latencyMs: probe.latencyMs,
              ),
            );
            progressOpen.add(port);
          } else {
            udpFindings.add(
              OpenPortFinding(
                port: port,
                service: service,
                security: PortSecurity(
                  risk: PortRisk.low,
                  title: 'Port UDP $port Tidak Merespons',
                  issue:
                      'Tidak ada balasan dalam batas waktu. Port UDP bisa saja '
                      'terbuka tetapi terfilter firewall, atau layanan sedang '
                      'tidak aktif.',
                  advice:
                      'Verifikasi manual bila layanan UDP ini seharusnya '
                      'berjalan, lalu batasi aksesnya ke LAN tepercaya.',
                ),
                protocol: PortProtocol.udp,
                status: PortStatus.udpNoResponse,
              ),
            );
          }
          report();
        },
        isCancelled: isCancelled,
      );
    }

    final wasCancelled = cancelled();
    final openPorts = [
      for (final f in tcpFindings)
        if (f.status == PortStatus.open) f.port,
    ]..sort();
    tcpFindings.sort((a, b) => a.port.compareTo(b.port));
    udpFindings.sort((a, b) => a.port.compareTo(b.port));

    return PortScanResult(
      host: target,
      ports: List.unmodifiable(uniquePorts),
      udpPorts: List.unmodifiable(uniqueUdpPorts),
      openPorts: List.unmodifiable(openPorts),
      checkedCount: done > totalProbes ? totalProbes : done,
      startedAt: startedAt,
      finishedAt: DateTime.now(),
      cancelled: wasCancelled,
      tcpFindings: tcpFindings,
      udpFindings: udpFindings,
    );
  }

  static String? _normalizeBanner(String? banner) {
    final trimmed = banner?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  static PortRisk _maxRisk(PortRisk a, PortRisk b) =>
      a.rank >= b.rank ? a : b;

  static PortSecurity _securityWithTls(
    int port,
    PortSecurity base,
    TlsInfo tls,
  ) {
    if (!tls.hasWeakConfiguration) return base;
    final issues = <String>[];
    final advices = <String>[];
    var risk = base.risk;

    if (tls.hasLegacyProtocol) {
      risk = _maxRisk(risk, PortRisk.high);
      final list = tls.legacyProtocols.join(', ');
      issues.add(
        'Server masih menerima negosiasi protokol TLS lama ($list). '
        'Protokol ini rentan terhadap serangan downgrade dan penurunan '
        'kekuatan enkripsi.',
      );
      advices.add(
        'Nonaktifkan $list dan izinkan hanya TLS 1.2/1.3 pada layanan HTTPS.',
      );
    }

    if (tls.certificateExpired == true) {
      risk = _maxRisk(risk, PortRisk.medium);
      final notAfter = tls.certificateNotAfter;
      final since = notAfter == null ? '' : ' sejak ${_formatDate(notAfter)}';
      issues.add(
        'Sertifikat TLS sudah kedaluwarsa$since. Klien tidak dapat '
        'memverifikasi identitas server dan rawan terkena peringatan atau '
        'serangan man-in-the-middle.',
      );
      advices.add(
        'Perbarui sertifikat TLS dengan sertifikat yang masih berlaku.',
      );
    }

    if (issues.isEmpty) return base;
    return PortSecurity(
      risk: risk,
      title: 'Konfigurasi TLS Tidak Aman (Port $port)',
      issue: issues.join(' '),
      advice: '${base.advice} ${advices.join(' ')}',
      cves: base.cves,
    );
  }

  static String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year}';
  }
}
