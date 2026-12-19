import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/services/router_client.dart';
import 'package:lanmonitor/services/router_transport.dart';
import 'package:lanmonitor/utils/crypto.dart';

const String _routerKeyBody = '''
MIICIjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAwlo/vZBnSJ2MyJ0dbNcwDvzPqBN+O/BP
vLX93GIJVSZmquJHD9X6Xn6VYeM9mRKzjEbXPlv73Dj/gjjtNj9jTq2QVyW2Sd4ZkY9e3h1ALCCC
fkbjnmSqedyrcvXriTeW+J65jhBje6lTJbafmC5qbGiItjt0OeOkT+Vb4S7hYPSWIjeYYBh+7Y/f
g25Rt2a+RgC8dahvJ3ttB1LHXADroCm6q7G+lpbRAlpC8jjc0rZdS0c6HcBoYgzW8vxjj2fTuFy3
CZZTrpPyTv/C8K6BhjTnjRe6ocgFVyQ0RIYfx2hxSJcuauR57OzfMzlgFQv3RAXguDZtuVUFLO2s
AiwLELph3Acfy9Eh58SHcswZvsOSXY0JNb0XeRM9gxpntLRfM6TB7f9hYtYTDw5oKdyNBY+nnEa/
IpBUjndGDrSs3Z4BxRbYcJEwkKQZkvw/5TpQYbkD6sTRVSlZPaXSjeCl0hsLCttqwJqRZcjbWXrI
NBYFw8PYE14Xr9BCyPgqocdQh7FgvasVgG6u5mLR1PBZo4EFF/LdY0yvMG5rl9egBk1XD/UMayhR
tmSQEUzYt3eEWLBbqJB6MbVJ2ygcv5ELReDY0SWXw1PIEbHeP51A/MyB6kwSgZwdoQW3JiaPnGHM
aE0NqfAYPNiGJLMsmvT/rNUI/8iSCW+WvSzx9tByUxsCAwEAAQ==''';

class FakeAp {
  FakeAp(this.id, this.essid, this.enabled, this.radio);
  final String id;
  String essid;
  bool enabled;
  final String radio;
}

class FakeRule {
  FakeRule(this.instId, this.mac, this.name, this.interfaceId);
  final String instId;
  final String mac;
  final String name;
  final String interfaceId;
}

/// Tiruan web API router ZTE: login bertoken, cookie sesi, token halaman
/// (_sessionTmpToken), header Check, data SSID/ACL, serta aturan Access Control.
class FakeZteTransport implements RouterTransport {
  FakeZteTransport() {
    aps.addAll([
      FakeAp('DEV.WIFI.AP1', 'MULTAZAM', true, 'DEV.WIFI.RD1'),
      FakeAp('DEV.WIFI.AP2', 'Tamu & Co', false, 'DEV.WIFI.RD1'),
      FakeAp('DEV.WIFI.AP3', 'SSID3', false, 'DEV.WIFI.RD1'),
      FakeAp('DEV.WIFI.AP4', 'SSID4', false, 'DEV.WIFI.RD1'),
      FakeAp('DEV.WIFI.AP5', 'MULTAZAM', true, 'DEV.WIFI.RD2'),
      FakeAp('DEV.WIFI.AP6', 'SSID6', false, 'DEV.WIFI.RD2'),
      FakeAp('DEV.WIFI.AP7', 'SSID7', false, 'DEV.WIFI.RD2'),
      FakeAp('DEV.WIFI.AP8', 'SSID8', false, 'DEV.WIFI.RD2'),
    ]);
    for (final ap in aps) {
      policies[ap.id] = 'Disabled';
    }
  }

  final List<FakeAp> aps = [];
  final Map<String, String> policies = {};
  final List<FakeRule> rules = [];
  final List<RouterHttpRequest> requests = [];

