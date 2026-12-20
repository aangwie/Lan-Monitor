import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/models/port_catalog.dart';
import 'package:lanmonitor/models/port_scan_history.dart';
import 'package:lanmonitor/services/platform_shell.dart';
import 'package:lanmonitor/services/port_hardening.dart';
import 'package:lanmonitor/services/port_scan_service.dart';
import 'package:lanmonitor/services/port_scanner.dart';
import 'package:lanmonitor/services/storage_service.dart';
import 'package:lanmonitor/services/tls_inspector.dart';
import 'package:lanmonitor/services/udp_port_scanner.dart';
import 'package:lanmonitor/utils/port_scan_report.dart';

import 'fakes.dart';

class BannerPortScanner extends PortScanner {
  BannerPortScanner(this.byPort);

  final Map<int, PortProbeResult> byPort;

  @override
  Future<PortProbeResult> probe(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 350),
    Duration bannerTimeout = const Duration(milliseconds: 320),
    bool Function()? isCancelled,
  }) async =>
      byPort[port] ?? const PortProbeResult(open: false);
}

class FakeUdpScanner extends UdpPortScanner {
  FakeUdpScanner(this.byPort);

  final Map<int, UdpProbeResult> byPort;

  @override
  Future<UdpProbeResult> probe(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 600),
    bool Function()? isCancelled,
  }) async =>
      byPort[port] ?? const UdpProbeResult(responding: false);
}

class FakeTlsInspector implements TlsInspector {
  FakeTlsInspector(this.info);

  final TlsInfo? info;
  final List<String> inspected = [];

  @override
  Future<TlsInfo?> inspect(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    inspected.add('$host:$port');
    return info;
  }
}

PortScanResult _result({
  String host = '192.168.1.10',
  required List<int> ports,
  required List<int> open,
  DateTime? at,
  List<int> udpPorts = const [],
  List<OpenPortFinding>? udpFindings,
}) {
  final time = at ?? DateTime(2026, 1, 1, 10);
  return PortScanResult(
    host: host,
    ports: ports,
    openPorts: open,
    checkedCount: ports.length + udpPorts.length,
    startedAt: time,
    finishedAt: time.add(const Duration(seconds: 2)),
    udpPorts: udpPorts,
    udpFindings: udpFindings,
  );
}

