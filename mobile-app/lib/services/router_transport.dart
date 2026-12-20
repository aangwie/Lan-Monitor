import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Permintaan HTTP tingkat rendah yang dikirim ke router.
class RouterHttpRequest {
  const RouterHttpRequest({
    required this.method,
    required this.uri,
    this.headers = const {},
    this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
}

/// Respons HTTP dari router.
class RouterHttpResponse {
  const RouterHttpResponse({
    required this.statusCode,
    required this.body,
    this.headers = const {},
    this.setCookies = const [],
  });

  final int statusCode;
  final String body;

  /// Header dengan nama huruf kecil.
  final Map<String, String> headers;
  final List<String> setCookies;

  String? header(String name) => headers[name.toLowerCase()];
}

/// Kegagalan transport (timeout, koneksi ditolak, dll.).
class RouterTransportException implements Exception {
  RouterTransportException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Abstraksi transport HTTP agar klien router dapat diuji tanpa jaringan.
abstract class RouterTransport {
  Future<RouterHttpResponse> send(RouterHttpRequest request);
  Future<void> close();
}

/// Transport HTTP nyata memakai [HttpClient] dengan penyimpanan cookie manual.
class IoRouterTransport implements RouterTransport {
  IoRouterTransport({this.timeout = const Duration(seconds: 8)}) {
    _client
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 5);
  }

  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  final Duration timeout;
  final HttpClient _client = HttpClient();
  final Map<String, String> _cookies = {};
  bool _closed = false;

  /// Cookie yang sedang disimpan (untuk pengujian/diagnostik).
  Map<String, String> get cookies => Map.unmodifiable(_cookies);

  @override
  Future<RouterHttpResponse> send(RouterHttpRequest request) async {
    if (_closed) {
      throw RouterTransportException('Koneksi ke router sudah ditutup.');
    }
    try {
      final req = await _client
          .openUrl(request.method, request.uri)
          .timeout(timeout);
      req.followRedirects = true;
      req.maxRedirects = 3;
      // Web server router menutup koneksi keep-alive secara sepihak; tanpa ini
      // permintaan berikutnya pada koneksi yang sama bisa menggantung.
      req.persistentConnection = false;
      req.headers.set(HttpHeaders.connectionHeader, 'close');
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      for (final entry in request.headers.entries) {
        if (entry.key.toLowerCase() == 'cookie') continue;
        if (entry.key.toLowerCase() == 'content-length') continue;
        req.headers.set(entry.key, entry.value);
      }
      if (_cookies.isNotEmpty) {
        req.headers.set(
          HttpHeaders.cookieHeader,
          _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
        );
      }
      if (request.body != null) {
        final bytes = utf8.encode(request.body!);
        req.headers.contentLength = bytes.length;
        req.add(bytes);
      }
      final resp = await req.close().timeout(timeout);
      final body = await resp
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(timeout);

      final setCookies = <String>[];
      final headers = <String, String>{};
      resp.headers.forEach((name, values) {
        final lower = name.toLowerCase();
        headers[lower] = values.join(', ');
        if (lower == HttpHeaders.setCookieHeader) {
          setCookies.addAll(values);
        }
      });
      _storeCookies(setCookies);
      return RouterHttpResponse(
        statusCode: resp.statusCode,
        body: body,
        headers: headers,
        setCookies: setCookies,
      );
    } on RouterTransportException {
      rethrow;
    } on TimeoutException catch (e) {
      throw RouterTransportException(
        'Waktu koneksi ke router habis. Pastikan komputer terhubung ke '
        'jaringan router dan alamat gateway benar.',
        cause: e,
      );
    } on SocketException catch (e) {
      throw RouterTransportException(
        'Tidak dapat terhubung ke router. Periksa koneksi jaringan dan '
        'alamat gateway.',
        cause: e,
      );
    } on HandshakeException catch (e) {
      throw RouterTransportException(
        'Koneksi aman (HTTPS) ke router gagal.',
        cause: e,
      );
    } on HttpException catch (e) {
      throw RouterTransportException(
        'Komunikasi HTTP dengan router gagal: ${e.message}',
        cause: e,
      );
    }
  }

  void _storeCookies(List<String> rawCookies) {
    for (final raw in rawCookies) {
      final first = raw.split(';').first;
      final idx = first.indexOf('=');
      if (idx <= 0) continue;
      final name = first.substring(0, idx).trim();
      final value = first.substring(idx + 1).trim();
      if (name.isEmpty) continue;
      if (value.isEmpty) {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _client.close(force: true);
  }
}