  String username = 'user';
  String password = 'user';
  String entryToken = 'entry-token-1';
  String loginToken = '482913';
  int lockSeconds = 0;
  bool unknownRouter = false;
  bool loggedIn = false;
  int loginPosts = 0;
  bool expireNextProtected = false;
  int networkFailuresRemaining = 0;
  int failPolicyPostsRemaining = 0;
  int _tokenCounter = 0;
  int _ruleCounter = 0;
  String? _currentToken;
  String? _basicReferer;
  String? _advancedReferer;
  final Map<String, String> lastPostedFields = {};

  static const Map<String, String> _radios = {
    'DEV.WIFI.RD1': '2.4GHz',
    'DEV.WIFI.RD2': '5GHz',
  };

  String preloadRule(String interfaceId, String mac, String name) {
    final id = 'DEV.ACL${++_ruleCounter}';
    rules.add(FakeRule(id, mac.toLowerCase(), name, interfaceId));
    return id;
  }

  List<RouterHttpRequest> get posts =>
      requests.where((r) => r.method == 'POST').toList(growable: false);

  RouterHttpRequest get lastRequest => requests.last;

  @override
  Future<void> close() async {}

  @override
  Future<RouterHttpResponse> send(RouterHttpRequest request) async {
    requests.add(request);
    final type = request.uri.queryParameters['_type'];
    final tag = request.uri.queryParameters['_tag'];
    if (type == 'loginData' && tag == 'login_entry') {
      if (request.method == 'POST') return _handleLoginPost(request);
      if (unknownRouter) {
        return const RouterHttpResponse(
          statusCode: 200,
          body: '<html><body>Router lain</body></html>',
        );
      }
      return RouterHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'sess_token': entryToken,
          'lockingTime': lockSeconds,
          'loginErrMsg': '',
          'promptMsg': '',
        }),
      );
    }
    if (type == 'loginData' && tag == 'login_token') {
      return RouterHttpResponse(
        statusCode: 200,
        body: '<ajax_response_xml_root>$loginToken</ajax_response_xml_root>',
      );
    }
    if (type == null && request.uri.path == '/') {
      final body = _page(
        'var pubKey = "-----BEGIN PUBLIC KEY-----\\n'
        '${_routerKeyBody.replaceAll('\n', '')}\\n'
        '-----END PUBLIC KEY-----";',
      );
      return RouterHttpResponse(statusCode: 200, body: body);
    }
    if (type == 'menuView') {
      final failure = _maybeFailProtected(request);
      if (failure != null) return failure;
      final token = 'tok${++_tokenCounter}Ab';
      _currentToken = token;
      final viewUri = request.uri.toString();
      if (tag == 'wlanBasic') {
        _basicReferer = viewUri;
      } else if (tag == 'wlanAdvanced') {
        _advancedReferer = viewUri;
      }
      return RouterHttpResponse(
        statusCode: 200,
        body: _page('<div id="menu_$tag">halaman</div>', token: token),
      );
    }
    if (type == 'menuData') {
      final failure = _maybeFailProtected(request);
      if (failure != null) return failure;
      if (request.method == 'POST') return _handleMenuPost(request, tag!);
      return _handleMenuGet(request, tag!);
    }
    return const RouterHttpResponse(statusCode: 404, body: 'not found');
  }

  RouterHttpResponse? _maybeFailProtected(RouterHttpRequest request) {
    if (networkFailuresRemaining > 0 && request.method == 'GET') {
      networkFailuresRemaining--;
      throw RouterTransportException('gangguan jaringan sementara');
    }
    if (expireNextProtected) {
      expireNextProtected = false;
      return const RouterHttpResponse(
        statusCode: 400,
        body: '<ajax_response_xml_root><IF_ERRORSTR>SessionTimeout</IF_ERRORSTR>'
            '<IF_ERRORPARAM>SUCC</IF_ERRORPARAM></ajax_response_xml_root>',
      );
    }
    return null;
  }

  String _page(String content, {String? token}) {
    final buffer = StringBuffer('<html><head><script>\n');
    if (token != null) {
      final escapes = token.codeUnits
          .map((c) => '\\x${c.toRadixString(16).padLeft(2, '0')}')
          .join();
      buffer.write('var _sessionTmpToken = "$escapes";\n');
    }
    buffer.write('$content\n</script></head><body></body></html>');
    return buffer.toString();
  }

  RouterHttpResponse _handleLoginPost(RouterHttpRequest request) {
    loginPosts++;
    final fields = Uri.splitQueryString(request.body ?? '');
    final ok = fields['action'] == 'login' &&
        fields['Username'] == username &&
        fields['Password'] ==
            sha256HexOfString('$password$loginToken') &&
        fields['_sessionTOKEN'] == entryToken;
    if (ok) {
      loggedIn = true;
      return RouterHttpResponse(
        statusCode: 200,
        body: jsonEncode({
          'sess_token': 'session-token-$loginPosts',
          'login_need_refresh': true,
        }),
      );
    }
    return RouterHttpResponse(
      statusCode: 200,
      body: jsonEncode({
        'sess_token': entryToken,
        'lockingTime': lockSeconds,
        'loginErrMsg': 'User name or password error.',
        'promptMsg': '',
      }),
    );
  }

  bool _validProtectedRequest(RouterHttpRequest request, String? referer, {bool requireToken = false}) {
    if (request.headers['X-Requested-With'] != 'XMLHttpRequest') return false;
    if (referer == null || request.headers['Referer'] != referer) return false;
    if (requireToken) {
      final fields = Uri.splitQueryString(request.body ?? '');
      lastPostedFields
        ..clear()
        ..addAll(fields);
      if (fields['_sessionTOKEN'] != _currentToken) return false;
    }
    return true;
  }

  RouterHttpResponse _sessionTimeout() => const RouterHttpResponse(
        statusCode: 400,
        body: '<ajax_response_xml_root><IF_ERRORSTR>SessionTimeout</IF_ERRORSTR>'
            '<IF_ERRORPARAM>SUCC</IF_ERRORPARAM></ajax_response_xml_root>',
      );

  RouterHttpResponse _handleMenuGet(RouterHttpRequest request, String tag) {
    final referer = tag == 'wlan_wlansssidconf_lua.lua'
        ? _basicReferer
        : _advancedReferer;
    if (!_validProtectedRequest(request, referer)) {
      return _sessionTimeout();
    }
    final buffer = StringBuffer('<ajax_response_xml_root>');
    buffer.write('<IF_ERRORPARAM>SUCC</IF_ERRORPARAM>'
        '<IF_ERRORTYPE>SUCC</IF_ERRORTYPE><IF_ERRORSTR>SUCC</IF_ERRORSTR>'
        '<IF_ERRORID>0</IF_ERRORID>');
    if (tag == 'wlan_wlansssidconf_lua.lua') {
      buffer.write('<OBJ_WLANAP_ID>');
      for (final ap in aps) {
        buffer.write(_instance([
          MapEntry('_InstID', ap.id),
          MapEntry('Enable', ap.enabled ? '1' : '0'),
          MapEntry('ESSID', ap.essid),
          MapEntry('Alias', ap.id.split('.').last),
          MapEntry('WLANViewName', ap.radio),
        ]));
      }
      buffer.write('</OBJ_WLANAP_ID><OBJ_WLANSETTING_ID>');
      _radios.forEach((id, band) {
        buffer.write(_instance([
          MapEntry('_InstID', id),
          MapEntry('Band', band),
        ]));
      });
      buffer.write('</OBJ_WLANSETTING_ID>');
    } else if (tag == 'wlan_macfilteraclpolicy_lua.lua') {
      buffer.write('<OBJ_WLANAP_ID>');
      for (final ap in aps) {
        buffer.write(_instance([
          MapEntry('_InstID', ap.id),
          MapEntry('ACLPolicy', policies[ap.id] ?? 'Disabled'),
        ]));
      }
      buffer.write('</OBJ_WLANAP_ID>');
    } else if (tag == 'wlan_macfilterrule_lua.lua') {
      buffer.write('<OBJ_ACLCFG_ID>');
      for (final rule in rules) {
        buffer.write(_instance([
          MapEntry('_InstID', rule.instId),
          MapEntry('MACAddress', rule.mac),
          MapEntry('Name', rule.name),
          MapEntry('Interface', rule.interfaceId),
        ]));
      }
      buffer.write('</OBJ_ACLCFG_ID>');
    }
    buffer.write('</ajax_response_xml_root>');
    return RouterHttpResponse(statusCode: 200, body: buffer.toString());
  }

  RouterHttpResponse _handleMenuPost(RouterHttpRequest request, String tag) {
    if (!_validProtectedRequest(request, _advancedReferer, requireToken: true)) {
      return _sessionTimeout();
    }
    if (request.method != 'POST') {
      return _sessionTimeout();
    }
    final check = request.headers['Check'];
    if (check == null || check.isEmpty) return _sessionTimeout();
    try {
      if (base64.decode(check).length != 512) return _sessionTimeout();
    } catch (_) {
      return _sessionTimeout();
    }
    final fields = Map<String, String>.from(lastPostedFields);
    if (tag == 'wlan_macfilteraclpolicy_lua.lua') {
      return _handlePolicyPost(fields);
    }
    if (tag == 'wlan_macfilterrule_lua.lua') {
      return _handleRulePost(fields);
    }
    return _fail(-1);
  }

  RouterHttpResponse _handlePolicyPost(Map<String, String> fields) {
    if (failPolicyPostsRemaining > 0) {
      failPolicyPostsRemaining--;
      return _fail(-1);
    }
    final count = int.tryParse(fields['_InstNum'] ?? '') ?? -1;
    if (fields['IF_ACTION'] != 'Apply' || count != aps.length) {
      return _fail(-2);
    }
    final updates = <String, String>{};
    for (var i = 0; i < count; i++) {
      final id = fields['_InstID_$i'];
      final policy = fields['ACLPolicy_$i'];
      if (id == null || !policies.containsKey(id)) return _fail(-3);
      if (policy != 'Disabled' && policy != 'Ban' && policy != 'Allow') {
        return _fail(-4);
      }
      updates[id] = policy!;
    }
    policies.addAll(updates);
    return const RouterHttpResponse(
      statusCode: 200,
      body: '<ajax_response_xml_root><INSTIDENTITY>DEV.WIFI.AP8'
          '</INSTIDENTITY><IF_ERRORID>0</IF_ERRORID>'
          '<IF_ERRORTYPE>SUCC</IF_ERRORTYPE><IF_ERRORSTR>SUCC</IF_ERRORSTR>'
          '<IF_ERRORPARAM>SUCC</IF_ERRORPARAM></ajax_response_xml_root>',
    );
  }

  RouterHttpResponse _handleRulePost(Map<String, String> fields) {
    final action = fields['IF_ACTION'];
    if (action == 'Apply') {
      final name = fields['Name'] ?? '';
      final interfaceId = fields['Interface'] ?? '';
      final mac = (fields['MACAddress'] ?? '').toLowerCase();
      if (name.isEmpty || name.length > 32) return _fail(-258);
      if (!aps.any((ap) => ap.id == interfaceId)) return _fail(-258);
      if (rules.any((r) => r.name.toLowerCase() == name.toLowerCase())) {
        return _fail(-258);
      }
      final sub = [
        for (var i = 0; i < 6; i++) fields['sub_MACAddress$i'] ?? '',
      ].join(':').toLowerCase();
      if (mac != sub || !RegExp(r'^[0-9a-f]{2}(:[0-9a-f]{2}){5}$').hasMatch(mac)) {
        return _fail(-259);
      }
      if (rules.any((r) => r.interfaceId == interfaceId && r.mac == mac)) {
        return _fail(-257);
      }
      final instId = 'DEV.ACL${++_ruleCounter}';
      rules.add(FakeRule(instId, mac, name, interfaceId));
      return RouterHttpResponse(
        statusCode: 200,
        body: '<ajax_response_xml_root><INSTIDENTITY>$instId</INSTIDENTITY>'
            '<IF_ERRORID>0</IF_ERRORID><IF_ERRORTYPE>SUCC</IF_ERRORTYPE>'
            '<IF_ERRORSTR>SUCC</IF_ERRORSTR><IF_ERRORPARAM>SUCC</IF_ERRORPARAM>'
            '<_InstID>$instId</_InstID></ajax_response_xml_root>',
      );
    }
    if (action == 'Delete') {
      final id = fields['_InstID'];
      final index = rules.indexWhere((r) => r.instId == id);
      if (index < 0) return _fail(-1);
      rules.removeAt(index);
      return const RouterHttpResponse(
        statusCode: 200,
        body: '<ajax_response_xml_root><IF_ERRORPARAM>SUCC</IF_ERRORPARAM>'
            '<IF_ERRORTYPE>SUCC</IF_ERRORTYPE><IF_ERRORSTR>SUCC</IF_ERRORSTR>'
            '<IF_ERRORID>0</IF_ERRORID><_InstID></_InstID>'
            '</ajax_response_xml_root>',
      );
    }
    return _fail(-1);
  }

  RouterHttpResponse _fail(int code) => RouterHttpResponse(
        statusCode: 200,
        body: '<ajax_response_xml_root><INSTIDENTITY></INSTIDENTITY>'
            '<IF_ERRORID>$code</IF_ERRORID><IF_ERRORTYPE>-1</IF_ERRORTYPE>'
            '<IF_ERRORSTR>FAIL</IF_ERRORSTR><IF_ERRORPARAM>SUCC</IF_ERRORPARAM>'
            '</ajax_response_xml_root>',
      );

  static String _xmlEscape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _instance(List<MapEntry<String, String>> pairs) {
    final buffer = StringBuffer('<Instance>');
    for (final pair in pairs) {
      buffer.write('<ParaName>${_xmlEscape(pair.key)}</ParaName>'
          '<ParaValue>${_xmlEscape(pair.value)}</ParaValue>');
    }
    buffer.write('</Instance>');
    return buffer.toString();
  }
}

