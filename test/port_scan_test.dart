import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/models/port_catalog.dart';
import 'package:lanmonitor/services/port_scan_service.dart';
import 'package:lanmonitor/utils/port_spec.dart';

import 'fakes.dart';

void main() {
  group('parsePortSpec', () {
    test('mengurai daftar port tunggal, dipisah koma/spasi', () {
      expect(parsePortSpec('80'), [80]);
      expect(parsePortSpec(' 443, 80 ;22  8080 '), [22, 80, 443, 8080]);
    });

    test('mengurai rentang port dan menggabungkan duplikat', () {
      expect(parsePortSpec('8000-8003'), [8000, 8001, 8002, 8003]);
      expect(parsePortSpec('80, 1-3, 2, 443'), [1, 2, 3, 80, 443]);
      expect(parsePortSpec('21\n22\n23'), [21, 22, 23]);
    });

    test('menolak input kosong dan port di luar 1-65535', () {
      expect(() => parsePortSpec('   '), throwsFormatException);
      expect(() => parsePortSpec('0'), throwsFormatException);
      expect(() => parsePortSpec('65536'), throwsFormatException);
      expect(() => parsePortSpec('80,abc'), throwsFormatException);
    });

    test('menolak rentang terbalik atau format salah', () {
      expect(() => parsePortSpec('100-50'), throwsFormatException);
      expect(() => parsePortSpec('1-2-3'), throwsFormatException);
      expect(() => parsePortSpec('-80'), throwsFormatException);
      expect(() => parsePortSpec('80-'), throwsFormatException);
    });

    test('summarizePortList meringkas daftar panjang', () {
      expect(summarizePortList([]), '-');
      expect(summarizePortList([443, 80, 22]), '22, 80, 443');
      expect(
        summarizePortList([1, 2, 3, 4, 5, 6, 7, 8]),
        '1, 2, 3, 4, 5, 6 (+2 lainnya)',
      );
    });
  });

  group('katalog port & risiko', () {
    test('setiap port cepat punya nama layanan dan profil risiko', () {
      final ports = kQuickScanPorts.map((info) => info.port).toList();
      expect(ports.toSet().length, ports.length, reason: 'port duplikat');
      expect(kQuickScanPorts.length, greaterThan(kCommonPorts.length));
      for (final info in kQuickScanPorts) {
        expect(
          serviceForPort(info.port),
          info.service,
          reason: 'layanan port ${info.port}',
        );
        expect(
          kPortSecurity.containsKey(info.port),
          isTrue,
          reason: 'profil risiko port ${info.port} belum ada',
        );
        expect(kPortSecurity[info.port]!.issue.trim(), isNotEmpty);
        expect(kPortSecurity[info.port]!.advice.trim(), isNotEmpty);
      }
    });

    test('port berbahaya memiliki risiko tinggi/kritis', () {
      expect(securityForPort(23).risk, PortRisk.critical); // Telnet
      expect(securityForPort(445).risk, PortRisk.critical); // SMB
      expect(securityForPort(3389).risk, PortRisk.critical); // RDP
      expect(securityForPort(5900).risk, PortRisk.critical); // VNC
      expect(securityForPort(6379).risk, PortRisk.critical); // Redis
      expect(securityForPort(21).risk, PortRisk.high); // FTP
      expect(securityForPort(22).risk, PortRisk.medium); // SSH
      expect(securityForPort(443).risk, PortRisk.low); // HTTPS
    });

    test('port tidak dikenal tetap diberi risiko rendah & saran', () {
      final sec = securityForPort(45678);
      expect(sec.risk, PortRisk.low);
      expect(sec.issue, contains('45678'));
      expect(sec.advice, isNotEmpty);
      expect(portServiceLabel(45678), 'Port 45678');
      expect(portServiceLabel(80), 'HTTP');
    });
  });

  group('PortScanService', () {
    test('mengembalikan port terbuka, temuan terurut risiko, dan progres',
        () async {
      final scanner = FakePortScanner({
        '192.168.1.10': [23, 80, 445],
      });
      final service = PortScanService(portScanner: scanner);
      final progress = <({int done, int total, int open})>[];

      final result = await service.scan(
        host: ' 192.168.1.10 ',
        ports: [80, 23, 443, 445, 9999, 80],
        onProgress: (done, total, open) {
          progress.add((done: done, total: total, open: open.length));
        },
      );

      expect(result.host, '192.168.1.10');
      expect(result.ports, [23, 80, 443, 445, 9999]);
      expect(result.checkedCount, 5);
      expect(result.scannedCount, 5);
      expect(result.totalCount, 5);
      expect(result.openPorts, [23, 80, 445]);
      expect(result.openCount, 3);
      expect(result.cancelled, isFalse);

      // Setiap port unik hanya diperiksa sekali.
      expect(scanner.probed, hasLength(5));
      expect(scanner.probed.toSet().length, 5);
      expect(scanner.probed, contains('192.168.1.10:445'));

      // Temuan diurutkan dari risiko tertinggi: 445 & 23 (kritis), lalu 80.
      final findings = result.findings;
      expect(findings.map((f) => f.port), [23, 445, 80]);
      expect(findings[0].security.risk, PortRisk.critical);
      expect(findings[1].security.risk, PortRisk.critical);
      expect(findings[2].security.risk, PortRisk.medium);
      expect(findings[0].service, 'Telnet');
      expect(result.potentialVulnerabilities, hasLength(3));
      expect(result.highestRisk, PortRisk.critical);

      // Progres awal dan akhir dilaporkan.
      expect(progress.first.done, 0);
      expect(progress.first.total, 5);
      expect(progress.last.done, 5);
      expect(progress.last.open, 3);
      expect(result.finishedAt.isBefore(result.startedAt), isFalse);
    });

    test('tanpa port terbuka -> highestRisk null dan tanpa temuan', () async {
      final service = PortScanService(
        portScanner: FakePortScanner(const {}),
      );
      final result = await service.scan(
        host: '192.168.1.1',
        ports: [22, 80, 443],
      );
      expect(result.openPorts, isEmpty);
      expect(result.findings, isEmpty);
      expect(result.potentialVulnerabilities, isEmpty);
      expect(result.highestRisk, isNull);
      expect(result.scannedCount, 3);
    });

    test('host kosong ditolak dan daftar port kosong menghasilkan hasil kosong',
        () async {
      final service = PortScanService(
        portScanner: FakePortScanner(const {}),
      );
      expect(
        () => service.scan(host: '   ', ports: [80]),
        throwsArgumentError,
      );
      final result = await service.scan(host: '10.0.0.1', ports: const []);
      expect(result.openPorts, isEmpty);
      expect(result.scannedCount, 0);
      expect(result.totalCount, 0);
    });

    test('pembatalan menghentikan pemindaian dan menandai cancelled', () async {
      final scanner = FakePortScanner({
        '10.0.0.5': [80],
      });
      final service = PortScanService(portScanner: scanner);
      var checks = 0;
      final result = await service.scan(
        host: '10.0.0.5',
        ports: [for (var p = 1; p <= 20; p++) p],
        concurrency: 1,
        isCancelled: () => ++checks > 2,
      );
      expect(result.cancelled, isTrue);
      expect(result.checkedCount, lessThan(20));
      expect(result.openPorts, isEmpty);
    });
  });
}
