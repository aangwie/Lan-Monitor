import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/app.dart';
import 'package:lanmonitor/app_info.dart';
import 'package:lanmonitor/models/device.dart';
import 'package:lanmonitor/models/network_interface_info.dart';
import 'package:lanmonitor/models/router_settings.dart';
import 'package:lanmonitor/models/scan_settings.dart';
import 'package:lanmonitor/services/lan_scanner.dart';
import 'package:lanmonitor/services/oui_service.dart';
import 'package:lanmonitor/services/platform_shell.dart';
import 'package:lanmonitor/services/storage_service.dart';
import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

final wRouter = scanned(
  ip: '192.168.1.1',
  mac: '58:D3:12:D3:41:C5',
  hostname: 'router',
  vendor: 'zte corporation',
  kind: DeviceKind.router,
  ports: [53, 80, 443],
);

final wPc = scanned(
  ip: '192.168.1.10',
  mac: 'D8:50:E6:AA:BB:CC',
  hostname: 'DESKTOP-ABC123',
  vendor: 'ASUSTek COMPUTER INC.',
  kind: DeviceKind.computer,
  ports: [445, 3389, 5357],
);

final wPhone = scanned(
  ip: '192.168.1.20',
  mac: '3C:5A:37:11:22:33',
  hostname: 'Galaxy-S21',
  vendor: 'Samsung Electronics Co.,Ltd',
  kind: DeviceKind.mobile,
  ports: [],
);

final wTablet = scanned(
  ip: '192.168.1.21',
  mac: 'DA:A1:19:00:00:09',
  hostname: 'iPad',
  vendor: 'MAC Acak / Privat',
  kind: DeviceKind.mobile,
  ports: [80],
);

const wWifi = WifiStatus(
  ssid: 'MULTAZAM',
  signalPercent: 99,
  radioType: '802.11n',
  bssid: '58:D3:12:D3:41:C5',
);

typedef Harness = ({
  MonitorController controller,
  FakeScanner scanner,
  FakeNetworkInfoService networkInfo,
  Directory dir,
  StorageService storage,
  FakeRouterState routerState,
  List<FakeRouterClient> routerClients,
});

