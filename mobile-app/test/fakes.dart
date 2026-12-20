import 'dart:async';

import 'package:lanmonitor/models/device.dart';
import 'package:lanmonitor/models/network_interface_info.dart';
import 'package:lanmonitor/models/router_state.dart';
import 'package:lanmonitor/models/scan_progress.dart';
import 'package:lanmonitor/models/scan_settings.dart';
import 'package:lanmonitor/services/lan_scanner.dart';
import 'package:lanmonitor/services/network_info_service.dart';
import 'package:lanmonitor/services/oui_service.dart';
import 'package:lanmonitor/services/platform_shell.dart';
import 'package:lanmonitor/services/port_scanner.dart';
import 'package:lanmonitor/services/router_client.dart';
import 'package:lanmonitor/utils/subnet.dart';

/// ProcessRunner palsu: semua perintah dijawab oleh [handler].
class FakeProcessRunner implements ProcessRunner {
  FakeProcessRunner([this.handler]);

  FutureOr<ShellResult> Function(String executable, List<String> arguments)?
      handler;
  final List<List<String>> calls = [];

  @override
  Future<ShellResult> run(
    String executable,
    List<String> arguments, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    calls.add([executable, ...arguments]);
    final h = handler;
    if (h == null) return const ShellResult(1, '', 'not mocked');
    return h(executable, arguments);
  }
}

class FakePortScanner extends PortScanner {
  FakePortScanner(this.openPortsByHost);

  final Map<String, List<int>> openPortsByHost;
  final List<String> probed = [];

  @override
  Future<bool> isOpen(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 350),
  }) async {
    probed.add('$host:$port');
    return openPortsByHost[host]?.contains(port) ?? false;
  }
}

class FakeNetworkInfoService extends NetworkInfoService {
  FakeNetworkInfoService({
    required this.interfaces,
    this.wifi,
    ProcessRunner? runner,
  }) : super(runner: runner ?? FakeProcessRunner());

  final List<NetworkInterfaceInfo> interfaces;
  final WifiStatus? wifi;
  int detectCalls = 0;

  @override
  Future<List<NetworkInterfaceInfo>> detectInterfaces() async {
    detectCalls++;
    return interfaces;
  }

  @override
  Future<WifiStatus?> wifiStatus() async => wifi;
}

/// Pemindai palsu yang mengembalikan daftar perangkat yang sudah ditentukan.
class FakeScanner extends LanScanner {
  FakeScanner({
    required OuiService oui,
    List<List<ScannedDevice>>? results,
    this.onScan,
    PortScanner? portScanner,
  })  : results = results ?? [],
        super(
          oui: oui,
          runner: FakeProcessRunner(),
          portScanner: portScanner ?? FakePortScanner(const {}),
          udpProber: (_) async {},
          reverseLookup: (_) async => null,
        );

  /// Antrean hasil; bila tersisa satu, hasil itu dipakai berulang kali.
  final List<List<ScannedDevice>> results;
  int scanCalls = 0;
  Completer<void>? gate;
  Object? errorToThrow;
  final void Function(FakeScanner scanner)? onScan;

