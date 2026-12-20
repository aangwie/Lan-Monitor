import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../models/device.dart';
import '../models/network_interface_info.dart';
import '../models/port_catalog.dart';
import '../models/scan_progress.dart';
import '../models/scan_settings.dart';
import '../utils/pool.dart';
import '../utils/subnet.dart';
import 'device_classifier.dart';
import 'native_bridge.dart';
import 'netbios_probe.dart';
import 'network_parser.dart';
import 'oui_service.dart';
import 'platform_shell.dart';
import 'port_scanner.dart';

typedef UdpProber = Future<void> Function(List<String> hosts);
typedef ReverseLookup = Future<String?> Function(String ip);

/// Hasil mentah satu perangkat dari pemindaian.
class ScannedDevice {
  const ScannedDevice({
    required this.ip,
    this.mac,
    this.hostname,
    this.netbiosName,
    this.dnsName,
    this.vendor,
    this.kind = DeviceKind.unknown,
    this.openPorts = const [],
  });

  final String ip;
  final String? mac;
  final String? hostname;
  final String? netbiosName;
  final String? dnsName;
  final String? vendor;
  final DeviceKind kind;
  final List<int> openPorts;
}

/// Ringkasan satu kali pemindaian.
class ScanOutcome {
  const ScanOutcome({
    required this.interfaceInfo,
    required this.target,
    required this.devices,
    required this.startedAt,
    required this.finishedAt,
    required this.hostsProbed,
    required this.pingResponders,
    required this.arpEntries,
    required this.portsScanned,
    this.cancelled = false,
  });

  final NetworkInterfaceInfo interfaceInfo;
  final ScanTarget target;
  final List<ScannedDevice> devices;
  final DateTime startedAt;
  final DateTime finishedAt;
  final int hostsProbed;
  final int pingResponders;
  final int arpEntries;
  final bool portsScanned;
  final bool cancelled;
}

/// Pemindai perangkat pada jaringan lokal.
///
/// Cara kerja:
/// 1. Mengirim probe UDP ke semua alamat (memicu resolusi ARP).
/// 2. Melakukan ping paralel ke semua alamat.
/// 3. Membaca tabel ARP untuk mendapatkan IP + MAC perangkat yang hidup.
/// 4. Mengidentifikasi nama (NetBIOS & reverse DNS), vendor MAC, dan port
///    TCP yang terbuka.
class LanScanner {
  LanScanner({
    this.runner = const SystemProcessRunner(),
    OuiService? oui,
    this.portScanner = const PortScanner(),
    UdpProber? udpProber,
    ReverseLookup? reverseLookup,
    this.netbiosProbe = const NetbiosProbe(),
    this.clock = DateTime.now,
  })  : oui = oui ?? OuiService.empty(),
        udpProber = udpProber ?? defaultUdpProbe,
        reverseLookup = reverseLookup ?? defaultReverseLookup;

  final ProcessRunner runner;
  final OuiService oui;
  final PortScanner portScanner;
  final UdpProber udpProber;
  final ReverseLookup reverseLookup;
  final NetbiosProbe netbiosProbe;
  final DateTime Function() clock;

