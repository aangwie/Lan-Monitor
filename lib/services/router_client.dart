import 'dart:convert';

import '../models/router_state.dart';
import '../utils/crypto.dart';
import '../utils/mac_utils.dart';
import 'router_transport.dart';

/// Jenis kesalahan saat berkomunikasi dengan router.
enum RouterErrorKind {
  network,
  auth,
  locked,
  session,
  unsupported,
  protocol,
  router,
  closed,
}

/// Kesalahan router dengan pesan yang siap ditampilkan ke pengguna.
class RouterException implements Exception {
  RouterException(
    this.message, {
    this.kind = RouterErrorKind.protocol,
    this.lockSeconds = 0,
    this.routerError,
    this.cause,
  });

  final String message;
  final RouterErrorKind kind;

  /// Sisa waktu kunci login (detik) bila router mengunci percobaan login.
  final int lockSeconds;

  /// Kode/teks kesalahan dari router, bila ada.
  final String? routerError;
  final Object? cause;

  @override
  String toString() => message;
}

/// Antarmuka sesi router yang dipakai controller (memudahkan pengujian).
abstract class RouterClient {
  Future<void> login({required String username, required String password});
  Future<RouterSnapshot> fetchSnapshot();
  Future<RouterSnapshot> blockDevice(String mac, {String? label});
  Future<RouterSnapshot> unblockDevice(String mac);
  Future<void> close();
}

/// Klien web API router ZTE (diuji pada ZTE F672Y).
///
/// Alur login:
/// 1. `GET /?_type=loginData&_tag=login_entry` → `sess_token`
/// 2. `GET /?_type=loginData&_tag=login_token` → token angka
/// 3. `POST /?_type=loginData&_tag=login_entry` dengan
///    `Password=sha256(password + token)` → cookie `SID`.
///
/// Setiap perubahan konfigurasi dikirim lewat `menuData` dengan token halaman
/// (`_sessionTmpToken`) dan header `Check` berisi SHA-256 body yang dienkripsi
/// RSA PKCS#1 v1.5 memakai kunci publik dari halaman admin router.
class ZteRouterClient implements RouterClient {
  ZteRouterClient({
    required Uri baseUri,
    RouterTransport? transport,
    DateTime Function()? clock,
    this.getRetryDelay = const Duration(milliseconds: 700),
  })  : _scheme = baseUri.scheme.isEmpty ? 'http' : baseUri.scheme,
        _host = baseUri.host,
        _port = baseUri.hasPort ? baseUri.port : null,
        _transport = transport ?? IoRouterTransport(),
        _clock = clock ?? DateTime.now {
    if (_host.isEmpty) {
      throw ArgumentError('Alamat router tidak valid');
    }
  }

  static const String _tagSsid = 'wlan_wlansssidconf_lua.lua';
  static const String _tagAclPolicy = 'wlan_macfilteraclpolicy_lua.lua';
  static const String _tagAclRule = 'wlan_macfilterrule_lua.lua';

  final String _scheme;
  final String _host;
  final int? _port;
  final RouterTransport _transport;
  final DateTime Function() _clock;

  /// Jeda antar percobaan ulang GET (dikalikan nomor percobaan).
  final Duration getRetryDelay;

  RsaPublicKey? _publicKey;
  bool _loggedIn = false;
  bool _closed = false;

  String get _origin {
    final port = _port;
    final isDefault = (port == null) ||
        (_scheme == 'http' && port == 80) ||
        (_scheme == 'https' && port == 443);
    return isDefault
        ? '$_scheme://$_host'
        : '$_scheme://$_host:$port';
  }

  Uri _uri(Map<String, String> query) {
    return Uri(
      scheme: _scheme,
      host: _host,
      port: _port,
      path: '/',
      queryParameters: query,
    );
  }

  Map<String, String> _ajaxHeaders({required String referer, String accept = '*/*'}) => {
        'Accept': accept,
        'X-Requested-With': 'XMLHttpRequest',
        'Referer': referer,
      };

