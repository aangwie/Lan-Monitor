import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/models/device.dart';
import 'package:lanmonitor/models/scan_progress.dart';
import 'package:lanmonitor/models/scan_settings.dart';
import 'package:lanmonitor/services/lan_scanner.dart';
import 'package:lanmonitor/services/oui_service.dart';
import 'package:lanmonitor/services/platform_shell.dart';

import 'fakes.dart';

void main() {
  final oui = OuiService.fromMap(const {
    '58D312': 'zte corporation',
    'D850E6': 'ASUSTek COMPUTER INC.',
    '001B63': 'Apple, Inc.',
  });

  const pingAlive = {
    '192.168.1.1',
    '192.168.1.10',
    '192.168.1.20',
  };

  const arpEntries = {
    '192.168.1.1': '58-d3-12-d3-41-c5',
    '192.168.1.10': 'd8-50-e6-aa-bb-cc',
    '192.168.1.20': 'da-a1-19-00-00-01',
    '192.168.1.30': '00-1b-63-84-45-e6',
  };

  const netbiosByIp = {
    '192.168.1.10': '''
    DESKTOP-ABC123 <00>  UNIQUE      Registered
    WORKGROUP      <00>  GROUP       Registered
''',
  };

  const dnsByIp = {
    '192.168.1.1': 'router.lan',
    '192.168.1.10': 'desktop-abc.lan',
    '192.168.1.20': 'iPhone.lan',
  };

  FakeProcessRunner buildRunner() => FakeProcessRunner((exe, args) {
        switch (exe) {
          case 'ping':
            final ip = args.last;
            if (pingAlive.contains(ip)) {
              return ShellResult(
                0,
                'Reply from $ip: bytes=32 time<1ms TTL=64',
                '',
              );
            }
            return const ShellResult(0, 'Request timed out.', '');
          case 'arp':
            final buffer = StringBuffer()
              ..writeln('Interface: 192.168.1.7 --- 0x11')
              ..writeln('  Internet Address      Physical Address      Type');
            arpEntries.forEach((ip, mac) {
              buffer.writeln('  $ip           $mac     dynamic');
            });
            // Entri di luar subnet & multicast yang harus diabaikan.
            buffer
              ..writeln('  10.0.0.1          00-11-22-33-44-55     dynamic')
              ..writeln('  224.0.0.251       01-00-5e-00-00-fb     static')
              ..writeln('  192.168.1.255     ff-ff-ff-ff-ff-ff     static');
            return ShellResult(0, buffer.toString(), '');
          case 'nbtstat':
            final ip = args.last;
            return ShellResult(0, netbiosByIp[ip] ?? '', '');
          default:
            return const ShellResult(1, '', 'unexpected command');
        }
      });

  LanScanner buildScanner({
    required FakeProcessRunner runner,
    required FakePortScanner portScanner,
  }) =>
      LanScanner(
        runner: runner,
        oui: oui,
        portScanner: portScanner,
        udpProber: (_) async {},
        reverseLookup: (ip) async => dnsByIp[ip],
      );

  test('scan menemukan perangkat via ping + ARP dan mengidentifikasinya', () async {
    final runner = buildRunner();
    final portScanner = FakePortScanner({
      '192.168.1.1': [80, 443, 53],
      '192.168.1.10': [445, 3389, 5357],
      '192.168.1.20': [],
      '192.168.1.30': [],
    });
    final scanner = buildScanner(runner: runner, portScanner: portScanner);
    final phases = <ScanPhase>[];

    final outcome = await scanner.scan(
      interfaceInfo: wifiInterface,
      settings: const ScanSettings(resolveNetbios: true, reverseDns: true),
      onProgress: (p) {
        if (phases.isEmpty || phases.last != p.phase) phases.add(p.phase);
      },
    );

    expect(outcome.cancelled, isFalse);
    expect(outcome.target.networkKey, '192.168.1.0/24');
    // 254 alamat host dikurangi IP komputer sendiri.
    expect(outcome.hostsProbed, 253);
    expect(outcome.pingResponders, 3);
    expect(outcome.portsScanned, isTrue);
    expect(phases, [
      ScanPhase.sweeping,
      ScanPhase.identifying,
      ScanPhase.scanningPorts,
      ScanPhase.finishing,
    ]);

    final ips = outcome.devices.map((d) => d.ip).toList();
    // 192.168.1.30 hanya ada di ARP (tidak menjawab ping) tetapi tetap terdeteksi.
    expect(ips, ['192.168.1.1', '192.168.1.10', '192.168.1.20', '192.168.1.30']);
    expect(ips.contains('192.168.1.7'), isFalse, reason: 'IP sendiri tidak dipindai');
    expect(ips.contains('10.0.0.1'), isFalse);

    final router = outcome.devices[0];
    expect(router.kind, DeviceKind.router);
    expect(router.mac, '58:D3:12:D3:41:C5');
    expect(router.vendor, 'zte corporation');
    expect(router.openPorts, [53, 80, 443]);
    expect(router.hostname, 'router');

    final pc = outcome.devices[1];
    expect(pc.kind, DeviceKind.computer);
    expect(pc.netbiosName, 'DESKTOP-ABC123');
    expect(pc.dnsName, 'desktop-abc');
    // NetBIOS diprioritaskan di atas reverse DNS.
    expect(pc.hostname, 'DESKTOP-ABC123');
    expect(pc.vendor, 'ASUSTek COMPUTER INC.');
    expect(pc.openPorts, [445, 3389, 5357]);

    final phone = outcome.devices[2];
    expect(phone.mac, 'DA:A1:19:00:00:01');
    expect(phone.vendor, 'MAC Acak / Privat');
    expect(phone.hostname, 'iPhone');
    expect(phone.kind, DeviceKind.mobile);
    expect(phone.openPorts, isEmpty);

    final arpOnly = outcome.devices[3];
    expect(arpOnly.mac, '00:1B:63:84:45:E6');
    expect(arpOnly.vendor, 'Apple, Inc.');
    expect(arpOnly.hostname, isNull);
    expect(arpOnly.kind, DeviceKind.mobile);
  });

  test('port scan dapat dinonaktifkan', () async {
    final runner = buildRunner();
    final portScanner = FakePortScanner({
      '192.168.1.1': [80, 443],
    });
    final scanner = buildScanner(runner: runner, portScanner: portScanner);

    final outcome = await scanner.scan(
      interfaceInfo: wifiInterface,
      settings: const ScanSettings(scanPorts: false),
    );

    expect(outcome.portsScanned, isFalse);
    expect(portScanner.probed, isEmpty);
    expect(outcome.devices.every((d) => d.openPorts.isEmpty), isTrue);
  });

  test('pembatalan menghentikan pemindaian lebih awal', () async {
    final runner = buildRunner();
    final scanner = buildScanner(
      runner: runner,
      portScanner: FakePortScanner(const {}),
    );

    final outcome = await scanner.scan(
      interfaceInfo: wifiInterface,
      settings: const ScanSettings(),
      isCancelled: () => true,
    );

    expect(outcome.cancelled, isTrue);
    expect(outcome.devices, isEmpty);
    expect(runner.calls.where((c) => c.first == 'ping'), isEmpty);
  });

  test('override subnet mengubah rentang yang dipindai', () async {
    final runner = buildRunner();
    final scanner = buildScanner(
      runner: runner,
      portScanner: FakePortScanner(const {}),
    );

    final outcome = await scanner.scan(
      interfaceInfo: wifiInterface,
      settings: const ScanSettings(
        subnetOverride: '10.0.5.0/24',
        scanPorts: false,
        resolveNetbios: false,
        reverseDns: false,
      ),
    );

    expect(outcome.target.networkKey, '10.0.5.0/24');
    final pingTargets = runner.calls
        .where((c) => c.first == 'ping')
        .map((c) => c.last)
        .toSet();
    expect(pingTargets.length, 255); // 254 host + gateway sebagai host tambahan
    expect(pingTargets.contains('10.0.5.1'), isTrue);
    expect(pingTargets.contains('10.0.5.254'), isTrue);
    expect(pingTargets.contains('192.168.1.1'), isTrue);
    // Gateway tetap terdeteksi lewat entri ARP walau berada di luar subnet target.
    expect(outcome.devices.map((d) => d.ip).toList(), ['192.168.1.1']);
    expect(outcome.devices.single.kind, DeviceKind.router);
  });

  test('readArpTable memakai fallback arp -a tanpa argumen', () async {
    final runner = FakeProcessRunner((exe, args) {
      if (args.length == 2) return const ShellResult(0, '', '');
      return const ShellResult(
        0,
        '  192.168.1.9    aa-bb-cc-dd-ee-ff   dynamic',
        '',
      );
    });
    final scanner = LanScanner(
      runner: runner,
      oui: OuiService.empty(),
      udpProber: (_) async {},
    );

    final arp = await scanner.readArpTable('192.168.1.7');

    expect(arp, {'192.168.1.9': 'AA:BB:CC:DD:EE:FF'});
    expect(runner.calls[0], ['arp', '-a', '192.168.1.7']);
    expect(runner.calls[1], ['arp', '-a']);
  });

  group('pembersih nama', () {
    test('cleanDnsName', () {
      expect(cleanDnsName('desktop-abc.lan'), 'desktop-abc');
      expect(cleanDnsName('iPhone.local.'), 'iPhone');
      expect(cleanDnsName('192.168.1.5'), isNull);
      expect(cleanDnsName('5.1.168.192.in-addr.arpa'), isNull);
      expect(cleanDnsName('localhost'), isNull);
      expect(cleanDnsName(''), isNull);
      expect(cleanDnsName(null), isNull);
    });

    test('cleanNetbiosName', () {
      expect(cleanNetbiosName('DESKTOP-1'), 'DESKTOP-1');
      expect(cleanNetbiosName('*'), isNull);
      expect(cleanNetbiosName('  '), isNull);
      expect(cleanNetbiosName(null), isNull);
    });
  });
}
