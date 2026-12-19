import '../models/device.dart';

bool _hasAny(String haystack, List<String> needles) =>
    needles.any(haystack.contains);

bool _hasPort(Set<int> ports, List<int> wanted) =>
    wanted.any(ports.contains);

const List<String> _printerHints = [
  'printer',
  'print',
  'officejet',
  'laserjet',
  'deskjet',
  'envy ',
  'pixma',
  'ecotank',
  'workcentre',
  'epson',
  'brother',
  'canon',
  'xerox',
  'lexmark',
  'kyocera',
  'ricoh',
];

const List<String> _printerVendors = [
  'canon',
  'seiko epson',
  'epson',
  'brother',
  'xerox',
  'lexmark',
  'ricoh',
  'kyocera',
  'zebra technologies',
  'pantum',
  'hp inc',
  'hewlett packard',
];

const List<String> _cameraHints = [
  'camera',
  'kamera',
  'ipcam',
  'ipc',
  'nvr',
  'dvr',
  'hikvision',
  'dahua',
  'ezviz',
  'imou',
  'reolink',
  'axis communications',
  'tiandy',
  'uniview',
  'wyze',
  'tapo camera',
];

const List<String> _nasVendors = [
  'synology',
  'qnap',
  'asustor',
  'terramaster',
  'buffalo',
  'western digital',
  'seagate',
  'drobo',
];

const List<String> _nasHints = [
  'nas',
  'synology',
  'diskstation',
  'qnap',
  'truenas',
  'freenas',
  'openmediavault',
  'unraid',
  'fileserver',
  'file server',
];

const List<String> _tvHints = [
  'tv',
  'bravia',
  'chromecast',
  'androidtv',
  'android tv',
  'google tv',
  'appletv',
  'apple tv',
  'apple-tv',
  'nvidia shield',
  'shield',
  'roku',
  'firetv',
  'fire tv',
  'mi box',
  'mibox',
  'mi tv',
  'smarttv',
  'smart tv',
  'webos',
  'tizen',
  'googletv',
];

const List<String> _tvVendors = [
  'roku',
  'vizio',
  'amlogic',
  'sony visual products',
  'hisense',
  'tcl',
  'skyworth',
  'coocaa',
  'polytron',
];

const List<String> _consoleHints = [
  'playstation',
  'xbox',
  'nintendo',
  'ps4',
  'ps5',
  'switch',
];

const List<String> _routerHints = [
  'router',
  'gateway',
  'openwrt',
  'padavan',
  'dd-wrt',
  'merlin',
  'access point',
  'accesspoint',
  'unifi',
  'deco ',
  'orbi',
  'archer',
  'airport',
  'time capsule',
  'expander',
  'repeater',
  'extender',
];

const List<String> _routerVendors = [
  'tp-link',
  'tenda',
  'd-link',
  'mikrotik',
  'ubiquiti',
  'netgear',
  'zyxel',
  'cisco',
  'linksys',
  'ruijie',
  'totolink',
  'mercusys',
  'fiberhome',
  'ruckus',
  'aruba',
  'juniper',
  'fortinet',
  'cambium',
  'cradlepoint',
];

const List<String> _computerHints = [
  'desktop',
  'laptop',
  'notebook',
  'pc-',
  '-pc',
  'windows',
  'win-',
  'macbook',
  'imac',
  'mac-mini',
  'macmini',
  'mac pro',
  'macpro',
  'ubuntu',
  'linux',
  'debian',
  'fedora',
  'archlinux',
  'raspberrypi',
  'raspberry pi',
  'workstation',
  'thinkpad',
  'ideapad',
  'inspiron',
  'latitude',
  'optiplex',
  'elitedesk',
  'probook',
  'surface',
];

const List<String> _computerVendors = [
  'dell',
  'lenovo',
  'asustek',
  'asustor',
  'acer',
  'micro-star',
  'gigabyte',
  'toshiba',
  'intel corporation',
  'apple',
  'framework',
  'system76',
  'raspberry pi',
];

const List<String> _mobileHints = [
  'iphone',
  'ipad',
  'ipod',
  'android',
  'galaxy',
  'redmi',
  'poco',
  'xiaomi',
  'oppo',
  'vivo',
  'realme',
  'oneplus',
  'infinix',
  'tecno',
  'itel',
  'pixel',
  'huawei',
  'honor',
  'motorola',
  'moto',
  'nokia',
  'advan',
  'polytron',
  'tab-',
  'sm-',
  'phone',
  'handphone',
  'smartphone',
];

