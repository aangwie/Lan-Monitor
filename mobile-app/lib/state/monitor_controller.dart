import 'dart:async';
import 'dart:io' show Platform, Socket;

import 'package:flutter/foundation.dart';

import '../models/device.dart';
import '../models/network_interface_info.dart';
import '../models/router_settings.dart';
import '../models/router_state.dart';
import '../models/scan_progress.dart';
import '../models/scan_settings.dart';
import '../services/lan_scanner.dart';
import '../services/native_bridge.dart';
import '../services/network_info_service.dart';
import '../services/router_client.dart';
import '../services/storage_service.dart';
import '../utils/mac_utils.dart';
import '../utils/subnet.dart';

typedef Clock = DateTime Function();

/// Pembuat klien router untuk alamat gateway tertentu (bisa diganti di tes).
typedef RouterClientFactory = RouterClient Function(Uri baseUri);

RouterClient _createZteRouterClient(Uri baseUri) =>
    ZteRouterClient(baseUri: baseUri);

/// Status koneksi sesi admin router.
enum RouterConnectionStatus { disconnected, connecting, connected, failed }

/// Pengendali utama aplikasi: status pemindaian, daftar perangkat,
/// pengaturan, pemindaian otomatis, dan penyimpanan.
class MonitorController extends ChangeNotifier {
  MonitorController({
    required this.networkInfo,
    required this.scanner,
    required this.storage,
    Clock? clock,
    RouterClientFactory? routerClientFactory,
  })  : clock = clock ?? DateTime.now,
        routerClientFactory = routerClientFactory ?? _createZteRouterClient;

  final NetworkInfoService networkInfo;
  final LanScanner scanner;
  final StorageService storage;
  final Clock clock;
  final RouterClientFactory routerClientFactory;

  bool _initStarted = false;
  bool _ready = false;
  bool _disposed = false;

  List<NetworkInterfaceInfo> _interfaces = const [];
  NetworkInterfaceInfo? _selectedInterface;
  WifiStatus? _wifiStatus;
  List<Device> _devices = [];
  ScanSettings _settings = const ScanSettings();

  bool _scanning = false;
  ScanProgress? _progress;
  DateTime? _lastScanAt;
  ScanOutcome? _lastOutcome;
  String? _error;
  DateTime? _nextScanAt;
  bool _bannerDismissed = false;

  int _scanGeneration = 0;
  Timer? _ticker;
  DateTime _lastProgressNotify = DateTime.fromMillisecondsSinceEpoch(0);

  // Penulisan berkas diserialkan agar tidak saling menimpa.
  Future<void>? _deviceSave;
  Future<void>? _settingsSave;
  Future<void>? _routerSettingsSave;

  // Sesi admin router (blokir otomatis via Access Control Wi-Fi ZTE).
  RouterSettings _routerSettings = const RouterSettings();
  RouterClient? _routerClient;
  RouterConnectionStatus _routerStatus = RouterConnectionStatus.disconnected;
  RouterSnapshot? _routerSnapshot;
  String? _routerError;
  String? _routerBusyAction;
  int _routerGeneration = 0;

  Future<void> _persistDevices() {
    final snapshot = List<Device>.unmodifiable(_devices);
    _deviceSave = (_deviceSave ?? Future<void>.value())
        .then((_) => storage.saveDevices(snapshot))
        .catchError((Object _) {});
    return _deviceSave!;
  }

  Future<void> _persistSettings() {
    final snapshot = _settings;
    _settingsSave = (_settingsSave ?? Future<void>.value())
        .then((_) => storage.saveSettings(snapshot))
        .catchError((Object _) {});
    return _settingsSave!;
  }

  Future<void> _persistRouterSettings(RouterSettings snapshot) {
    _routerSettingsSave = (_routerSettingsSave ?? Future<void>.value())
        .then((_) => storage.saveRouterSettings(snapshot))
        .catchError((Object _) {});
    return _routerSettingsSave!;
  }

