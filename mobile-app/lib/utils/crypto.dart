import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Utilitas kriptografi ringan tanpa dependensi luar:
/// SHA-256, enkoding form ala `encodeURIComponent`, dan enkripsi RSA
/// PKCS#1 v1.5 untuk header integritas web UI router ZTE.

const List<int> _k = [
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;

/// Menghitung digest SHA-256 (32 byte).
List<int> sha256Bytes(List<int> data) {
  final bitLength = data.length * 8;
  final paddedLength = ((data.length + 9 + 63) ~/ 64) * 64;
  final bytes = Uint8List(paddedLength);
  bytes.setRange(0, data.length, data);
  bytes[data.length] = 0x80;
  final view = ByteData.sublistView(bytes);
  view.setUint32(paddedLength - 8, bitLength ~/ 4294967296, Endian.big);
  view.setUint32(paddedLength - 4, bitLength & 0xffffffff, Endian.big);

  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;

  final w = Uint32List(64);
  for (var chunk = 0; chunk < paddedLength; chunk += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = view.getUint32(chunk + i * 4, Endian.big);
    }
    for (var i = 16; i < 64; i++) {
      final x = w[i - 15];
      final y = w[i - 2];
      final s0 = _rotr(x, 7) ^ _rotr(x, 18) ^ (x >> 3);
      final s1 = _rotr(y, 17) ^ _rotr(y, 19) ^ (y >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }

    var a = h0, b = h1, c = h2, d = h3;
    var e = h4, f = h5, g = h6, h = h7;
    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;
      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }

    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }

  final out = Uint8List(32);
  final outView = ByteData.sublistView(out);
  final words = [h0, h1, h2, h3, h4, h5, h6, h7];
  for (var i = 0; i < 8; i++) {
    outView.setUint32(i * 4, words[i], Endian.big);
  }
  return out;
}