  Future<RouterHttpResponse> _send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    try {
      return await _transport.send(
        RouterHttpRequest(method: method, uri: uri, headers: headers, body: body),
      );
    } on RouterTransportException catch (e) {
      throw RouterException(e.message, kind: RouterErrorKind.network, cause: e);
    }
  }

  /// GET dengan percobaan ulang untuk gangguan jaringan sesaat. Setelah
  /// kebijakan Access Control diterapkan, web server router bisa tertunda
  /// beberapa detik; GET aman diulang karena tidak mengubah konfigurasi.
  Future<RouterHttpResponse> _sendGet(
    Uri uri, {
    Map<String, String> headers = const {},
  }) async {
    RouterException? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        return await _send('GET', uri, headers: headers);
      } on RouterException catch (e) {
        if (e.kind != RouterErrorKind.network) rethrow;
        lastError = e;
        if (attempt < 2 && getRetryDelay > Duration.zero) {
          await Future<void>.delayed(getRetryDelay * (attempt + 1));
        }
      }
    }
    throw lastError!;
  }

  // ------------------------------------------------------------------ login

  @override
  Future<void> login({required String username, required String password}) async {
    _ensureOpen();
    _loggedIn = false;
    _publicKey = null;

    final name = username.trim();
    if (name.isEmpty || password.isEmpty) {
      throw RouterException(
        'Nama pengguna dan kata sandi admin router wajib diisi.',
        kind: RouterErrorKind.auth,
      );
    }

    final entryUri = _uri({'_type': 'loginData', '_tag': 'login_entry'});
    final entry = await _sendGet(
      entryUri,
      headers: _ajaxHeaders(
        referer: '$_origin/',
        accept: 'application/json, text/javascript, */*; q=0.01',
      ),
    );
    _throwIfSessionExpired(entry);
    final entryJson = _tryJsonDecode(entry.body);
    if (entry.statusCode != 200 || entryJson is! Map) {
      throw RouterException(
        'Router di $_origin tidak dikenali sebagai web UI ZTE. '
        'Blokir otomatis saat ini hanya mendukung router ZTE F672Y.',
        kind: RouterErrorKind.unsupported,
      );
    }
    final lockBefore = _intValue(entryJson['lockingTime']);
    if (lockBefore > 0) {
      throw _lockedException(lockBefore);
    }
    final entryToken = entryJson['sess_token'];
    if (entryToken is! String || entryToken.isEmpty) {
      throw RouterException(
        'Router tidak memberikan token login. Periksa apakah alamat admin '
        'router sudah benar.',
        kind: RouterErrorKind.unsupported,
      );
    }

    final tokenUri = _uri({'_type': 'loginData', '_tag': 'login_token'});
    final tokenResp = await _sendGet(
      tokenUri,
      headers: _ajaxHeaders(referer: '$_origin/'),
    );
    _throwIfSessionExpired(tokenResp);
    final loginToken = _xmlValue(tokenResp.body, 'ajax_response_xml_root');
    if (tokenResp.statusCode != 200 ||
        loginToken.isEmpty ||
        loginToken.contains('<')) {
      throw RouterException(
        'Token login router tidak dapat dibaca. Coba lagi beberapa saat.',
        kind: RouterErrorKind.protocol,
      );
    }

    final hashed = sha256HexOfString('$password$loginToken');
    final body = encodeFormBody([
      MapEntry('action', 'login'),
      MapEntry('Password', hashed),
      MapEntry('Username', name),
      MapEntry('_sessionTOKEN', entryToken),
    ]);
    final loginResp = await _send(
      'POST',
      entryUri,
      headers: {
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
        'Referer': '$_origin/',
        'Origin': _origin,
      },
      body: body,
    );
    _throwIfSessionExpired(loginResp);
    final loginJson = _tryJsonDecode(loginResp.body);
    if (loginResp.statusCode != 200 || loginJson is! Map) {
      throw RouterException(
        'Respons login router tidak dapat dibaca. Coba lagi beberapa saat.',
        kind: RouterErrorKind.protocol,
      );
    }
    if (loginJson['login_need_refresh'] != true) {
      final lock = _intValue(loginJson['lockingTime']);
      if (lock > 0) throw _lockedException(lock);
      final rawMessage =
          (loginJson['loginErrMsg'] ?? loginJson['promptMsg'] ?? '').toString().trim();
      throw RouterException(
        rawMessage.isNotEmpty
            ? 'Login router ditolak: $rawMessage'
            : 'Nama pengguna atau kata sandi admin router salah.',
        kind: RouterErrorKind.auth,
        routerError: rawMessage.isEmpty ? null : rawMessage,
      );
    }

    // Ambil halaman utama untuk mendapatkan kunci publik RSA (header Check).
    final root = await _sendGet(
      _uri(const {}),
      headers: {
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Referer': '$_origin/',
      },
    );
    _throwIfSessionExpired(root);
    if (root.statusCode != 200) {
      throw RouterException(
        'Halaman admin router tidak dapat dimuat (HTTP ${root.statusCode}).',
        kind: RouterErrorKind.protocol,
      );
    }
    final key = parseRouterPublicKeyFromHtml(root.body);
    if (key == null) {
      throw RouterException(
        'Kunci integritas halaman admin router tidak ditemukan. Router ini '
        'mungkin memakai firmware ZTE yang belum didukung.',
        kind: RouterErrorKind.unsupported,
      );
    }
    _publicKey = key;
    _loggedIn = true;
  }

  RouterException _lockedException(int seconds) {
    final wait = seconds > 0
        ? ' Coba lagi dalam ${_formatWait(seconds)}.'
        : ' Coba lagi beberapa saat lagi.';
    return RouterException(
      'Terlalu banyak percobaan login gagal. Router untuk sementara mengunci '
      'login.$wait',
      kind: RouterErrorKind.locked,
      lockSeconds: seconds,
    );
  }

  static String _formatWait(int seconds) {
    if (seconds < 60) return '$seconds detik';
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return rest == 0 ? '$minutes menit' : '$minutes menit $rest detik';
  }

  // ------------------------------------------------------------- menu helpers

  Future<_MenuPage> _openMenu(String menuId) async {
    _ensureLoggedIn();
    final viewUri = _uri({
      '_type': 'menuView',
      '_tag': menuId,
      'Menu3Location': '0',
    });
    final resp = await _sendGet(
      viewUri,
      headers: _ajaxHeaders(
        referer: '$_origin/',
        accept: 'text/html, */*; q=0.01',
      ),
    );
    _throwIfSessionExpired(resp);
    if (resp.statusCode != 200) {
      throw RouterException(
        'Halaman admin router ($menuId) tidak dapat dibuka '
        '(HTTP ${resp.statusCode}).',
        kind: RouterErrorKind.protocol,
      );
    }
    final token = _extractSessionToken(resp.body);
    if (token == null || token.isEmpty) {
      if (resp.body.contains('<IF_ERRORSTR>') ||
          resp.body.contains('loginData')) {
        throw RouterException(
          'Sesi login router berakhir. Hubungkan ulang ke router.',
          kind: RouterErrorKind.session,
        );
      }
      throw RouterException(
        'Token sesi halaman router tidak ditemukan. Firmware router ini '
        'mungkin belum didukung.',
        kind: RouterErrorKind.unsupported,
      );
    }
    return _MenuPage(referer: viewUri.toString(), token: token);
  }

  Future<String> _fetchData(_MenuPage page, String tag, {required String menuId}) async {
    final uri = _uri({'_type': 'menuData', '_tag': tag});
    final resp = await _sendGet(
      uri,
      headers: _ajaxHeaders(referer: page.referer),
    );
    _throwIfSessionExpired(resp);
    if (resp.statusCode != 200) {
      throw RouterException(
        'Data router ($tag) gagal dimuat (HTTP ${resp.statusCode}).',
        kind: RouterErrorKind.protocol,
      );
    }
    final error = _xmlValue(resp.body, 'IF_ERRORSTR');
    if (error.isNotEmpty && error != 'SUCC') {
      throw RouterException(
        'Router menolak permintaan data ($menuId): $error.',
        kind: RouterErrorKind.router,
        routerError: error,
      );
    }
    return resp.body;
  }

  Future<String> _postData(
    _MenuPage page,
    String tag,
    List<MapEntry<String, String>> fields,
  ) async {
    final key = _publicKey;
    if (key == null) {
      throw RouterException(
        'Kunci integritas router belum tersedia. Hubungkan ulang ke router.',
        kind: RouterErrorKind.session,
      );
    }
    final pairs = [...fields, MapEntry('_sessionTOKEN', page.token)];
    final body = encodeFormBody(pairs);
    final digest = sha256HexOfString(body);
    final check = key.encryptPkcs1v15Base64(ascii.encode(digest));
    final uri = _uri({'_type': 'menuData', '_tag': tag});
    final resp = await _send(
      'POST',
      uri,
      headers: {
        'Accept': '*/*',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        'X-Requested-With': 'XMLHttpRequest',
        'Origin': _origin,
        'Referer': page.referer,
        'Check': check,
      },
      body: body,
    );
    _throwIfSessionExpired(resp);
    final errorStr = _xmlValue(resp.body, 'IF_ERRORSTR');
    final errorId = _xmlValue(resp.body, 'IF_ERRORID');
    if (resp.statusCode != 200) {
      throw RouterException(
        'Router menolak perubahan (HTTP ${resp.statusCode}'
        '${errorStr.isNotEmpty ? ', $errorStr' : ''}).',
        kind: RouterErrorKind.router,
        routerError: errorStr.isNotEmpty ? errorStr : 'HTTP ${resp.statusCode}',
      );
    }
    if (errorStr != 'SUCC' || (errorId.isNotEmpty && errorId != '0')) {
      throw RouterException(
        'Router menolak perubahan: ${_describeRouterError(errorId, errorStr)}.',
        kind: RouterErrorKind.router,
        routerError: errorId.isNotEmpty ? errorId : errorStr,
      );
    }
    return resp.body;
  }

  static String _describeRouterError(String id, String str) {
    switch (id) {
      case '-257':
        return 'aturan untuk MAC tersebut sudah ada (duplikat)';
      case '-258':
        return 'batas aturan tercapai atau antarmuka tidak valid';
      default:
        if (id.isNotEmpty) return 'kode kesalahan $id ($str)';
        return str.isEmpty ? 'kesalahan tidak diketahui' : str;
    }
  }

  // ------------------------------------------------------------ public API

  @override
  Future<RouterSnapshot> fetchSnapshot() async {
    _ensureLoggedIn();

    final basicPage = await _openMenu('wlanBasic');
    final ssidXml =
        await _fetchData(basicPage, _tagSsid, menuId: 'wlanBasic');
    final ssidObjects = _parseObjects(ssidXml);
    final apRows = ssidObjects['OBJ_WLANAP_ID'] ?? const <Map<String, String>>[];
    if (apRows.isEmpty) {
      throw RouterException(
        'Konfigurasi SSID router tidak ditemukan atau formatnya tidak dikenali.',
        kind: RouterErrorKind.unsupported,
      );
    }
    final bandByRadio = <String, String>{};
    for (final radio
        in ssidObjects['OBJ_WLANSETTING_ID'] ?? const <Map<String, String>>[]) {
      final id = radio['_InstID'];
      final band = radio['Band'];
      if (id != null && id.isNotEmpty && band != null && band.isNotEmpty) {
        bandByRadio[id] = band;
      }
    }

    final advPage = await _openMenu('wlanAdvanced');
    final policyXml =
        await _fetchData(advPage, _tagAclPolicy, menuId: 'wlanAdvanced');
    final policyObjects = _parseObjects(policyXml);
    final policyById = <String, String>{};
    for (final row
        in policyObjects['OBJ_WLANAP_ID'] ?? const <Map<String, String>>[]) {
      final id = row['_InstID'];
      if (id == null || id.isEmpty) continue;
      policyById[id] = row['ACLPolicy'] ?? 'Disabled';
    }

    final rulesXml =
        await _fetchData(advPage, _tagAclRule, menuId: 'wlanAdvanced');
    final rules = <RouterAclRule>[];
    for (final row in _parseObjects(rulesXml)['OBJ_ACLCFG_ID'] ??
        const <Map<String, String>>[]) {
      final instId = row['_InstID'];
      final interfaceId = row['Interface'];
      final mac = normalizeMac(row['MACAddress']);
      if (instId == null ||
          instId.isEmpty ||
          interfaceId == null ||
          interfaceId.isEmpty ||
          mac == null) {
        continue;
      }
      rules.add(
        RouterAclRule(
          instId: instId,
          name: row['Name'] ?? '',
          interfaceId: interfaceId,
          mac: mac.toLowerCase(),
        ),
      );
    }

    final accessPoints = <RouterApInfo>[];
    for (final row in apRows) {
      final id = row['_InstID'];
      if (id == null || id.isEmpty) continue;
      final view = row['WLANViewName'];
      accessPoints.add(
        RouterApInfo(
          id: id,
          essid: row['ESSID'] ?? row['Alias'] ?? id,
          enabled: row['Enable'] == '1',
          band: view == null ? null : bandByRadio[view],
          aclPolicy: policyById[id] ?? 'Disabled',
        ),
      );
    }

    return RouterSnapshot(
      accessPoints: accessPoints,
      rules: rules,
      fetchedAt: _clock(),
    );
  }

  @override
  Future<RouterSnapshot> blockDevice(String mac, {String? label}) async {
    _ensureLoggedIn();
    final normalized = normalizeMac(mac);
    if (normalized == null) {
      throw RouterException(
        'Alamat MAC perangkat tidak valid.',
        kind: RouterErrorKind.protocol,
      );
    }
    final targetMac = normalized.toLowerCase();
    final snapshot = await fetchSnapshot();
    final active = snapshot.activeAps;
    if (active.isEmpty) {
      throw RouterException(
        'Tidak ada SSID Wi-Fi yang aktif di router. Blokir otomatis lewat '
        'Access Control Wi-Fi memerlukan minimal satu SSID aktif.',
        kind: RouterErrorKind.router,
      );
    }

    final baseName = _ruleNameFor(targetMac, label);
    // Nama aturan harus unik di seluruh router (bukan hanya per AP), jadi
    // setiap SSID mendapat akhiran ID AP dan dicek terhadap aturan yang ada.
    final usedNames = snapshot.rules.map((r) => r.name.toLowerCase()).toSet();
    String uniqueRuleName(String apId) {
      final apTag = apId.split('.').last;
      String build(int attempt) {
        final suffix = attempt == 0 ? '-$apTag' : '-$apTag$attempt';
        final maxBase = 32 - suffix.length;
        final head =
            baseName.length > maxBase ? baseName.substring(0, maxBase) : baseName;
        return '$head$suffix';
      }

      var candidate = build(0);
      var attempt = 1;
      while (usedNames.contains(candidate.toLowerCase())) {
        candidate = build(attempt++);
      }
      usedNames.add(candidate.toLowerCase());
      return candidate;
    }

    final added = <RouterAclRule>[];
    try {
      for (final ap in active) {
        final exists = snapshot.rules
            .any((r) => r.interfaceId == ap.id && r.mac == targetMac);
        if (exists) continue;
        final ruleName = uniqueRuleName(ap.id);
        final page = await _openMenu('wlanAdvanced');
        final response = await _postData(page, _tagAclRule, [
          MapEntry('IF_ACTION', 'Apply'),
          MapEntry('_InstID', '-1'),
          MapEntry('Name', ruleName),
          MapEntry('Interface', ap.id),
          MapEntry('MACAddress', targetMac),
          ..._macFields(targetMac),
        ]);
        final instId = _xmlValue(response, 'INSTIDENTITY');
        added.add(
          RouterAclRule(
            instId: instId.isEmpty ? '?' : instId,
            name: ruleName,
            interfaceId: ap.id,
            mac: targetMac,
          ),
        );
      }
      final needsPolicy = active.any((ap) => ap.aclPolicy != 'Ban');
      if (needsPolicy) {
        await _applyPolicies({for (final ap in active) ap.id: 'Ban'});
      }
    } catch (_) {
      if (added.isNotEmpty) {
        await _deleteRulesBestEffort(added);
      }
      rethrow;
    }

    final verify = await fetchSnapshot();
    final status = verify.blockStatusFor(targetMac);
    if (status.activeAps.isEmpty) {
      throw RouterException(
        'Tidak ada SSID Wi-Fi yang aktif saat verifikasi blokir.',
        kind: RouterErrorKind.router,
      );
    }
    if (!status.isFullyBlocked) {
      throw RouterException(
        'Perintah blokir terkirim, tetapi router belum menampilkan aturan dan '
        'kebijakan Ban untuk semua SSID aktif. Muat ulang status router untuk '
        'memeriksa.',
        kind: RouterErrorKind.router,
      );
    }
    return verify;
  }

  @override
  Future<RouterSnapshot> unblockDevice(String mac) async {
    _ensureLoggedIn();
    final normalized = normalizeMac(mac);
    if (normalized == null) {
      throw RouterException(
        'Alamat MAC perangkat tidak valid.',
        kind: RouterErrorKind.protocol,
      );
    }
    final targetMac = normalized.toLowerCase();
    final snapshot = await fetchSnapshot();
    final matching =
        snapshot.rules.where((r) => r.mac == targetMac).toList(growable: false);
    if (matching.isEmpty) return snapshot;

    for (final rule in matching) {
      await _deleteRule(rule);
    }

    final afterDelete = await fetchSnapshot();
    final remainingForMac =
        afterDelete.rules.where((r) => r.mac == targetMac).toList(growable: false);
    if (remainingForMac.isNotEmpty) {
      throw RouterException(
        'Sebagian aturan blokir belum terhapus dari router. Coba lagi.',
        kind: RouterErrorKind.router,
      );
    }

    // Kembalikan kebijakan AP yang masih Ban tetapi tidak punya aturan lagi.
    final desired = <String, String>{};
    for (final ap in afterDelete.accessPoints) {
      if (ap.aclPolicy != 'Ban') continue;
      final hasRule =
          afterDelete.rules.any((r) => r.interfaceId == ap.id);
      if (!hasRule) desired[ap.id] = 'Disabled';
    }
    if (desired.isNotEmpty) {
      await _applyPolicies(desired);
    }

    final verify = await fetchSnapshot();
    if (verify.rules.any((r) => r.mac == targetMac)) {
      throw RouterException(
        'Aturan blokir untuk perangkat ini masih terpasang di router.',
        kind: RouterErrorKind.router,
      );
    }
    return verify;
  }

  Future<void> _deleteRule(RouterAclRule rule) async {
    final page = await _openMenu('wlanAdvanced');
    await _postData(page, _tagAclRule, [
      MapEntry('IF_ACTION', 'Delete'),
      MapEntry('_InstID', rule.instId),
      MapEntry('Name', rule.name),
      MapEntry('Interface', rule.interfaceId),
      MapEntry('MACAddress', rule.mac),
      ..._macFields(rule.mac),
    ]);
  }

  Future<void> _deleteRulesBestEffort(List<RouterAclRule> rules) async {
    for (final rule in rules) {
      if (rule.instId == '?' || rule.instId.isEmpty) continue;
      try {
        await _deleteRule(rule);
      } catch (_) {
        // Rollback best-effort; kesalahan asli tetap dilempar oleh pemanggil.
      }
    }
  }

  Future<void> _applyPolicies(Map<String, String> desired) async {
    final page = await _openMenu('wlanAdvanced');
    final xml = await _fetchData(page, _tagAclPolicy, menuId: 'wlanAdvanced');
    final rows = (_parseObjects(xml)['OBJ_WLANAP_ID'] ??
            const <Map<String, String>>[])
        .where((row) => (row['_InstID'] ?? '').isNotEmpty)
        .toList(growable: false);
    if (rows.isEmpty) {
      throw RouterException(
        'Kebijakan Access Control router tidak ditemukan atau formatnya tidak '
        'dikenali.',
        kind: RouterErrorKind.unsupported,
      );
    }
    final fields = <MapEntry<String, String>>[
      MapEntry('IF_ACTION', 'Apply'),
      MapEntry('_InstNum', '${rows.length}'),
    ];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final id = row['_InstID']!;
      final current = row['ACLPolicy'] ?? 'Disabled';
      fields.add(MapEntry('_InstID_$i', id));
      fields.add(MapEntry('ACLPolicy_$i', desired[id] ?? current));
    }
    await _postData(page, _tagAclPolicy, fields);
  }

  static List<MapEntry<String, String>> _macFields(String mac) {
    final parts = mac.split(':');
    return [
      for (var i = 0; i < parts.length; i++)
        MapEntry('sub_MACAddress$i', parts[i]),
    ];
  }

  static String _ruleNameFor(String mac, String? label) {
    if (label != null) {
      final clean = label
          .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), '-');
      if (clean.isNotEmpty) {
        final candidate = 'LM-$clean';
        return candidate.length <= 32 ? candidate : candidate.substring(0, 32);
      }
    }
    final hex = mac.replaceAll(':', '').toUpperCase();
    final tail = hex.length >= 4 ? hex.substring(hex.length - 4) : hex;
    return 'LANMonitor-$tail';
  }

  // ------------------------------------------------------------------ misc

  void _ensureOpen() {
    if (_closed) {
      throw RouterException(
        'Koneksi ke router sudah ditutup.',
        kind: RouterErrorKind.closed,
      );
    }
  }

  void _ensureLoggedIn() {
    _ensureOpen();
    if (!_loggedIn) {
      throw RouterException(
        'Belum terhubung ke router. Masukkan akun admin dan hubungkan dulu.',
        kind: RouterErrorKind.auth,
      );
    }
  }

  void _throwIfSessionExpired(RouterHttpResponse resp) {
    if (resp.body.contains('<IF_ERRORSTR>SessionTimeout</IF_ERRORSTR>') ||
        resp.statusCode == 401 ||
        resp.statusCode == 403) {
      throw RouterException(
        'Sesi login router berakhir atau ditolak. Hubungkan ulang ke router.',
        kind: RouterErrorKind.session,
      );
    }
  }

  static dynamic _tryJsonDecode(String text) {
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  static int _intValue(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? 0;
    return 0;
  }

  static String _xmlValue(String xml, String tag) {
    final match =
        RegExp('<$tag>([\\s\\S]*?)</$tag>').firstMatch(xml);
    return match?.group(1)?.trim() ?? '';
  }

  static Map<String, List<Map<String, String>>> _parseObjects(String xml) {
    final objects = <String, List<Map<String, String>>>{};
    final objectPattern =
        RegExp(r'<(OBJ_[A-Za-z0-9_]+)>([\s\S]*?)</\1>');
    final instancePattern = RegExp(r'<Instance>([\s\S]*?)</Instance>');
    final pairPattern = RegExp(
      r'<ParaName>([\s\S]*?)</ParaName>\s*<ParaValue>([\s\S]*?)</ParaValue>',
    );
    for (final objectMatch in objectPattern.allMatches(xml)) {
      final name = objectMatch.group(1)!;
      final list = objects.putIfAbsent(name, () => []);
      for (final instanceMatch
          in instancePattern.allMatches(objectMatch.group(2)!)) {
        final values = <String, String>{};
        for (final pairMatch
            in pairPattern.allMatches(instanceMatch.group(1)!)) {
          final key = _unescapeXml(pairMatch.group(1)!.trim());
          final value = _unescapeXml(pairMatch.group(2)!);
          values[key] = value;
        }
        if (values.isNotEmpty) list.add(values);
      }
    }
    return objects;
  }

  static String _unescapeXml(String value) {
    if (!value.contains('&')) return value;
    var result = value
        .replaceAllMapped(
          RegExp(r'&#x([0-9a-fA-F]+);'),
          (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
        )
        .replaceAllMapped(
          RegExp(r'&#([0-9]+);'),
          (m) => String.fromCharCode(int.parse(m.group(1)!)),
        );
    result = result
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
    return result;
  }

  static String? _extractSessionToken(String page) {
    final match = RegExp(r'_sessionTmpToken\s*=\s*"((?:[^"\\]|\\.)*)"')
        .firstMatch(page);
    if (match == null) return null;
    return _decodeJsEscapes(match.group(1)!);
  }

  static String _decodeJsEscapes(String raw) {
    final buffer = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final code = raw.codeUnitAt(i);
      if (code == 0x5c && i + 1 < raw.length) {
        final next = raw[i + 1];
        if (next == 'x' && i + 3 < raw.length) {
          final value = int.tryParse(raw.substring(i + 2, i + 4), radix: 16);
          if (value != null) {
            buffer.writeCharCode(value);
            i += 3;
            continue;
          }
        } else if (next == 'u' && i + 5 < raw.length) {
          final value = int.tryParse(raw.substring(i + 2, i + 6), radix: 16);
          if (value != null) {
            buffer.writeCharCode(value);
            i += 5;
            continue;
          }
        } else if (next == '\\' || next == '"' || next == "'") {
          buffer.write(next);
          i += 1;
          continue;
        }
      }
      buffer.writeCharCode(code);
    }
    return buffer.toString();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _loggedIn = false;
    _publicKey = null;
    await _transport.close();
  }
}

class _MenuPage {
  const _MenuPage({required this.referer, required this.token});

  final String referer;
  final String token;
}