  /// Menunggu semua penyimpanan yang masih tertunda selesai.
  Future<void> flushPendingSaves() async {
    final deviceSave = _deviceSave;
    if (deviceSave != null) await deviceSave;
    final settingsSave = _settingsSave;
    if (settingsSave != null) await settingsSave;
    final routerSave = _routerSettingsSave;
    if (routerSave != null) await routerSave;
  }

  // ---------------------------------------------------------------- getters

  bool get ready => _ready;
  List<NetworkInterfaceInfo> get interfaces => _interfaces;
  NetworkInterfaceInfo? get selectedInterface => _selectedInterface;
  WifiStatus? get wifiStatus => _wifiStatus;
  ScanSettings get settings => _settings;
  bool get scanning => _scanning;
  ScanProgress? get progress => _progress;
  DateTime? get lastScanAt => _lastScanAt;
  ScanOutcome? get lastOutcome => _lastOutcome;
  String? get error => _error;

  String get dataPath => storage.dataPath;

  RouterSettings get routerSettings => _routerSettings;
  RouterConnectionStatus get routerStatus => _routerStatus;
  RouterSnapshot? get routerSnapshot => _routerSnapshot;
  String? get routerError => _routerError;
  String? get routerBusyAction => _routerBusyAction;
  bool get routerBusy => _routerBusyAction != null;
  bool get routerConnected =>
      _routerStatus == RouterConnectionStatus.connected && _routerClient != null;

  /// Alamat gateway router pada antarmuka yang sedang dipilih.
  String? get routerGateway {
    final gateway = _selectedInterface?.gateway;
    if (gateway == null || gateway.isEmpty) return null;
    return gateway;
  }

  /// URI dasar web admin router (hanya bila gateway diketahui).
  Uri? get routerBaseUri {
    final gateway = routerGateway;
    if (gateway == null) return null;
    final uri = Uri.tryParse('http://$gateway/');
    if (uri == null || uri.host.isEmpty) return null;
    return uri;
  }

  /// Apakah perangkat adalah komputer ini sendiri atau router/gateway.
  bool isSelfOrGatewayDevice(Device device) {
    final iface = _selectedInterface;
    if (iface == null) return false;
    if (device.ip == iface.ip) return true;
    final gateway = iface.gateway;
    return gateway != null && gateway.isNotEmpty && device.ip == gateway;
  }

  /// URL halaman admin router (gateway) untuk jaringan yang sedang dipantau.
  String? get routerAdminUrl {
    final iface = _selectedInterface;
    final host = iface?.gateway ?? iface?.ip;
    if (host == null || host.isEmpty) return null;
    return 'http://$host/';
  }

  bool get selectedIsWifi {
    final alias = _selectedInterface?.alias.toLowerCase() ?? '';
    return alias.contains('wi-fi') ||
        alias.contains('wifi') ||
        alias.contains('wireless') ||
        alias.contains('wlan');
  }

  /// Rentang alamat yang sedang dipantau, mis. "192.168.1.0/24".
  String? get currentNetworkKey {
    final iface = _selectedInterface;
    if (iface == null) return null;
    return resolveScanTarget(
      localIp: iface.ip,
      prefixLength: iface.prefixLength,
      gateway: iface.gateway,
      subnetOverride: _settings.subnetOverride,
    ).networkKey;
  }

  /// Perangkat pada jaringan yang sedang dipilih, online lebih dulu.
  List<Device> get devices {
    final key = currentNetworkKey;
    final list = _devices
        .where((d) => key == null || d.network == key)
        .toList();
    list.sort(_compareDevices);
    return list;
  }

  int get onlineCount => devices.where((d) => d.online).length;
  int get offlineCount => devices.where((d) => !d.online).length;
  int get newCount => devices.where((d) => d.isNew).length;
  int get totalCount => devices.length;

  /// Perangkat yang ditandai baru (dan belum dilihat).
  List<Device> get newDevices => devices.where((d) => d.isNew).toList();

  bool get showNewBanner =>
      !_bannerDismissed &&
      _settings.notifyNewDevices &&
      newDevices.isNotEmpty;

