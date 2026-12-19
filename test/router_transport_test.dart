import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/services/router_transport.dart';

void main() {
  test('IoRouterTransport menyimpan cookie dan mengirim header/body', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    final captured = <Map<String, Object?>>[];
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      captured.add({
        'method': req.method,
        'uri': req.uri.toString(),
        'cookie': req.headers.value('cookie'),
        'x-test': req.headers.value('x-test'),
        'content-type': req.headers.value('content-type'),
        'body': body,
      });
      req.response.statusCode = 200;
      if (captured.length == 1) {
        req.response.headers.add('Set-Cookie', 'SID=abc123; Path=/; HttpOnly');
        req.response.headers.add('Set-Cookie', 'pref=gelap; Path=/');
        req.response.write('pertama');
      } else {
        req.response.headers.contentType = ContentType.json;
        req.response.write('{"ok":true}');
      }
      await req.response.close();
    });

    final transport = IoRouterTransport(timeout: const Duration(seconds: 3));
    addTearDown(transport.close);
    final base = Uri.parse('http://127.0.0.1:${server.port}/');

    final first = await transport.send(
      RouterHttpRequest(
        method: 'GET',
        uri: base,
        headers: const {'X-Test': 'satu'},
      ),
    );
    expect(first.statusCode, 200);
    expect(first.body, 'pertama');
    expect(first.setCookies, hasLength(2));
    expect(transport.cookies, {'SID': 'abc123', 'pref': 'gelap'});

    final second = await transport.send(
      RouterHttpRequest(
        method: 'POST',
        uri: base.replace(
          queryParameters: const {'_type': 'menuData', '_tag': 'x'},
        ),
        headers: const {
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          'X-Test': 'dua',
        },
        body: 'a=1&b=halo%20dunia',
      ),
    );
    expect(second.statusCode, 200);
    expect(second.body, '{"ok":true}');
    expect(second.header('Content-Type'), contains('application/json'));

    expect(captured, hasLength(2));
    expect(captured[0]['cookie'], isNull);
    expect(captured[0]['method'], 'GET');
    expect(captured[1]['method'], 'POST');
    expect(captured[1]['x-test'], 'dua');
    expect(captured[1]['body'], 'a=1&b=halo%20dunia');
    expect(
      captured[1]['content-type'],
      'application/x-www-form-urlencoded; charset=UTF-8',
    );
    expect(captured[1]['uri'], contains('_type=menuData'));
    final cookie = captured[1]['cookie'] as String;
    expect(cookie, contains('SID=abc123'));
    expect(cookie, contains('pref=gelap'));
  });

  test('timeout dilaporkan sebagai RouterTransportException', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async => server.close(force: true));
    server.listen((req) async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      try {
        req.response.write('lambat');
        await req.response.close();
      } catch (_) {}
    });
    final transport = IoRouterTransport(timeout: const Duration(milliseconds: 120));
    addTearDown(transport.close);
    await expectLater(
      transport.send(
        RouterHttpRequest(
          method: 'GET',
          uri: Uri.parse('http://127.0.0.1:${server.port}/'),
        ),
      ),
      throwsA(
        isA<RouterTransportException>().having(
          (e) => e.message,
          'message',
          contains('Waktu koneksi'),
        ),
      ),
    );
  });

  test('koneksi ditolak dilaporkan sebagai RouterTransportException', () async {
    final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close(force: true);
    final transport = IoRouterTransport(timeout: const Duration(seconds: 2));
    addTearDown(transport.close);
    await expectLater(
      transport.send(
        RouterHttpRequest(
          method: 'GET',
          uri: Uri.parse('http://127.0.0.1:$port/'),
        ),
      ),
      throwsA(isA<RouterTransportException>()),
    );
  });

  test('transport yang sudah ditutup menolak permintaan', () async {
    final transport = IoRouterTransport();
    await transport.close();
    await expectLater(
      transport.send(
        RouterHttpRequest(method: 'GET', uri: Uri.parse('http://127.0.0.1/')),
      ),
      throwsA(isA<RouterTransportException>()),
    );
  });
}
