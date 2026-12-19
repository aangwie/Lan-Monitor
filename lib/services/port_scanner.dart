import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Port TCP yang lazim melayani TLS/SSL. Port ini tidak dikirimi probe HTTP
/// polos; pengecekan TLS dilakukan terpisah oleh [TlsInspector].
const Set<int> kTlsPorts = {
  443,
  465,
  636,
  993,
  995,
  5001,
  5061,
  8443,
  8883,
};

/// Port yang lazim melayani HTTP; probe banner memakai `HEAD /` (read-only).
const Set<int> kHttpBannerPorts = {
  80,
  3000,
  5000,
  5357,
  5984,
  7547,
  8000,
  8008,
  8080,
  8081,
  8200,
  9000,
  9090,
  9200,
  15672,
};

/// Hasil satu probe TCP: status terbuka, latency koneksi, dan banner/versi.
class PortProbeResult {
  const PortProbeResult({required this.open, this.latencyMs, this.banner});

  final bool open;

  /// Waktu dari mulai koneksi sampai TCP handshake selesai (milidetik).
  final int? latencyMs;

  /// Banner/versi layanan yang terdeteksi (bila ada).
  final String? banner;
}

/// Memeriksa apakah port TCP tertentu terbuka pada sebuah host, sekaligus
/// mengambil latency dan banner layanan secara ringan/non-destruktif.
class PortScanner {
  const PortScanner();