  static Future<void> defaultUdpProbe(List<String> hosts) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final payload = Uint8List.fromList(const [0]);
      for (final host in hosts) {
        final address = InternetAddress.tryParse(host);
        if (address == null) continue;
        try {
          socket.send(payload, address, 9);
        } catch (_) {
          // Abaikan host yang tidak dapat dijangkau.
        }
      }
      // Beri kesempatan paket keluar sebelum soket ditutup.
      await Future<void>.delayed(const Duration(milliseconds: 40));
    } catch (_) {
      // UDP probe bersifat opsional; ping & ARP tetap berjalan.
    } finally {
      socket?.close();
    }
  }

  static Future<String?> defaultReverseLookup(String ip) async {
    try {
      final address = InternetAddress.tryParse(ip);
      if (address == null) return null;
      final resolved = await address
          .reverse()
          .timeout(const Duration(milliseconds: 900));
      return resolved.host;
    } catch (_) {
      return null;
    }
  }

  Future<ScanOutcome> scan({
    required NetworkInterfaceInfo interfaceInfo,
    required ScanSettings settings,
    void Function(ScanProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final startedAt = clock();
    final target = resolveScanTarget(
      localIp: interfaceInfo.ip,
      prefixLength: interfaceInfo.prefixLength,
      gateway: interfaceInfo.gateway,
      subnetOverride: settings.subnetOverride,
    );
    bool cancelled() => isCancelled?.call() ?? false;

    final allHosts = target.allHosts
        .where((host) => host != target.localIp)
        .toList(growable: false);
    final hostSet = allHosts.toSet();

    ScanOutcome emptyOutcome({required bool cancelled}) => ScanOutcome(
          interfaceInfo: interfaceInfo,
          target: target,
          devices: const [],
          startedAt: startedAt,
          finishedAt: clock(),
          hostsProbed: 0,
          pingResponders: 0,
          arpEntries: 0,
          portsScanned: false,
          cancelled: cancelled,
        );
    ScanOutcome cancelledOutcome() => emptyOutcome(cancelled: true);

    if (allHosts.isEmpty) return emptyOutcome(cancelled: false);

    // Tahap 1: probe UDP + ping paralel.
    onProgress?.call(
      ScanProgress(
        phase: ScanPhase.sweeping,
        done: 0,
        total: allHosts.length,
        message: 'Menghubungi ${allHosts.length} alamat di ${target.range.cidr}…',
      ),
    );
    try {
      await udpProber(allHosts);
    } catch (_) {}

    final pingAlive = <String>{};
    var pingDone = 0;
    void reportSweep() {
      onProgress?.call(
        ScanProgress(
          phase: ScanPhase.sweeping,
          done: pingDone,
          total: allHosts.length,
          message: 'Memeriksa $pingDone dari ${allHosts.length} alamat…',
        ),
      );
    }

    if (Platform.isAndroid) {
      // Android tidak punya PowerShell/arp/nbtstat. Gunakan ICMP (bila
      // binary ping diizinkan) lalu probe TCP untuk menemukan host hidup.
      final pingAvailable = await _androidPingAvailable();
      if (pingAvailable) {
        final waitSeconds = (settings.pingTimeoutMs / 1000).ceil().clamp(1, 5);
        await runPool(
          allHosts,
          48,
          (ip, _) async {
            final result = await runner.run(
              'ping',
              ['-c', '1', '-W', '$waitSeconds', ip],
              timeout: Duration(milliseconds: settings.pingTimeoutMs + 2000),
            );
            if (pingSucceeded('${result.stdout}\n${result.stderr}')) {
              pingAlive.add(ip);
            }
            pingDone++;
            reportSweep();
          },
          isCancelled: isCancelled,
        );
        if (cancelled()) return cancelledOutcome();
      } else {
        pingDone = allHosts.length;
        reportSweep();
      }

      final tcpAlive = <String>{};
      var tcpDone = 0;
      const discoveryPorts = [
        80, 443, 22, 445, 139, 53, 8080, 8008, 554, 9100, 5000, 62078, 3389,
        5900, 1883, 8000,
      ];
      final discoveryTimeout =
          Duration(milliseconds: settings.portTimeoutMs.clamp(180, 400));
      await runPool(
        allHosts,
        64,
        (ip, _) async {
          if (!pingAlive.contains(ip)) {
            for (final port in discoveryPorts) {
              if (cancelled()) return;
              try {
                if (await portScanner.isOpen(
                  ip,
                  port,
                  timeout: discoveryTimeout,
                )) {
                  tcpAlive.add(ip);
                  break;
                }
              } catch (_) {}
            }
          }
          tcpDone++;
          onProgress?.call(
            ScanProgress(
              phase: ScanPhase.sweeping,
              done: tcpDone,
              total: allHosts.length,
              message: 'Memeriksa host $tcpDone dari ${allHosts.length} alamat…',
            ),
          );
        },
        isCancelled: isCancelled,
      );
      if (cancelled()) return cancelledOutcome();
      pingAlive.addAll(tcpAlive);
    } else {
      await runPool(
        allHosts,
        64,
        (ip, _) async {
          final result = await runner.run(
            'ping',
            ['-n', '1', '-w', '${settings.pingTimeoutMs}', ip],
            timeout: Duration(milliseconds: settings.pingTimeoutMs + 2000),
          );
          if (pingSucceeded('${result.stdout}\n${result.stderr}')) {
            pingAlive.add(ip);
          }
          pingDone++;
          reportSweep();
        },
        isCancelled: isCancelled,
      );
    }

    if (cancelled()) return cancelledOutcome();

    // Tahap 2: baca tabel ARP.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    Map<String, String> arp = const {};
    try {
      if (Platform.isAndroid) {
        arp = await NativeBridge.arpTable();
      } else {
        arp = await readArpTable(interfaceInfo.ip);
      }
    } catch (_) {}

    final arpInScope = <String, String>{
      for (final entry in arp.entries)
        if (hostSet.contains(entry.key)) entry.key: entry.value,
    };

    final liveIps = <String>{...pingAlive, ...arpInScope.keys}.toList()
      ..sort((a, b) => ipToInt(a).compareTo(ipToInt(b)));

    // Tahap 3: identifikasi nama & vendor.
    onProgress?.call(
      ScanProgress(
        phase: ScanPhase.identifying,
        done: 0,
        total: liveIps.length,
        message: 'Mengidentifikasi ${liveIps.length} perangkat…',
      ),
    );

    final resolved = <String, _HostDetails>{};
    var identifyDone = 0;
    await runPool(
      liveIps,
      12,
      (ip, _) async {
        String? dnsName;
        NetbiosInfo? netbios;

        Future<void> lookupDns() async {
          if (!settings.reverseDns) return;
          try {
            dnsName = cleanDnsName(await reverseLookup(ip));
          } catch (_) {}
        }

        Future<void> lookupNetbios() async {
          if (!settings.resolveNetbios) return;
          try {
            if (Platform.isAndroid) {
              netbios = await netbiosProbe.query(ip);
            } else {
              final result = await runner.run(
                'nbtstat',
                ['-A', ip],
                timeout: const Duration(seconds: 3),
              );
              if (result.stdout.trim().isNotEmpty) {
                netbios = parseNetbiosOutput(result.stdout);
              }
            }
          } catch (_) {}
        }

        await Future.wait([lookupDns(), lookupNetbios()]);
        resolved[ip] = _HostDetails(
          ip: ip,
          mac: arpInScope[ip] ?? netbios?.mac,
          netbiosName: cleanNetbiosName(netbios?.name),
          dnsName: dnsName,
        );
        identifyDone++;
        onProgress?.call(
          ScanProgress(
            phase: ScanPhase.identifying,
            done: identifyDone,
            total: liveIps.length,
            message: 'Mengidentifikasi perangkat $identifyDone/${liveIps.length}…',
          ),
        );
      },
      isCancelled: isCancelled,
    );

    if (cancelled()) return cancelledOutcome();

    // Tahap 4: pemindaian port TCP.
    final openPorts = <String, List<int>>{
      for (final ip in liveIps) ip: <int>[],
    };
    if (settings.scanPorts && liveIps.isNotEmpty) {
      final tasks = <_PortTask>[
        for (final ip in liveIps)
          for (final info in kCommonPorts) _PortTask(ip, info.port),
      ];
      var portDone = 0;
      final timeout = Duration(milliseconds: settings.portTimeoutMs);
      onProgress?.call(
        ScanProgress(
          phase: ScanPhase.scanningPorts,
          done: 0,
          total: tasks.length,
          message:
              'Memeriksa port umum pada ${liveIps.length} perangkat (${kCommonPorts.length} port per perangkat)…',
        ),
      );
      await runPool(
        tasks,
        96,
        (task, _) async {
          final open =
              await portScanner.isOpen(task.ip, task.port, timeout: timeout);
          if (open) openPorts[task.ip]!.add(task.port);
          portDone++;
          if (portDone % 24 == 0 || portDone == tasks.length) {
            onProgress?.call(
              ScanProgress(
                phase: ScanPhase.scanningPorts,
                done: portDone,
                total: tasks.length,
                message: 'Memeriksa port & layanan…',
              ),
            );
          }
        },
        isCancelled: isCancelled,
      );
    }

    if (cancelled()) return cancelledOutcome();

    // Tahap 5: susun hasil.
    onProgress?.call(
      ScanProgress(
        phase: ScanPhase.finishing,
        done: liveIps.length,
        total: liveIps.length,
        message: 'Menyusun daftar perangkat…',
      ),
    );

    final devices = <ScannedDevice>[];
    for (final ip in liveIps) {
      final details = resolved[ip] ?? _HostDetails(ip: ip, mac: arpInScope[ip]);
      final ports = openPorts[ip]!..sort();
      final vendor = oui.lookup(details.mac);
      final hostname = details.netbiosName ?? details.dnsName;
      final kind = classifyDevice(
        ip: ip,
        gateway: target.gateway,
        hostname: hostname,
        vendor: vendor,
        openPorts: ports,
      );
      devices.add(
        ScannedDevice(
          ip: ip,
          mac: details.mac,
          hostname: hostname,
          netbiosName: details.netbiosName,
          dnsName: details.dnsName,
          vendor: vendor,
          kind: kind,
          openPorts: List.unmodifiable(ports),
        ),
      );
    }

    return ScanOutcome(
      interfaceInfo: interfaceInfo,
      target: target,
      devices: devices,
      startedAt: startedAt,
      finishedAt: clock(),
      hostsProbed: allHosts.length,
      pingResponders: pingAlive.length,
      arpEntries: arpInScope.length,
      portsScanned: settings.scanPorts,
    );
  }

  Future<bool> _androidPingAvailable() async {
    try {
      final result = await runner.run(
        'ping',
        const ['-c', '1', '-W', '1', '127.0.0.1'],
        timeout: const Duration(seconds: 2),
      );
      return result.exitCode >= 0;
    } catch (_) {
      return false;
    }
  }

  /// Membaca tabel ARP untuk antarmuka dengan IP lokal [localIp].
  Future<Map<String, String>> readArpTable(String localIp) async {
    final scoped = await runner.run(
      'arp',
      ['-a', localIp],
      timeout: const Duration(seconds: 6),
    );
    final scopedEntries = parseArpTable(scoped.stdout);
    if (scopedEntries.isNotEmpty) return scopedEntries;

    final all = await runner.run(
      'arp',
      const ['-a'],
      timeout: const Duration(seconds: 6),
    );
    return parseArpTable(all.stdout);
  }
}

class _HostDetails {
  _HostDetails({required this.ip, this.mac, this.netbiosName, this.dnsName});

  final String ip;
  final String? mac;
  final String? netbiosName;
  final String? dnsName;
}

class _PortTask {
  const _PortTask(this.ip, this.port);

  final String ip;
  final int port;
}

/// Membersihkan nama host dari reverse DNS.
String? cleanDnsName(String? raw) {
  if (raw == null) return null;
  var name = raw.trim();
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  if (name.isEmpty) return null;
  final lower = name.toLowerCase();
  if (lower == 'localhost' ||
      lower.endsWith('.in-addr.arpa') ||
      lower.contains('in-addr.arpa') ||
      RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(name)) {
    return null;
  }
  final label = name.split('.').first.trim();
  if (label.isEmpty || label.toLowerCase() == 'localhost') return null;
  return label;
}

/// Membersihkan nama NetBIOS.
String? cleanNetbiosName(String? raw) {
  if (raw == null) return null;
  final name = raw.trim();
  if (name.isEmpty || name == '*' || name == '-') return null;
  return name;
}
