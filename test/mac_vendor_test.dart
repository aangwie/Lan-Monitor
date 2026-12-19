import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/services/oui_service.dart';
import 'package:lanmonitor/utils/mac_utils.dart';
import 'package:lanmonitor/utils/vendor_utils.dart';

void main() {
  group('MAC utils', () {
    test('normalizeMac menerima berbagai format', () {
      expect(normalizeMac('58-d3-12-d3-41-c5'), '58:D3:12:D3:41:C5');
      expect(normalizeMac('aa:bb:cc:dd:ee:ff'), 'AA:BB:CC:DD:EE:FF');
      expect(normalizeMac('AABBCCDDEEFF'), 'AA:BB:CC:DD:EE:FF');
      expect(normalizeMac('aabb.ccdd.eeff'), 'AA:BB:CC:DD:EE:FF');
      expect(normalizeMac('bukan-mac'), isNull);
      expect(normalizeMac(null), isNull);
    });

    test('mengenali MAC broadcast, nol, multicast, unicast', () {
      expect(isBroadcastMac('FF:FF:FF:FF:FF:FF'), isTrue);
      expect(isZeroMac('00:00:00:00:00:00'), isTrue);
      expect(isMulticastMac('01:00:5E:00:00:FB'), isTrue);
      expect(isMulticastMac('33:33:00:00:00:01'), isTrue);
      expect(isUnicastDeviceMac('58:D3:12:D3:41:C5'), isTrue);
      expect(isUnicastDeviceMac('FF:FF:FF:FF:FF:FF'), isFalse);
      expect(isUnicastDeviceMac('01:00:5E:7F:FF:FA'), isFalse);
      expect(isUnicastDeviceMac('00:00:00:00:00:00'), isFalse);
      expect(isUnicastDeviceMac(null), isFalse);
    });

    test('mendeteksi MAC acak/privat (locally administered)', () {
      // Oktet pertama 0xDA = 11011010: bit lokal menyala.
      expect(isLocallyAdministeredMac('DA:A1:19:00:00:01'), isTrue);
      expect(isLocallyAdministeredMac('58:D3:12:D3:41:C5'), isFalse);
      expect(isLocallyAdministeredMac('04:EA:56:85:59:D0'), isFalse);
    });
  });

  group('OuiService', () {
    final oui = OuiService.fromMap(const {
      '58D312': 'zte corporation',
      'D850E6': 'ASUSTek COMPUTER INC.',
      '001B63': 'Apple, Inc.',
      '70B3D5A': 'Vendor Tujuh Digit',
    });

    test('mencari vendor berdasarkan 6 digit pertama', () {
      expect(oui.lookup('58:D3:12:D3:41:C5'), 'zte corporation');
      expect(oui.lookup('d8-50-e6-11-22-33'), 'ASUSTek COMPUTER INC.');
      expect(oui.lookup('00:1B:63:84:45:E6'), 'Apple, Inc.');
    });

    test('mencocokkan prefix 7 digit lebih dulu (MA-M/MA-S)', () {
      expect(oui.lookup('70:B3:D5:A0:11:22'), 'Vendor Tujuh Digit');
      expect(oui.lookup('70:B3:D5:FF:11:22'), isNull);
    });

    test('MAC acak dikenali sebagai MAC Acak / Privat', () {
      expect(oui.lookup('DA:A1:19:00:00:01'), 'MAC Acak / Privat');
    });

    test('mengembalikan null untuk MAC tidak dikenal / tidak valid', () {
      expect(oui.lookup('F0:11:22:33:44:55'), isNull);
      expect(oui.lookup(null), isNull);
      expect(oui.lookup('zz'), isNull);
    });
  });

  group('shortVendor', () {
    test('memendekkan nama vendor populer', () {
      expect(shortVendor('Apple, Inc.'), 'Apple');
      expect(shortVendor('ASUSTek COMPUTER INC.'), 'ASUS');
      expect(shortVendor('Samsung Electronics Co.,Ltd'), 'Samsung');
      expect(shortVendor('Hewlett Packard'), 'HP');
      expect(shortVendor('TP-LINK TECHNOLOGIES CO.,LTD.'), 'TP-Link');
      expect(shortVendor('Xiaomi Communications Co Ltd'), 'Xiaomi');
    });

    test('menangani null dan nama panjang', () {
      expect(shortVendor(null), 'Tidak diketahui');
      final long = shortVendor('Perusahaan Teknologi Nusantara Sejahtera Abadi');
      expect(long.length, lessThanOrEqualTo(29));
    });
  });

  group('asset OUI IEEE', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('assets/oui.json termuat dan berisi data vendor', () async {
      final oui = await OuiService.loadFromAsset();
      expect(oui.length, greaterThan(30000));
      expect(oui.lookup('58:D3:12:D3:41:C5')?.toLowerCase(), contains('zte'));
      expect(oui.lookup('D8:50:E6:11:22:33'), contains('ASUSTek'));
      expect(oui.lookup('DA:A1:19:00:00:01'), 'MAC Acak / Privat');
    });
  });
}