const List<String> _mobileVendors = [
  'apple',
  'samsung',
  'xiaomi',
  'oppo',
  'vivo',
  'realme',
  'oneplus',
  'motorola',
  'google',
  'honor',
  'infinix',
  'tecno',
  'itel',
  'advan',
  'polytron',
  'meizu',
  'nokia',
  'huawei',
  'wiko',
  'bbk electronics',
  'guangdong oppo',
  'vivo mobile',
  'sharp',
];

const List<String> _iotHints = [
  'esp',
  'esp32',
  'esp8266',
  'tasmota',
  'shelly',
  'sonoff',
  'tuya',
  'smart',
  'plug',
  'bulb',
  'lamp',
  'switch',
  'sensor',
  'thermostat',
  'doorbell',
  'iot',
  'raspberry',
];

const List<String> _iotVendors = [
  'espressif',
  'itead',
  'shelly',
  'tuya',
  'signify',
  'philips lighting',
  'nest labs',
  'ring',
  'amazon technologies',
  'sonos',
  'ecobee',
  'lifx',
  'aqara',
  'lumi united',
  'broadlink',
  'ewelink',
];

/// Menebak jenis perangkat dari bukti yang tersedia (port, vendor, hostname).
DeviceKind classifyDevice({
  required String ip,
  String? gateway,
  String? hostname,
  String? vendor,
  List<int> openPorts = const [],
}) {
  if (gateway != null && gateway.isNotEmpty && ip == gateway) {
    return DeviceKind.router;
  }

  final ports = openPorts.toSet();
  final host = (hostname ?? '').toLowerCase();
  final vend = (vendor ?? '').toLowerCase();
  final hints = '$host $vend';

  // 1. Printer
  if (_hasPort(ports, [9100, 515, 631]) ||
      _hasAny(hints, _printerHints) ||
      (_hasAny(vend, _printerVendors) &&
          _hasAny(host, ['print', 'officejet', 'laserjet', 'deskjet', 'envy']))) {
    return DeviceKind.printer;
  }

  // 2. Kamera IP
  if (_hasAny(hints, _cameraHints)) {
    return DeviceKind.camera;
  }
  if (ports.contains(554) &&
      (ports.contains(8000) || ports.contains(8080) || ports.contains(80))) {
    if (!ports.contains(3389) && !ports.contains(445)) {
      // RTSP + web server adalah ciri umum kamera IP / NVR.
      if (!_hasAny(hints, ['tv', 'roku', 'chromecast', 'apple'])) {
        return DeviceKind.camera;
      }
    }
  }

  // 3. NAS / penyimpanan jaringan
  if (_hasAny(hints, _nasHints) ||
      (_hasAny(vend, _nasVendors) && !ports.contains(3389)) ||
      (ports.contains(5000) && ports.contains(5001)) ||
      ports.contains(2049)) {
    return DeviceKind.nas;
  }

  // 4. TV / media streaming
  if (_hasAny(hints, _tvHints) ||
      (_hasAny(vend, _tvVendors) && !ports.contains(3389)) ||
      ports.contains(8008)) {
    return DeviceKind.tv;
  }

  // 5. Konsol game
  if (_hasAny(hints, _consoleHints)) {
    return DeviceKind.console;
  }

  // 6. Router / perangkat jaringan (selain gateway utama)
  if (_hasAny(host, _routerHints) ||
      (_hasAny(vend, _routerVendors) &&
          !_hasPort(ports, [3389, 445, 139, 9100, 631, 515]))) {
    return DeviceKind.router;
  }

  // 7. Server
  if (_hasPort(ports, [3306, 6379, 2049]) ||
      (ports.contains(22) && _hasPort(ports, [80, 443, 8080, 8443]))) {
    return DeviceKind.server;
  }

  // 8. Komputer
  if (_hasPort(ports, [3389, 445, 139, 5357, 548]) ||
      (_hasAny(host, _computerHints) &&
          !_hasAny(vend, _mobileVendors.where((v) => v != 'apple').toList())) ||
      (_hasAny(vend, _computerVendors) && ports.contains(22)) ||
      ports.contains(22)) {
    return DeviceKind.computer;
  }

  // 9. Ponsel / tablet
  if (_hasAny(host, _mobileHints) || _hasAny(vend, _mobileVendors)) {
    return DeviceKind.mobile;
  }

  // 10. Perangkat IoT
  if (_hasAny(hints, _iotHints) ||
      _hasAny(vend, _iotVendors) ||
      (ports.isNotEmpty &&
          vendor != null &&
          ports.every((p) => const [80, 443, 8080, 8443].contains(p)))) {
    return DeviceKind.iot;
  }

  return DeviceKind.unknown;
}