  Duration? get nextScanIn {
    final next = _nextScanAt;
    if (next == null) return null;
    final diff = next.difference(clock());
    return diff.isNegative ? Duration.zero : diff;
  }

  static int _compareDevices(Device a, Device b) {
    if (a.online != b.online) return a.online ? -1 : 1;
    final byIp = _compareIp(a.ip, b.ip);
    if (byIp != 0) return byIp;
    return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  }

  static int _compareIp(String a, String b) {
    try {
      return ipToInt(a).compareTo(ipToInt(b));
    } catch (_) {
      return a.compareTo(b);
    }
  }

  // ------------------------------------------------------------------ init

  Future<void> init() async {
    if (_initStarted || _disposed) return;
    _initStarted = true;
    _notify(force: true);
    try {
      _settings = await storage.loadSettings();
      _routerSettings = await storage.loadRouterSettings();
      _devices = await storage.loadDevices();
      final detected = await networkInfo.detectInterfaces();
      if (_disposed) return;
      _interfaces = detected;
      _selectedInterface = _pickInitialInterface(detected);
      _ready = true;
      _setupTicker(reset: true);
      _notify(force: true);
      if (_selectedInterface != null) {
        unawaited(_loadWifi());
        unawaited(scanNow());
      }
    } catch (e) {
      if (_disposed) return;
      _ready = true;
      _error = 'Gagal memuat data awal: $e';
      _notify(force: true);
    }
  }

  NetworkInterfaceInfo? _pickInitialInterface(
    List<NetworkInterfaceInfo> detected,
  ) {
    final wanted = _settings.lastInterfaceAlias;
    if (wanted != null) {
      for (final info in detected) {
        if (info.alias == wanted) return info;
      }
    }
    return NetworkInfoService.pickPreferred(detected);
  }

  /// Mencoba mendeteksi ulang antarmuka (mis. setelah koneksi Wi-Fi tersambung).
  Future<void> refreshInterfaces() async {
    if (_disposed) return;
    final detected = await networkInfo.detectInterfaces();
    if (_disposed) return;
    _interfaces = detected;
    if (_selectedInterface == null) {
      _selectedInterface = _pickInitialInterface(detected);
      if (_selectedInterface != null) {
        _teardownRouter();
        _error = null;
        _notify(force: true);
        unawaited(_loadWifi());
        unawaited(scanNow());
        return;
      }
    } else if (!detected.any((i) =>
        i.alias == _selectedInterface!.alias && i.ip == _selectedInterface!.ip)) {
      // Antarmuka lama hilang: pindah ke yang tersedia.
      _scanGeneration++;
      _scanning = false;
      _progress = null;
      _teardownRouter();
      _selectedInterface = _pickInitialInterface(detected);
      _wifiStatus = null;
      _nextScanAt = null;
      _notify(force: true);
      if (_selectedInterface != null) {
        unawaited(_loadWifi());
        unawaited(scanNow());
      }
    } else {
      _notify(force: true);
    }
  }

  Future<void> _loadWifi() async {
    final wifi = await networkInfo.wifiStatus();
    if (_disposed) return;
    _wifiStatus = wifi;
    _notify(force: true);
  }

  // -------------------------------------------------------------- interface

  Future<void> selectInterface(NetworkInterfaceInfo info) async {
    final current = _selectedInterface;
    if (current != null && current.alias == info.alias && current.ip == info.ip) {
      return;
    }
    _scanGeneration++;
    _teardownRouter();
    _selectedInterface = info;
    _scanning = false;
    _progress = null;
    _nextScanAt = null;
    _error = null;
    _bannerDismissed = false;
    _wifiStatus = null;
    _lastOutcome = null;
    _settings = _settings.copyWith(lastInterfaceAlias: info.alias);
    _setupTicker(reset: true);
    _notify(force: true);
    unawaited(_persistSettings());
    unawaited(_loadWifi());
    unawaited(scanNow());
  }

  // ------------------------------------------------------------------ scan

