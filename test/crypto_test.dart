import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/utils/crypto.dart';

// Kunci publik RSA-4096 dari halaman admin router ZTE F672Y (hanya publik).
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

String _pemFromBody(String body) {
  final lines = <String>[
    '-----BEGIN PUBLIC KEY-----',
    for (final line in const LineSplitter().convert(body))
      if (line.isNotEmpty) line,
    '-----END PUBLIC KEY-----',
  ];
  return lines.join('\n');
}

// ---- Encoder DER minimal untuk membuat kunci RSA kecil di pengujian ----

List<int> _derLength(int length) {
  if (length < 0x80) return [length];
  final bytes = <int>[];
  var value = length;
  while (value > 0) {
    bytes.insert(0, value & 0xff);
    value >>= 8;
  }
  return [0x80 | bytes.length, ...bytes];
}

List<int> _derTlv(int tag, List<int> value) =>
    [tag, ..._derLength(value.length), ...value];

List<int> _derSequence(List<int> value) => _derTlv(0x30, value);

List<int> _derInteger(BigInt value) {
  var hex = value.toRadixString(16);
  if (hex.length.isOdd) hex = '0$hex';
  final bytes = <int>[
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  if (bytes.isNotEmpty && (bytes.first & 0x80) != 0) {
    return _derTlv(0x02, [0, ...bytes]);
  }
  return _derTlv(0x02, bytes);
}

BigInt _bytesToBigInt(List<int> bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

void main() {
  group('SHA-256', () {
    test('vektor uji standar', () {
      expect(
        sha256HexOfString(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256HexOfString('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        sha256HexOfString(
          'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('masukan panjang (lebih dari satu blok) dan UTF-8', () {
      // 1000 huruf 'a'
      final million = 'a' * 1000;
      final hex = sha256HexOfString(million);
      expect(hex.length, 64);
      expect(
        hex,
        '41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3',
      );
      // Password + token dengan karakter non-ASCII.
      expect(sha256Hex(utf8.encode('rahasia✓123')), hasLength(64));
    });
  });

  group('encodeUriComponent', () {
    test('sama dengan encodeURIComponent JavaScript', () {
      expect(encodeUriComponent('hello world'), 'hello%20world');
      expect(encodeUriComponent("a-b_c.d!~*'()"), "a-b_c.d!~*'()");
      expect(encodeUriComponent('a+b&c=d'), 'a%2Bb%26c%3Dd');
      expect(encodeUriComponent('é'), '%C3%A9');
      expect(encodeUriComponent('日本語'), '%E6%97%A5%E6%9C%AC%E8%AA%9E');
      expect(encodeUriComponent('100%'), '100%25');
    });

    test('encodeFormBody menyusun pasangan dengan benar', () {
      final body = encodeFormBody([
        const MapEntry('IF_ACTION', 'Apply'),
        const MapEntry('Name', 'LM-Ponsel Budi'),
        const MapEntry('MACAddress', 'aa:bb:cc:dd:ee:ff'),
      ]);
      expect(body, 'IF_ACTION=Apply&Name=LM-Ponsel%20Budi&MACAddress=aa%3Abb%3Acc%3Add%3Aee%3Aff');
    });
  });

  group('RsaPublicKey', () {
    test('mengurai kunci publik RSA-4096 router', () {
      final key = RsaPublicKey.fromPem(_pemFromBody(_routerKeyBody));
      expect(key.bitLength, 4096);
      expect(key.byteLength, 512);
      expect(key.exponent, BigInt.from(65537));
    });

    test('mengambil kunci dari HTML halaman router dengan escape \\n', () {
      final body = _routerKeyBody.replaceAll('\n', '');
      final html =
          '<script>var pubKey = "-----BEGIN PUBLIC KEY-----\\n$body\\n'
          '-----END PUBLIC KEY-----";</script>';
      final key = parseRouterPublicKeyFromHtml(html);
      expect(key, isNotNull);
      expect(key!.byteLength, 512);
      expect(parseRouterPublicKeyFromHtml('<html>tidak ada kunci</html>'), isNull);
      expect(parseRouterPublicKeyFromHtml('var pubKey = "bukan kunci";'), isNull);
    });

    test('enkripsi PKCS#1 v1.5 dapat didekripsi dengan kunci privat', () {
      // Kunci RSA kecil buatan sendiri: p dan q adalah bilangan prima Mersenne
      // (2^127-1 dan 2^107-1), e = 65537.
      final p = (BigInt.one << 127) - BigInt.one;
      final q = (BigInt.one << 107) - BigInt.one;
      final n = p * q;
      final e = BigInt.from(65537);
      final d = e.modInverse((p - BigInt.one) * (q - BigInt.one));
      final k = (n.bitLength + 7) >> 3;

      final rsaOid = [0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01];
      final algorithm = _derSequence([...rsaOid, 0x05, 0x00]);
      final rsaPublic = _derSequence([..._derInteger(n), ..._derInteger(e)]);
      final bitString = _derTlv(0x03, [0x00, ...rsaPublic]);
      final spki = _derSequence([...algorithm, ...bitString]);

      final key = RsaPublicKey.fromDer(spki);
      expect(key.modulus, n);
      expect(key.exponent, e);
      expect(key.byteLength, k);

      final message = utf8.encode('uji!');
      final encoded = key.encryptPkcs1v15Base64(
        message,
        random: Random(12345),
      );
      final cipherBytes = base64.decode(encoded);
      expect(cipherBytes.length, k);
      final cipher = _bytesToBigInt(Uint8List.fromList(cipherBytes));
      final decrypted = cipher.modPow(d, n);
      final hex = decrypted.toRadixString(16).padLeft(k * 2, '0');
      final block = <int>[
        for (var i = 0; i < hex.length; i += 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ];
      expect(block.sublist(0, 2), [0x00, 0x02]);
      final separator = block.indexOf(0x00, 2);
      expect(separator, greaterThan(9));
      for (var i = 2; i < separator; i++) {
        expect(block[i], isNot(0), reason: 'padding PS tidak boleh nol');
      }
      expect(block.sublist(separator + 1), message);
    });

    test('pesan terlalu panjang ditolak', () {
      final key = RsaPublicKey.fromPem(_pemFromBody(_routerKeyBody));
      expect(
        () => key.encryptPkcs1v15Base64(List.filled(502, 1)),
        throwsArgumentError,
      );
    });

    test('kunci dengan panjang 512 byte menghasilkan ciphertext 512 byte', () {
      final key = RsaPublicKey.fromPem(_pemFromBody(_routerKeyBody));
      final digest = ascii.encode(
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      final cipher = base64.decode(key.encryptPkcs1v15Base64(digest));
      expect(cipher.length, 512);
      // Dua enkripsi pesan sama harus berbeda karena padding acak.
      final cipher2 = base64.decode(key.encryptPkcs1v15Base64(digest));
      expect(cipher, isNot(equals(cipher2)));
    });

    test('kunci bukan RSA ditolak', () {
      final ecAlgorithm = _derSequence([0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01]);
      final der = _derSequence([...ecAlgorithm, 0x03, 0x02, 0x00, 0x00]);
      expect(() => RsaPublicKey.fromDer(der), throwsFormatException);
    });
  });
}
