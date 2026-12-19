import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Hasil probe satu port UDP.
class UdpProbeResult {
  const UdpProbeResult({
    required this.responding,
    this.latencyMs,
    this.banner,
  });

  /// `true` bila host membalas paket probe dalam batas waktu.
  final bool responding;

  final int? latencyMs;

  /// Ringkasan balasan (mis. versi/rcode) bila bisa dikenali.
  final String? banner;
}

/// Probe UDP non-destruktif untuk port penting: DNS (53), NetBIOS (137),
/// SNMP (161), dan SSDP/UPnP (1900).
///
/// UDP tidak memiliki handshake seperti TCP, sehingga status yang dilaporkan
/// hanya "Merespons" atau "Tidak ada respons (terbuka/terfilter)".
class UdpPortScanner {
  const UdpPortScanner();

  Future<UdpProbeResult> probe(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 600),
    bool Function()? isCancelled,
  }) async {
    final trimmed = host.trim();
    if (trimmed.isEmpty || (isCancelled?.call() ?? false)) {
      return const UdpProbeResult(responding: false);
    }
    final payload = buildUdpProbe(port);
    if (payload.isEmpty) {
      return const UdpProbeResult(responding: false);
    }

    InternetAddress? target;
    try {
      final addresses = await InternetAddress.lookup(trimmed);
      if (addresses.isEmpty) return const UdpProbeResult(responding: false);
      target = addresses.firstWhere(
        (a) => a.type == InternetAddressType.IPv4,
        orElse: () => addresses.first,
      );
    } catch (_) {
      return const UdpProbeResult(responding: false);
    }

    RawDatagramSocket? socket;
    StreamSubscription<RawSocketEvent>? subscription;
    Timer? timeoutTimer;
    Timer? cancelTimer;
    final completer = Completer<UdpProbeResult>();
    final stopwatch = Stopwatch();

    void finish(UdpProbeResult result) {
      if (!completer.isCompleted) completer.complete(result);
    }

    try {
      final bindAddress = target.type == InternetAddressType.IPv6
          ? InternetAddress.anyIPv6
          : InternetAddress.anyIPv4;
      socket = await RawDatagramSocket.bind(bindAddress, 0);
      socket.broadcastEnabled = true;

      subscription = socket.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          Datagram? datagram;
          try {
            datagram = socket?.receive();
          } catch (_) {
            datagram = null;
          }
          if (datagram == null) return;
          if (datagram.address.address != target!.address) return;
          finish(
            UdpProbeResult(
              responding: true,
              latencyMs: stopwatch.elapsedMilliseconds,
              banner: _parseUdpReply(port, datagram.data),
            ),
          );
        },
        onError: (_) => finish(const UdpProbeResult(responding: false)),
      );

      stopwatch.start();
      socket.send(payload, target, port);

      timeoutTimer = Timer(timeout, () {
        finish(const UdpProbeResult(responding: false));
      });
      cancelTimer = Timer.periodic(const Duration(milliseconds: 25), (_) {
        if (isCancelled?.call() ?? false) {
          finish(const UdpProbeResult(responding: false));
        }
      });

      final result = await completer.future;
      if (isCancelled?.call() ?? false) {
        return const UdpProbeResult(responding: false);
      }
      return result;
    } catch (_) {
      return const UdpProbeResult(responding: false);
    } finally {
      timeoutTimer?.cancel();
      cancelTimer?.cancel();
      try {
        await subscription?.cancel();
      } catch (_) {}
      socket?.close();
    }
  }

  static String? _parseUdpReply(int port, List<int> data) {
    if (data.isEmpty) return null;
    switch (port) {
      case 53:
        if (data.length < 12) return 'Respons DNS';
        final rcode = data[3] & 0x0F;
        final answers = (data[6] << 8) | data[7];
        return 'Respons DNS (rcode $rcode, $answers jawaban)';
      case 137:
        return 'Respons NetBIOS (NBSTAT)';
      case 161:
        return 'Respons SNMP';
      case 1900:
        final text = latin1.decode(data, allowInvalid: true);
        final server = RegExp(
          r'^SERVER:\s*(.+)$',
          caseSensitive: false,
          multiLine: true,
        ).firstMatch(text);
        final firstLine = text.split(RegExp(r'\r?\n')).first.trim();
        if (server != null) {
          final value = server.group(1)!.trim();
          if (value.isNotEmpty) return 'SSDP · $value';
        }
        return firstLine.isEmpty ? 'Respons SSDP' : 'SSDP $firstLine';
      default:
        return null;
    }
  }
}

/// Paket probe standar (read-only) untuk port UDP penting.
List<int> buildUdpProbe(int port) {
  switch (port) {
    case 53:
      return _dnsQuery;
    case 137:
      return _netbiosNodeStatusQuery;
    case 161:
      return _snmpSysDescrRequest;
    case 1900:
      return _ssdpMSearch;
    default:
      return const [];
  }
}

final List<int> _dnsQuery = [
  0x4C, 0x4D, // ID
  0x01, 0x00, // flag: recursion desired
  0x00, 0x01, // QDCOUNT = 1
  0x00, 0x00, // ANCOUNT
  0x00, 0x00, // NSCOUNT
  0x00, 0x00, // ARCOUNT
  0x07, ...'example'.codeUnits,
  0x03, ...'com'.codeUnits,
  0x00, // root
  0x00, 0x01, // QTYPE A
  0x00, 0x01, // QCLASS IN
];

final List<int> _netbiosNodeStatusQuery = [
  0x82, 0x28, // transaction id
  0x00, 0x00, // flags
  0x00, 0x01, // QDCOUNT
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x20, // length of encoded NetBIOS name (32)
  ...'CKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'.codeUnits,
  0x00, // name terminator
  0x00, 0x21, // QTYPE NBSTAT
  0x00, 0x01, // QCLASS IN
];

final List<int> _snmpSysDescrRequest = [
  0x30, 0x29, // sequence
  0x02, 0x01, 0x00, // version: SNMPv1
  0x04, 0x06, ...'public'.codeUnits, // community
  0xA0, 0x1C, // GetRequest PDU
  0x02, 0x04, 0x12, 0x34, 0x56, 0x78, // request-id
  0x02, 0x01, 0x00, // error-status
  0x02, 0x01, 0x00, // error-index
  0x30, 0x0E, // variable-bindings
  0x30, 0x0C,
  0x06, 0x08, 0x2B, 0x06, 0x01, 0x02, 0x01, 0x01, 0x01, 0x00, // sysDescr.0
  0x05, 0x00, // NULL value
];

final List<int> _ssdpMSearch = utf8.encode(
  'M-SEARCH * HTTP/1.1\r\n'
  'HOST: 239.255.255.250:1900\r\n'
  'MAN: "ssdp:discover"\r\n'
  'MX: 1\r\n'
  'ST: ssdp:all\r\n'
  'User-Agent: LANMonitor/1.0 UPnP/1.0\r\n\r\n',
);
