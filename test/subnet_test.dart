import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/utils/subnet.dart';

void main() {
  group('ipToInt / intToIp', () {
    test('mengonversi bolak-balik dengan benar', () {
      expect(ipToInt('192.168.1.7'), 0xC0A80107);
      expect(intToIp(0xC0A80107), '192.168.1.7');
      expect(ipToInt('0.0.0.0'), 0);
      expect(intToIp(0xFFFFFFFF), '255.255.255.255');
      expect(intToIp(ipToInt('10.0.0.254')), '10.0.0.254');
    });

    test('menolak alamat tidak valid', () {
      expect(() => ipToInt('192.168.1'), throwsFormatException);
      expect(() => ipToInt('192.168.1.256'), throwsFormatException);
      expect(() => ipToInt('abc.def.ghi.jkl'), throwsFormatException);
      expect(isValidIpv4('192.168.1.1'), isTrue);
      expect(isValidIpv4('999.1.1.1'), isFalse);
    });
  });

  group('mask & prefix', () {
    test('maskFromPrefix', () {
      expect(maskFromPrefix(24), 0xFFFFFF00);
      expect(maskFromPrefix(16), 0xFFFF0000);
      expect(maskFromPrefix(30), 0xFFFFFFFC);
      expect(maskFromPrefix(32), 0xFFFFFFFF);
      expect(maskFromPrefix(0), 0);
    });

    test('prefixFromMask', () {
      expect(prefixFromMask('255.255.255.0'), 24);
      expect(prefixFromMask('255.255.0.0'), 16);
      expect(prefixFromMask('255.255.255.252'), 30);
      expect(prefixFromMask('255.255.255.255'), 32);
    });
  });

  group('scanRangeFor', () {
    test('/24 menghasilkan 254 host (.1 sampai .254)', () {
      final range = scanRangeFor('192.168.1.7', 24);
      expect(range.cidr, '192.168.1.0/24');
      expect(range.total, 254);
      final hosts = range.hosts();
      expect(hosts.first, '192.168.1.1');
      expect(hosts.last, '192.168.1.254');
      expect(hosts.contains('192.168.1.7'), isTrue);
    });

    test('prefix lebih lebar dari /24 dibatasi ke /24 milik IP lokal', () {
      final range = scanRangeFor('10.20.30.40', 16);
      expect(range.cidr, '10.20.30.0/24');
      expect(range.total, 254);
      expect(range.hosts().first, '10.20.30.1');
    });

    test('/26 hanya mencakup blok 64 alamat', () {
      final range = scanRangeFor('192.168.1.70', 26);
      expect(range.cidr, '192.168.1.64/26');
      expect(range.total, 62);
      expect(range.hosts().first, '192.168.1.65');
      expect(range.hosts().last, '192.168.1.126');
    });

    test('/30 hanya dua host', () {
      final range = scanRangeFor('192.168.1.6', 30);
      expect(range.cidr, '192.168.1.4/30');
      expect(range.hosts(), ['192.168.1.5', '192.168.1.6']);
    });

    test('/31 dan /32', () {
      final p2p = scanRangeFor('10.0.0.1', 31);
      expect(p2p.cidr, '10.0.0.0/31');
      expect(p2p.hosts(), ['10.0.0.0', '10.0.0.1']);

      final single = scanRangeFor('192.168.1.7', 32);
      expect(single.cidr, '192.168.1.7/32');
      expect(single.hosts(), ['192.168.1.7']);
    });
  });

  group('parseCidr', () {
    test('menerima format valid', () {
      final parsed = parseCidr('192.168.1.0/24');
      expect(parsed?.ip, '192.168.1.0');
      expect(parsed?.prefix, 24);
      expect(parseCidr(' 10.0.0.5 / 16 ')?.prefix, 16);
    });

    test('menolak format tidak valid', () {
      expect(parseCidr('192.168.1.0'), isNull);
      expect(parseCidr('192.168.1.0/33'), isNull);
      expect(parseCidr('192.168.1.0/-1'), isNull);
      expect(parseCidr('999.1.1.1/24'), isNull);
      expect(parseCidr('halo/24'), isNull);
      expect(parseCidr(''), isNull);
    });
  });

  group('resolveScanTarget', () {
    test('memakai gateway sebagai host tambahan bila di luar rentang', () {
      final target = resolveScanTarget(
        localIp: '192.168.1.7',
        prefixLength: 32,
        gateway: '192.168.1.1',
      );
      expect(target.networkKey, '192.168.1.7/32');
      expect(target.range.hosts(), ['192.168.1.7']);
      expect(target.extraHosts, ['192.168.1.1']);
      expect(target.gateway, '192.168.1.1');
    });

    test('gateway di dalam subnet tidak diduplikasi', () {
      final target = resolveScanTarget(
        localIp: '192.168.1.7',
        prefixLength: 24,
        gateway: '192.168.1.1',
      );
      expect(target.extraHosts, isEmpty);
      expect(target.networkKey, '192.168.1.0/24');
    });

    test('override subnet yang valid mengganti rentang', () {
      final target = resolveScanTarget(
        localIp: '192.168.1.7',
        prefixLength: 24,
        gateway: '192.168.1.1',
        subnetOverride: '10.0.5.0/24',
      );
      expect(target.networkKey, '10.0.5.0/24');
      expect(target.range.hosts().first, '10.0.5.1');
      expect(target.gateway, '192.168.1.1');
      expect(target.extraHosts, ['192.168.1.1']);
    });

    test('override tidak valid diabaikan', () {
      final target = resolveScanTarget(
        localIp: '192.168.1.7',
        prefixLength: 24,
        subnetOverride: 'bukan-cidr',
      );
      expect(target.networkKey, '192.168.1.0/24');
    });
  });
}
