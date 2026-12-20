import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../utils/mac_utils.dart';
import 'network_parser.dart';

/// Probe NetBIOS Node Status (NBNS, UDP 137) murni Dart.
///
/// Dipakai di Android karena perintah `nbtstat` tidak tersedia. Balasan
/// perangkat Windows/Samba berisi nama NetBIOS, workgroup, dan alamat MAC.
class NetbiosProbe {
  const NetbiosProbe({this.timeout = const Duration(milliseconds: 900)});

  final Duration timeout;

  Future<NetbiosInfo?> query(String ip) async {
    final address = InternetAddress.tryParse(ip.trim());
    if (address == null) return null;
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = false;

      final completer = Completer<NetbiosInfo?>();
      final subscription = socket.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          Datagram? datagram;
          while ((datagram = socket?.receive()) != null) {
            final data = datagram!.data;
            final parsed = parseNodeStatusResponse(data);
            if (parsed != null && !completer.isCompleted) {
              completer.complete(parsed);
              return;
            }
          }
        },
        onError: (Object _) {
          if (!completer.isCompleted) completer.complete(null);
        },
      );

      socket.send(buildNodeStatusQuery(), address, 137);

      final result = await completer.future.timeout(
        timeout,
        onTimeout: () => null,
      );
      await subscription.cancel();
      return result;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }
}

/// Membangun paket query NetBIOS Node Status untuk nama `*`.
Uint8List buildNodeStatusQuery({int transactionId = 0x4C4D}) {
  final bytes = <int>[
    (transactionId >> 8) & 0xFF,
    transactionId & 0xFF,
    0x00, 0x00, // flags: standard query
    0x00, 0x01, // questions = 1
    0x00, 0x00, // answers
    0x00, 0x00, // authority
    0x00, 0x00, // additional
    0x20, // panjang nama ter-encode (32 byte)
  ];
  // Nama "*" + 15 byte NUL, masing-masing di-encode ke dua karakter 'A'..'P'.
  const name = [0x2A, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
  for (final b in name) {
    bytes.add(0x41 + ((b >> 4) & 0x0F));
    bytes.add(0x41 + (b & 0x0F));
  }
  bytes.add(0x00); // akhir nama
  bytes.addAll(const [0x00, 0x21]); // QTYPE = NBSTAT
  bytes.addAll(const [0x00, 0x01]); // QCLASS = IN
  return Uint8List.fromList(bytes);
}

/// Mem-parsing balasan NBNS Node Status menjadi [NetbiosInfo].
NetbiosInfo? parseNodeStatusResponse(Uint8List data) {
  if (data.length < 12) return null;
  final answerCount = (data[6] << 8) | data[7];
  if (answerCount < 1) return null;

  var offset = 12;
  // Lewati bagian question (1 pertanyaan).
  final questionCount = (data[4] << 8) | data[5];
  for (var q = 0; q < questionCount; q++) {
    offset = _skipName(data, offset);
    if (offset < 0 || offset + 4 > data.length) return null;
    offset += 4; // QTYPE + QCLASS
  }

  // Cari answer bertipe NBSTAT (0x0021).
  for (var a = 0; a < answerCount; a++) {
    if (offset >= data.length) break;
    if (data[offset] == 0xC0) {
      offset += 2; // pointer kompresi
    } else {
      offset = _skipName(data, offset);
      if (offset < 0) return null;
    }
    if (offset + 10 > data.length) return null;
    final type = (data[offset] << 8) | data[offset + 1];
    final rdLength = (data[offset + 8] << 8) | data[offset + 9];
    offset += 10;
    if (offset + rdLength > data.length) return null;
    if (type != 0x0021 || rdLength < 1) {
      offset += rdLength;
      continue;
    }

    final numNames = data[offset];
    String? unique00;
    String? unique20;
    String? group00;
    var cursor = offset + 1;
    for (var i = 0; i < numNames; i++) {
      if (cursor + 18 > data.length) break;
      final rawName = data.sublist(cursor, cursor + 15);
      final suffix = data[cursor + 15];
      final flags = (data[cursor + 16] << 8) | data[cursor + 17];
      final isGroup = (flags & 0x8000) != 0;
      final name = String.fromCharCodes(rawName)
          .replaceAll(RegExp(r'[\x00-\x1F]'), '')
          .trim();
      cursor += 18;
      if (name.isEmpty || name == '*' || name == '-') continue;
      if (suffix == 0x00 && !isGroup) unique00 ??= name;
      if (suffix == 0x20 && !isGroup) unique20 ??= name;
      if (suffix == 0x00 && isGroup) group00 ??= name;
    }

    String? mac;
    if (cursor + 6 <= data.length) {
      final parts = data.sublist(cursor, cursor + 6);
      final candidate = parts
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join(':');
      final normalized = normalizeMac(candidate);
      if (normalized != null && isUnicastDeviceMac(normalized)) {
        mac = normalized;
      }
    }

    final name = unique00 ?? unique20;
    if (name == null && group00 == null && mac == null) return null;
    return NetbiosInfo(name: name, workgroup: group00, mac: mac);
  }
  return null;
}

int _skipName(Uint8List data, int offset) {
  var cursor = offset;
  var guard = 0;
  while (cursor < data.length && guard < 128) {
    final len = data[cursor];
    if (len == 0) return cursor + 1;
    if ((len & 0xC0) == 0xC0) return cursor + 2;
    cursor += 1 + len;
    guard++;
  }
  return -1;
}