Future<Harness> pumpLanMonitor(
  WidgetTester tester, {
  required List<List<ScannedDevice>> results,
  Size size = const Size(1440, 900),
  FakeRouterState? routerState,
  RouterSettings? routerSettings,
  Map<String, List<int>> openPortsByHost = const {},
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final dir = Directory.systemTemp.createTempSync('lanmonitor_widget_');
  final storage = StorageService(
    dir,
    exportDirectory: Directory('${dir.path}${Platform.pathSeparator}export'),
  );

  final networkInfo = FakeNetworkInfoService(
    interfaces: List.of([tailscaleInterface, wifiInterface]),
    wifi: wWifi,
    runner: FakeProcessRunner(
      (exe, args) => const ShellResult(
        0,
        'Reply from 192.168.1.10: bytes=32 time<1ms TTL=128',
        '',
      ),
    ),
  );
  final scanner = FakeScanner(
    oui: OuiService.empty(),
    results: [...results],
    portScanner: FakePortScanner(openPortsByHost),
  );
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

  // Semua I/O nyata (berkas, init, scan awal) harus dijalankan di zona async
  // nyata lewat runAsync; jika tidak, Future I/O tidak akan pernah selesai.
  await tester.runAsync(() async {
    await storage.saveSettings(const ScanSettings(intervalSeconds: 0));
    if (routerSettings != null) {
      await storage.saveRouterSettings(routerSettings);
    }
    await controller.init();
    final watch = Stopwatch()..start();
    while (!controller.ready || controller.scanning) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (watch.elapsedMilliseconds > 5000) break;
    }
    await controller.flushPendingSaves();
  });

  await tester.pumpWidget(LanMonitorApp(controller: controller));
  await tester.pumpAndSettle();

  addTearDown(() async {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  return (
    controller: controller,
    scanner: scanner,
    networkInfo: networkInfo,
    dir: dir,
    storage: storage,
    routerState: fakeRouter,
    routerClients: routerClients,
  );
}

void main() {
  testWidgets('menampilkan ringkasan jaringan, statistik, dan daftar perangkat',
      (tester) async {
    final h = await pumpLanMonitor(tester, results: [
      [wRouter, wPc, wPhone],
    ]);

    expect(find.text('LAN Monitor'), findsOneWidget);
    expect(find.text('MULTAZAM'), findsOneWidget);
    expect(find.text('Pemantau perangkat jaringan lokal'), findsOneWidget);
    expect(find.text('192.168.1.7'), findsWidgets);
    expect(find.text('192.168.1.0/24'), findsWidgets);
    expect(find.text('99%'), findsOneWidget);
    expect(find.text('Pemindaian otomatis nonaktif'), findsOneWidget);

    // Kartu statistik & ringkasan daftar.
    expect(find.text('Total Perangkat'), findsOneWidget);
    expect(find.text('3 tercatat · 3 ditampilkan'), findsOneWidget);
    expect(find.text('Perangkat Terdeteksi'), findsOneWidget);

    // Baris perangkat (layout lebar menampilkan MAC, tipe, dan port).
    expect(find.text('DESKTOP-ABC123'), findsOneWidget);
    expect(find.text('Galaxy-S21'), findsOneWidget);
    expect(find.text('D8:50:E6:AA:BB:CC'), findsOneWidget);
    expect(find.text('SMB'), findsNothing); // nama layanan hanya di tooltip/detail
    expect(find.text('445'), findsWidgets);
    expect(find.text('Baru'), findsOneWidget);
    expect(h.controller.totalCount, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pindai ulang menampilkan banner perangkat baru dan detail perangkat',
      (tester) async {
    final h = await pumpLanMonitor(tester, results: [
      [wRouter, wPc, wPhone],
      [wRouter, wPc, wPhone, wTablet],
    ]);

    expect(find.textContaining('perangkat baru terdeteksi'), findsNothing);

    await tester.tap(find.text('Pindai Sekarang'));
    await tester.pumpAndSettle();

    expect(h.scanner.scanCalls, 2);
    expect(find.text('1 perangkat baru terdeteksi'), findsOneWidget);
    expect(find.text('iPad'), findsNWidgets(2)); // baris + preview banner
    expect(find.text('BARU'), findsOneWidget);
    expect(find.text('4 tercatat · 4 ditampilkan'), findsOneWidget);

    // Buka detail perangkat baru -> isNew dibersihkan, dialog tampil.
    await tester.tap(find.text('iPad').last);
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('PORT TERBUKA'),
      ),
      findsOneWidget,
    );
    expect(find.text('80 · HTTP'), findsWidgets);
    expect(find.text('Salin IP'), findsOneWidget);
    expect(find.text('Salin MAC'), findsOneWidget);
    expect(find.text('Hapus dari Daftar'), findsOneWidget);

    // Ping dari dialog.
    await tester.tap(find.text('Ping'));
    await tester.pumpAndSettle();
    expect(find.text('Host merespons ping'), findsOneWidget);

    // Salin IP -> snackbar muncul, lalu hilang setelah durasi habis.
    await tester.tap(find.text('Salin IP'));
    await tester.pump();
    expect(find.text('Alamat IP disalin: 192.168.1.21'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Tutup dialog.
    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    // Banner hilang karena perangkat sudah dilihat.
    expect(find.textContaining('perangkat baru terdeteksi'), findsNothing);
    expect(find.text('BARU'), findsNothing);
    expect(h.controller.newCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('banner perangkat baru bisa ditutup tanpa menandai dilihat',
      (tester) async {
    final h = await pumpLanMonitor(tester, results: [
      [wRouter, wPc],
      [wRouter, wPc, wTablet],
    ]);

    await tester.tap(find.text('Pindai Sekarang'));
    await tester.pumpAndSettle();
    expect(find.text('1 perangkat baru terdeteksi'), findsOneWidget);

    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
    expect(find.text('1 perangkat baru terdeteksi'), findsNothing);
    expect(h.controller.newCount, 1);
    expect(find.text('BARU'), findsOneWidget);

    // Filter "Baru" hanya menampilkan perangkat baru.
    await tester.tap(find.text('Baru'));
    await tester.pumpAndSettle();
    expect(find.text('3 tercatat · 1 ditampilkan'), findsOneWidget);
    expect(find.text('iPad'), findsOneWidget);
    expect(find.text('DESKTOP-ABC123'), findsNothing);
  });

  testWidgets('pengaturan: validasi subnet, simpan, dan terapkan', (tester) async {
    final h = await pumpLanMonitor(tester, results: [
      [wRouter, wPc],
    ]);

    await tester.tap(find.byTooltip('Pengaturan'));
    await tester.pumpAndSettle();
    expect(find.text('Pemindaian Otomatis'), findsOneWidget);
    expect(find.text('Subnet Manual (opsional)'), findsOneWidget);

    final subnetField = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    expect(subnetField, findsOneWidget);

    // Subnet tidak valid ditolak.
    await tester.enterText(subnetField, '999.1.1.1/24');
    await tester.tap(find.text('Simpan & Pindai'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Format tidak valid'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(h.controller.settings.subnetOverride, isNull);

    // Subnet valid disimpan dan pemindaian ulang dimulai.
    await tester.enterText(subnetField, '192.168.99.0/24');
    await tester.tap(find.text('Simpan & Pindai'));
    await tester.pumpAndSettle();

    expect(find.byType(Dialog), findsNothing);
    expect(h.controller.settings.subnetOverride, '192.168.99.0/24');
    expect(h.controller.currentNetworkKey, '192.168.99.0/24');
    expect(h.controller.lastOutcome?.target.networkKey, '192.168.99.0/24');
    expect(h.scanner.scanCalls, 2);
    expect(find.text('Pemindaian otomatis nonaktif'), findsOneWidget);

    // Biarkan snackbar konfirmasi selesai.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('filter status, pencarian, dan keadaan kosong berfungsi',
      (tester) async {
    final h = await pumpLanMonitor(tester, results: [
      [wRouter, wPc, wPhone],
      [wRouter, wPhone], // DESKTOP-ABC123 hilang -> offline
    ]);

    await tester.tap(find.text('Pindai Sekarang'));
    await tester.pumpAndSettle();
    expect(h.controller.offlineCount, 1);

    await tester.tap(find.byKey(const ValueKey('filter-offline')));
    await tester.pumpAndSettle();
    expect(find.text('3 tercatat · 1 ditampilkan'), findsOneWidget);
    expect(find.text('DESKTOP-ABC123'), findsOneWidget);
    expect(find.text('router'), findsNothing);

    // Cari yang tidak ada -> keadaan kosong dengan tombol hapus filter.
    await tester.enterText(find.byType(TextField).first, 'tidak-ada-perangkat');
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada perangkat yang cocok'), findsOneWidget);

    await tester.tap(find.text('Hapus Filter'));
    await tester.pumpAndSettle();
    expect(find.text('3 tercatat · 3 ditampilkan'), findsOneWidget);
    expect(find.text('DESKTOP-ABC123'), findsOneWidget);

    // Cari berdasarkan IP.
    await tester.enterText(find.byType(TextField).first, '192.168.1.20');
    await tester.pumpAndSettle();
    expect(find.text('3 tercatat · 1 ditampilkan'), findsOneWidget);
    expect(find.text('Galaxy-S21'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ekspor CSV dari tombol UI menulis berkas', (tester) async {
    final h = await pumpLanMonitor(tester, results: [
      [wRouter, wPc],
    ]);

    await tester.tap(find.text('Ekspor CSV'));
    await tester.pump();

    final exportDir = Directory('${h.dir.path}${Platform.pathSeparator}export');
    String? content;
    for (var i = 0; i < 80 && (content == null || content.isEmpty); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (exportDir.existsSync()) {
        final files = exportDir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.csv'))
            .toList();
        if (files.isNotEmpty) {
          try {
            final text = files.single.readAsStringSync();
            if (text.isNotEmpty) content = text;
          } catch (_) {
            // Berkas mungkin masih ditulis.
          }
        }
      }
    }
    expect(content, isNotNull, reason: 'berkas CSV harus tertulis');
    expect(content, contains('DESKTOP-ABC123'));
    expect(content, contains('sep=;'));

    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('panduan blokir di router: buka admin & salin MAC', (tester) async {
    await pumpLanMonitor(tester, results: [
      [wRouter, wPc],
    ]);

    await tester.tap(find.text('DESKTOP-ABC123'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);

    await tester.tap(find.text('Blokir di Router'));
    await tester.pumpAndSettle();

    // Dialog panduan tampil di atas dialog detail.
    expect(find.byType(Dialog), findsNWidgets(2));
    expect(find.text('Blokir Perangkat di Router'), findsOneWidget);
    expect(find.text('Alamat admin router:'), findsOneWidget);
    expect(find.text('http://192.168.1.1/'), findsOneWidget);
    expect(find.text('Buka Admin Router'), findsOneWidget);
    expect(find.textContaining('memerlukan login admin'), findsOneWidget);

    // Gulir dialog ke tombol aksi, lalu buka halaman admin -> perintah
    // sistem dijalankan dan snackbar tampil.
    await tester.ensureVisible(find.text('Buka Admin Router'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buka Admin Router'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.textContaining('Membuka http://192.168.1.1/ di browser'), findsOneWidget);

    // Salin MAC dari dialog panduan (tombol terakhir = milik dialog teratas).
    await tester.ensureVisible(find.text('Salin MAC').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin MAC').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.text('Alamat MAC disalin: D8:50:E6:AA:BB:CC'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Tutup panduan lalu dialog detail.
    await tester.ensureVisible(find.byTooltip('Tutup panduan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tutup panduan'));
    await tester.pumpAndSettle();
    expect(find.text('Blokir Perangkat di Router'), findsNothing);
    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // Dialog blokir router berada di atas dialog detail; keduanya memakai
  // Dialog sehingga pencarian field dibatasi ke dialog router.
  Finder routerDialog() => find.ancestor(
        of: find.text('Blokir Perangkat di Router'),
        matching: find.byType(Dialog),
      );
  Finder routerFields() => find.descendant(
        of: routerDialog(),
        matching: find.byType(TextField),
      );
  Finder routerCheckbox() => find.descendant(
        of: routerDialog(),
        matching: find.byType(Checkbox),
      );
  Finder routerText(String text) => find.descendant(
        of: routerDialog(),
        matching: find.text(text),
      );

  // Dialog bisa bergulir saat kotak error/panel muncul, jadi gulir dulu ke
  // tombol sebelum mengetuk.
  Future<void> tapRouter(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> openRouterDialog(WidgetTester tester, String deviceName) async {
    await tester.tap(find.text(deviceName));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.ensureVisible(find.text('Blokir di Router'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blokir di Router'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNWidgets(2));
  }

  Future<void> closeRouterDialog(WidgetTester tester) async {
    await tester.ensureVisible(find.byTooltip('Tutup panduan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tutup panduan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  }

  testWidgets('blokir otomatis via router: login, blokir, buka blokir, putuskan',
      (tester) async {
    final h = await pumpLanMonitor(tester, results: [
      [wRouter, wPc, wPhone],
    ]);
    await openRouterDialog(tester, 'Galaxy-S21');

    // Form login tampil dengan pilihan ingat sandi.
    expect(find.text('Akun Admin Router'), findsOneWidget);
    expect(routerText('Hubungkan ke Router'), findsOneWidget);
    expect(routerFields(), findsNWidgets(2));
    expect(routerCheckbox(), findsOneWidget);

    // Kosong -> pesan validasi, tidak ada klien router yang dibuat.
    await tapRouter(tester, routerText('Hubungkan ke Router'));
    expect(
      find.text('Nama pengguna dan kata sandi admin router wajib diisi.'),
      findsWidgets,
    );
    expect(h.routerClients, isEmpty);

    // Password salah -> error dari router ditampilkan di kotak error.
    await tester.enterText(routerFields().at(0), 'user');
    await tester.enterText(routerFields().at(1), 'salah');
    await tapRouter(tester, routerText('Hubungkan ke Router'));
    expect(h.routerClients, hasLength(1));
    expect(h.controller.routerConnected, isFalse);
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(find.textContaining('ditolak'), findsWidgets);

    // Password benar -> panel blokir otomatis tampil.
    await tester.enterText(routerFields().at(1), 'user');
    await tapRouter(tester, routerText('Hubungkan ke Router'));
    expect(h.controller.routerConnected, isTrue);
    expect(find.text('Terhubung ke router'), findsOneWidget);
    expect(
      find.text('Terhubung ke router. 2 SSID Wi-Fi aktif terdeteksi.'),
      findsOneWidget,
    );
    expect(find.text('Blokir Otomatis (Access Control Wi-Fi)'), findsOneWidget);
    expect(
      find.text('SSID aktif: MULTAZAM · 2.4 GHz, MULTAZAM · 5 GHz'),
      findsOneWidget,
    );
    expect(find.text('Belum diblokir di router'), findsOneWidget);
    expect(h.routerClients.last.calls, contains('fetchSnapshot'));

    // Blokir: minta konfirmasi lalu aturan Access Control terpasang.
    await tapRouter(tester, routerText('Blokir Sekarang'));
    expect(find.text('Blokir perangkat di router?'), findsOneWidget);
    expect(
      find.textContaining('akan ditolak bergabung ke Wi-Fi router'),
      findsOneWidget,
    );
    await tester.tap(find.text('Ya, Blokir'));
    await tester.pumpAndSettle();
    expect(h.routerState.rules, hasLength(2));
    expect(
      h.controller.routerSnapshot!.isMacBlocked('3C:5A:37:11:22:33'),
      isTrue,
    );
    expect(find.text('Diblokir di router'), findsOneWidget);
    expect(find.text('Galaxy-S21 diblokir di router.'), findsOneWidget);
    expect(
      find.textContaining('Ditolak di 2 dari 2 SSID aktif · 2 aturan MAC'),
      findsOneWidget,
    );

    // Buka blokir: aturan dihapus dan kebijakan kembali Disabled.
    await tapRouter(tester, routerText('Buka Blokir'));
    expect(h.routerState.rules, isEmpty);
    expect(
      h.routerState.policies.values.every((p) => p == 'Disabled'),
      isTrue,
    );
    expect(find.text('Belum diblokir di router'), findsOneWidget);
    expect(find.text('Blokir Galaxy-S21 dibuka di router.'), findsOneWidget);

    // Putuskan sesi: kembali ke form login.
    await tapRouter(tester, routerText('Putuskan'));
    expect(h.controller.routerConnected, isFalse);
    expect(find.text('Akun Admin Router'), findsOneWidget);
    expect(find.text('Hubungkan ke Router'), findsOneWidget);

    await closeRouterDialog(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'blokir otomatis: akun tersimpan terisi, lihat sandi, ingat sandi, dan guard gateway',
      (tester) async {
    final h = await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      routerSettings: const RouterSettings(
        username: 'user',
        password: 'user',
        rememberPassword: true,
      ),
    );
    await openRouterDialog(tester, 'Galaxy-S21');

    // Field terisi dari router.json; sandi tersembunyi.
    expect(
      tester.widget<TextField>(routerFields().at(0)).controller!.text,
      'user',
    );
    expect(
      tester.widget<TextField>(routerFields().at(1)).controller!.text,
      'user',
    );
    expect(
      tester.widget<TextField>(routerFields().at(1)).obscureText,
      isTrue,
    );

    // Tombol lihat sandi mengubah obscureText.
    final showPassword = find.descendant(
      of: routerDialog(),
      matching: find.byTooltip('Tampilkan kata sandi'),
    );
    await tapRouter(tester, showPassword);
    expect(
      tester.widget<TextField>(routerFields().at(1)).obscureText,
      isFalse,
    );
    expect(find.byTooltip('Sembunyikan kata sandi'), findsOneWidget);

    // Matikan "ingat" -> opsi diteruskan ke controller tanpa menyimpan sandi.
    await tapRouter(tester, routerCheckbox());
    expect(tester.widget<Checkbox>(routerCheckbox()).value, isFalse);

    await tapRouter(tester, routerText('Hubungkan ke Router'));
    expect(h.controller.routerConnected, isTrue);
    expect(h.controller.routerSettings.username, 'user');
    expect(h.controller.routerSettings.password, 'user');
    expect(h.controller.routerSettings.rememberPassword, isFalse);
    expect(h.controller.routerError, isNull);

    // Tutup dialog Galaxy-S21 lalu buka untuk perangkat router/gateway:
    // sesi tetap terhubung, tetapi router tidak boleh diblokir.
    await closeRouterDialog(tester);
    await openRouterDialog(tester, 'router');
    expect(find.text('Terhubung ke router'), findsOneWidget);
    expect(
      find.text(
        'Perangkat ini adalah komputer ini sendiri atau router/gateway, '
        'sehingga tidak bisa diblokir dari aplikasi.',
      ),
      findsOneWidget,
    );
    final blockButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Blokir Sekarang'),
        matching: find.byWidgetPredicate((w) => w is FilledButton),
      ),
    );
    expect(blockButton.onPressed, isNull);

    await closeRouterDialog(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tombol tema mengganti tema terang/gelap', (tester) async {
    await pumpLanMonitor(tester, results: [
      [wRouter],
    ]);

    expect(find.byTooltip('Ganti ke tema terang'), findsOneWidget);
    await tester.tap(find.byTooltip('Ganti ke tema terang'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ganti ke tema gelap'), findsOneWidget);

    await tester.tap(find.byTooltip('Ganti ke tema gelap'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Ganti ke tema terang'), findsOneWidget);
  });

  testWidgets('tata letak ringkas (jendela 720px) tidak overflow', (tester) async {
    await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      size: const Size(720, 1200),
    );

    expect(find.text('LAN Monitor'), findsOneWidget);
    expect(find.text('DESKTOP-ABC123'), findsOneWidget);
    // Kolom MAC disembunyikan pada tata letak ringkas.
    expect(find.text('D8:50:E6:AA:BB:CC'), findsNothing);
    // Tombol pindai berubah menjadi ikon.
    expect(find.byTooltip('Pindai sekarang'), findsOneWidget);

    await tester.tap(find.byTooltip('Pindai sekarang'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Pindai sekarang'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tata letak sedang (jendela 1000px) menampilkan kolom tanpa MAC',
      (tester) async {
    await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      size: const Size(1000, 860),
    );

    expect(find.text('Pindai Sekarang'), findsOneWidget);
    expect(find.text('DESKTOP-ABC123'), findsOneWidget);
    expect(find.text('D8:50:E6:AA:BB:CC'), findsNothing);
    expect(find.text('445'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tata letak 820px: tombol Port Scan ikon tanpa overflow',
      (tester) async {
    await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      size: const Size(820, 1000),
    );

    expect(find.byTooltip('Port Scanner'), findsOneWidget);
    expect(find.text('Pindai Sekarang'), findsOneWidget);
    expect(find.text('DESKTOP-ABC123'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Port Scanner'));
    await tester.pumpAndSettle();
    expect(find.text('Port Scanner'), findsOneWidget);
    expect(find.text('Daftar port kustom'), findsNothing);
    await tester.tap(find.byTooltip('Tutup port scanner'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('logo gambar, warna kartu berbeda, dan footer versi & pembuat',
      (tester) async {
    await pumpLanMonitor(tester, results: [
      [wRouter, wPc],
    ]);

    // Footer: versi aplikasi dan nama pembuat.
    expect(find.text('Versi $kAppVersion'), findsOneWidget);
    expect(find.text('Versi 26.12.1'), findsOneWidget);
    expect(find.text(kAppAuthor), findsOneWidget);
    expect(find.text('Dev By Aang Wirawan'), findsOneWidget);

    // Logo memakai asset gambar LanMonitor.jpeg.
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(
      images.any(
        (img) =>
            img.image is AssetImage &&
            (img.image as AssetImage).assetName == kAppLogoAsset,
      ),
      isTrue,
    );

    // Lima kartu utama (ringkasan + 4 statistik) punya warna latar berbeda.
    final cards = tester.widgetList<PanelCard>(find.byType(PanelCard)).toList();
    expect(cards.length, greaterThanOrEqualTo(5));
    final colors = cards.take(5).map((card) => card.color).toList();
    expect(colors.every((color) => color != null), isTrue);
    expect(colors.toSet().length, 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'fitur port scanning menampilkan port terbuka & potensi celah keamanan',
      (tester) async {
    await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      openPortsByHost: {
        '192.168.1.10': [23, 80, 445],
      },
    );

    // Buka Port Scanner dari bilah atas.
    await tester.tap(find.text('Port Scan'));
    await tester.pumpAndSettle();
    expect(find.text('Port Scanner'), findsOneWidget);
    expect(find.byKey(const ValueKey('portscan-host')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('portscan-host')),
      '192.168.1.10',
    );
    await tester.tap(find.byKey(const ValueKey('portscan-preset-custom')));
    await tester.pumpAndSettle();

    // Input port tidak valid ditolak dengan pesan jelas.
    await tester.enterText(
      find.byKey(const ValueKey('portscan-custom-ports')),
      '70000',
    );
    await tester.tap(find.text('Mulai Scan'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Port di luar rentang 1–65535'),
      findsOneWidget,
    );
    expect(find.text('HASIL PEMINDAIAN'), findsNothing);

    // Scan valid -> hanya port terbuka (23, 80, 445) yang ditampilkan.
    await tester.enterText(
      find.byKey(const ValueKey('portscan-custom-ports')),
      '22,23,80,443,445,9999',
    );
    await tester.tap(find.text('Mulai Scan'));
    await tester.pumpAndSettle();

    expect(find.text('HASIL PEMINDAIAN'), findsOneWidget);
    expect(find.text('Port Terbuka'), findsOneWidget);
    expect(find.text('POTENSI CELAH KEAMANAN'), findsOneWidget);
    expect(find.text('Telnet'), findsOneWidget);
    expect(find.text('HTTP'), findsOneWidget);
    expect(find.text('SMB'), findsOneWidget);
    expect(find.text('SSH'), findsNothing);
    expect(find.text('TERBUKA'), findsNWidgets(3));
    expect(find.text('Risiko Kritis'), findsWidgets);
    expect(find.textContaining('Matikan layanan Telnet'), findsOneWidget);
    expect(find.textContaining('Blokir port 445'), findsOneWidget);

    // Salin hasil ke clipboard.
    await tester.ensureVisible(find.text('Salin Hasil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin Hasil'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      find.text('Hasil port scanning disalin ke clipboard.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Tutup port scanner'));
    await tester.pumpAndSettle();
    expect(find.text('Port Scanner'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail perangkat menampilkan potensi celah & tombol Scan Port',
      (tester) async {
    await pumpLanMonitor(tester, results: [
      [wRouter, wPc, wPhone],
    ]);

    await tester.tap(find.text('DESKTOP-ABC123'));
    await tester.pumpAndSettle();

    // Port 445 & 3389 berisiko kritis, 5357 rendah.
    expect(find.text('Potensi Celah Keamanan (2)'), findsOneWidget);
    expect(find.text('Scan Port'), findsOneWidget);

    await tester.ensureVisible(find.text('Scan Port'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan Port'));
    await tester.pumpAndSettle();

    expect(find.text('Port Scanner'), findsOneWidget);
    final hostField = tester.widget<TextField>(
      find.byKey(const ValueKey('portscan-host')),
    );
    expect(hostField.controller!.text, '192.168.1.10');

    await tester.tap(find.byTooltip('Tutup port scanner'));
    await tester.pumpAndSettle();
    expect(find.text('Port Scanner'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'port scanner: preset resiko tinggi, salin perintah, peringatan, ekspor',
      (tester) async {
    final h = await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      openPortsByHost: {
        '192.168.1.10': [3389],
      },
    );

    await tester.tap(find.text('Port Scan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('portscan-host')),
      '192.168.1.10',
    );

    // Preset baru "Layanan dan Resiko Tinggi" & toggle UDP penting tersedia.
    expect(find.byKey(const ValueKey('portscan-preset-high-risk')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('portscan-preset-high-risk')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Layanan dan Resiko Tinggi (12 port)'), findsOneWidget);
    expect(find.textContaining('3389'), findsWidgets);

    final udpToggle = find.byKey(const ValueKey('portscan-udp-toggle'));
    await tester.ensureVisible(udpToggle);
    await tester.tap(udpToggle);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Checkbox>(find.byKey(const ValueKey('portscan-udp-checkbox')))
          .value,
      isTrue,
    );
    // Matikan lagi agar scan widget test tidak melakukan I/O UDP nyata.
    await tester.tap(udpToggle);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Checkbox>(find.byKey(const ValueKey('portscan-udp-checkbox')))
          .value,
      isFalse,
    );

    await tester.ensureVisible(find.text('Mulai Scan'));
    await tester.tap(find.text('Mulai Scan'));
    await tester.pumpAndSettle();

    expect(find.text('HASIL PEMINDAIAN'), findsOneWidget);
    expect(find.text('Remote Desktop (RDP) Terbuka'), findsOneWidget);
    expect(find.text('Risiko Kritis'), findsWidgets);
    expect(find.textContaining('CVE-2019-0708'), findsOneWidget);

    // Tombol salin perintah tersedia; Tambal Sekarang tidak tampil untuk IP
    // yang bukan komputer ini.
    expect(find.text('Salin Perintah'), findsOneWidget);
    expect(find.text('Tambal Sekarang'), findsNothing);

    await tester.ensureVisible(find.text('Salin Perintah'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin Perintah'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Perintah PowerShell untuk port 3389 disalin ke clipboard.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Salin pesan peringatan WhatsApp.
    await tester.ensureVisible(find.text('Salin Pesan Peringatan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salin Pesan Peringatan'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Pesan peringatan disalin ke clipboard.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Ekspor laporan HTML ke folder ekspor.
    await tester.ensureVisible(find.text('Ekspor Laporan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ekspor Laporan'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('portscan-export-markdown')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('portscan-export-html')));
    await tester.pump();

    final exportDir = Directory('${h.dir.path}${Platform.pathSeparator}export');
    String? htmlContent;
    for (var i = 0; i < 80 && (htmlContent == null || htmlContent.isEmpty); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (exportDir.existsSync()) {
        final files = exportDir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.html'))
            .toList();
        if (files.isNotEmpty) {
          try {
            final text = files.single.readAsStringSync();
            if (text.isNotEmpty) htmlContent = text;
          } catch (_) {}
        }
      }
    }
    expect(htmlContent, isNotNull, reason: 'laporan HTML harus tertulis');
    expect(htmlContent, contains('Laporan Port Scanner'));
    expect(htmlContent, contains('Remote Desktop (RDP) Terbuka'));
    expect(htmlContent, contains('CVE-2019-0708'));

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tutup port scanner'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('port scanner: Tambal Sekarang hanya tampil untuk IP lokal',
      (tester) async {
    await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      openPortsByHost: {
        wifiInterface.ip: [445, 4444],
      },
    );

    await tester.tap(find.text('Port Scan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('portscan-host')),
      wifiInterface.ip,
    );
    await tester.tap(find.byKey(const ValueKey('portscan-preset-custom')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('portscan-custom-ports')),
      '445,4444',
    );
    await tester.tap(find.text('Mulai Scan'));
    await tester.pumpAndSettle();

    expect(find.text('SMB'), findsOneWidget);
    expect(find.text('Salin Perintah'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('portscan-fix-now-tcp-445')), findsOneWidget);
    // 4444 tidak punya template hardening -> hanya "Salin Perintah".
    expect(find.byKey(const ValueKey('portscan-fix-now-tcp-4444')), findsNothing);
    expect(find.text('Tambal Sekarang'), findsOneWidget);

    // Konfirmasi eksplisit sebelum menjalankan PowerShell (UAC).
    await tester.ensureVisible(find.byKey(const ValueKey('portscan-fix-now-tcp-445')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('portscan-fix-now-tcp-445')));
    await tester.pumpAndSettle();
    expect(find.text('Tambal Sekarang · Port 445'), findsOneWidget);
    expect(find.textContaining('hak Administrator (UAC)'), findsOneWidget);
    expect(find.textContaining('Nonaktifkan SMBv1'), findsWidgets);
    expect(find.byKey(const ValueKey('portscan-fix-confirm')), findsOneWidget);

    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('portscan-fix-confirm')), findsNothing);
    expect(find.text('HASIL PEMINDAIAN'), findsOneWidget);

    await tester.tap(find.byTooltip('Tutup port scanner'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('port scanner: riwayat menandai Baru Terbuka dan Sudah Ditutup',
      (tester) async {
    final open = <String, List<int>>{
      '192.168.1.10': [23, 445],
    };
    final h = await pumpLanMonitor(
      tester,
      results: [
        [wRouter, wPc, wPhone],
      ],
      openPortsByHost: open,
    );

    await tester.tap(find.text('Port Scan'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('portscan-host')),
      '192.168.1.10',
    );
    await tester.tap(find.byKey(const ValueKey('portscan-preset-custom')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('portscan-custom-ports')),
      '22,23,80,445',
    );
    await tester.tap(find.text('Mulai Scan'));
    await tester.pumpAndSettle();

    expect(find.text('Baru Terbuka'), findsNothing);
    expect(find.text('Sudah Ditutup'), findsNothing);
    expect(h.storage.loadPortScanSnapshot('192.168.1.10'), isNotNull);

    // Scan ulang: 23 ditutup, 80 (sebelumnya diperiksa & tertutup) terbuka.
    open['192.168.1.10'] = [80, 445];
    await tester.ensureVisible(find.text('Mulai Scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mulai Scan'));
    await tester.pumpAndSettle();

    expect(find.text('Baru Terbuka'), findsWidgets);
    expect(find.text('Sudah Ditutup'), findsOneWidget);
    expect(find.textContaining('Port 23 · Telnet'), findsOneWidget);
    expect(find.textContaining('sebelumnya risiko Kritis'), findsOneWidget);
    expect(
      h.storage
          .loadPortScanSnapshot('192.168.1.10')!
          .openFindings
          .map((f) => f.port)
          .toList()
        ..sort(),
      [80, 445],
    );

    await tester.tap(find.byTooltip('Tutup port scanner'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('tata letak ponsel 360px: beranda, port scanner, detail, pengaturan',
      (tester) async {
    final h = await pumpLanMonitor(
      tester,
      size: const Size(360, 800),
      results: [
        [wRouter, wPc, wPhone],
      ],
    );
    expect(h.controller.totalCount, 3);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Port Scanner'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('portscan-host')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Tutup port scanner'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('DESKTOP-ABC123'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('DESKTOP-ABC123'));
    await tester.pumpAndSettle();
    expect(find.text('ALAMAT IP'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Tutup').first);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Pengaturan'));
    await tester.pumpAndSettle();
    expect(find.text('Pemindaian Otomatis'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Tutup'));
    await tester.pumpAndSettle();
  });
}
