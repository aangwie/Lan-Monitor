import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/models/device.dart';
import 'package:lanmonitor/models/network_interface_info.dart';
import 'package:lanmonitor/models/router_settings.dart';
import 'package:lanmonitor/models/scan_settings.dart';
import 'package:lanmonitor/services/lan_scanner.dart';
import 'package:lanmonitor/services/oui_service.dart';
import 'package:lanmonitor/services/platform_shell.dart';
import 'package:lanmonitor/services/router_client.dart';
import 'package:lanmonitor/services/storage_service.dart';
import 'package:lanmonitor/state/monitor_controller.dart';

import 'fakes.dart';

Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
  String reason = 'kondisi',
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > timeout) {
      fail('Timeout menunggu $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

final router = scanned(
  ip: '192.168.1.1',
  mac: '58:D3:12:D3:41:C5',
  hostname: 'router',
  vendor: 'zte corporation',
  kind: DeviceKind.router,
  ports: [53, 80, 443],
);

final pc = scanned(
  ip: '192.168.1.10',
  mac: 'D8:50:E6:AA:BB:CC',
  hostname: 'DESKTOP-ABC123',
  vendor: 'ASUSTek COMPUTER INC.',
  kind: DeviceKind.computer,
  ports: [445, 3389],
);

final phone = scanned(
  ip: '192.168.1.20',
  mac: '3C:5A:37:11:22:33',
  hostname: 'Galaxy-S21',
  vendor: 'Samsung Electronics Co.,Ltd',
  kind: DeviceKind.mobile,
);

final tablet = scanned(
  ip: '192.168.1.21',
  mac: 'DA:A1:19:00:00:09',
  hostname: 'iPad',
  vendor: 'MAC Acak / Privat',
  kind: DeviceKind.mobile,
);

const wifi = WifiStatus(
  ssid: 'MULTAZAM',
  signalPercent: 99,
  radioType: '802.11n',
  bssid: '58:D3:12:D3:41:C5',
);

Device storedDevice(
  ScannedDevice s, {
  required DateTime firstSeen,
  required DateTime lastSeen,
  bool online = false,
  bool isNew = false,
  String network = '192.168.1.0/24',
}) =>
    Device(
      id: s.mac ?? 'ip:${s.ip}',
      ip: s.ip,
      mac: s.mac,
      hostname: s.hostname,
      vendor: s.vendor,
      kind: s.kind,
      openPorts: s.openPorts,
      firstSeen: firstSeen,
      lastSeen: lastSeen,
      online: online,
      isNew: isNew,
      network: network,
    );

class Env {
  Env({
    required this.tempDir,
    required this.storage,
    required this.networkInfo,
    required this.scanner,
    required this.controller,
    required this.routerState,
    required this.routerClients,
  });

  final Directory tempDir;
  final StorageService storage;
  final FakeNetworkInfoService networkInfo;
  final FakeScanner scanner;
  final MonitorController controller;
  final FakeRouterState routerState;
  final List<FakeRouterClient> routerClients;
  bool _controllerDisposed = false;

  Future<List<Device>> savedDevices() async {
    await controller.flushPendingSaves();
    return storage.loadDevices();
  }

  Future<ScanSettings> savedSettings() async {
    await controller.flushPendingSaves();
    return storage.loadSettings();
  }

  Future<RouterSettings> savedRouterSettings() async {
    await controller.flushPendingSaves();
    return storage.loadRouterSettings();
  }

  /// Menutup controller sekali saja (aman dipanggil dari tes maupun tearDown).
  void disposeController() {
    if (_controllerDisposed) return;
    _controllerDisposed = true;
    controller.dispose();
  }

  Future<void> dispose() async {
    disposeController();
    await controller.flushPendingSaves();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

Future<Env> createEnv({
  List<Device> stored = const [],
  ScanSettings settings = const ScanSettings(intervalSeconds: 0),
  RouterSettings? routerSettings,
  List<List<ScannedDevice>> results = const [],
  List<NetworkInterfaceInfo> interfaces = const [tailscaleInterface, wifiInterface],
  WifiStatus? wifiStatus = wifi,
  ProcessRunner? runner,
  FakeRouterState? routerState,
  bool init = true,
}) async {
  final tempDir = await Directory.systemTemp.createTemp('lanmonitor_ctrl_');
  final storage = StorageService(
    Directory('${tempDir.path}${Platform.pathSeparator}data'),
    exportDirectory: Directory('${tempDir.path}${Platform.pathSeparator}export'),
  );
  if (stored.isNotEmpty) await storage.saveDevices(stored);
  await storage.saveSettings(settings);
  if (routerSettings != null) {
    await storage.saveRouterSettings(routerSettings);
  }
  final networkInfo = FakeNetworkInfoService(
    interfaces: List.of(interfaces),
    wifi: wifiStatus,
    runner: runner,
  );
  final scanner = FakeScanner(oui: OuiService.empty(), results: [...results]);
  final fakeRouter = routerState ?? FakeRouterState();
  final routerClients = <FakeRouterClient>[];
  final controller = MonitorController(
    networkInfo: networkInfo,
    scanner: scanner,
    storage: storage,
    routerClientFactory: (baseUri) {
      final client = FakeRouterClient(fakeRouter, baseUri: baseUri);
      routerClients.add(client);
      return client;
    },
  );
  final env = Env(
    tempDir: tempDir,
    storage: storage,
    networkInfo: networkInfo,
    scanner: scanner,
    controller: controller,
    routerState: fakeRouter,
    routerClients: routerClients,
  );
  if (init) {
    await controller.init();
    await waitFor(
      () => controller.ready && !controller.scanning,
      reason: 'pemindaian awal selesai',
    );
  }
  return env;
}

void main() {
  test('init memilih Wi-Fi (bukan Tailscale), memindai, dan menyimpan hasil', () async {
    final env = await createEnv(results: [
      [router, pc],
    ]);
    addTearDown(env.dispose);
    final c = env.controller;

    expect(c.ready, isTrue);
    expect(c.selectedInterface?.alias, 'Wi-Fi');
    expect(c.interfaces, hasLength(2));
    expect(c.selectedIsWifi, isTrue);
    expect(env.networkInfo.detectCalls, 1);

    // Data WiFi dimuat asinkron.
    await waitFor(() => c.wifiStatus != null, reason: 'status wifi');
    expect(c.wifiStatus?.ssid, 'MULTAZAM');

    expect(c.currentNetworkKey, '192.168.1.0/24');
    expect(c.devices.map((d) => d.ip), ['192.168.1.1', '192.168.1.10']);
    expect(c.onlineCount, 2);
    expect(c.offlineCount, 0);
    expect(c.totalCount, 2);
    // Pemindaian pertama = baseline, tidak ada yang ditandai baru.
    expect(c.newCount, 0);
    expect(c.showNewBanner, isFalse);
    expect(c.error, isNull);
    expect(c.lastScanAt, isNotNull);
    expect(c.lastOutcome?.hostsProbed, 254);
    expect(c.progress, isNull);

    final saved = await env.savedDevices();
    expect(saved, hasLength(2));
    expect(saved.first.network, '192.168.1.0/24');
    expect(saved.first.openPorts, [53, 80, 443]);
    await c.flushPendingSaves();
    final json = jsonDecode(
      await File('${env.storage.dataPath}${Platform.pathSeparator}devices.json')
          .readAsString(),
    );
    expect(json['version'], 1);

    expect(c.nextScanIn, isNull); // interval 0 = otomatis nonaktif
  });

  test('pemindaian berikutnya: perangkat baru ditandai, yang hilang jadi offline', () async {
    final now = DateTime.now();
    final env = await createEnv(
      stored: [
        storedDevice(router, firstSeen: now.subtract(const Duration(days: 1)), lastSeen: now.subtract(const Duration(hours: 2))),
        storedDevice(pc, firstSeen: now.subtract(const Duration(days: 1)), lastSeen: now.subtract(const Duration(hours: 2))),
      ],
      results: [
        [router, pc, phone],
        [router, phone],
        [router, phone, tablet],
      ],
    );
    addTearDown(env.dispose);
    final c = env.controller;

    // Scan #1 (setelah init): phone baru, pc online kembali, firstSeen lama dipertahankan.
    expect(c.totalCount, 3);
    expect(c.newCount, 1);
    expect(c.newDevices.single.hostname, 'Galaxy-S21');
    expect(c.showNewBanner, isTrue);
    final pcDevice = c.devices.firstWhere((d) => d.ip == '192.168.1.10');
    expect(pcDevice.online, isTrue);
    expect(
      pcDevice.firstSeen.difference(now.subtract(const Duration(days: 1))).inSeconds.abs(),
      lessThan(2),
    );
    final phoneDevice = c.devices.firstWhere((d) => d.ip == '192.168.1.20');
    expect(phoneDevice.id, '3C:5A:37:11:22:33');
    expect(phoneDevice.isNew, isTrue);
    final phoneFirstSeen = phoneDevice.firstSeen;

    // Scan #2: pc tidak terlihat -> offline; phone tetap baru.
    await c.scanNow();
    expect(env.scanner.scanCalls, 2);
    expect(c.totalCount, 3);
    expect(c.onlineCount, 2);
    expect(c.offlineCount, 1);
    final pcAfter = c.devices.firstWhere((d) => d.ip == '192.168.1.10');
    expect(pcAfter.online, isFalse);
    expect(c.devices.last.ip, '192.168.1.10', reason: 'offline diurutkan paling bawah');
    expect(c.newCount, 1);

    // Tandai dilihat -> badge & banner hilang.
    c.markSeen(phoneDevice.id);
    expect(c.newCount, 0);
    expect(c.showNewBanner, isFalse);
    expect(c.devices.firstWhere((d) => d.ip == '192.168.1.20').isNew, isFalse);

    // Scan #3: tablet baru -> banner muncul lagi.
    await c.scanNow();
    expect(c.newCount, 1);
    expect(c.newDevices.single.hostname, 'iPad');
    expect(c.showNewBanner, isTrue);
    expect(c.devices.firstWhere((d) => d.ip == '192.168.1.20').firstSeen, phoneFirstSeen);

    // Tutup banner: perangkat tetap ditandai baru sampai ditandai dilihat.
    c.dismissNewBanner();
    expect(c.showNewBanner, isFalse);
    expect(c.newCount, 1);
    c.markAllSeen();
    expect(c.newCount, 0);
    expect(c.showNewBanner, isFalse);
    expect(c.devices.where((d) => d.online).every((d) => !d.isNew), isTrue);
  });

  test('perangkat tanpa MAC yang kemudian punya MAC digabung, bukan duplikat', () async {
    final first = scanned(ip: '192.168.1.20', kind: DeviceKind.mobile);
    final second = scanned(
      ip: '192.168.1.20',
      mac: '3C:5A:37:11:22:33',
      hostname: 'Galaxy-S21',
      vendor: 'Samsung Electronics Co.,Ltd',
      kind: DeviceKind.mobile,
      ports: [80],
    );
    final now = DateTime.now();
    final env = await createEnv(
      // Belum ada data untuk jaringan ini -> scan pertama baseline.
      stored: [
        Device(
          id: 'ip:192.168.1.20',
          ip: '192.168.1.20',
          kind: DeviceKind.mobile,
          firstSeen: now.subtract(const Duration(days: 3)),
          lastSeen: now.subtract(const Duration(days: 3)),
          network: '192.168.1.0/24',
        ),
      ],
      results: [
        [first],
        [second],
      ],
    );
    addTearDown(env.dispose);
    final c = env.controller;

    expect(c.devices, hasLength(1));
    final afterFirst = c.devices.single;
    expect(afterFirst.id, 'ip:192.168.1.20');
    expect(afterFirst.online, isTrue);
    expect(afterFirst.hostname, isNull);

    await c.scanNow();
    expect(c.devices, hasLength(1), reason: 'tidak boleh ada duplikat');
    final afterSecond = c.devices.single;
    expect(afterSecond.id, '3C:5A:37:11:22:33');
    expect(afterSecond.mac, '3C:5A:37:11:22:33');
    expect(afterSecond.hostname, 'Galaxy-S21');
    expect(afterSecond.openPorts, [80]);
    // firstSeen lama dipertahankan karena perangkat yang sama.
    expect(afterSecond.firstSeen.difference(now.subtract(const Duration(days: 3))).inSeconds.abs(), lessThan(2));
    // Perangkat yang sudah tercatat sebelumnya tidak ditandai baru.
    expect(afterSecond.isNew, isFalse);
  });

  test('forgetDevice, forgetOffline, dan resetAllData', () async {
    final now = DateTime.now();
    final env = await createEnv(
      stored: [
        storedDevice(router, firstSeen: now, lastSeen: now),
        storedDevice(pc, firstSeen: now, lastSeen: now),
      ],
      results: [
        [router],
      ],
    );
    addTearDown(env.dispose);
    final c = env.controller;

    expect(c.offlineCount, 1);
    expect(c.devices.map((d) => d.ip), ['192.168.1.1', '192.168.1.10']);

    expect(c.forgetOffline(), 1);
    expect(c.devices.map((d) => d.ip), ['192.168.1.1']);
    expect(await env.savedDevices(), hasLength(1));
    expect(c.forgetOffline(), 0);

    c.forgetDevice(router.mac!);
    expect(c.devices, isEmpty);
    expect(await env.savedDevices(), isEmpty);

    // Reset menyeluruh memicu pemindaian baseline baru.
    env.scanner.results
      ..clear()
      ..addAll([
        [router, pc],
      ]);
    final callsBefore = env.scanner.scanCalls;
    await c.resetAllData();
    await waitFor(() => !c.scanning && env.scanner.scanCalls > callsBefore, reason: 'scan setelah reset');
    expect(c.totalCount, 2);
    expect(c.newCount, 0, reason: 'setelah reset, semua dianggap baseline');
    expect((await env.savedDevices()), hasLength(2));
  });

  test('multi-jaringan: perangkat dipisah per subnet, override subnet bekerja', () async {
    final now = DateTime.now();
    final env = await createEnv(
      stored: [
        storedDevice(router, firstSeen: now, lastSeen: now),
      ],
      results: [
        [router],
      ],
    );
    addTearDown(env.dispose);
    final c = env.controller;
    expect(c.totalCount, 1);

    // Pindah ke Tailscale: daftar kosong, data Wi-Fi tidak terhapus.
    env.scanner.results
      ..clear()
      ..addAll([<ScannedDevice>[]]);
    await c.selectInterface(tailscaleInterface);
    await waitFor(() => !c.scanning && env.scanner.scanCalls == 2, reason: 'scan tailscale');
    expect(c.selectedInterface?.alias, 'Tailscale');
    expect(c.currentNetworkKey, '100.69.186.108/32');
    expect(c.devices, isEmpty);
    expect((await env.savedDevices()).length, 1);

    // Kembali ke Wi-Fi: scan kosong membuat perangkat lama offline, bukan hilang.
    await c.selectInterface(wifiInterface);
    await waitFor(() => !c.scanning && env.scanner.scanCalls == 3, reason: 'scan wifi lagi');
    expect(c.currentNetworkKey, '192.168.1.0/24');
    expect(c.totalCount, 1);
    expect(c.offlineCount, 1);

    // Override subnet manual -> jaringan baru yang terpisah.
    await c.updateSettings(
      c.settings.copyWith(subnetOverride: '10.0.5.0/24', intervalSeconds: 0),
    );
    await waitFor(() => !c.scanning && env.scanner.scanCalls == 4, reason: 'scan override');
    expect(c.currentNetworkKey, '10.0.5.0/24');
    expect(c.devices, isEmpty);
    expect((await env.savedSettings()).subnetOverride, '10.0.5.0/24');

    // Hapus override -> kembali ke jaringan Wi-Fi.
    await c.updateSettings(c.settings.copyWith(subnetOverride: null));
    await waitFor(() => !c.scanning && env.scanner.scanCalls == 5, reason: 'scan override dihapus');
    expect(c.currentNetworkKey, '192.168.1.0/24');
    expect(c.totalCount, 1);
  });

  test('pengaturan tersimpan, opsi pemindaian diteruskan ke scanner', () async {
    final env = await createEnv(results: [
      [router],
    ]);
    addTearDown(env.dispose);
    final c = env.controller;
    expect(c.lastOutcome?.portsScanned, isTrue);

    final next = c.settings.copyWith(
      intervalSeconds: 60,
      pingTimeoutMs: 1000,
      scanPorts: false,
      resolveNetbios: false,
      reverseDns: false,
      notifyNewDevices: false,
      subnetOverride: '192.168.1.0/24',
    );
    // Bungkus scanner untuk memeriksa pengaturan yang dipakai.
    await c.updateSettings(next);
    await waitFor(() => !c.scanning && env.scanner.scanCalls == 2, reason: 'scan pengaturan');
    final saved = await env.savedSettings();
    expect(saved.intervalSeconds, 60);
    expect(saved.pingTimeoutMs, 1000);
    expect(saved.scanPorts, isFalse);
    expect(saved.resolveNetbios, isFalse);
    expect(saved.reverseDns, isFalse);
    expect(saved.notifyNewDevices, isFalse);
    expect(saved.subnetOverride, '192.168.1.0/24');
    expect(c.lastOutcome?.portsScanned, isFalse);

    // Interval > 0 -> hitung mundur aktif.
    expect(c.nextScanIn, isNotNull);
    expect(c.nextScanIn!.inSeconds, greaterThan(55));

    // Nonaktifkan lagi -> ticker berhenti.
    await c.updateSettings(c.settings.copyWith(intervalSeconds: 0));
    await waitFor(() => !c.scanning && env.scanner.scanCalls == 3, reason: 'scan nonaktif');
    expect(c.nextScanIn, isNull);
  });

  test('kesalahan scanner ditangkap sebagai pesan error dan bisa pulih', () async {
    final env = await createEnv(results: [
      [router],
    ]);
    addTearDown(env.dispose);
    final c = env.controller;

    env.scanner.errorToThrow = StateError('adaptor bermasalah');
    await c.scanNow();
    expect(c.error, contains('Pemindaian gagal'));
    expect(c.scanning, isFalse);
    expect(c.totalCount, 1, reason: 'daftar lama tetap dipertahankan');

    env.scanner.errorToThrow = null;
    await c.scanNow();
    expect(c.error, isNull);
    expect(c.scanning, isFalse);
  });

  test('berpindah antarmuka saat scan berjalan mengabaikan hasil scan lama', () async {
    final env = await createEnv(results: [
      [router],
    ], init: false);
    addTearDown(env.dispose);
    final c = env.controller;
    final oldGate = Completer<void>();
    env.scanner.gate = oldGate;

    await c.init();
    await waitFor(() => c.scanning, reason: 'scan pertama mulai');
    expect(c.selectedInterface?.alias, 'Wi-Fi');

    // Pindah antarmuka saat scan lama masih tertahan.
    env.scanner.gate = null;
    env.scanner.results
      ..clear()
      ..addAll([
        [pc],
      ]);
    await c.selectInterface(tailscaleInterface);
    await waitFor(() => !c.scanning && c.devices.isNotEmpty, reason: 'scan baru selesai');
    expect(c.currentNetworkKey, '100.69.186.108/32');
    expect(c.devices.single.ip, '192.168.1.10');
    expect(c.devices.single.network, '100.69.186.108/32');

    // Scan lama yang dibatalkan tidak boleh menimpa state scan baru.
    oldGate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(c.devices.single.ip, '192.168.1.10');
    expect(c.currentNetworkKey, '100.69.186.108/32');
    expect(c.scanning, isFalse);
  });

  test('ekspor CSV berisi kolom lengkap dan aman untuk Excel', () async {
    final env = await createEnv(results: [
      [router, pc, phone],
    ]);
    addTearDown(env.dispose);
    final c = env.controller;

    final path = await c.exportCsv();
    final file = File(path);
    expect(await file.exists(), isTrue);
    expect(file.path, contains('export'));
    expect(file.path, endsWith('.csv'));

    final content = await file.readAsString();
    final lines = const LineSplitter().convert(content);
    expect(lines.first, 'sep=;');
    expect(
      lines[1],
      'Nama;Hostname;IP;MAC;Vendor;Tipe;Status;Port Terbuka;Layanan;Pertama Terlihat;Terakhir Terlihat;Jaringan',
    );
    expect(lines, hasLength(5)); // sep + header + 3 perangkat
    final pcLine = lines.firstWhere((l) => l.contains('DESKTOP-ABC123'));
    final cols = pcLine.split(';');
    expect(cols, hasLength(12));
    expect(cols[0], 'DESKTOP-ABC123');
    expect(cols[2], '192.168.1.10');
    expect(cols[3], 'D8:50:E6:AA:BB:CC');
    expect(cols[5], 'Komputer');
    expect(cols[6], 'Online');
    expect(cols[7], '445 3389');
    expect(cols[8], '445 SMB, 3389 Remote Desktop');
    expect(cols[11], '192.168.1.0/24');

    // Ekspor juga mencakup perangkat offline yang tersimpan.
    env.scanner.results
      ..clear()
      ..addAll([
        [router, phone],
      ]);
    await c.scanNow();
    final path2 = await c.exportCsv();
    final content2 = await File(path2).readAsString();
    expect(content2, contains('DESKTOP-ABC123'));
    expect(content2, contains(';Offline;'));
  });

  test('pemindaian otomatis berjalan sesuai interval', () async {
    final env = await createEnv(
      settings: const ScanSettings(intervalSeconds: 1),
      results: [
        [router],
      ],
    );
    addTearDown(env.dispose);
    final c = env.controller;
    expect(c.nextScanIn, isNotNull);
    final before = env.scanner.scanCalls;
    await waitFor(
      () => env.scanner.scanCalls > before && !c.scanning,
      timeout: const Duration(seconds: 4),
      reason: 'scan otomatis',
    );
    expect(env.scanner.scanCalls, greaterThan(before));
    expect(c.nextScanIn, isNotNull);
  });

  test('refreshInterfaces menemukan antarmuka baru saat sebelumnya tidak ada', () async {
    final env = await createEnv(
      interfaces: const [],
      results: [
        [router],
      ],
      init: false,
    );
    addTearDown(env.dispose);
    final c = env.controller;
    await c.init();
    await waitFor(() => c.ready, reason: 'init selesai');
    expect(c.selectedInterface, isNull);
    expect(c.devices, isEmpty);

    // Sambungkan Wi-Fi lalu deteksi ulang. Daftar antarmuka palsu bersifat
    // mutable sehingga bisa berubah seperti kondisi jaringan sebenarnya.
    (env.networkInfo.interfaces).add(wifiInterface);
    await c.refreshInterfaces();
    await waitFor(
      () => !c.scanning && c.devices.isNotEmpty,
      reason: 'scan setelah refresh',
    );
    expect(c.selectedInterface?.alias, 'Wi-Fi');
    expect(c.totalCount, 1);
    expect(c.error, isNull);
  });

  test('panduan blokir: routerAdminUrl memakai gateway dan membuka browser', () async {
    var exitCode = 0;
    final runner = FakeProcessRunner(
      (exe, args) => ShellResult(exitCode, '', ''),
    );
    final env = await createEnv(results: [
      [router],
    ], runner: runner);
    addTearDown(env.dispose);
    final c = env.controller;

    // Gateway Wi-Fi 192.168.1.1 dipakai sebagai alamat admin router.
    expect(c.routerAdminUrl, 'http://192.168.1.1/');
    expect(await c.openRouterAdmin(), isTrue);
    final call = runner.calls.single;
    if (Platform.isWindows) {
      expect(call, ['cmd', '/c', 'start', '', 'http://192.168.1.1/']);
    } else {
      expect(call.last, 'http://192.168.1.1/');
    }

    // Perintah gagal -> false, bukan exception.
    exitCode = 1;
    expect(await c.openRouterAdmin(), isFalse);

    // Antarmuka tanpa gateway (Tailscale): tetap menunjuk IP-nya sendiri.
    await c.selectInterface(tailscaleInterface);
    expect(c.routerAdminUrl, 'http://100.69.186.108/');
  });

  test('refreshInterfaces berpindah ke antarmuka lain bila antarmuka lama hilang', () async {
    final env = await createEnv(results: [
      [router],
    ]);
    addTearDown(env.dispose);
    final c = env.controller;
    expect(c.selectedInterface?.alias, 'Wi-Fi');

    final mutable = env.networkInfo.interfaces;
    mutable.removeWhere((i) => i.alias == 'Wi-Fi');
    env.scanner.results
      ..clear()
      ..addAll([<ScannedDevice>[]]);
    final callsBefore = env.scanner.scanCalls;
    await c.refreshInterfaces();
    await waitFor(
      () => !c.scanning && env.scanner.scanCalls > callsBefore,
      reason: 'scan setelah antarmuka hilang',
    );
    expect(c.selectedInterface?.alias, 'Tailscale');
    expect(c.currentNetworkKey, '100.69.186.108/32');
  });

  group('router admin', () {
    Device deviceAt(Env env, String ip) =>
        env.controller.devices.firstWhere((d) => d.ip == ip);

    Device customDevice({
      required String ip,
      String? mac,
      String hostname = 'Uji',
    }) {
      final first = DateTime(2026, 12, 19, 10);
      return Device(
        id: mac ?? 'ip:$ip',
        ip: ip,
        mac: mac,
        hostname: hostname,
        vendor: null,
        kind: DeviceKind.computer,
        openPorts: const [],
        firstSeen: first,
        lastSeen: first,
        online: true,
        isNew: false,
        network: '192.168.1.0/24',
      );
    }

    test('init memuat akun router tersimpan dan status awal terputus',
        () async {
      final env = await createEnv(
        results: [
          [router, pc, phone],
        ],
        routerSettings: const RouterSettings(
          username: 'user',
          password: 'rahasia',
          rememberPassword: true,
        ),
      );
      addTearDown(env.dispose);
      final c = env.controller;
      expect(c.routerSettings.username, 'user');
      expect(c.routerSettings.password, 'rahasia');
      expect(c.routerSettings.rememberPassword, isTrue);
      expect(c.routerConnected, isFalse);
      expect(c.routerStatus, RouterConnectionStatus.disconnected);
      expect(c.routerSnapshot, isNull);
      expect(c.routerError, isNull);
      expect(c.routerBusy, isFalse);
      expect(c.routerGateway, '192.168.1.1');
      expect(c.routerBaseUri.toString(), 'http://192.168.1.1/');
      expect(env.routerClients, isEmpty);
    });

    test('kredensial hanya ditulis ke router.json bila "ingat" dicentang',
        () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;

      // Ingat = false: kata sandi tidak ditulis ke berkas.
      expect(
        await c.connectRouter(
          username: 'user',
          password: 'user',
          rememberPassword: false,
        ),
        isTrue,
      );
      final saved = await env.savedRouterSettings();
      expect(saved.username, 'user');
      expect(saved.password, isEmpty);
      expect(saved.rememberPassword, isFalse);
      final raw =
          await File('${c.dataPath}${Platform.pathSeparator}router.json')
              .readAsString();
      expect(raw, isNot(contains('"password":"user"')));
      // Sesi yang sedang berjalan tetap dapat login ulang dari memori.
      expect(c.routerSettings.password, 'user');

      // Ingat = true: kata sandi ikut tersimpan.
      expect(
        await c.connectRouter(
          username: 'user',
          password: 'user',
          rememberPassword: true,
        ),
        isTrue,
      );
      final saved2 = await env.savedRouterSettings();
      expect(saved2.password, 'user');
      expect(saved2.rememberPassword, isTrue);
      // Klien lama ditutup saat terhubung ulang.
      expect(env.routerClients.first.closed, isTrue);
      expect(c.routerConnected, isTrue);

      // Berkas lama dengan sandi dihapus lagi saat "ingat" dimatikan.
      expect(
        await c.connectRouter(
          username: 'user',
          password: 'user',
          rememberPassword: false,
        ),
        isTrue,
      );
      final saved3 = await env.savedRouterSettings();
      expect(saved3.password, isEmpty);
      expect(saved3.rememberPassword, isFalse);
    });

    test('connectRouter memvalidasi input dan menangani login gagal',
        () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;

      expect(await c.connectRouter(username: ' ', password: 'user'), isFalse);
      expect(c.routerStatus, RouterConnectionStatus.failed);
      expect(c.routerError, contains('wajib diisi'));
      expect(env.routerClients, isEmpty);

      // Password salah: pesan dari klien, tidak terhubung, klien ditutup.
      expect(
        await c.connectRouter(username: 'user', password: 'salah'),
        isFalse,
      );
      expect(c.routerConnected, isFalse);
      expect(c.routerStatus, RouterConnectionStatus.failed);
      expect(c.routerError, contains('ditolak'));
      expect(c.routerBusy, isFalse);
      expect(env.routerClients, hasLength(1));
      expect(
        env.routerClients.single.baseUri.toString(),
        'http://192.168.1.1/',
      );
      expect(env.routerClients.single.loggedIn, isFalse);
      expect(env.routerClients.single.closed, isTrue);

      // Password benar: terhubung dan snapshot langsung dimuat.
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );
      expect(c.routerConnected, isTrue);
      expect(c.routerStatus, RouterConnectionStatus.connected);
      expect(c.routerError, isNull);
      expect(c.routerBusy, isFalse);
      expect(
        c.routerSnapshot!.activeAps.map((a) => a.id),
        ['DEV.WIFI.AP1', 'DEV.WIFI.AP5'],
      );
      expect(env.routerClients, hasLength(2));
      expect(env.routerClients.last.loggedIn, isTrue);
      expect(env.routerClients.last.calls, contains('fetchSnapshot'));

      // Putuskan sesi: klien ditutup dan state dibersihkan.
      final client = env.routerClients.last;
      await c.disconnectRouter();
      expect(c.routerConnected, isFalse);
      expect(c.routerStatus, RouterConnectionStatus.disconnected);
      expect(c.routerSnapshot, isNull);
      expect(c.routerError, isNull);
      expect(client.closed, isTrue);
    });

    test('blokir otomatis dan buka blokir lewat Access Control', () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;
      final phoneDevice = deviceAt(env, '192.168.1.20');

      // Belum terhubung: ditolak dengan pesan jelas tanpa membuat klien.
      expect(await c.blockDeviceAtRouter(phoneDevice), isFalse);
      expect(c.routerError, contains('Belum terhubung'));
      expect(env.routerClients, isEmpty);

      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );
      expect(await c.blockDeviceAtRouter(phoneDevice), isTrue);
      expect(c.routerError, isNull);
      expect(c.routerBusy, isFalse);
      expect(c.routerSnapshot!.isMacBlocked('3C:5A:37:11:22:33'), isTrue);
      expect(
        c.routerSnapshot!.blockStatusFor(phoneDevice.mac).isFullyBlocked,
        isTrue,
      );
      expect(env.routerState.rules, hasLength(2));
      expect(env.routerState.policies['DEV.WIFI.AP1'], 'Ban');
      expect(env.routerState.policies['DEV.WIFI.AP5'], 'Ban');
      // AP nonaktif tidak diubah.
      expect(env.routerState.policies['DEV.WIFI.AP2'], 'Disabled');

      expect(await c.unblockDeviceAtRouter(phoneDevice), isTrue);
      expect(c.routerError, isNull);
      expect(c.routerSnapshot!.isMacBlocked('3C:5A:37:11:22:33'), isFalse);
      expect(env.routerState.rules, isEmpty);
      expect(
        env.routerState.policies.values.every((p) => p == 'Disabled'),
        isTrue,
      );

      // Tanpa aturan: unblock tetap sukses (idempoten).
      expect(await c.unblockDeviceAtRouter(phoneDevice), isTrue);
    });

    test('komputer sendiri, gateway, dan perangkat tanpa MAC tidak diblokir',
        () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );

      final routerDevice = deviceAt(env, '192.168.1.1');
      expect(c.isSelfOrGatewayDevice(routerDevice), isTrue);
      expect(await c.blockDeviceAtRouter(routerDevice), isFalse);
      expect(c.routerError, contains('router/gateway'));

      final selfDevice = customDevice(ip: '192.168.1.7', mac: '04:EA:56:85:59:D0');
      expect(c.isSelfOrGatewayDevice(selfDevice), isTrue);
      expect(await c.blockDeviceAtRouter(selfDevice), isFalse);
      expect(c.routerError, contains('router/gateway'));

      final noMac = customDevice(ip: '192.168.1.99');
      expect(c.isSelfOrGatewayDevice(noMac), isFalse);
      expect(await c.blockDeviceAtRouter(noMac), isFalse);
      expect(c.routerError, contains('Alamat MAC'));

      // Tidak ada perintah blokir yang sampai ke router.
      expect(
        env.routerClients.single.calls.where((x) => x.startsWith('block')),
        isEmpty,
      );
      expect(env.routerState.rules, isEmpty);
      expect(c.routerBusy, isFalse);
    });

    test('sesi kedaluwarsa di-login ulang otomatis sekali', () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );
      final first = env.routerClients.single;
      final phoneDevice = deviceAt(env, '192.168.1.20');

      env.routerState.nextError =
          RouterException('Sesi habis', kind: RouterErrorKind.session);
      expect(await c.refreshRouter(), isTrue);
      expect(env.routerClients, hasLength(2));
      final second = env.routerClients.last;
      expect(second.loginCalls, 1);
      expect(first.closed, isTrue);
      expect(c.routerConnected, isTrue);
      expect(c.routerError, isNull);
      expect(c.routerBusy, isFalse);

      // Sesi habis saat blokir: login ulang memakai kredensial di memori lalu
      // operasi diulang pada klien baru.
      env.routerState.nextError =
          RouterException('Sesi habis', kind: RouterErrorKind.session);
      expect(await c.blockDeviceAtRouter(phoneDevice), isTrue);
      expect(env.routerClients, hasLength(3));
      expect(env.routerClients.last.loginCalls, 1);
      expect(second.closed, isTrue);
      expect(c.routerSnapshot!.isMacBlocked(phoneDevice.mac), isTrue);
      expect(c.routerConnected, isTrue);
    });

    test('login ulang gagal: sesi diputus dan pesan error ditampilkan',
        () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );
      env.routerState.nextError =
          RouterException('Sesi habis', kind: RouterErrorKind.session);
      env.routerState.loginError = RouterException(
        'Akun dikunci sementara.',
        kind: RouterErrorKind.locked,
      );

      expect(await c.refreshRouter(), isFalse);
      expect(c.routerConnected, isFalse);
      expect(c.routerStatus, RouterConnectionStatus.failed);
      expect(c.routerError, 'Akun dikunci sementara.');
      expect(c.routerBusy, isFalse);
      expect(c.routerSnapshot, isNull);
      expect(env.routerClients, hasLength(2));
      expect(env.routerClients.every((cl) => cl.closed), isTrue);

      // Tanpa sesi, refresh berikutnya langsung false tanpa klien baru.
      expect(await c.refreshRouter(), isFalse);
      expect(env.routerClients, hasLength(2));
    });

    test('kegagalan router biasa tidak memutus sesi', () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );
      final phoneDevice = deviceAt(env, '192.168.1.20');

      env.routerState.failNextBlock = RouterException(
        'Router menolak perubahan.',
        kind: RouterErrorKind.router,
      );
      expect(await c.blockDeviceAtRouter(phoneDevice), isFalse);
      expect(c.routerError, 'Router menolak perubahan.');
      expect(c.routerConnected, isTrue);
      expect(c.routerBusy, isFalse);
      expect(env.routerState.rules, isEmpty);

      // Percobaan berikutnya berhasil tanpa login ulang.
      expect(await c.blockDeviceAtRouter(phoneDevice), isTrue);
      expect(c.routerError, isNull);
      expect(env.routerClients, hasLength(1));

      env.routerState.failNextFetch = RouterException(
        'Gagal membaca status router.',
        kind: RouterErrorKind.protocol,
      );
      expect(await c.refreshRouter(), isFalse);
      expect(c.routerError, 'Gagal membaca status router.');
      expect(c.routerConnected, isTrue);
      expect(c.routerSnapshot, isNotNull);
      expect(c.routerBusy, isFalse);
      expect(env.routerClients, hasLength(1));
    });

    test('ganti antarmuka dan dispose menutup sesi router', () async {
      final env = await createEnv(results: [
        [router, pc, phone],
      ]);
      addTearDown(env.dispose);
      final c = env.controller;
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );
      final client = env.routerClients.single;

      await c.selectInterface(tailscaleInterface);
      expect(c.routerConnected, isFalse);
      expect(c.routerStatus, RouterConnectionStatus.disconnected);
      expect(c.routerSnapshot, isNull);
      expect(c.routerBusy, isFalse);
      expect(client.closed, isTrue);
      expect(c.routerGateway, isNull);
      expect(c.routerBaseUri, isNull);
      await waitFor(() => !c.scanning, reason: 'scan setelah ganti antarmuka');

      // Antarmuka tanpa gateway: connectRouter menolak dengan pesan jelas.
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isFalse,
      );
      expect(c.routerStatus, RouterConnectionStatus.failed);
      expect(c.routerError, contains('gateway'));
      expect(env.routerClients, hasLength(1));

      // Kembali ke Wi-Fi, terhubung lagi, lalu dispose menutup klien.
      await c.selectInterface(wifiInterface);
      await waitFor(() => !c.scanning, reason: 'scan Wi-Fi');
      expect(
        await c.connectRouter(username: 'user', password: 'user'),
        isTrue,
      );
      final second = env.routerClients.last;
      expect(second.closed, isFalse);
      env.disposeController();
      expect(second.closed, isTrue);
      await c.flushPendingSaves();
    });
  });
}