  Future<void> scanNow() async {
    if (_disposed) return;
    final iface = _selectedInterface;
    if (iface == null || _scanning) return;

    final generation = ++_scanGeneration;
    _scanning = true;
    _error = null;
    _nextScanAt = null;
    _lastProgressNotify = DateTime.fromMillisecondsSinceEpoch(0);
    _progress = const ScanProgress(
      phase: ScanPhase.sweeping,
      message: 'Menyiapkan pemindaian…',
    );
    _notify(force: true);

    final settingsForScan = _settings;
    try {
      final outcome = await scanner.scan(
        interfaceInfo: iface,
        settings: settingsForScan,
        isCancelled: () => _disposed || generation != _scanGeneration,
        onProgress: (p) {
          if (_disposed || generation != _scanGeneration) return;
          _progress = p;
          final now = DateTime.now();
          if (now.difference(_lastProgressNotify).inMilliseconds >= 90) {
            _lastProgressNotify = now;
            _notify(force: true);
          }
        },
      );
      if (_disposed || generation != _scanGeneration) return;
      if (outcome.cancelled) return;
      _applyOutcome(outcome, settingsForScan);
      _lastScanAt = outcome.finishedAt;
      _lastOutcome = outcome;
    } catch (e) {
      if (!_disposed && generation == _scanGeneration) {
        _error = 'Pemindaian gagal: $e';
      }
    } finally {
      if (!_disposed && generation == _scanGeneration) {
        _scanning = false;
        _progress = null;
        _nextScanAt = _settings.intervalSeconds > 0
            ? clock().add(Duration(seconds: _settings.intervalSeconds))
            : null;
        _ensureTicker();
        unawaited(_persistDevices());
        _notify(force: true);
      }
    }
  }

  void _applyOutcome(ScanOutcome outcome, ScanSettings usedSettings) {
    final networkKey = outcome.target.networkKey;
    final now = outcome.finishedAt;
    final baseline =
        !_devices.any((d) => d.network == networkKey);
    final markNew = !baseline && usedSettings.notifyNewDevices;
    final seenIds = <String>{};
    final newlyFound = <Device>[];
    final result = [..._devices];

    for (final scanned in outcome.devices) {
      final mac = scanned.mac;
      final id = mac ?? 'ip:${scanned.ip}';
      var index = result.indexWhere(
        (d) => d.network == networkKey && d.id == id,
      );
      if (index < 0) {
        // Cocokkan berdasarkan IP bila salah satu pihak belum punya MAC.
        index = result.indexWhere(
          (d) =>
              d.network == networkKey &&
              d.ip == scanned.ip &&
              (d.mac == null || mac == null),
        );
      }
      if (index >= 0) {
        final old = result[index];
        final updated = old.copyWith(
          id: id,
          ip: scanned.ip,
          mac: mac,
          hostname: scanned.hostname,
          vendor: scanned.vendor,
          kind: scanned.kind,
          openPorts:
              outcome.portsScanned ? scanned.openPorts : old.openPorts,
          lastSeen: now,
          online: true,
          network: networkKey,
        );
        result[index] = updated;
        seenIds.add(updated.id);
      } else {
        final created = Device(
          id: id,
          ip: scanned.ip,
          mac: mac,
          hostname: scanned.hostname,
          vendor: scanned.vendor,
          kind: scanned.kind,
          openPorts: outcome.portsScanned ? scanned.openPorts : const [],
          firstSeen: now,
          lastSeen: now,
          online: true,
          isNew: markNew,
          network: networkKey,
        );
        result.add(created);
        seenIds.add(created.id);
        if (markNew) newlyFound.add(created);
      }
    }

    for (var i = 0; i < result.length; i++) {
      final d = result[i];
      if (d.network == networkKey && d.online && !seenIds.contains(d.id)) {
        result[i] = d.copyWith(online: false);
      }
    }

    _devices = result;
    if (newlyFound.isNotEmpty) _bannerDismissed = false;
  }

  // ------------------------------------------------------------- auto scan

