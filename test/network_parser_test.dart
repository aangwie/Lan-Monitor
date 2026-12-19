import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/services/network_parser.dart';

void main() {
  group('parsePowerShellInterfaces', () {
    test('mengurai array JSON (Tailscale + Wi-Fi)', () {
      const json = '[{"alias":"Tailscale","description":"Tailscale Tunnel",'
          '"ip":"100.69.186.108","prefix":32,"gateway":null,'
          '"dns":["fec0:0:0:ffff::1"],"profile":"Tailscale"},'
          '{"alias":"Wi-Fi","description":"Intel(R) Wireless-AC 9560",'
          '"ip":"192.168.1.7","prefix":24,"gateway":"192.168.1.1",'
          '"dns":["103.204.46.46"],"profile":"MULTAZAM"}]';
      final result = parsePowerShellInterfaces(json);
      expect(result, hasLength(2));
      expect(result[0].alias, 'Tailscale');
      expect(result[0].isTailscale, isTrue);
      expect(result[0].gateway, isNull);
      expect(result[1].alias, 'Wi-Fi');
      expect(result[1].ip, '192.168.1.7');
      expect(result[1].prefixLength, 24);
      expect(result[1].gateway, '192.168.1.1');
      expect(result[1].dnsServers, ['103.204.46.46']);
      expect(result[1].profileName, 'MULTAZAM');
    });

    test('mengurai objek tunggal dan tahan terhadap nilai null/aneh', () {
      const json = '{"alias":"Ethernet","description":"Realtek",'
          '"ip":"192.168.0.12","prefix":"24","gateway":null,'
          '"dns":"8.8.8.8","profile":null}';
      final result = parsePowerShellInterfaces(json);
      expect(result, hasLength(1));
      expect(result.first.prefixLength, 24);
      expect(result.first.gateway, isNull);
      expect(result.first.dnsServers, ['8.8.8.8']);
    });

    test('mengabaikan loopback, IP tidak valid, dan teks bukan JSON', () {
      expect(parsePowerShellInterfaces(''), isEmpty);
      expect(parsePowerShellInterfaces('Error: something'), isEmpty);
      expect(parsePowerShellInterfaces('[{"alias":"x","ip":"127.0.0.1","prefix":8}]'), isEmpty);
      expect(parsePowerShellInterfaces('[{"alias":"x","ip":"999.1.1.1","prefix":24}]'), isEmpty);
    });
  });

  group('parseIpconfig', () {
    test('mengurai keluaran ipconfig bahasa Inggris', () {
      const text = '''
Windows IP Configuration


Unknown adapter Tailscale:

   Connection-specific DNS Suffix  . :
   IPv4 Address. . . . . . . . . . . : 100.69.186.108
   Subnet Mask . . . . . . . . . . . : 255.255.255.255
   Default Gateway . . . . . . . . . :

Wireless LAN adapter Wi-Fi:

   Connection-specific DNS Suffix  . :
   IPv4 Address. . . . . . . . . . . : 192.168.1.7
   Subnet Mask . . . . . . . . . . . : 255.255.255.0
   Default Gateway . . . . . . . . . : 192.168.1.1

Ethernet adapter Bluetooth Network Connection:

   Media State . . . . . . . . . . . : Media disconnected
''';
      final result = parseIpconfig(text);
      expect(result, hasLength(2));
      expect(result[0].alias, 'Unknown adapter Tailscale');
      expect(result[0].prefixLength, 32);
      expect(result[0].gateway, isNull);
      expect(result[1].alias, 'Wireless LAN adapter Wi-Fi');
      expect(result[1].ip, '192.168.1.7');
      expect(result[1].prefixLength, 24);
      expect(result[1].gateway, '192.168.1.1');
    });

    test('mengurai keluaran ipconfig bahasa Indonesia', () {
      const text = '''
Konfigurasi IP Windows


Adaptor Ethernet Ethernet:

   Akhiran DNS Khusus Koneksi. . . . :
   Alamat IPv4. . . . . . . . . . . . : 10.10.0.25
   Subnet Mask . . . . . . . . . . . : 255.255.255.0
   Gateway Default . . . . . . . . . : 10.10.0.1
   Server DNS . . . . . . . . . . . . : 10.10.0.1
                                       8.8.8.8
''';
      final result = parseIpconfig(text);
      expect(result, hasLength(1));
      expect(result.first.alias, 'Adaptor Ethernet Ethernet');
      expect(result.first.ip, '10.10.0.25');
      expect(result.first.prefixLength, 24);
      expect(result.first.gateway, '10.10.0.1');
      expect(result.first.dnsServers, ['10.10.0.1', '8.8.8.8']);
    });

    test('melewati APIPA 169.254', () {
      const text = '''
Ethernet adapter Ethernet:

   Autoconfiguration IPv4 Address. . : 169.254.10.20
   Subnet Mask . . . . . . . . . . . : 255.255.0.0
   Default Gateway . . . . . . . . . :
''';
      expect(parseIpconfig(text), isEmpty);
    });
  });

  group('parseWifiStatus', () {
    const connected = '''
There is 1 interface on the system: 

    Name                   : Wi-Fi
    Description            : Intel(R) Wireless-AC 9560 160MHz
    GUID                   : d51c6ed9-96f4-4b68-bf4d-37015cd0245a
    Physical address       : 04:ea:56:85:59:d0
    State                  : connected
    SSID                   : MULTAZAM
    BSSID                  : 58:d3:12:d3:41:c5
    Network type           : Infrastructure
    Radio type             : 802.11n
    Authentication         : WPA2-Personal
    Cipher                 : CCMP
    Connection mode        : Auto Connect
    Channel                : 6
    Receive rate (Mbps)    : 130
    Transmit rate (Mbps)   : 104
    Signal                 : 99% 
    Profile                : MULTAZAM 
''';

    test('mengurai status Wi-Fi yang terhubung', () {
      final wifi = parseWifiStatus(connected);
      expect(wifi, isNotNull);
      expect(wifi!.ssid, 'MULTAZAM');
      expect(wifi.signalPercent, 99);
      expect(wifi.radioType, '802.11n');
      expect(wifi.bssid, '58:D3:12:D3:41:C5');
    });

    test('mendukung keluaran berbahasa Indonesia', () {
      const localized = '''
    Nama                   : Wi-Fi
    Status                 : terhubung
    SSID                   : Rumah Saya
    Jenis radio            : 802.11ac
    Sinyal                 : 76%
''';
      final wifi = parseWifiStatus(localized);
      expect(wifi?.ssid, 'Rumah Saya');
      expect(wifi?.signalPercent, 76);
      expect(wifi?.radioType, '802.11ac');
    });

    test('mengembalikan null bila tidak terhubung', () {
      const disconnected = '''
    Name                   : Wi-Fi
    State                  : disconnected
    Radio status           : Hardware Off
''';
      expect(parseWifiStatus(disconnected), isNull);
      expect(parseWifiStatus(''), isNull);
    });
  });

  group('parseArpTable', () {
    test('mengurai entri dinamis dan mengabaikan multicast/broadcast', () {
      const text = '''
Interface: 192.168.1.7 --- 0x11
  Internet Address      Physical Address      Type
  192.168.1.1           58-d3-12-d3-41-c5     dynamic   
  192.168.1.10          d8-50-e6-11-22-33     dynamic   
  192.168.1.255         ff-ff-ff-ff-ff-ff     static    
  224.0.0.22            01-00-5e-00-00-16     static    
  224.0.0.251           01-00-5e-00-00-fb     static    
  239.255.255.250       01-00-5e-7f-ff-fa     static    
  192.168.1.50          01-00-5e-7f-ff-fa     static    
  192.168.1.51          00-00-00-00-00-00     static    
  192.168.1.52                                dynamic   
''';
      final arp = parseArpTable(text);
      expect(arp, {
        '192.168.1.1': '58:D3:12:D3:41:C5',
        '192.168.1.10': 'D8:50:E6:11:22:33',
      });
    });

    test('mengurai MAC dengan pemisah titik dua', () {
      final arp = parseArpTable('  10.0.0.5   AA:BB:CC:DD:EE:FF   dynamic');
      expect(arp['10.0.0.5'], 'AA:BB:CC:DD:EE:FF');
    });
  });

  group('parseNetbiosOutput', () {
    test('mengambil nama unik <00> dan MAC', () {
      const text = '''
Local Area Connection:
Node IpAddress: [192.168.1.7] Scope Id: []

           NetBIOS Remote Machine Name Table

       Name               Type         Status
    ---------------------------------------------
    DESKTOP-ABC123 <00>  UNIQUE      Registered
    WORKGROUP      <00>  GROUP       Registered
    DESKTOP-ABC123 <20>  UNIQUE      Registered

    MAC Address = 58-D3-12-D3-41-C5
''';
      final info = parseNetbiosOutput(text);
      expect(info?.name, 'DESKTOP-ABC123');
      expect(info?.workgroup, 'WORKGROUP');
      expect(info?.mac, '58:D3:12:D3:41:C5');
    });

    test('mengembalikan null bila tidak ada data', () {
      expect(parseNetbiosOutput(''), isNull);
      expect(parseNetbiosOutput('Host not found.'), isNull);
    });
  });

  group('pingSucceeded', () {
    test('mendeteksi balasan ping', () {
      expect(
        pingSucceeded('Reply from 192.168.1.1: bytes=32 time<1ms TTL=64'),
        isTrue,
      );
      expect(
        pingSucceeded('Balasan dari 192.168.1.10: byte=32 waktu=2ms TTL=128'),
        isTrue,
      );
    });

    test('menganggap gagal bila tidak ada TTL', () {
      expect(
        pingSucceeded('Request timed out.\n\nPing statistics: 100% loss'),
        isFalse,
      );
      expect(pingSucceeded('Destination host unreachable.'), isFalse);
      expect(pingSucceeded(''), isFalse);
      // TTL tanpa angka tidak dihitung.
      expect(pingSucceeded('TTL='), isFalse);
    });
  });
}