/// Digest SHA-256 dalam bentuk string heksadesimal huruf kecil.
String sha256Hex(List<int> data) {
  final digest = sha256Bytes(data);
  final buffer = StringBuffer();
  for (final b in digest) {
    buffer.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

String sha256HexOfString(String text) => sha256Hex(utf8.encode(text));

const String _unreservedChars =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*\'()';

final Uint8List _unreservedTable = () {
  final table = Uint8List(256);
  for (final code in _unreservedChars.codeUnits) {
    table[code] = 1;
  }
  return table;
}();

/// Enkoding nilai form yang identik dengan `encodeURIComponent` JavaScript
/// (dan `urllib.parse.quote` dengan safe `-_.!~*'()`).
/// Body yang dikirim harus sama persis dengan yang di-hash untuk header Check.
String encodeUriComponent(String value) {
  final bytes = utf8.encode(value);
  final buffer = StringBuffer();
  for (final b in bytes) {
    if (_unreservedTable[b] == 1) {
      buffer.writeCharCode(b);
    } else {
      buffer.write('%');
      buffer.write(b.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
  }
  return buffer.toString();
}

/// Menyusun body `application/x-www-form-urlencoded` dari daftar pasangan.
String encodeFormBody(List<MapEntry<String, String>> pairs) {
  return pairs
      .map((e) =>
          '${encodeUriComponent(e.key)}=${encodeUriComponent(e.value)}')
      .join('&');
}

class _DerReader {
  _DerReader(this.bytes);

  final List<int> bytes;
  int offset = 0;

  bool get isDone => offset >= bytes.length;

  List<int> readTLV(int expectedTag) {
    if (offset >= bytes.length) {
      throw const FormatException('Data DER tidak lengkap');
    }
    final tag = bytes[offset++];
    if (tag != expectedTag) {
      throw FormatException(
        'Tag DER tidak sesuai: ${tag.toRadixString(16)}',
      );
    }
    if (offset >= bytes.length) {
      throw const FormatException('Panjang DER tidak lengkap');
    }
    var length = bytes[offset++];
    if (length & 0x80 != 0) {
      final count = length & 0x7f;
      if (count == 0 || count > 4 || offset + count > bytes.length) {
        throw const FormatException('Panjang DER tidak didukung');
      }
      length = 0;
      for (var i = 0; i < count; i++) {
        length = (length << 8) | bytes[offset++];
      }
    }
    if (offset + length > bytes.length) {
      throw const FormatException('Isi DER terpotong');
    }
    final value = bytes.sublist(offset, offset + length);
    offset += length;
    return value;
  }
}

BigInt _bytesToBigInt(List<int> bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

List<int> _bigIntToBytes(BigInt value, int length) {
  final out = Uint8List(length);
  var v = value;
  final mask = BigInt.from(0xff);
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (v & mask).toInt();
    v = v >> 8;
  }
  if (v != BigInt.zero) {
    throw ArgumentError('Nilai tidak muat dalam $length byte');
  }
  return out;
}

const List<int> _rsaEncryptionOid = [
  0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01,
];

/// Kunci publik RSA yang dibaca dari SubjectPublicKeyInfo (PEM/DER).
class RsaPublicKey {
  RsaPublicKey._withLength(this.modulus, this.exponent, this.byteLength);

  final BigInt modulus;
  final BigInt exponent;

  /// Panjang modulus dalam byte (mis. 512 untuk RSA-4096).
  final int byteLength;

  int get bitLength => modulus.bitLength;

  factory RsaPublicKey.fromPem(String pem) {
    final base64Text = pem
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('-----'))
        .join();
    if (base64Text.isEmpty) {
      throw const FormatException('PEM kosong');
    }
    return RsaPublicKey.fromDer(base64.decode(base64Text));
  }

  factory RsaPublicKey.fromDer(List<int> der) {
    final spki = _DerReader(der).readTLV(0x30);
    final reader = _DerReader(spki);
    final algorithm = reader.readTLV(0x30);
    final algReader = _DerReader(algorithm);
    final oid = algReader.readTLV(0x06);
    var isRsa = oid.length == _rsaEncryptionOid.length;
    if (isRsa) {
      for (var i = 0; i < oid.length; i++) {
        if (oid[i] != _rsaEncryptionOid[i]) {
          isRsa = false;
          break;
        }
      }
    }
    if (!isRsa) {
      throw const FormatException('Kunci publik bukan RSA');
    }
    final bitString = reader.readTLV(0x03);
    if (bitString.isEmpty || bitString[0] != 0) {
      throw const FormatException('BIT STRING kunci publik tidak valid');
    }
    final rsaSequence = _DerReader(bitString.sublist(1)).readTLV(0x30);
    final keyReader = _DerReader(rsaSequence);
    final nBytes = keyReader.readTLV(0x02);
    final eBytes = keyReader.readTLV(0x02);
    final n = _bytesToBigInt(nBytes);
    final e = _bytesToBigInt(eBytes);
    if (n <= BigInt.zero || e <= BigInt.one) {
      throw const FormatException('Kunci publik RSA tidak valid');
    }
    final length = (n.bitLength + 7) >> 3;
    if (length < 12) {
      throw const FormatException('Kunci publik RSA terlalu pendek');
    }
    return RsaPublicKey._withLength(n, e, length);
  }

  /// Enkripsi RSA PKCS#1 v1.5 (tipe 2) lalu base64.
  /// [random] dapat diisi untuk pengujian deterministik.
  String encryptPkcs1v15Base64(List<int> message, {Random? random}) {
    final k = byteLength;
    if (message.length > k - 11) {
      throw ArgumentError('Pesan terlalu panjang untuk kunci RSA ini');
    }
    final rng = random ?? Random.secure();
    final block = Uint8List(k);
    block[0] = 0x00;
    block[1] = 0x02;
    final paddingEnd = k - message.length - 1;
    for (var i = 2; i < paddingEnd; i++) {
      var b = 0;
      while (b == 0) {
        b = rng.nextInt(256);
      }
      block[i] = b;
    }
    block[paddingEnd] = 0x00;
    block.setRange(k - message.length, k, message);
    final m = _bytesToBigInt(block);
    final c = m.modPow(exponent, modulus);
    return base64.encode(_bigIntToBytes(c, k));
  }
}

final RegExp _pubKeyPattern =
    RegExp(r'var\s+pubKey\s*=\s*"([^"]+)"', multiLine: true);

/// Mengambil kunci publik RSA dari halaman web router (`var pubKey = "..."`).
/// Mengembalikan null bila tidak ditemukan atau tidak dapat diurai.
RsaPublicKey? parseRouterPublicKeyFromHtml(String html) {
  final match = _pubKeyPattern.firstMatch(html);
  if (match == null) return null;
  var pem = match.group(1)!;
  // JS string dapat berisi escape newline ganda.
  pem = pem
      .replaceAll(r'\\n', '\n')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '')
      .replaceAll(r'\"', '"');
  try {
    return RsaPublicKey.fromPem(pem);
  } catch (_) {
    return null;
  }
}