  Future<bool> isOpen(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 350),
  }) async {
    try {
      final socket = await Socket.connect(host, port, timeout: timeout);
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Melakukan probe lengkap pada [port].
  ///
  /// Subclass yang hanya meng-override [isOpen] (mis. fake pada pengujian)
  /// otomatis memakai jalur [isOpen] saja tanpa menyentuh jaringan.
  Future<PortProbeResult> probe(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 350),
    Duration bannerTimeout = const Duration(milliseconds: 320),
    bool Function()? isCancelled,
  }) async {
    if (runtimeType != PortScanner) {
      final open = await isOpen(host, port, timeout: timeout);
      return PortProbeResult(open: open);
    }
    if (isCancelled?.call() ?? false) {
      return const PortProbeResult(open: false);
    }

    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await _connect(host, port, timeout, isCancelled);
      if (socket == null) {
        // Dibatalkan sebelum koneksi selesai.
        return const PortProbeResult(open: false);
      }
      final latencyMs = stopwatch.elapsedMilliseconds;
      if (isCancelled?.call() ?? false) {
        socket.destroy();
        return PortProbeResult(open: true, latencyMs: latencyMs);
      }

      String? banner;
      if (!kTlsPorts.contains(port)) {
        banner = await _grabBanner(
          socket,
          host,
          port,
          bannerTimeout,
          isCancelled,
        );
      }
      socket.destroy();
      return PortProbeResult(
        open: true,
        latencyMs: latencyMs,
        banner: banner,
      );
    } catch (_) {
      socket?.destroy();
      return const PortProbeResult(open: false);
    }
  }

  /// Membuka koneksi TCP yang langsung dibatalkan (socket ditutup) begitu
  /// [isCancelled] bernilai true, tanpa menunggu timeout koneksi habis.
  Future<Socket?> _connect(
    String host,
    int port,
    Duration timeout,
    bool Function()? isCancelled,
  ) async {
    final connectFuture = Socket.connect(host, port, timeout: timeout);
    if (isCancelled == null) return connectFuture;

    final cancelSignal = Completer<void>();
    final poll = Timer.periodic(const Duration(milliseconds: 20), (_) {
      if (isCancelled() && !cancelSignal.isCompleted) {
        cancelSignal.complete();
      }
    });
    try {
      final winner = await Future.any<Object?>([
        connectFuture,
        cancelSignal.future,
      ]);
      if (winner is Socket) return winner;
      // Pembatalan menang: tutup socket bila koneksi tetap berhasil nanti.
      connectFuture.then<void>(
        (socket) => socket.destroy(),
        onError: (_) {},
      );
      return null;
    } finally {
      poll.cancel();
    }
  }

  Future<String?> _grabBanner(
    Socket socket,
    String host,
    int port,
    Duration timeout,
    bool Function()? isCancelled,
  ) async {
    final buffer = BytesBuilder(copy: false);
    final ready = Completer<void>();

    void complete() {
      if (!ready.isCompleted) ready.complete();
    }

    final subscription = socket.listen(
      (data) {
        buffer.add(data);
        if (_bannerReady(port, buffer.toBytes())) complete();
      },
      onError: (_) => complete(),
      onDone: complete,
      cancelOnError: true,
    );

    Timer? cancelPoll;
    if (isCancelled != null) {
      cancelPoll = Timer.periodic(const Duration(milliseconds: 20), (_) {
        if (isCancelled()) complete();
      });
    }

    try {
      if (kHttpBannerPorts.contains(port)) {
        final hostHeader = host.contains(':') ? '[$host]' : host;
        socket.add(
          utf8.encode(
            'HEAD / HTTP/1.0\r\n'
            'Host: $hostHeader\r\n'
            'User-Agent: LANMonitor/1.0\r\n'
            'Connection: close\r\n\r\n',
          ),
        );
        await socket.flush();
      } else if (port == 6379) {
        // Perintah INFO server bersifat read-only dan mengembalikan versi Redis.
        socket.add(utf8.encode('INFO server\r\n'));
        await socket.flush();
      }

      await ready.future.timeout(timeout, onTimeout: () {});
    } catch (_) {
      // Timeout / koneksi ditutup server: tetap coba parsing data yang ada.
    } finally {
      cancelPoll?.cancel();
      try {
        await subscription.cancel();
      } catch (_) {}
    }

    if (isCancelled?.call() ?? false) return null;
    return parseBanner(port, buffer.toBytes());
  }

  bool _bannerReady(int port, List<int> bytes) {
    if (bytes.isEmpty) return false;
    if (kHttpBannerPorts.contains(port)) {
      if (bytes.length >= 4096) return true;
      final text = latin1.decode(bytes, allowInvalid: true);
      return text.contains('\r\n\r\n') || text.contains('\n\n');
    }
    if (port == 3306) {
      if (bytes.length < 5) return false;
      final packetLength = bytes[0] | (bytes[1] << 8) | (bytes[2] << 16);
      return bytes.length >= packetLength + 4 || bytes.length >= 512;
    }
    if (port == 6379) {
      final text = latin1.decode(bytes, allowInvalid: true);
      return text.contains('NOAUTH') ||
          text.contains('redis_version') && text.contains('\r\n') ||
          bytes.length >= 512;
    }
    if (bytes.length >= 512) return true;
    return bytes.contains(10) || bytes.contains(13);
  }

  /// Mengubah data mentah dari socket menjadi banner/versi ringkas yang aman
  /// ditampilkan. Dipisah agar mudah diuji tanpa koneksi jaringan.
  static String? parseBanner(int port, List<int> bytes) {
    if (bytes.isEmpty) return null;
    if (kHttpBannerPorts.contains(port)) return _parseHttpBanner(bytes);
    if (port == 3306) return _parseMysqlBanner(bytes);

    final text = latin1.decode(bytes, allowInvalid: true);
    if (port == 6379) {
      final version = RegExp(
        r'redis_version:([^\r\n]+)',
        caseSensitive: false,
      ).firstMatch(text);
      if (version != null) {
        return _cleanBanner('Redis ${version.group(1)}');
      }
      if (text.contains('NOAUTH')) {
        return 'NOAUTH (perlu autentikasi)';
      }
      return _cleanBanner(text);
    }

    if (port == 22) {
      for (final line in text.split(RegExp(r'\r?\n'))) {
        if (line.trimLeft().startsWith('SSH-')) return _cleanBanner(line);
      }
    }

    final firstLine = text.split(RegExp(r'\r?\n')).firstWhere(
          (line) => line.trim().isNotEmpty,
          orElse: () => '',
        );
    final cleaned = _cleanBanner(firstLine.isEmpty ? text : firstLine);
    return cleaned.isEmpty ? null : cleaned;
  }

  static String? _parseHttpBanner(List<int> bytes) {
    final text = latin1.decode(bytes, allowInvalid: true);
    final lines = text.split(RegExp(r'\r?\n'));
    String? server;
    String? poweredBy;
    for (final line in lines.skip(1)) {
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      final name = line.substring(0, idx).trim().toLowerCase();
      final value = line.substring(idx + 1).trim();
      if (value.isEmpty) continue;
      if (name == 'server') server = value;
      if (name == 'x-powered-by') poweredBy = value;
    }
    if (server != null && poweredBy != null) {
      return _cleanBanner('$server · $poweredBy');
    }
    if (server != null) return _cleanBanner(server);
    if (poweredBy != null) return _cleanBanner(poweredBy);
    if (lines.isNotEmpty) {
      final status = lines.first.trim();
      if (status.toUpperCase().startsWith('HTTP/')) {
        return _cleanBanner(status);
      }
    }
    return null;
  }

  static String? _parseMysqlBanner(List<int> bytes) {
    if (bytes.length < 6) return null;
    final end = bytes.indexOf(0, 5);
    if (end <= 5) return null;
    final version = latin1.decode(bytes.sublist(5, end), allowInvalid: true);
    final cleaned = _cleanBanner(version);
    return cleaned.isEmpty ? null : cleaned;
  }

  static String _cleanBanner(String raw) {
    final printable = raw.replaceAll(
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F\uFFFD]'),
      ' ',
    );
    final collapsed = printable.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.length <= 160) return collapsed;
    return '${collapsed.substring(0, 157)}...';
  }
}