void main() {
  group('preset Layanan dan Resiko Tinggi & UDP penting', () {
    test('semua port preset > 1024, unik, dan punya rule keamanan', () {
      final ports = kHighRiskServicePorts.map((info) => info.port).toList();
      expect(ports.toSet().length, ports.length);
      expect(
        ports,
        containsAll([3389, 5900, 8080, 8443, 8291, 3306, 5432, 1433, 6379,
          5000, 1883, 554]),
      );
      for (final port in ports) {
        // 554 (RTSP) secara teknis < 1024, tetapi diminta eksplisit masuk
        // preset layanan berisiko tinggi.
        expect(port > 1024 || port == 554, isTrue, reason: 'port $port');
        expect(kPortSecurity.containsKey(port), isTrue, reason: 'port $port');
        expect(serviceForPort(port), isNot('Port $port'));
        expect(kPortSecurity[port]!.title?.trim(), isNotEmpty);
      }
      expect(securityForPort(8291).cves, contains('CVE-2018-14847'));
    });

    test('daftar UDP penting berisi 53, 137, 161, 1900', () {
      expect(
        kImportantUdpPorts.map((info) => info.port).toList(),
        [53, 137, 161, 1900],
      );
      for (final info in kImportantUdpPorts) {
        expect(kPortSecurity.containsKey(info.port), isTrue);
        expect(serviceForPort(info.port), info.service);
      }
    });

    test('referensi CVE terpasang pada rule utama', () {
      expect(securityForPort(445).cves, contains('CVE-2017-0144'));
      expect(securityForPort(445).cves, contains('CVE-2020-0796'));
      expect(securityForPort(3389).cves, contains('CVE-2019-0708'));
      expect(securityForPort(139).cves, contains('CVE-2017-0144'));
      expect(securityForPort(135).cves, contains('CVE-2003-0352'));
    });
  });

  group('probe TCP: banner & latency', () {
    test('parseBanner HTTP mengambil header Server & X-Powered-By', () {
      final bytes = latin1.encode(
        'HTTP/1.1 200 OK\r\n'
        'Server: nginx/1.24.0\r\n'
        'X-Powered-By: PHP/8.2\r\n'
        '\r\n',
      );
      expect(PortScanner.parseBanner(80, bytes), 'nginx/1.24.0 · PHP/8.2');
      final statusOnly = latin1.encode('HTTP/1.1 403 Forbidden\r\n\r\n');
      expect(PortScanner.parseBanner(8080, statusOnly), 'HTTP/1.1 403 Forbidden');
    });

    test('parseBanner SSH, Redis, MySQL, dan data kosong', () {
      expect(
        PortScanner.parseBanner(
          22,
          utf8.encode('SSH-2.0-OpenSSH_9.6p1 Ubuntu\r\n'),
        ),
        'SSH-2.0-OpenSSH_9.6p1 Ubuntu',
      );
      expect(
        PortScanner.parseBanner(
          6379,
          utf8.encode('\$5\r\nredis\r\nredis_version:7.2.4\r\n'),
        ),
        'Redis 7.2.4',
      );
      expect(
        PortScanner.parseBanner(6379, utf8.encode('-NOAUTH Authentication required.\r\n')),
        'NOAUTH (perlu autentikasi)',
      );
      final mysql = <int>[
        3, 0, 0, 0, 10, ...'8.0.36'.codeUnits, 0,
      ];
      expect(PortScanner.parseBanner(3306, mysql), '8.0.36');
      expect(PortScanner.parseBanner(22, const []), isNull);
    });

    test('probe nyata mengukur latency & berhenti cepat saat dibatalkan',
        () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = <Socket>[];
      server.listen(accepted.add);
      var cancelled = false;
      Timer? timer;
      try {
        timer = Timer(const Duration(milliseconds: 80), () => cancelled = true);
        final stopwatch = Stopwatch()..start();
        final result = await const PortScanner().probe(
          '127.0.0.1',
          server.port,
          timeout: const Duration(seconds: 3),
          bannerTimeout: const Duration(seconds: 5),
          isCancelled: () => cancelled,
        );
        stopwatch.stop();
        expect(result.open, isTrue);
        expect(result.latencyMs, isNotNull);
        expect(result.banner, isNull);
        expect(stopwatch.elapsedMilliseconds, lessThan(1500));
      } finally {
        timer?.cancel();
        for (final socket in accepted) {
          socket.destroy();
        }
        await server.close();
      }
    });
  });

  group('probe UDP penting', () {
    test('paket probe protokol standar terbentuk untuk 53/137/161/1900', () {
      final dns = buildUdpProbe(53);
      expect(dns.sublist(0, 2), [0x4C, 0x4D]);
      expect(dns.length, greaterThan(12));
      expect(buildUdpProbe(137), isNotEmpty);
      expect(buildUdpProbe(161).first, 0x30);
      expect(
        utf8.decode(buildUdpProbe(1900)),
        contains('M-SEARCH * HTTP/1.1'),
      );
      expect(buildUdpProbe(9999), isEmpty);
    });
  });

  group('PortScanService dengan banner, TLS, dan UDP', () {
    test('menggabungkan temuan TCP + UDP dan mengeskalasi risiko TLS',
        () async {
      final scanner = BannerPortScanner({
        22: const PortProbeResult(
          open: true,
          latencyMs: 12,
          banner: 'SSH-2.0-OpenSSH_9.6',
        ),
        80: const PortProbeResult(
          open: true,
          latencyMs: 5,
          banner: 'nginx/1.24.0',
        ),
        445: const PortProbeResult(open: true, latencyMs: 3),
        8443: const PortProbeResult(open: true, latencyMs: 30),
      });
      final udp = FakeUdpScanner({
        53: const UdpProbeResult(
          responding: true,
          latencyMs: 8,
          banner: 'Respons DNS (rcode 0, 1 jawaban)',
        ),
        137: const UdpProbeResult(
          responding: true,
          latencyMs: 9,
          banner: 'Respons NetBIOS (NBSTAT)',
        ),
      });
      final tls = FakeTlsInspector(
        TlsInfo(
          legacyProtocols: const ['TLS 1.0', 'TLS 1.1'],
          negotiatedProtocol: 'TLS 1.2',
          certificateExpired: true,
          certificateNotAfter: DateTime.utc(2020, 1, 1),
        ),
      );
      final service = PortScanService(
        portScanner: scanner,
        udpScanner: udp,
        tlsInspector: tls,
      );
      final progress = <int>[];

      final result = await service.scan(
        host: '192.168.1.10',
        ports: [22, 80, 445, 8443, 9999],
        udpPorts: [53, 137, 161, 1900],
        onProgress: (done, total, open) {
          progress.add(done);
        },
      );

      expect(result.cancelled, isFalse);
      expect(result.checkedCount, 9);
      expect(result.totalCount, 9);
      expect(result.openPorts, [22, 80, 445, 8443]);
      expect(result.udpPorts, [53, 137, 161, 1900]);
      expect(result.udpCheckedCount, 4);
      expect(result.udpRespondingCount, 2);
      expect(result.confirmedOpenCount, 6);
      expect(tls.inspected, ['192.168.1.10:8443']);
      expect(progress.last, 9);

      OpenPortFinding byPort(int port, {PortProtocol? protocol}) =>
          result.findings.firstWhere(
            (f) => f.port == port && (protocol == null || f.protocol == protocol),
          );

      final ssh = byPort(22);
      expect(ssh.protocolLabel, 'TCP');
      expect(ssh.banner, 'SSH-2.0-OpenSSH_9.6');
      expect(ssh.latencyMs, 12);
      expect(ssh.title, 'Port 22 · SSH');

      final https = byPort(8443);
      expect(https.security.risk, PortRisk.high);
      expect(https.security.title, contains('TLS'));
      expect(https.security.issue, contains('TLS 1.0, TLS 1.1'));
      expect(https.security.issue, contains('kedaluwarsa'));
      expect(https.security.advice, contains('Nonaktifkan TLS 1.0'));

      final dns = byPort(53, protocol: PortProtocol.udp);
      expect(dns.status, PortStatus.udpResponding);
      expect(dns.statusLabel, 'Merespons');
      expect(dns.banner, contains('Respons DNS'));
      expect(dns.isConfirmedOpen, isTrue);

      final snmp = byPort(161, protocol: PortProtocol.udp);
      expect(snmp.status, PortStatus.udpNoResponse);
      expect(snmp.statusLabel, 'Tidak ada respons (terbuka/terfilter)');
      expect(snmp.isConfirmedOpen, isFalse);
      expect(snmp.security.risk, PortRisk.low);

      // UDP tanpa respons tidak dihitung sebagai potensi celah.
      expect(
        result.potentialVulnerabilities.any(
          (f) => f.protocol == PortProtocol.udp && f.port == 161,
        ),
        isFalse,
      );
      expect(
        result.potentialVulnerabilities.any(
          (f) => f.protocol == PortProtocol.udp && f.port == 53,
        ),
        isTrue,
      );
      expect(result.highestRisk, PortRisk.critical);

      // Serialisasi temuan untuk riwayat tetap lengkap.
      final roundTrip = OpenPortFinding.fromJson(https.toJson());
      expect(roundTrip.port, 8443);
      expect(roundTrip.protocol, PortProtocol.tcp);
      expect(roundTrip.banner, isNull);
      expect(roundTrip.tls!.legacyProtocols, ['TLS 1.0', 'TLS 1.1']);
      expect(roundTrip.security.title, https.security.title);
    });
  });

  group('TLS inspector', () {
    test('parseOutput membaca protokol lama, sertifikat, dan error', () {
      final info = PowerShellTlsInspector.parseOutput(
        const ShellResult(
          0,
          'DEFAULT|Tls12|2030-01-01T00:00:00.0000000Z|None|CN=example.local|CN=CA\n'
              'LEGACY|SSLv3|False\n'
              'LEGACY|TLS 1.0|True\n'
              'LEGACY|TLS 1.1|False\n',
          '',
        ),
      )!;
      expect(info.negotiatedProtocol, 'TLS 1.2');
      expect(info.legacyProtocols, ['TLS 1.0']);
      expect(info.hasLegacyProtocol, isTrue);
      expect(info.hasWeakConfiguration, isTrue);
      expect(info.certificateExpired, isFalse);
      expect(info.certificateTrusted, isTrue);
      expect(info.certificateSubject, 'CN=example.local');
      expect(info.certificateStatusLabel, 'Valid');

      final expired = PowerShellTlsInspector.parseOutput(
        const ShellResult(
          0,
          'DEFAULT|Tls13|2020-01-01T00:00:00.0000000Z|RemoteCertificateChainErrors|CN=old|CN=CA\n'
              'LEGACY|TLS 1.0|False\n',
          '',
        ),
      )!;
      expect(expired.certificateExpired, isTrue);
      expect(expired.certificateTrusted, isFalse);
      expect(expired.hasWeakConfiguration, isTrue);
      expect(expired.certificateStatusLabel, 'Kedaluwarsa');

      final clean = PowerShellTlsInspector.parseOutput(
        const ShellResult(
          0,
          'DEFAULT|Tls13|2031-05-05T00:00:00.0000000Z|None|CN=ok|CN=CA\n',
          '',
        ),
      )!;
      expect(clean.hasWeakConfiguration, isFalse);
      expect(clean.hasLegacyProtocol, isFalse);

      final failed = PowerShellTlsInspector.parseOutput(
        const ShellResult(1, 'ERROR|connect-timeout', ''),
      )!;
      expect(failed.error, contains('connect-timeout'));
      expect(failed.certificateExpired, isNull);

      final timeout = PowerShellTlsInspector.parseOutput(
        const ShellResult(-1, '', ''),
      )!;
      expect(timeout.error, contains('batas waktu'));
    });

    test('PowerShellTlsInspector memanggil runner dan mem-parsing hasil',
        () async {
      final runner = FakeProcessRunner(
        (exe, args) => const ShellResult(
          0,
          'DEFAULT|Tls12|2030-01-01T00:00:00.0000000Z|None|CN=host|CN=CA\n'
              'LEGACY|TLS 1.0|True\n',
          '',
        ),
      );
      final info = await PowerShellTlsInspector(runner: runner)
          .inspect("192.168.1.10'", 443);
      expect(info!.legacyProtocols, ['TLS 1.0']);
      expect(runner.calls.single.first, 'powershell.exe');
      expect(runner.calls.single.join(' '), contains("192.168.1.10''"));
    });
  });

  group('riwayat & perbandingan scan', () {
    test('PortScanDiff menandai Baru Terbuka dan Sudah Ditutup', () {
      final previous = PortScanSnapshot.fromResult(
        _result(
          ports: [22, 23, 80, 445, 9999],
          open: [23, 445],
          at: DateTime(2026, 1, 1, 10),
        ),
      );
      final current = _result(
        ports: [22, 23, 80, 445, 8080, 9999],
        open: [80, 445, 8080],
        at: DateTime(2026, 1, 2, 10),
      );

      final diff = PortScanDiff.compare(previous: previous, current: current);
      expect(diff.previousFinishedAt, DateTime(2026, 1, 1, 10, 0, 2));
      expect(diff.newOpen.map((f) => f.port), [80]);
      expect(diff.nowClosed.map((c) => c.finding.port), [23]);
      expect(diff.nowClosed.single.previousRisk, PortRisk.critical);
      expect(diff.isEmpty, isFalse);
      expect(diff.isNewOpen(current.findings.firstWhere((f) => f.port == 80)),
          isTrue);
      expect(diff.isNewOpen(current.findings.firstWhere((f) => f.port == 445)),
          isFalse);

      // Port baru yang belum pernah diperiksa sebelumnya bukan "Baru Terbuka".
      expect(diff.newOpen.any((f) => f.port == 8080), isFalse);
    });

    test('Port UDP yang sebelumnya merespons lalu diam ditandai Sudah Ditutup',
        () {
      final previous = PortScanSnapshot.fromResult(
        _result(
          ports: [80],
          open: [],
          udpPorts: [53, 161],
          udpFindings: const [
            OpenPortFinding(
              port: 53,
              service: 'DNS',
              security: PortSecurity(
                risk: PortRisk.medium,
                issue: 'x',
                advice: 'y',
              ),
              protocol: PortProtocol.udp,
              status: PortStatus.udpResponding,
            ),
            OpenPortFinding(
              port: 161,
              service: 'SNMP',
              security: PortSecurity(
                risk: PortRisk.high,
                issue: 'x',
                advice: 'y',
              ),
              protocol: PortProtocol.udp,
              status: PortStatus.udpResponding,
            ),
          ],
        ),
      );
      final current = _result(
        ports: [80],
        open: [],
        udpPorts: [53, 161],
        udpFindings: const [
          OpenPortFinding(
            port: 53,
            service: 'DNS',
            security: PortSecurity(risk: PortRisk.low, issue: 'x', advice: 'y'),
            protocol: PortProtocol.udp,
            status: PortStatus.udpNoResponse,
          ),
          OpenPortFinding(
            port: 161,
            service: 'SNMP',
            security: PortSecurity(risk: PortRisk.low, issue: 'x', advice: 'y'),
            protocol: PortProtocol.udp,
            status: PortStatus.udpNoResponse,
          ),
        ],
      );
      final diff = PortScanDiff.compare(previous: previous, current: current);
      expect(diff.newOpen, isEmpty);
      expect(
        diff.nowClosed.map((c) => '${c.finding.protocol.name}:${c.finding.port}'),
        ['udp:161', 'udp:53'],
      );
    });

    test('StorageService menyimpan & memuat snapshot per IP dengan aman', () {
      final dir = Directory.systemTemp.createTempSync('lanmonitor_history_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = StorageService(dir);
      expect(storage.loadPortScanSnapshot('192.168.1.10'), isNull);

      final snapshot = PortScanSnapshot.fromResult(
        _result(
          ports: [22, 80, 445],
          open: [23, 445],
          at: DateTime(2026, 2, 3, 4, 5, 6),
        ),
      );
      storage.savePortScanSnapshot(snapshot);
      storage.savePortScanSnapshot(
        PortScanSnapshot.fromResult(
          _result(
            host: '192.168.1.20',
            ports: [80],
            open: [80],
            at: DateTime(2026, 2, 3, 4, 5, 7),
          ),
        ),
      );

      final loaded = storage.loadPortScanSnapshot(' 192.168.1.10 ')!;
      expect(loaded.host, '192.168.1.10');
      expect(loaded.finishedAt, DateTime(2026, 2, 3, 4, 5, 8));
      expect(loaded.tcpPorts, [22, 80, 445]);
      expect(loaded.openFindings.map((f) => f.port), [23, 445]);
      expect(
        loaded.openFindings.firstWhere((f) => f.port == 445).security.title,
        securityForPort(445).title,
      );
      expect(
        loaded.openFindings.firstWhere((f) => f.port == 445).security.cves,
        contains('CVE-2017-0144'),
      );
      expect(storage.loadPortScanSnapshot('192.168.1.20')!.openFindings.single.port,
          80);

      // Berkas rusak tidak membuat aplikasi crash.
      File('${dir.path}${Platform.pathSeparator}port_scan_history.json')
          .writeAsStringSync('{bukan json');
      expect(storage.loadPortScanSnapshot('192.168.1.10'), isNull);
      storage.savePortScanSnapshot(snapshot);
      expect(storage.loadPortScanSnapshot('192.168.1.10'), isNotNull);
    });
  });

  group('hardening port', () {
    test('template 445 memuat SMBv1, signing, NetBIOS, dan firewall', () {
      const service = PortHardeningService();
      final plan = service.planFor(port: 445);
      expect(plan.disablesSmb1, isTrue);
      expect(plan.enforcesSmbSigning, isTrue);
      expect(plan.disablesNetbios, isTrue);
      expect(plan.autoFixable, isTrue);
      expect(plan.changes, hasLength(4));
      expect(plan.command, contains('Set-SmbServerConfiguration -EnableSMB1Protocol \$false -Force'));
      expect(plan.command, contains('-RequireSecuritySignature \$true'));
      expect(plan.command, contains('NetbiosOptions -Value 2'));
      expect(plan.command, contains('New-NetFirewallRule'));
      expect(plan.command, contains('-Protocol TCP -LocalPort 445 -Action Block'));
    });

    test('template 135, 139, 3389, dan UDP 137 sesuai port', () {
      const service = PortHardeningService();
      final rpc = service.planFor(port: 135);
      expect(rpc.command, contains('-LocalPort 135 -Action Block'));
      expect(rpc.command, isNot(contains('EnableSMB1Protocol')));
      expect(rpc.disablesNetbios, isFalse);

      final netbios = service.planFor(port: 139);
      expect(netbios.disablesNetbios, isTrue);
      expect(netbios.command, contains('NetbiosOptions -Value 2'));
      expect(netbios.command, contains('-LocalPort 139 -Action Block'));

      final rdp = service.planFor(port: 3389);
      expect(rdp.title, contains('Remote Desktop'));
      expect(rdp.command, contains('-LocalPort 3389 -Action Block'));

      final udp = service.planFor(port: 137, protocol: PortProtocol.udp);
      expect(udp.disablesNetbios, isTrue);
      expect(udp.command, contains('-Protocol UDP -LocalPort 137 -Action Block'));
    });

    test('port tanpa template hardening hanya mendapat perintah salin', () {
      const service = PortHardeningService();
      final backdoor = service.planFor(port: 4444);
      expect(backdoor.autoFixable, isFalse);
      expect(backdoor.command, contains('New-NetFirewallRule'));
      expect(service.planFor(port: 3389).autoFixable, isTrue);
      expect(service.planFor(port: 8291).autoFixable, isTrue);
    });

    test('apply menulis skrip, backup, rollback, dan memanggil UAC', () async {
      final dir = Directory.systemTemp.createTempSync('lanmonitor_backup_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final runner = FakeProcessRunner(
        (exe, args) => const ShellResult(0, 'OK', ''),
      );
      final service = PortHardeningService(
        runner: runner,
        backupDirectory: dir,
      );
      final plan = service.planFor(port: 445);
      final result = await service.apply(plan);

      expect(result.success, isTrue);
      expect(result.message, contains('berhasil diterapkan'));
      expect(result.backupPath, endsWith('.wfw'));
      expect(result.rollbackPath, isNotNull);
      expect(File(result.scriptPath!).existsSync(), isTrue);
      expect(File(result.rollbackPath!).existsSync(), isTrue);

      final script = File(result.scriptPath!).readAsStringSync();
      expect(script, contains('netsh.exe advfirewall export'));
      expect(script, contains('Set-SmbServerConfiguration -EnableSMB1Protocol \$false'));
      expect(script, contains('New-NetFirewallRule'));
      expect(script, contains('NetbiosOptions -Value 2'));

      final rollback = File(result.rollbackPath!).readAsStringSync();
      expect(rollback, contains('Remove-NetFirewallRule'));
      expect(rollback, contains('netsh.exe advfirewall import'));
      expect(rollback, contains('ConvertFrom-Json'));

      final call = runner.calls.single;
      expect(call.first, 'powershell');
      expect(call.join(' '), contains('-Verb RunAs'));
      expect(call.join(' '), contains(result.scriptPath!));

      final rolled = await service.rollback(result.rollbackPath!);
      expect(rolled.success, isTrue);
      expect(rolled.message, contains('Rollback berhasil'));

      // UAC dibatalkan & kegagalan lain dilaporkan dengan pesan jelas.
      runner.handler = (exe, args) => const ShellResult(
            1,
            '',
            'The operation was canceled by the user',
          );
      final denied = await service.apply(plan);
      expect(denied.success, isFalse);
      expect(denied.message, contains('dibatalkan atau ditolak'));

      runner.handler = (exe, args) => const ShellResult(1, '', 'Access is denied');
      final failed = await service.apply(plan);
      expect(failed.success, isFalse);
      expect(failed.message, contains('Perbaikan gagal'));
    });
  });

  group('laporan & pesan peringatan', () {
    test('Salin Hasil, pesan WhatsApp, Markdown, dan HTML berisi data lengkap',
        () {
      final previous = PortScanSnapshot.fromResult(
        _result(ports: [22, 23, 445], open: [23]),
      );
      final result = PortScanResult(
        host: '192.168.1.10',
        ports: const [22, 23, 80, 445],
        openPorts: const [80, 445],
        checkedCount: 4,
        startedAt: DateTime(2026, 3, 1, 9),
        finishedAt: DateTime(2026, 3, 1, 9, 0, 3),
        tcpFindings: const [
          OpenPortFinding(
            port: 80,
            service: 'HTTP',
            security: PortSecurity(
              risk: PortRisk.medium,
              title: 'HTTP Tanpa Enkripsi',
              issue: 'Data tidak terenkripsi.',
              advice: 'Alihkan ke HTTPS.',
            ),
            banner: 'nginx/1.24.0',
            latencyMs: 5,
          ),
          OpenPortFinding(
            port: 445,
            service: 'SMB',
            security: PortSecurity(
              risk: PortRisk.critical,
              title: 'SMB Terbuka — Risiko Ransomware',
              issue: 'SMB rentan EternalBlue.',
              advice: 'Blokir port 445 dan nonaktifkan SMBv1.',
              cves: ['CVE-2017-0144', 'CVE-2020-0796'],
            ),
            latencyMs: 3,
          ),
        ],
      );
      final diff = PortScanDiff.compare(previous: previous, current: result);

      final clipboard = buildPortScanClipboardText(
        result,
        deviceName: 'DESKTOP-ABC',
        diff: diff,
      );
      expect(clipboard, contains('Host: 192.168.1.10'));
      expect(clipboard, contains('Port 80/TCP · HTTP'));
      expect(clipboard, contains('Banner/Versi: nginx/1.24.0'));
      expect(clipboard, contains('Latency: 5 ms'));
      expect(clipboard, contains('Referensi CVE: CVE-2017-0144, CVE-2020-0796'));
      // 445 sebelumnya diperiksa & tertutup lalu terbuka; 80 belum pernah
      // diperiksa pada baseline sehingga bukan "Baru Terbuka".
      expect(clipboard, contains('Baru Terbuka: Port 445/TCP'));
      expect(clipboard, contains('Sudah Ditutup: Port 23/TCP'));

      final warning = buildWarningMessage(
        result,
        deviceName: 'DESKTOP-ABC',
        diff: diff,
      );
      expect(warning, contains('PERINGATAN KEAMANAN JARINGAN'));
      expect(warning, contains('DESKTOP-ABC (192.168.1.10)'));
      expect(warning, contains('Port 445/TCP'));
      expect(warning, contains('CVE-2017-0144'));
      expect(warning, contains('Baru Terbuka'));
      expect(warning, contains('Sudah Ditutup'));

      final markdown = buildMarkdownReport(
        result,
        deviceName: 'DESKTOP-ABC',
        diff: diff,
      );
      expect(markdown, contains('| 80 | HTTP | TCP |'));
      expect(markdown, contains('nginx/1.24.0'));
      expect(markdown, contains('### SMB Terbuka — Risiko Ransomware'));
      expect(markdown, contains('**Referensi CVE:** CVE-2017-0144, CVE-2020-0796'));
      expect(markdown, contains('**Baru Terbuka:** 445/TCP'));
      expect(markdown, contains('**Sudah Ditutup:** 23/TCP'));

      final html = buildHtmlReport(
        result,
        deviceName: '<b>PC</b>',
        diff: diff,
      );
      expect(html, startsWith('<!DOCTYPE html>'));
      expect(html, contains('&lt;b&gt;PC&lt;/b&gt;'));
      expect(html, contains('nginx/1.24.0'));
      expect(html, contains('CVE-2017-0144, CVE-2020-0796'));
      expect(html, contains('Baru Terbuka:'));
      expect(html, contains('Sudah Ditutup:'));
      expect(html, isNot(contains('<b>PC</b>')));
    });

    test('ekspor laporan menulis berkas Markdown & HTML ke folder ekspor',
        () async {
      final dir = Directory.systemTemp.createTempSync('lanmonitor_export_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final exportDir = Directory('${dir.path}${Platform.pathSeparator}export');
      final storage = StorageService(dir, exportDirectory: exportDir);
      final mdPath = await storage.exportPortScanReport(
        host: '192.168.1.10',
        extension: 'md',
        content: '# laporan',
      );
      final htmlPath = await storage.exportPortScanReport(
        host: '192.168.1.10',
        extension: 'html',
        content: '<h1>laporan</h1>',
      );
      expect(File(mdPath).readAsStringSync(), '# laporan');
      expect(File(htmlPath).readAsStringSync(), '<h1>laporan</h1>');
      expect(mdPath, endsWith('.md'));
      expect(htmlPath, endsWith('.html'));
      expect(mdPath, contains('laporan_port_192.168.1.10_'));
    });
  });
}