ZteRouterClient _client(FakeZteTransport fake) => ZteRouterClient(
      baseUri: Uri.parse('http://192.168.1.1/'),
      transport: fake,
      getRetryDelay: Duration.zero,
      clock: () => DateTime(2026, 12, 19, 14, 30),
    );

void main() {
  group('login', () {
    test('mengirim hash SHA-256(password+token) dan memuat snapshot', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      expect(fake.loggedIn, isTrue);
      expect(fake.loginPosts, 1);

      // Request login POST memakai hash yang benar (diverifikasi fake).
      final loginPost = fake.posts.first;
      final fields = Uri.splitQueryString(loginPost.body!);
      expect(fields['action'], 'login');
      expect(fields['Username'], 'user');
      expect(fields['_sessionTOKEN'], fake.entryToken);
      expect(fields['Password'], isNot('user'));
      expect(fields['Password'], hasLength(64));
      expect(
        fields['Password'],
        sha256HexOfString('user${fake.loginToken}'),
      );

      final snapshot = await client.fetchSnapshot();
      expect(snapshot.fetchedAt, DateTime(2026, 12, 19, 14, 30));
      expect(snapshot.accessPoints, hasLength(8));
      final active = snapshot.activeAps;
      expect(active.map((ap) => ap.id), ['DEV.WIFI.AP1', 'DEV.WIFI.AP5']);
      expect(active.every((ap) => ap.essid == 'MULTAZAM'), isTrue);
      expect(active.map((ap) => ap.bandLabel), ['2.4 GHz', '5 GHz']);
      expect(active.every((ap) => ap.aclPolicy == 'Disabled'), isTrue);
      // Entitas XML (&amp;) di-decode.
      expect(
        snapshot.accessPoints.firstWhere((ap) => ap.id == 'DEV.WIFI.AP2').essid,
        'Tamu & Co',
      );
      expect(snapshot.rules, isEmpty);
      await client.close();
    });

    test('password salah menghasilkan RouterException auth', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await expectLater(
        client.login(username: 'user', password: 'salah'),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.auth)
              .having((e) => e.message, 'message', contains('ditolak')),
        ),
      );
      expect(fake.loggedIn, isFalse);
    });

    test('router mengunci login -> RouterErrorKind.locked dengan sisa waktu',
        () async {
      final fake = FakeZteTransport()..lockSeconds = 300;
      final client = _client(fake);
      await expectLater(
        client.login(username: 'user', password: 'salah'),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.locked)
              .having((e) => e.lockSeconds, 'lockSeconds', 300)
              .having((e) => e.message, 'message', contains('5 menit')),
        ),
      );
      expect(fake.loginPosts, 0);
    });

    test('router bukan web UI ZTE -> unsupported', () async {
      final fake = FakeZteTransport()..unknownRouter = true;
      final client = _client(fake);
      await expectLater(
        client.login(username: 'user', password: 'user'),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.unsupported),
        ),
      );
    });

    test('kredensial kosong ditolak sebelum menghubungi jaringan', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await expectLater(
        client.login(username: ' ', password: ''),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.auth),
        ),
      );
      expect(fake.requests, isEmpty);
    });

    test('login mengirim header ajax dan referer yang benar', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      final entryGet = fake.requests.first;
      expect(entryGet.method, 'GET');
      expect(entryGet.headers['X-Requested-With'], 'XMLHttpRequest');
      expect(entryGet.headers['Referer'], 'http://192.168.1.1/');
      final loginPost = fake.posts.first;
      expect(loginPost.headers['Origin'], 'http://192.168.1.1');
      expect(
        loginPost.headers['Content-Type'],
        'application/x-www-form-urlencoded; charset=UTF-8',
      );
    });
  });

  group('fetchSnapshot & token', () {
    test('memakai token halaman hasil decode hex dan referer menuView',
        () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await client.blockDevice('D8:50:E6:AA:BB:CC');
      // Fake menolak POST bila token/referer salah; blokir berhasil berarti
      // token hex dan referer sudah tepat.
      expect(fake.rules, hasLength(2));
      expect(fake.lastPostedFields['_sessionTOKEN'], isNotNull);
    });

    test('sesi kedaluwarsa -> RouterErrorKind.session', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      fake.expireNextProtected = true;
      await expectLater(
        client.fetchSnapshot(),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.session),
        ),
      );
    });

    test('GET diulang saat gangguan jaringan sesaat', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      final requestsBefore = fake.requests.length;
      fake.networkFailuresRemaining = 2;
      final snapshot = await client.fetchSnapshot();
      expect(snapshot.activeAps, hasLength(2));
      expect(fake.requests.length, requestsBefore + 2 + 5);
    });

    test('fetchSnapshot sebelum login ditolak', () async {
      final client = _client(FakeZteTransport());
      await expectLater(
        client.fetchSnapshot(),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.auth),
        ),
      );
    });
  });

  group('blockDevice', () {
    const mac = 'D8:50:E6:AA:BB:CC';

    test('menambah aturan di semua SSID aktif dan mengaktifkan Ban', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');

      final snapshot = await client.blockDevice(mac, label: 'DESKTOP-ABC123');
      expect(snapshot.rules, hasLength(2));
      expect(snapshot.rules.map((r) => r.interfaceId).toSet(),
          {'DEV.WIFI.AP1', 'DEV.WIFI.AP5'});
      expect(snapshot.rules.every((r) => r.mac == mac.toLowerCase()), isTrue);
      final names = snapshot.rules.map((r) => r.name).toList();
      expect(names.toSet(), hasLength(2), reason: 'nama aturan harus unik');
      expect(names.every((n) => n.length <= 32), isTrue);
      expect(names, contains('LM-DESKTOP-ABC123-AP1'));
      expect(names, contains('LM-DESKTOP-ABC123-AP5'));

      expect(snapshot.accessPoints.firstWhere((a) => a.id == 'DEV.WIFI.AP1').aclPolicy, 'Ban');
      expect(snapshot.accessPoints.firstWhere((a) => a.id == 'DEV.WIFI.AP5').aclPolicy, 'Ban');
      for (final ap in snapshot.accessPoints.where((a) => !a.enabled)) {
        expect(ap.aclPolicy, 'Disabled');
      }
      final status = snapshot.blockStatusFor(mac);
      expect(status.isBlocked, isTrue);
      expect(status.isFullyBlocked, isTrue);
      expect(status.blockedAps, hasLength(2));
      expect(snapshot.isMacBlocked(mac), isTrue);
      expect(snapshot.isMacBlocked('D8:50:E6:AA:BB:CD'), isFalse);
      await client.close();
    });

    test('idempoten: blokir dua kali tidak menambah aturan ganda', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await client.blockDevice(mac);
      final first = fake.requests.length;
      final snapshot = await client.blockDevice(mac);
      expect(snapshot.rules, hasLength(2));
      expect(fake.rules, hasLength(2));
      // Panggilan kedua hanya membaca status (tidak ada POST baru).
      expect(
        fake.requests.skip(first).where((r) => r.method == 'POST'),
        isEmpty,
      );
    });

    test('nama aturan panjang dipotong <= 32 karakter dan tetap unik',
        () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      final snapshot = await client.blockDevice(
        mac,
        label: 'Perangkat-Dengan-Nama-Hostname-Yang-Sangat-Panjang-Sekali',
      );
      final names = snapshot.rules.map((r) => r.name).toList();
      expect(names.toSet(), hasLength(2));
      expect(names.every((n) => n.length <= 32), isTrue);
      await client.close();
    });

    test('nama aturan bentrok dengan aturan lama diberi akhiran angka',
        () async {
      final fake = FakeZteTransport();
      // Aturan lama di AP lain (nonaktif) kebetulan bernama sama.
      fake.preloadRule('DEV.WIFI.AP2', '02:00:00:00:00:01', 'LM-AP1');
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      final snapshot = await client.blockDevice(mac, label: '');
      final ourRules = snapshot.rules.where((r) => r.mac == mac.toLowerCase());
      expect(ourRules, hasLength(2));
      expect(ourRules.map((r) => r.name).toSet(), hasLength(2));
    });

    test('aturan yang sudah ada di salah satu SSID tidak diduplikasi',
        () async {
      final fake = FakeZteTransport();
      fake.preloadRule('DEV.WIFI.AP1', mac.toLowerCase(), 'Aturan-Lama');
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      final snapshot = await client.blockDevice(mac);
      expect(snapshot.rules, hasLength(2));
      expect(
        snapshot.rules.where((r) => r.interfaceId == 'DEV.WIFI.AP1').single.name,
        'Aturan-Lama',
      );
      expect(
        snapshot.rules.where((r) => r.interfaceId == 'DEV.WIFI.AP5').single.name,
        isNot('Aturan-Lama'),
      );
      expect(snapshot.blockStatusFor(mac).isFullyBlocked, isTrue);
    });

    test('rollback: aturan yang baru ditambah dihapus bila POST kebijakan gagal',
        () async {
      final fake = FakeZteTransport()..failPolicyPostsRemaining = 1;
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await expectLater(
        client.blockDevice(mac),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.router),
        ),
      );
      // Kebijakan tetap Disabled dan aturan yang sempat ditambah sudah dihapus.
      expect(fake.policies.values.every((p) => p == 'Disabled'), isTrue);
      final snapshot = await client.fetchSnapshot();
      expect(snapshot.rules, isEmpty);
      expect(snapshot.isMacBlocked(mac), isFalse);
    });

    test('tanpa SSID aktif -> RouterErrorKind.router', () async {
      final fake = FakeZteTransport();
      for (final ap in fake.aps) {
        ap.enabled = false;
      }
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await expectLater(
        client.blockDevice(mac),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.router)
              .having((e) => e.message, 'message', contains('SSID')),
        ),
      );
      expect(fake.posts.where((r) => r.body!.contains('IF_ACTION=Apply')), isEmpty);
    });

    test('MAC tidak valid ditolak', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await expectLater(
        client.blockDevice('bukan-mac'),
        throwsA(
          isA<RouterException>()
              .having((e) => e.kind, 'kind', RouterErrorKind.protocol),
        ),
      );
    });

    test('POST aturan memakai token halaman baru & header Check', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await client.blockDevice(mac);
      final rulePosts = fake.posts
          .where((r) => r.uri.queryParameters['_tag'] ==
              'wlan_macfilterrule_lua.lua')
          .toList();
      expect(rulePosts, hasLength(2));
      for (final post in rulePosts) {
        expect(post.headers['Check'], isNotEmpty);
        expect(base64.decode(post.headers['Check']!).length, 512);
        expect(post.headers['X-Requested-With'], 'XMLHttpRequest');
        expect(post.headers['Referer'], contains('_type=menuView'));
        expect(post.headers['Referer'], contains('wlanAdvanced'));
        // Body yang dikirim harus sama dengan yang di-hash (urutan stabil).
        expect(post.body, startsWith('IF_ACTION=Apply&_InstID=-1&Name='));
        expect(post.body, contains('sub_MACAddress0=d8'));
        // Token halaman diambil ulang untuk setiap POST, jadi tokennya berbeda.
        expect(post.body, matches(RegExp(r'&_sessionTOKEN=tok\d+Ab$')));
      }
      final tokens = rulePosts
          .map((p) => p.body!.split('&_sessionTOKEN=').last)
          .toSet();
      expect(tokens, hasLength(2));
    });
  });

  group('unblockDevice', () {
    const mac = 'D8:50:E6:AA:BB:CC';

    test('menghapus aturan dan mengembalikan kebijakan ke Disabled', () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await client.blockDevice(mac);
      expect(fake.rules, hasLength(2));

      final snapshot = await client.unblockDevice(mac);
      expect(snapshot.rules, isEmpty);
      expect(snapshot.isMacBlocked(mac), isFalse);
      expect(fake.rules, isEmpty);
      expect(fake.policies.values.every((p) => p == 'Disabled'), isTrue);
    });

    test('mempertahankan Ban bila AP masih punya aturan perangkat lain',
        () async {
      const other = '3C:5A:37:11:22:33';
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await client.blockDevice(other);
      await client.blockDevice(mac);

      final snapshot = await client.unblockDevice(mac);
      expect(snapshot.rules, hasLength(2));
      expect(snapshot.rules.every((r) => r.mac == other.toLowerCase()), isTrue);
      expect(
        snapshot.activeAps.every((ap) => ap.aclPolicy == 'Ban'),
        isTrue,
        reason: 'aturan perangkat lain masih butuh kebijakan Ban',
      );
      expect(snapshot.isMacBlocked(mac), isFalse);
      expect(snapshot.isMacBlocked(other), isTrue);
      expect(snapshot.blockStatusFor(other).isFullyBlocked, isTrue);
    });

    test('tanpa aturan untuk MAC tsb: snapshot dikembalikan tanpa POST',
        () async {
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      final before = fake.posts.length;
      final snapshot = await client.unblockDevice(mac);
      expect(snapshot.rules, isEmpty);
      expect(fake.posts.length, before);
    });

    test('hanya menghapus aturan milik MAC yang diminta', () async {
      const other = '3C:5A:37:11:22:33';
      final fake = FakeZteTransport();
      final client = _client(fake);
      await client.login(username: 'user', password: 'user');
      await client.blockDevice(other);
      // Tambahkan aturan MAC target hanya di AP1 secara manual.
      fake.preloadRule('DEV.WIFI.AP1', mac.toLowerCase(), 'Manual-Target');
      final snapshot = await client.unblockDevice(mac);
      expect(snapshot.isMacBlocked(mac), isFalse);
      expect(snapshot.blockStatusFor(other).isFullyBlocked, isTrue);
      expect(snapshot.rules, hasLength(2));
    });
  });
}