  @override
  Future<ScanOutcome> scan({
    required NetworkInterfaceInfo interfaceInfo,
    required ScanSettings settings,
    void Function(ScanProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    scanCalls++;
    onScan?.call(this);
    final devices = results.length > 1
        ? results.removeAt(0)
        : (results.isEmpty ? <ScannedDevice>[] : results.first);
    final target = resolveScanTarget(
      localIp: interfaceInfo.ip,
      prefixLength: interfaceInfo.prefixLength,
      gateway: interfaceInfo.gateway,
      subnetOverride: settings.subnetOverride,
    );
    onProgress?.call(
      ScanProgress(
        phase: ScanPhase.sweeping,
        done: 0,
        total: 254,
        message: 'uji',
      ),
    );
    final g = gate;
    if (g != null) await g.future;
    if (errorToThrow != null) throw errorToThrow!;
    if (isCancelled?.call() ?? false) {
      return ScanOutcome(
        interfaceInfo: interfaceInfo,
        target: target,
        devices: const [],
        startedAt: DateTime.now(),
        finishedAt: DateTime.now(),
        hostsProbed: 0,
        pingResponders: 0,
        arpEntries: 0,
        portsScanned: false,
        cancelled: true,
      );
    }
    onProgress?.call(
      ScanProgress(
        phase: ScanPhase.finishing,
        done: 254,
        total: 254,
        message: 'selesai',
      ),
    );
    return ScanOutcome(
      interfaceInfo: interfaceInfo,
      target: target,
      devices: devices,
      startedAt: DateTime.now().subtract(const Duration(milliseconds: 1500)),
      finishedAt: DateTime.now(),
      hostsProbed: 254,
      pingResponders: devices.length,
      arpEntries: devices.length,
      portsScanned: settings.scanPorts,
    );
  }
}

/// Membuat perangkat hasil pindai untuk pengujian.
ScannedDevice scanned({
  required String ip,
  String? mac,
  String? hostname,
  String? vendor,
  DeviceKind kind = DeviceKind.unknown,
  List<int> ports = const [],
}) =>
    ScannedDevice(
      ip: ip,
      mac: mac,
      hostname: hostname,
      vendor: vendor,
      kind: kind,
      openPorts: ports,
    );

const wifiInterface = NetworkInterfaceInfo(
  alias: 'Wi-Fi',
  description: 'Intel(R) Wireless-AC 9560',
  ip: '192.168.1.7',
  prefixLength: 24,
  gateway: '192.168.1.1',
  dnsServers: ['103.204.46.46'],
  profileName: 'MULTAZAM',
);

const tailscaleInterface = NetworkInterfaceInfo(
  alias: 'Tailscale',
  description: 'Tailscale Tunnel',
  ip: '100.69.186.108',
  prefixLength: 32,
  profileName: 'Tailscale',
);

/// Keadaan router palsu (SSID, kebijakan Access Control, aturan ACL) yang
/// dipakai bersama oleh semua [FakeRouterClient] buatan pabrik di pengujian.
class FakeRouterState {
  FakeRouterState() {
    for (final ap in aps) {
      policies[ap.id] = 'Disabled';
    }
  }

  final List<RouterApInfo> aps = const [
    RouterApInfo(
      id: 'DEV.WIFI.AP1',
      essid: 'MULTAZAM',
      enabled: true,
      band: '2.4GHz',
    ),
    RouterApInfo(id: 'DEV.WIFI.AP2', essid: 'SSID2', enabled: false, band: '2.4GHz'),
    RouterApInfo(id: 'DEV.WIFI.AP3', essid: 'SSID3', enabled: false, band: '2.4GHz'),
    RouterApInfo(id: 'DEV.WIFI.AP4', essid: 'SSID4', enabled: false, band: '2.4GHz'),
    RouterApInfo(
      id: 'DEV.WIFI.AP5',
      essid: 'MULTAZAM',
      enabled: true,
      band: '5GHz',
    ),
    RouterApInfo(id: 'DEV.WIFI.AP6', essid: 'SSID6', enabled: false, band: '5GHz'),
    RouterApInfo(id: 'DEV.WIFI.AP7', essid: 'SSID7', enabled: false, band: '5GHz'),
    RouterApInfo(id: 'DEV.WIFI.AP8', essid: 'SSID8', enabled: false, band: '5GHz'),
  ];

  final Map<String, String> policies = {};
  final List<RouterAclRule> rules = [];
  int _ruleCounter = 0;

  String username = 'user';
  String password = 'user';

  /// Bila diisi, setiap login gagal dengan error ini.
  RouterException? loginError;

  /// Bila diisi, operasi terlindung berikutnya gagal dengan error ini lalu
  /// dikosongkan (mis. untuk mensimulasikan sesi kedaluwarsa).
  RouterException? nextError;

  /// Error sekali pakai untuk operasi tertentu.
  RouterException? failNextFetch;
  RouterException? failNextBlock;
  RouterException? failNextUnblock;

  RouterSnapshot snapshot() => RouterSnapshot(
        accessPoints: [
          for (final ap in aps) ap.copyWith(aclPolicy: policies[ap.id] ?? 'Disabled'),
        ],
        rules: List.of(rules),
        fetchedAt: DateTime(2026, 12, 19, 14, 30),
      );
}

/// Klien router palsu untuk menguji controller dan UI tanpa jaringan.
class FakeRouterClient implements RouterClient {
  FakeRouterClient(this.state, {this.baseUri});

  final FakeRouterState state;
  final Uri? baseUri;
  bool loggedIn = false;
  bool closed = false;
  int loginCalls = 0;
  final List<String> calls = [];

  @override
  Future<void> login({
    required String username,
    required String password,
  }) async {
    loginCalls++;
    calls.add('login:$username');
    final error = state.loginError;
    if (error != null) throw error;
    if (username != state.username || password != state.password) {
      throw RouterException(
        'Nama pengguna atau kata sandi router ditolak. Periksa kembali.',
        kind: RouterErrorKind.auth,
      );
    }
    loggedIn = true;
  }

  void _requireSession(String operation) {
    calls.add(operation);
    if (closed) {
      throw RouterException(
        'Sesi router sudah ditutup.',
        kind: RouterErrorKind.closed,
      );
    }
    if (!loggedIn) {
      throw RouterException(
        'Sesi login router berakhir. Silakan hubungkan ulang.',
        kind: RouterErrorKind.session,
      );
    }
    final error = state.nextError;
    if (error != null) {
      state.nextError = null;
      if (error.kind == RouterErrorKind.session) loggedIn = false;
      throw error;
    }
  }

  @override
  Future<RouterSnapshot> fetchSnapshot() async {
    _requireSession('fetchSnapshot');
    final error = state.failNextFetch;
    if (error != null) {
      state.failNextFetch = null;
      throw error;
    }
    return state.snapshot();
  }

  @override
  Future<RouterSnapshot> blockDevice(String mac, {String? label}) async {
    _requireSession('blockDevice:${mac.toLowerCase()}');
    final error = state.failNextBlock;
    if (error != null) {
      state.failNextBlock = null;
      throw error;
    }
    final target = mac.toLowerCase();
    for (final ap in state.aps.where((a) => a.enabled)) {
      final exists = state.rules
          .any((r) => r.interfaceId == ap.id && r.mac == target);
      if (!exists) {
        state._ruleCounter++;
        final tag = ap.id.split('.').last.toLowerCase();
        state.rules.add(
          RouterAclRule(
            instId: 'DEV.ACL${state._ruleCounter}',
            name: 'LM-$tag-${state._ruleCounter}',
            interfaceId: ap.id,
            mac: target,
          ),
        );
      }
      state.policies[ap.id] = 'Ban';
    }
    return state.snapshot();
  }

  @override
  Future<RouterSnapshot> unblockDevice(String mac) async {
    _requireSession('unblockDevice:${mac.toLowerCase()}');
    final error = state.failNextUnblock;
    if (error != null) {
      state.failNextUnblock = null;
      throw error;
    }
    final target = mac.toLowerCase();
    state.rules.removeWhere((r) => r.mac == target);
    for (final ap in state.aps) {
      if (state.policies[ap.id] == 'Ban' &&
          !state.rules.any((r) => r.interfaceId == ap.id)) {
        state.policies[ap.id] = 'Disabled';
      }
    }
    return state.snapshot();
  }

  @override
  Future<void> close() async {
    closed = true;
    calls.add('close');
  }
}
