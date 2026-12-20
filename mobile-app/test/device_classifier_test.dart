import 'package:flutter_test/flutter_test.dart';
import 'package:lanmonitor/models/device.dart';
import 'package:lanmonitor/services/device_classifier.dart';

void main() {
  DeviceKind classify({
    String ip = '192.168.1.50',
    String? gateway = '192.168.1.1',
    String? hostname,
    String? vendor,
    List<int> ports = const [],
  }) =>
      classifyDevice(
        ip: ip,
        gateway: gateway,
        hostname: hostname,
        vendor: vendor,
        openPorts: ports,
      );

  test('gateway selalu dikenali sebagai router', () {
    expect(
      classify(ip: '192.168.1.1', ports: [80, 443, 22, 53]),
      DeviceKind.router,
    );
  });

  test('printer dari port cetak atau nama', () {
    expect(classify(ports: [9100, 80], vendor: 'Hewlett Packard'), DeviceKind.printer);
    expect(classify(ports: [631]), DeviceKind.printer);
    expect(classify(ports: [515]), DeviceKind.printer);
    expect(classify(hostname: 'HP-LaserJet-Pro'), DeviceKind.printer);
    expect(classify(vendor: 'Seiko Epson Corporation', ports: [80]), DeviceKind.printer);
  });

  test('kamera IP dari vendor atau RTSP + web', () {
    expect(
      classify(vendor: 'Hangzhou Hikvision Digital Technology Co.,Ltd.'),
      DeviceKind.camera,
    );
    expect(classify(hostname: 'IPCAM-Garage', ports: [554, 80]), DeviceKind.camera);
    expect(classify(hostname: 'NVR-01'), DeviceKind.camera);
  });

  test('NAS dari vendor atau port khas', () {
    expect(
      classify(hostname: 'DiskStation', vendor: 'Synology Incorporated', ports: [5000, 5001]),
      DeviceKind.nas,
    );
    expect(classify(ports: [5000, 5001, 445]), DeviceKind.nas);
    expect(classify(ports: [2049]), DeviceKind.nas);
  });

  test('router non-gateway dari vendor jaringan', () {
    expect(classify(vendor: 'TP-LINK TECHNOLOGIES CO.,LTD.', ports: [80, 443]), DeviceKind.router);
    expect(classify(hostname: 'OpenWrt.lan', ports: [80, 22]), DeviceKind.router);
    // Netgear bukan NAS.
    expect(classify(vendor: 'NETGEAR', ports: [80]), DeviceKind.router);
  });

  test('TV / media streaming', () {
    expect(classify(hostname: 'Living-Room-TV', ports: [80]), DeviceKind.tv);
    expect(classify(ports: [8008, 8009]), DeviceKind.tv);
    expect(classify(vendor: 'Roku, Inc.', ports: [80]), DeviceKind.tv);
  });

  test('konsol game', () {
    expect(classify(hostname: 'PlayStation-5', vendor: 'Sony Interactive Entertainment'), DeviceKind.console);
    expect(classify(hostname: 'XBOX-SERIESX'), DeviceKind.console);
  });

  test('komputer Windows dari port SMB/RDP/WSD atau nama', () {
    expect(classify(hostname: 'DESKTOP-ABC123', ports: [135, 139, 445]), DeviceKind.computer);
    expect(classify(ports: [3389]), DeviceKind.computer);
    expect(classify(ports: [5357, 80]), DeviceKind.computer);
    expect(
      classify(hostname: 'LAPTOP-KERJA', vendor: 'Dell Inc.', ports: [80]),
      DeviceKind.computer,
    );
  });

  test('komputer Linux dari port SSH', () {
    expect(classify(ports: [22]), DeviceKind.computer);
    // SSH + web = server.
    expect(classify(ports: [22, 80]), DeviceKind.server);
    expect(classify(ports: [3306]), DeviceKind.server);
  });

  test('ponsel/tablet dari vendor atau nama', () {
    expect(classify(vendor: 'Apple, Inc.', hostname: 'iPhone-13'), DeviceKind.mobile);
    expect(classify(vendor: 'Samsung Electronics Co.,Ltd', ports: [80]), DeviceKind.mobile);
    expect(classify(vendor: 'Xiaomi Communications Co Ltd'), DeviceKind.mobile);
    // Apple dengan nama laptop dikenali komputer.
    expect(
      classify(vendor: 'Apple, Inc.', hostname: 'MacBook-Pro'),
      DeviceKind.computer,
    );
  });

  test('perangkat IoT', () {
    expect(classify(vendor: 'Espressif Inc.', ports: [80]), DeviceKind.iot);
    expect(classify(hostname: 'tasmota-1234', ports: [80]), DeviceKind.iot);
    expect(classify(vendor: 'Tuya Smart Inc.', ports: [6668]), DeviceKind.iot);
  });

  test('tidak diketahui bila tidak ada bukti', () {
    expect(classify(), DeviceKind.unknown);
    expect(classify(ports: [80]), DeviceKind.unknown);
  });

  test('label jenis perangkat berbahasa Indonesia', () {
    expect(DeviceKind.router.label, 'Router / Jaringan');
    expect(DeviceKind.unknown.label, 'Perangkat Lain');
    expect(DeviceKind.fromName('printer'), DeviceKind.printer);
    expect(DeviceKind.fromName('tidak-ada'), DeviceKind.unknown);
    expect(DeviceKind.fromName(null), DeviceKind.unknown);
  });
}