  void _setupTicker({required bool reset}) {
    _ticker?.cancel();
    _ticker = null;
    final interval = _settings.intervalSeconds;
    if (interval <= 0) {
      _nextScanAt = null;
      return;
    }
    if (reset || _nextScanAt == null) {
      _nextScanAt = clock().add(Duration(seconds: interval));
    }
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _ensureTicker() {
    if (_settings.intervalSeconds <= 0) return;
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() {
    if (_disposed || _scanning) return;
    final next = _nextScanAt;
    if (_settings.intervalSeconds <= 0) return;
    if (next == null) {
      _nextScanAt = clock().add(Duration(seconds: _settings.intervalSeconds));
      _notify(force: true);
      return;
    }
    if (!clock().isBefore(next)) {
      unawaited(scanNow());
    } else {
      // Perbarui hitung mundur di UI.
      _notify(force: true);
    }
  }

  // --------------------------------------------------------------- settings

  Future<void> updateSettings(ScanSettings next) async {
    if (_disposed) return;
    final intervalChanged = next.intervalSeconds != _settings.intervalSeconds ||
        next.lastInterfaceAlias != _settings.lastInterfaceAlias;
    _settings = next;
    _setupTicker(reset: intervalChanged);
    _notify(force: true);
    unawaited(_persistSettings());
    if (!_scanning) unawaited(scanNow());
  }

  // ------------------------------------------------------------- mutations

  void markSeen(String id) {
    final index = _devices.indexWhere((d) => d.id == id);
    if (index < 0 || !_devices[index].isNew) return;
    _devices = [..._devices]..[index] = _devices[index].copyWith(isNew: false);
    unawaited(_persistDevices());
    _notify(force: true);
  }

  void markAllSeen() {
    final key = currentNetworkKey;
    if (!_devices.any((d) => (key == null || d.network == key) && d.isNew)) {
      return;
    }
    _devices = [
      for (final d in _devices)
        if ((key == null || d.network == key) && d.isNew)
          d.copyWith(isNew: false)
        else
          d,
    ];
    _bannerDismissed = true;
    unawaited(_persistDevices());
    _notify(force: true);
  }

  void dismissNewBanner() {
    if (_bannerDismissed) return;
    _bannerDismissed = true;
    _notify(force: true);
  }

  void forgetDevice(String id) {
    final before = _devices.length;
    _devices = _devices.where((d) => d.id != id).toList();
    if (_devices.length == before) return;
    unawaited(_persistDevices());
    _notify(force: true);
  }

  /// Menghapus perangkat berstatus offline pada jaringan aktif.
  /// Mengembalikan jumlah perangkat yang dihapus.
  int forgetOffline() {
    final key = currentNetworkKey;
    final before = _devices.length;
    _devices = [
      for (final d in _devices)
        if (!(d.online == false && (key == null || d.network == key))) d,
    ];
    final removed = before - _devices.length;
    if (removed > 0) {
      unawaited(_persistDevices());
      _notify(force: true);
    }
    return removed;
  }

  /// Menghapus seluruh riwayat perangkat lalu memulai pemindaian baru.
  Future<void> resetAllData() async {
    if (_disposed) return;
    _scanGeneration++;
    _scanning = false;
    _progress = null;
    _devices = [];
    _lastScanAt = null;
    _lastOutcome = null;
    _error = null;
    _bannerDismissed = false;
    _nextScanAt = null;
    await _persistDevices();
    if (_disposed) return;
    _setupTicker(reset: true);
    _notify(force: true);
    if (_selectedInterface != null) unawaited(scanNow());
  }

  Future<String> exportCsv() => storage.exportCsv(devices);

  // ------------------------------------------------------------- router admin

  /// Menutup sesi router dan mengembalikan state ke belum terhubung.
  void _teardownRouter() {
    _routerGeneration++;
    final client = _routerClient;
    _routerClient = null;
    _routerStatus = RouterConnectionStatus.disconnected;
    _routerSnapshot = null;
    _routerError = null;
    _routerBusyAction = null;
    if (client != null) {
      unawaited(client.close().catchError((Object _) {}));
    }
  }

  RouterException _notConnectedError() => RouterException(
        'Belum terhubung ke router. Masukkan akun admin lalu hubungkan dulu.',
        kind: RouterErrorKind.auth,
      );

  /// Login ke router dan muat konfigurasi SSID + Access Control.
  Future<bool> connectRouter({
    required String username,
    required String password,
    bool rememberPassword = true,
  }) async {
    if (_disposed) return false;
    final name = username.trim();
    if (name.isEmpty || password.isEmpty) {
      _routerError = 'Nama pengguna dan kata sandi admin router wajib diisi.';
      _routerStatus = RouterConnectionStatus.failed;
      _notify(force: true);
      return false;
    }
    final base = routerBaseUri;
    if (base == null) {
      _routerError =
          'Alamat gateway router tidak tersedia untuk antarmuka ini. Pilih '
          'antarmuka Wi-Fi/LAN yang terhubung ke router.';
      _routerStatus = RouterConnectionStatus.failed;
      _notify(force: true);
      return false;
    }

    final previous = _routerClient;
    _routerClient = null;
    _routerSnapshot = null;
    if (previous != null) {
      unawaited(previous.close().catchError((Object _) {}));
    }
    final generation = ++_routerGeneration;
    _routerSettings = RouterSettings(
      username: name,
      password: password,
      rememberPassword: rememberPassword,
    );
    unawaited(_persistRouterSettings(_routerSettings));
    _routerStatus = RouterConnectionStatus.connecting;
    _routerBusyAction = 'connect';
    _routerError = null;
    _notify(force: true);

    final client = routerClientFactory(base);
    try {
      await client.login(username: name, password: password);
      final snapshot = await client.fetchSnapshot();
      if (_disposed || generation != _routerGeneration) {
        unawaited(client.close().catchError((Object _) {}));
        return false;
      }
      _routerClient = client;
      _routerSnapshot = snapshot;
      _routerStatus = RouterConnectionStatus.connected;
      _routerBusyAction = null;
      _routerError = null;
      _notify(force: true);
      return true;
    } on RouterException catch (e) {
      unawaited(client.close().catchError((Object _) {}));
      if (_disposed || generation != _routerGeneration) return false;
      _routerStatus = RouterConnectionStatus.failed;
      _routerBusyAction = null;
      _routerError = e.message;
      _notify(force: true);
      return false;
    } catch (e) {
      unawaited(client.close().catchError((Object _) {}));
      if (_disposed || generation != _routerGeneration) return false;
      _routerStatus = RouterConnectionStatus.failed;
      _routerBusyAction = null;
      _routerError = 'Gagal terhubung ke router: $e';
      _notify(force: true);
      return false;
    }
  }

  /// Memutus sesi admin router (kredensial tersimpan tidak dihapus).
  Future<void> disconnectRouter() async {
    if (_disposed) return;
    final client = _routerClient;
    _routerGeneration++;
    _routerClient = null;
    _routerSnapshot = null;
    _routerStatus = RouterConnectionStatus.disconnected;
    _routerError = null;
    _routerBusyAction = null;
    _notify(force: true);
    if (client != null) {
      try {
        await client.close();
      } catch (_) {}
    }
  }

  /// Menjalankan operasi router dan mencoba login ulang sekali bila sesi
  /// router kedaluwarsa.
  Future<T> _withRouterClient<T>(
    Future<T> Function(RouterClient client) operation,
  ) async {
    final client = _routerClient;
    if (client == null) throw _notConnectedError();
    try {
      return await operation(client);
    } on RouterException catch (e) {
      if (e.kind != RouterErrorKind.session) rethrow;
      final base = routerBaseUri;
      final creds = _routerSettings;
      if (base == null || !creds.hasCredentials) rethrow;
      final fresh = routerClientFactory(base);
      try {
        await fresh.login(username: creds.username, password: creds.password);
        final result = await operation(fresh);
        if (_disposed || !identical(_routerClient, client)) {
          unawaited(fresh.close().catchError((Object _) {}));
          return result;
        }
        _routerClient = fresh;
        _routerStatus = RouterConnectionStatus.connected;
        unawaited(client.close().catchError((Object _) {}));
        return result;
      } catch (e) {
        unawaited(fresh.close().catchError((Object _) {}));
        if (e is RouterException) {
          // Sesi lama sudah tidak berlaku dan login ulang gagal: apa pun jenis
          // kegagalannya, controller harus memutus sesi agar pengguna bisa
          // menghubungkan ulang dengan kredensial yang benar.
          throw RouterException(
            e.message,
            kind: RouterErrorKind.session,
            lockSeconds: e.lockSeconds,
            routerError: e.routerError,
            cause: e,
          );
        }
        rethrow;
      }
    }
  }

  void _handleRouterOperationError(RouterException e) {
    _routerError = e.message;
    _routerBusyAction = null;
    if (e.kind == RouterErrorKind.session ||
        e.kind == RouterErrorKind.auth ||
        e.kind == RouterErrorKind.closed) {
      final client = _routerClient;
      _routerGeneration++;
      _routerClient = null;
      _routerSnapshot = null;
      _routerStatus = RouterConnectionStatus.failed;
      if (client != null) {
        unawaited(client.close().catchError((Object _) {}));
      }
    }
    _notify(force: true);
  }

  /// Memuat ulang status SSID, kebijakan Access Control, dan aturan blokir.
  Future<bool> refreshRouter() async {
    if (_disposed || _routerClient == null || _routerBusyAction != null) {
      return false;
    }
    final generation = _routerGeneration;
    _routerBusyAction = 'refresh';
    _routerError = null;
    _notify(force: true);
    try {
      final snapshot =
          await _withRouterClient((client) => client.fetchSnapshot());
      if (_disposed || generation != _routerGeneration) return false;
      _routerSnapshot = snapshot;
      _routerBusyAction = null;
      _routerError = null;
      _notify(force: true);
      return true;
    } on RouterException catch (e) {
      if (_disposed || generation != _routerGeneration) return false;
      _handleRouterOperationError(e);
      return false;
    } catch (e) {
      if (_disposed || generation != _routerGeneration) return false;
      _routerBusyAction = null;
      _routerError = 'Gagal memuat status router: $e';
      _notify(force: true);
      return false;
    }
  }

  /// Memblokir perangkat lewat Access Control Wi-Fi router (semua SSID aktif).
  Future<bool> blockDeviceAtRouter(Device device) async {
    if (_disposed) return false;
    final mac = normalizeMac(device.mac)?.toLowerCase();
    if (mac == null) {
      _routerError =
          'Alamat MAC perangkat belum diketahui. Lakukan pemindaian ulang.';
      _notify(force: true);
      return false;
    }
    if (isSelfOrGatewayDevice(device)) {
      _routerError =
          'Perangkat ini dan router/gateway tidak dapat diblokir dari aplikasi.';
      _notify(force: true);
      return false;
    }
    if (_routerClient == null) {
      _routerError = _notConnectedError().message;
      _notify(force: true);
      return false;
    }
    if (_routerBusyAction != null) return false;
    final generation = _routerGeneration;
    _routerBusyAction = 'block:$mac';
    _routerError = null;
    _notify(force: true);
    try {
      final label = device.hostname ?? device.displayName;
      final snapshot = await _withRouterClient(
        (client) => client.blockDevice(mac, label: label),
      );
      if (_disposed || generation != _routerGeneration) return false;
      _routerSnapshot = snapshot;
      _routerBusyAction = null;
      _routerError = null;
      _notify(force: true);
      return true;
    } on RouterException catch (e) {
      if (_disposed || generation != _routerGeneration) return false;
      _handleRouterOperationError(e);
      return false;
    } catch (e) {
      if (_disposed || generation != _routerGeneration) return false;
      _routerBusyAction = null;
      _routerError = 'Gagal memblokir perangkat di router: $e';
      _notify(force: true);
      return false;
    }
  }

  /// Membuka blokir perangkat (menghapus aturan MAC di router).
  Future<bool> unblockDeviceAtRouter(Device device) async {
    if (_disposed) return false;
    final mac = normalizeMac(device.mac)?.toLowerCase();
    if (mac == null) {
      _routerError =
          'Alamat MAC perangkat belum diketahui. Lakukan pemindaian ulang.';
      _notify(force: true);
      return false;
    }
    if (_routerClient == null) {
      _routerError = _notConnectedError().message;
      _notify(force: true);
      return false;
    }
    if (_routerBusyAction != null) return false;
    final generation = _routerGeneration;
    _routerBusyAction = 'unblock:$mac';
    _routerError = null;
    _notify(force: true);
    try {
      final snapshot = await _withRouterClient(
        (client) => client.unblockDevice(mac),
      );
      if (_disposed || generation != _routerGeneration) return false;
      _routerSnapshot = snapshot;
      _routerBusyAction = null;
      _routerError = null;
      _notify(force: true);
      return true;
    } on RouterException catch (e) {
      if (_disposed || generation != _routerGeneration) return false;
      _handleRouterOperationError(e);
      return false;
    } catch (e) {
      if (_disposed || generation != _routerGeneration) return false;
      _routerBusyAction = null;
      _routerError = 'Gagal membuka blokir perangkat di router: $e';
      _notify(force: true);
      return false;
    }
  }

  /// Membuka halaman admin router di peramban bawaan sistem.
  /// Mengembalikan true bila perintah pembuka berhasil dijalankan.
  Future<bool> openRouterAdmin() async {
    final url = routerAdminUrl;
    if (url == null) return false;
    if (Platform.isAndroid) {
      return NativeBridge.openUrl(url);
    }
    try {
      final List<String> command;
      if (Platform.isWindows) {
        // "start" adalah perintah bawaan cmd.exe; argumen kosong = judul jendela.
        command = ['cmd', '/c', 'start', '', url];
      } else if (Platform.isMacOS) {
        command = ['open', url];
      } else {
        command = ['xdg-open', url];
      }
      final result = await networkInfo.runner.run(
        command.first,
        command.sublist(1),
        timeout: const Duration(seconds: 8),
      );
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<String> pingHost(String ip) async {
    if (Platform.isAndroid) {
      final result = await networkInfo.runner.run(
        'ping',
        ['-c', '4', '-W', '1', ip],
        timeout: const Duration(seconds: 10),
      );
      final text = '${result.stdout}${result.stderr}'.trim();
      if (result.exitCode >= 0 && text.isNotEmpty) return text;
      // Fallback bila binary ping tidak diizinkan di perangkat: probe TCP.
      const probePorts = [
        80, 443, 22, 445, 139, 53, 8080, 8008, 554, 9100, 5000, 62078,
      ];
      for (final port in probePorts) {
        final sw = Stopwatch()..start();
        try {
          final socket = await Socket.connect(
            ip,
            port,
            timeout: const Duration(milliseconds: 450),
          );
          socket.destroy();
          return 'Host merespons melalui TCP port $port '
              '(${sw.elapsedMilliseconds} ms) — TTL=64';
        } catch (_) {}
      }
      return 'Tidak ada balasan dari perintah ping maupun probe TCP.';
    }
    final result = await networkInfo.runner.run(
      'ping',
      ['-n', '4', '-w', '1000', ip],
      timeout: const Duration(seconds: 14),
    );
    final text = '${result.stdout}${result.stderr}'.trim();
    return text.isEmpty ? 'Tidak ada balasan dari perintah ping.' : text;
  }

  // ---------------------------------------------------------------- helpers

  void _notify({bool force = false}) {
    if (_disposed) return;
    if (force) {
      _lastProgressNotify = DateTime.now();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _scanGeneration++;
    _routerGeneration++;
    final routerClient = _routerClient;
    _routerClient = null;
    if (routerClient != null) {
      unawaited(routerClient.close().catchError((Object _) {}));
    }
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}
