/// Katalog port TCP umum, nama layanan, dan potensi celah keamanannya.
class PortInfo {
  const PortInfo(this.port, this.service);

  final int port;
  final String service;
}

/// Tingkat risiko potensi celah keamanan sebuah port yang terbuka.
enum PortRisk {
  low('Rendah', 1),
  medium('Sedang', 2),
  high('Tinggi', 3),
  critical('Kritis', 4);

  const PortRisk(this.label, this.rank);

  final String label;
  final int rank;
}

/// Potensi celah keamanan dan saran penanganan untuk sebuah port.
class PortSecurity {
  const PortSecurity({
    required this.risk,
    required this.issue,
    required this.advice,
    this.title,
    this.cves = const [],
  });

  final PortRisk risk;

  /// Dampak risiko bila port/layanan ini terbuka.
  final String issue;

  /// Saran perbaikan yang bisa ditindaklanjuti.
  final String advice;

  /// Judul singkat potensi celah; bila null UI memakai judul bawaan port.
  final String? title;

  /// Referensi CVE yang relevan dengan rule ini (bila ada).
  final List<String> cves;

  PortSecurity copyWith({
    PortRisk? risk,
    String? issue,
    String? advice,
    String? title,
    List<String>? cves,
  }) =>
      PortSecurity(
        risk: risk ?? this.risk,
        issue: issue ?? this.issue,
        advice: advice ?? this.advice,
        title: title ?? this.title,
        cves: cves ?? this.cves,
      );
}

/// Port TCP umum yang diperiksa untuk mengenali jenis perangkat/layanan.
const List<PortInfo> kCommonPorts = [
  PortInfo(21, 'FTP'),
  PortInfo(22, 'SSH'),
  PortInfo(23, 'Telnet'),
  PortInfo(53, 'DNS'),
  PortInfo(80, 'HTTP'),
  PortInfo(139, 'NetBIOS'),
  PortInfo(443, 'HTTPS'),
  PortInfo(445, 'SMB'),
  PortInfo(515, 'Printer LPD'),
  PortInfo(548, 'Apple Filing'),
  PortInfo(554, 'RTSP'),
  PortInfo(631, 'Printer IPP'),
  PortInfo(1883, 'MQTT'),
  PortInfo(2049, 'NFS'),
  PortInfo(3306, 'MySQL'),
  PortInfo(3389, 'Remote Desktop'),
  PortInfo(5000, 'UPnP / HTTP-alt'),
  PortInfo(5001, 'HTTPS-alt'),
  PortInfo(5357, 'Web Services (WSD)'),
  PortInfo(5900, 'VNC'),
  PortInfo(6379, 'Redis'),
  PortInfo(8008, 'Chromecast'),
  PortInfo(8080, 'HTTP-alt'),
  PortInfo(8443, 'HTTPS-alt'),
  PortInfo(9100, 'Printer RAW'),
  PortInfo(32400, 'Plex'),
];

/// Port tambahan untuk pemindaian port yang lebih lengkap.
const List<PortInfo> kExtendedPorts = [
  PortInfo(20, 'FTP-Data'),
  PortInfo(25, 'SMTP'),
  PortInfo(69, 'TFTP'),
  PortInfo(110, 'POP3'),
  PortInfo(111, 'RPCbind'),
  PortInfo(123, 'NTP'),
  PortInfo(135, 'MSRPC'),
  PortInfo(137, 'NetBIOS-NS'),
  PortInfo(138, 'NetBIOS-DGM'),
  PortInfo(143, 'IMAP'),
  PortInfo(161, 'SNMP'),
  PortInfo(179, 'BGP'),
  PortInfo(389, 'LDAP'),
  PortInfo(427, 'SLP'),
  PortInfo(465, 'SMTPS'),
  PortInfo(500, 'IKE / IPsec'),
  PortInfo(514, 'Syslog'),
  PortInfo(587, 'SMTP Submission'),
  PortInfo(623, 'IPMI'),
  PortInfo(636, 'LDAPS'),
  PortInfo(873, 'rsync'),
  PortInfo(902, 'VMware'),
  PortInfo(993, 'IMAPS'),
  PortInfo(995, 'POP3S'),
  PortInfo(1080, 'SOCKS Proxy'),
  PortInfo(1194, 'OpenVPN'),
  PortInfo(1433, 'Microsoft SQL Server'),
  PortInfo(1521, 'Oracle Database'),
  PortInfo(1723, 'PPTP'),
  PortInfo(1900, 'SSDP / UPnP'),
  PortInfo(2181, 'ZooKeeper'),
  PortInfo(2375, 'Docker API (tanpa TLS)'),
  PortInfo(2376, 'Docker API (TLS)'),
  PortInfo(3000, 'Dev Server / Node'),
  PortInfo(3128, 'Squid Proxy'),
  PortInfo(3260, 'iSCSI'),
  PortInfo(4444, 'Port Berisiko / Backdoor'),
  PortInfo(4786, 'Cisco Smart Install'),
  PortInfo(5060, 'SIP'),
  PortInfo(5061, 'SIP-TLS'),
  PortInfo(5222, 'XMPP'),
  PortInfo(5432, 'PostgreSQL'),
  PortInfo(5672, 'AMQP / RabbitMQ'),
  PortInfo(5901, 'VNC Display :1'),
  PortInfo(5984, 'CouchDB'),
  PortInfo(7001, 'WebLogic'),
  PortInfo(7547, 'TR-069 / CWMP'),
  PortInfo(8000, 'HTTP-alt'),
  PortInfo(8081, 'HTTP-alt'),
  PortInfo(8086, 'InfluxDB'),
  PortInfo(8200, 'HashiCorp Vault'),
  PortInfo(8883, 'MQTT over TLS'),
  PortInfo(9000, 'Portainer / SonarQube'),
  PortInfo(9042, 'Cassandra'),
  PortInfo(9090, 'Prometheus / Cockpit'),
  PortInfo(9200, 'Elasticsearch'),
  PortInfo(11211, 'Memcached'),
  PortInfo(15672, 'RabbitMQ Management'),
  PortInfo(27017, 'MongoDB'),
];

/// Daftar port untuk pemindaian cepat (port umum + tambahan penting).
const List<PortInfo> kQuickScanPorts = [...kCommonPorts, ...kExtendedPorts];

/// Port layanan penting di atas 1024 untuk preset "Layanan dan Resiko Tinggi":
/// remote & manajemen, database/layanan internal, serta IoT & jaringan.
const List<PortInfo> kHighRiskServicePorts = [
  PortInfo(3389, 'Remote Desktop'),
  PortInfo(5900, 'VNC'),
  PortInfo(8080, 'HTTP-alt'),
  PortInfo(8443, 'HTTPS-alt'),
  PortInfo(8291, 'MikroTik Winbox'),
  PortInfo(3306, 'MySQL'),
  PortInfo(5432, 'PostgreSQL'),
  PortInfo(1433, 'Microsoft SQL Server'),
  PortInfo(6379, 'Redis'),
  PortInfo(5000, 'UPnP / HTTP-alt'),
  PortInfo(1883, 'MQTT'),
  PortInfo(554, 'RTSP'),
];

/// Port UDP penting yang bisa diikutsertakan lewat opsi "Scan UDP Penting".
const List<PortInfo> kImportantUdpPorts = [
  PortInfo(53, 'DNS'),
  PortInfo(137, 'NetBIOS-NS'),
  PortInfo(161, 'SNMP'),
  PortInfo(1900, 'SSDP / UPnP'),
];

final Map<int, String> _serviceIndex = {
  for (final info in kQuickScanPorts) info.port: info.service,
  for (final info in kHighRiskServicePorts) info.port: info.service,
  for (final info in kImportantUdpPorts) info.port: info.service,
};

String? serviceForPort(int port) => _serviceIndex[port];

/// Nama layanan port, atau `Port <nomor>` bila tidak dikenali.
String portServiceLabel(int port) => serviceForPort(port) ?? 'Port $port';

const Map<int, PortSecurity> kPortSecurity = {
  20: PortSecurity(
    risk: PortRisk.medium,
    issue: 'FTP-Data membawa transfer berkas FTP tanpa enkripsi.',
    advice: 'Nonaktifkan FTP dan gunakan SFTP/FTPS.',
  ),
  21: PortSecurity(
    risk: PortRisk.high,
    title: 'FTP Mengirim Kredensial Tanpa Enkripsi',
    issue:
        'FTP mengirim nama pengguna, kata sandi, dan berkas dalam teks polos. '
        'Sering menjadi sasaran brute force dan login anonim.',
    advice:
        'Nonaktifkan FTP, ganti dengan SFTP/FTPS, dan gunakan kata sandi kuat.',
  ),
  22: PortSecurity(
    risk: PortRisk.medium,
    issue:
        'SSH terbuka untuk login jarak jauh dan dapat menjadi sasaran brute '
        'force bila kata sandi lemah atau autentikasi kata sandi aktif.',
    advice:
        'Gunakan kunci SSH, nonaktifkan login root/kata sandi, dan batasi '
        'akses dari IP tepercaya.',
  ),
  23: PortSecurity(
    risk: PortRisk.critical,
    title: 'Telnet Tidak Terenkripsi',
    issue:
        'Telnet mengirim kredensial dan seluruh sesi dalam teks polos. '
        'Siapa pun di jaringan dapat menyadap atau membajak sesi.',
    advice:
        'Matikan layanan Telnet dan ganti dengan SSH. Periksa apakah perangkat '
        'memakai kata sandi bawaan.',
  ),
  25: PortSecurity(
    risk: PortRisk.medium,
    title: 'SMTP Berpotensi Open Relay',
    issue:
        'SMTP terbuka dapat disalahgunakan sebagai open relay untuk mengirim '
        'spam atau memalsukan surel.',
    advice: 'Batasi relay hanya untuk jaringan lokal dan wajibkan autentikasi.',
  ),
  53: PortSecurity(
    risk: PortRisk.medium,
    title: 'DNS Berpotensi Dipakai Amplifikasi',
    issue:
        'DNS terbuka dapat dipakai untuk DNS amplification DDoS atau '
        'pembajakan resolusi bila menerima kueri dari jaringan luar.',
    advice: 'Batasi DNS hanya untuk klien LAN dan nonaktifkan rekursi terbuka.',
  ),
  69: PortSecurity(
    risk: PortRisk.medium,
    issue: 'TFTP tidak memiliki autentikasi dan mengirim berkas tanpa enkripsi.',
    advice: 'Nonaktifkan bila tidak dipakai; gunakan SFTP/HTTPS untuk transfer.',
  ),
  80: PortSecurity(
    risk: PortRisk.medium,
    title: 'HTTP Tanpa Enkripsi',
    issue:
        'HTTP tidak terenkripsi sehingga data dan sesi login dapat disadap. '
        'Halaman admin dengan kata sandi bawaan sangat berisiko.',
    advice:
        'Alihkan ke HTTPS, perbarui firmware/aplikasi, dan ganti kredensial bawaan.',
  ),
  110: PortSecurity(
    risk: PortRisk.high,
    title: 'POP3 Tanpa Enkripsi',
    issue: 'POP3 mengirim kredensial dan isi surel dalam teks polos.',
    advice: 'Nonaktifkan POP3 atau gunakan POP3S (port 995).',
  ),
  111: PortSecurity(
    risk: PortRisk.medium,
    issue: 'RPCbind membuka informasi layanan RPC (NFS) ke jaringan.',
    advice: 'Batasi dengan firewall dan matikan bila tidak diperlukan.',
  ),
  123: PortSecurity(
    risk: PortRisk.low,
    issue: 'NTP terbuka dapat dipakai untuk serangan NTP amplification.',
    advice: 'Batasi NTP ke klien lokal, nonaktifkan mode monitoring (monlist).',
  ),
  135: PortSecurity(
    risk: PortRisk.high,
    title: 'Microsoft RPC Terbuka di Jaringan',
    cves: ['CVE-2003-0352'],
    issue:
        'Microsoft RPC terbuka di jaringan. Kerentanan layanan Windows RPC '
        'pernah dieksploitasi worm untuk mengambil alih sistem.',
    advice:
        'Blokir port 135 dari jaringan tidak tepercaya dan pasang pembaruan '
        'keamanan Windows.',
  ),
  137: PortSecurity(
    risk: PortRisk.medium,
    title: 'NetBIOS Name Service Membocorkan Informasi',
    issue: 'NetBIOS membocorkan nama komputer, pengguna, dan informasi share.',
    advice: 'Nonaktifkan NetBIOS over TCP/IP bila tidak diperlukan.',
  ),
  138: PortSecurity(
    risk: PortRisk.medium,
    title: 'NetBIOS Datagram Terbuka',
    issue: 'NetBIOS Datagram dapat dipakai untuk enumerasi dan spoofing nama.',
    advice: 'Nonaktifkan NetBIOS over TCP/IP bila tidak diperlukan.',
  ),
  139: PortSecurity(
    risk: PortRisk.high,
    title: 'NetBIOS Session (SMB Lama) Terbuka',
    cves: ['CVE-2017-0144'],
    issue:
        'NetBIOS Session (SMB lama) rawan enumerasi share dan serangan '
        'NTLM relay.',
    advice: 'Nonaktifkan NetBIOS over TCP/IP dan blokir port 139.',
  ),
  143: PortSecurity(
    risk: PortRisk.high,
    title: 'IMAP Tanpa Enkripsi',
    issue: 'IMAP mengirim kredensial dan isi surel dalam teks polos.',
    advice: 'Nonaktifkan IMAP polos atau gunakan IMAPS (port 993).',
  ),
  161: PortSecurity(
    risk: PortRisk.high,
    title: 'SNMP dengan Community String Bawaan',
    issue:
        'SNMP sering memakai community string bawaan (public/private) dan '
        'membocorkan konfigurasi perangkat.',
    advice: 'Gunakan SNMPv3, ganti community string, dan batasi akses.',
  ),
  179: PortSecurity(
    risk: PortRisk.medium,
    issue: 'BGP terbuka dapat memungkinkan pembajakan rute jika tanpa autentikasi.',
    advice: 'Aktifkan autentikasi MD5/TCP-AO dan batasi peer tepercaya.',
  ),
  389: PortSecurity(
    risk: PortRisk.medium,
    issue:
        'LDAP tanpa enkripsi dapat membocorkan kredensial dan mengizinkan '
        'anonymous bind.',
    advice: 'Gunakan LDAPS (636) dan nonaktifkan anonymous bind.',
  ),
  427: PortSecurity(
    risk: PortRisk.low,
    issue: 'SLP membocorkan inventaris layanan (umumnya perangkat Apple/VMware).',
    advice: 'Batasi ke jaringan lokal atau nonaktifkan bila tidak dipakai.',
  ),
  443: PortSecurity(
    risk: PortRisk.low,
    title: 'HTTPS dengan Konfigurasi Berisiko',
    issue:
        'HTTPS terenkripsi, namun konfigurasi TLS lama, sertifikat kedaluwarsa, '
        'atau kredensial bawaan tetap menjadi risiko.',
    advice:
        'Nonaktifkan TLS 1.0/1.1 dan sertifikat lemah, perbarui layanan, '
        'serta ganti kata sandi bawaan.',
  ),
  445: PortSecurity(
    risk: PortRisk.critical,
    title: 'SMB Terbuka — Risiko Ransomware',
    cves: ['CVE-2017-0144', 'CVE-2020-0796'],
    issue:
        'SMB (port 445) menjadi jalur utama worm ransomware dan kerentanan '
        'EternalBlue serta NTLM relay.',
    advice:
        'Blokir port 445 dari jaringan tidak tepercaya, nonaktifkan SMBv1, '
        'wajibkan SMB signing, dan pasang patch keamanan.',
  ),
  465: PortSecurity(
    risk: PortRisk.low,
    issue: 'SMTPS aman secara transport, tetapi bisa jadi open relay bila salah konfigurasi.',
    advice: 'Wajibkan autentikasi dan batasi relay.',
  ),
  500: PortSecurity(
    risk: PortRisk.medium,
    issue:
        'IKE/IPsec terbuka dapat dipakai untuk pemindaian VPN dan serangan '
        'dictionary terhadap PSK lemah.',
    advice: 'Gunakan PSK kuat atau sertifikat, dan batasi akses VPN.',
  ),
  514: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Syslog tanpa enkripsi dapat disadap dan dipalsukan.',
    advice: 'Gunakan syslog over TLS atau batasi ke jaringan manajemen.',
  ),
  515: PortSecurity(
    risk: PortRisk.low,
    issue: 'Print server LPD dapat disalahgunakan untuk mencetak tanpa izin.',
    advice: 'Batasi printer hanya untuk jaringan lokal/terautentikasi.',
  ),
  548: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Apple Filing Protocol (AFP) dapat membocorkan berkas dan memakai autentikasi lama.',
    advice: 'Nonaktifkan AFP dan gunakan SMB yang terkonfigurasi aman.',
  ),
  554: PortSecurity(
    risk: PortRisk.medium,
    title: 'RTSP Kamera IP Terbuka',
    cves: ['CVE-2017-7921'],
    issue:
        'RTSP membuka stream kamera. Banyak kamera IP memakai kata sandi '
        'bawaan dan firmware rentan.',
    advice: 'Ganti kata sandi bawaan, perbarui firmware, dan batasi akses kamera.',
  ),
  587: PortSecurity(
    risk: PortRisk.low,
    issue: 'SMTP Submission dapat dipakai untuk spam bila autentikasi lemah.',
    advice: 'Wajibkan TLS dan autentikasi yang kuat.',
  ),
  623: PortSecurity(
    risk: PortRisk.high,
    title: 'IPMI Rentan Autentikasi Lemah',
    cves: ['CVE-2013-4786'],
    issue:
        'IPMI (management server) dikenal memiliki banyak kerentanan '
        'autentikasi dan membuka kendali penuh perangkat keras.',
    advice: 'Batasi IPMI ke jaringan manajemen terpisah dan perbarui firmware.',
  ),
  631: PortSecurity(
    risk: PortRisk.low,
    issue: 'CUPS/IPP dapat membocorkan informasi printer dan menerima job dari jaringan.',
    advice: 'Batasi akses ke jaringan lokal dan nonaktifkan berbagi printer.',
  ),
  636: PortSecurity(
    risk: PortRisk.low,
    issue: 'LDAPS terenkripsi, tetapi masih rentan bila sertifikat/kredensial lemah.',
    advice: 'Gunakan sertifikat valid, nonaktifkan anonymous bind, dan update server.',
  ),
  873: PortSecurity(
    risk: PortRisk.high,
    title: 'rsync Anonim Terbuka',
    issue: 'rsync tanpa autentikasi dapat membocorkan atau menimpa berkas (module anonim).',
    advice: 'Batasi module rsync, aktifkan autentikasi, dan gunakan SSH.',
  ),
  902: PortSecurity(
    risk: PortRisk.medium,
    issue: 'VMware management membuka konsol hipervisor dan rentan pada versi lama.',
    advice: 'Batasi ke jaringan manajemen dan perbarui host VMware.',
  ),
  993: PortSecurity(
    risk: PortRisk.low,
    issue: 'IMAPS terenkripsi, tetapi kredensial lemah tetap bisa dibobol.',
    advice: 'Aktifkan rate limit login dan kata sandi kuat.',
  ),
  995: PortSecurity(
    risk: PortRisk.low,
    issue: 'POP3S terenkripsi, tetapi kredensial lemah tetap bisa dibobol.',
    advice: 'Aktifkan rate limit login dan kata sandi kuat.',
  ),
  1080: PortSecurity(
    risk: PortRisk.high,
    title: 'SOCKS Proxy Terbuka',
    issue: 'SOCKS proxy terbuka dapat dipakai penyerang untuk menyamarkan lalu lintas.',
    advice: 'Nonaktifkan proxy terbuka atau wajibkan autentikasi dan batasi IP.',
  ),
  1194: PortSecurity(
    risk: PortRisk.low,
    issue: 'OpenVPN terbuka untuk koneksi VPN; rentan bila sertifikat/konfigurasi lama.',
    advice: 'Perbarui OpenVPN dan gunakan sertifikat serta TLS modern.',
  ),
  1433: PortSecurity(
    risk: PortRisk.high,
    title: 'Microsoft SQL Server Terbuka',
    issue:
        'Microsoft SQL Server terbuka di jaringan. Rentan brute force akun sa '
        'dan eksekusi perintah sistem melalui xp_cmdshell.',
    advice: 'Batasi port 1433 ke aplikasi tepercaya dan gunakan kata sandi kuat.',
  ),
  1521: PortSecurity(
    risk: PortRisk.high,
    title: 'Oracle Database Terbuka',
    issue: 'Oracle Database terbuka; akun bawaan dan listener lama sering rentan.',
    advice: 'Batasi port 1521 dengan firewall dan ganti semua kata sandi bawaan.',
  ),
  1723: PortSecurity(
    risk: PortRisk.high,
    title: 'PPTP dengan Autentikasi Lemah',
    issue: 'PPTP memakai autentikasi MS-CHAPv2 yang lemah dan mudah diretas.',
    advice: 'Ganti PPTP dengan WireGuard, OpenVPN, atau L2TP/IPsec.',
  ),
  1883: PortSecurity(
    risk: PortRisk.medium,
    title: 'MQTT Tanpa TLS',
    issue: 'MQTT tanpa TLS sering mengizinkan publish/subscribe anonim ke perangkat IoT.',
    advice: 'Aktifkan autentikasi MQTT dan gunakan TLS (port 8883).',
  ),
  1900: PortSecurity(
    risk: PortRisk.medium,
    title: 'SSDP / UPnP Terbuka',
    issue: 'SSDP/UPnP dapat membocorkan perangkat dan dipakai untuk serangan DDoS.',
    advice: 'Nonaktifkan UPnP/SSDP bila tidak diperlukan dan batasi ke LAN.',
  ),
  2049: PortSecurity(
    risk: PortRisk.high,
    title: 'NFS Terbuka Tanpa Autentikasi Kuat',
    issue: 'NFS dapat membuka direktori bersama tanpa autentikasi yang kuat.',
    advice: 'Batasi export NFS ke subnet tepercaya, aktifkan autentikasi dan firewall.',
  ),
  2181: PortSecurity(
    risk: PortRisk.high,
    title: 'ZooKeeper Tanpa Autentikasi',
    issue: 'ZooKeeper tanpa autentikasi dapat dibaca/diubah dan mengacaukan cluster.',
    advice: 'Aktifkan ACL/autentikasi dan batasi ke jaringan internal.',
  ),
  2375: PortSecurity(
    risk: PortRisk.critical,
    title: 'Docker API Tanpa TLS / Tanpa Autentikasi',
    issue:
        'Docker API tanpa TLS umumnya tanpa autentikasi setara akses root '
        'penuh ke host — penyerang dapat menjalankan container berhak istimewa.',
    advice: 'Jangan pernah mengekspos port 2375; gunakan 2376 dengan TLS atau socket lokal.',
  ),
  2376: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Docker API dengan TLS tetap berisiko bila sertifikat klien bocor.',
    advice: 'Batasi ke jaringan manajemen dan kelola sertifikat klien dengan ketat.',
  ),
  3000: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Server pengembangan/aplikasi web sering berjalan dengan debug mode aktif.',
    advice: 'Matikan mode debug dan jangan jalankan server dev di jaringan produksi.',
  ),
  3128: PortSecurity(
    risk: PortRisk.high,
    title: 'Squid Open Proxy',
    issue: 'Squid proxy terbuka dapat disalahgunakan sebagai open proxy.',
    advice: 'Batasi akses proxy berdasarkan IP dan wajibkan autentikasi.',
  ),
  3260: PortSecurity(
    risk: PortRisk.medium,
    issue: 'iSCSI membuka akses ke storage jaringan; autentikasi CHAP sering tidak aktif.',
    advice: 'Aktifkan CHAP, batasi ke jaringan storage terpisah, dan gunakan IPsec.',
  ),
  3306: PortSecurity(
    risk: PortRisk.high,
    title: 'MySQL Terbuka ke Jaringan',
    issue:
        'MySQL terbuka di jaringan. Rentan terhadap brute force, akun root '
        'tanpa kata sandi, dan pembacaan data langsung.',
    advice: 'Ikat MySQL ke 127.0.0.1, batasi firewall, dan gunakan kata sandi kuat.',
  ),
  3389: PortSecurity(
    risk: PortRisk.critical,
    title: 'Remote Desktop (RDP) Terbuka',
    cves: ['CVE-2019-0708', 'CVE-2019-1181', 'CVE-2019-1182'],
    issue:
        'Remote Desktop terbuka menjadi sasaran utama brute force dan '
        'kerentanan RDP (mis. BlueKeep).',
    advice:
        'Aktifkan NLA/MFA, batasi akses RDP lewat VPN/firewall, dan pasang patch.',
  ),
  4444: PortSecurity(
    risk: PortRisk.critical,
    title: 'Port Backdoor / Reverse Shell',
    issue:
        'Port 4444 sering dipakai backdoor, reverse shell, dan alat eksploitasi. '
        'Sangat tidak biasa untuk layanan sah.',
    advice: 'Selidiki segera proses yang mendengarkan port ini; kemungkinan malware.',
  ),
  4786: PortSecurity(
    risk: PortRisk.critical,
    title: 'Cisco Smart Install Rentan RCE',
    cves: ['CVE-2018-0171'],
    issue:
        'Cisco Smart Install rentan dieksploitasi untuk mengambil alih '
        'konfigurasi switch (CVE-2018-0171).',
    advice: 'Nonaktifkan fitur Smart Install pada switch Cisco dan update firmware.',
  ),
  5000: PortSecurity(
    risk: PortRisk.medium,
    title: 'UPnP / Panel Admin Tanpa Enkripsi',
    issue: 'UPnP/HTTP-alt sering menampilkan panel admin tanpa enkripsi atau autentikasi.',
    advice: 'Periksa isi layanan, ganti kredensial bawaan, dan batasi ke LAN.',
  ),
  5001: PortSecurity(
    risk: PortRisk.medium,
    title: 'Panel Admin / NAS HTTPS Alternatif',
    issue: 'HTTPS-alt umumnya dipakai panel admin/NAS; periksa sertifikat dan kredensial bawaan.',
    advice: 'Ganti kata sandi bawaan dan perbarui firmware aplikasi.',
  ),
  5060: PortSecurity(
    risk: PortRisk.medium,
    issue: 'SIP terbuka dapat dipakai untuk toll fraud dan pemindaian ekstensi VoIP.',
    advice: 'Batasi SIP ke provider/klien tepercaya dan aktifkan autentikasi kuat.',
  ),
  5061: PortSecurity(
    risk: PortRisk.low,
    issue: 'SIP-TLS terenkripsi, tetapi ekstensi/kredensial lemah masih dapat disalahgunakan.',
    advice: 'Gunakan kata sandi ekstensi kuat dan batasi akses.',
  ),
  5222: PortSecurity(
    risk: PortRisk.medium,
    issue: 'XMPP terbuka dapat dipakai untuk registrasi akun anonim atau spam.',
    advice: 'Nonaktifkan registrasi in-band dan batasi akses.',
  ),
  5432: PortSecurity(
    risk: PortRisk.high,
    title: 'PostgreSQL Terbuka ke Jaringan',
    issue: 'PostgreSQL terbuka; rentan brute force dan konfigurasi trust yang longgar.',
    advice: 'Ikat ke localhost, gunakan pg_hba.conf ketat, dan kata sandi kuat.',
  ),
  5672: PortSecurity(
    risk: PortRisk.high,
    title: 'AMQP / RabbitMQ dengan Akun Bawaan',
    issue: 'AMQP/RabbitMQ terbuka; akun bawaan guest/guest berbahaya bila diaktifkan.',
    advice: 'Hapus akun guest, aktifkan autentikasi kuat, dan batasi akses.',
  ),
  5900: PortSecurity(
    risk: PortRisk.critical,
    title: 'VNC Terbuka Tanpa Enkripsi Kuat',
    issue:
        'VNC sering kali hanya dilindungi kata sandi lemah atau tanpa kata '
        'sandi sama sekali, serta tidak terenkripsi.',
    advice: 'Matikan VNC terbuka, gunakan kata sandi kuat, dan akses lewat tunnel SSH/VPN.',
  ),
  5901: PortSecurity(
    risk: PortRisk.critical,
    title: 'VNC Display Tambahan Terbuka',
    issue: 'VNC display tambahan memiliki risiko sama seperti port 5900 (kontrol penuh jarak jauh).',
    advice: 'Batasi ke localhost/VPN, gunakan kata sandi kuat, dan enkripsi tunnel.',
  ),
  5984: PortSecurity(
    risk: PortRisk.high,
    title: 'CouchDB Admin Party / Tanpa Autentikasi',
    cves: ['CVE-2017-12635', 'CVE-2017-12636'],
    issue: 'CouchDB terbuka dapat memiliki admin party (tanpa autentikasi) dan membocorkan data.',
    advice: 'Aktifkan admin password dan batasi akses ke jaringan internal.',
  ),
  6379: PortSecurity(
    risk: PortRisk.critical,
    title: 'Redis Tanpa Autentikasi',
    issue:
        'Redis secara bawaan tanpa autentikasi. Penyerang dapat membaca/menulis '
        'data bahkan menulis SSH key atau cron job untuk mengambil alih server.',
    advice: 'Ikat Redis ke localhost, aktifkan requirepass/ACL, dan matikan perintah berbahaya.',
  ),
  7001: PortSecurity(
    risk: PortRisk.critical,
    title: 'Oracle WebLogic Rentan RCE Deserialisasi',
    cves: ['CVE-2019-2725', 'CVE-2020-14882'],
    issue:
        'Oracle WebLogic memiliki riwayat kerentanan deserialisasi RCE yang '
        'sering dieksploitasi.',
    advice: 'Pasang patch Oracle terbaru, batasi akses konsol, dan gunakan WAF.',
  ),
  7547: PortSecurity(
    risk: PortRisk.critical,
    title: 'TR-069 / CWMP Rentan Kendali Botnet',
    cves: ['CVE-2016-10372'],
    issue:
        'TR-069/CWMP pada modem/router sering memakai kredensial bawaan dan '
        'pernah dipakai botnet (Mirai) untuk kendali jarak jauh.',
    advice: 'Nonaktifkan TR-069 dari sisi WAN, perbarui firmware, dan ganti kredensial.',
  ),
  8000: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Server HTTP alternatif sering menjalankan panel admin/pengembangan tanpa TLS.',
    advice: 'Periksa layanan, aktifkan HTTPS, dan batasi akses.',
  ),
  8008: PortSecurity(
    risk: PortRisk.low,
    issue: 'Chromecast/Google Cast mengizinkan siapa pun di LAN mengendalikan perangkat.',
    advice: 'Batasi perangkat ke jaringan tepercaya bila perlu.',
  ),
  8080: PortSecurity(
    risk: PortRisk.medium,
    title: 'Panel Admin HTTP Alternatif Tanpa Enkripsi',
    issue: 'HTTP-alt sering dipakai panel admin/proxy tanpa enkripsi atau dengan kredensial bawaan.',
    advice: 'Ganti kredensial bawaan, aktifkan HTTPS, dan batasi akses.',
  ),
  8291: PortSecurity(
    risk: PortRisk.critical,
    title: 'MikroTik Winbox Terbuka',
    cves: ['CVE-2018-14847'],
    issue:
        'Winbox adalah panel manajemen penuh MikroTik RouterOS. Akses terbuka '
        'rentan terhadap kredensial bawaan/lemah dan pernah dieksploitasi '
        'untuk membaca berkas serta mengambil alih kredensial admin.',
    advice:
        'Batasi port 8291 hanya dari jaringan manajemen, nonaktifkan akses '
        'Winbox dari WAN, ganti kata sandi admin, dan perbarui RouterOS.',
  ),
  8081: PortSecurity(
    risk: PortRisk.medium,
    issue: 'HTTP-alt dapat mengekspos panel manajemen, Jenkins, atau proxy tanpa TLS.',
    advice: 'Perbarui aplikasi, aktifkan autentikasi/TLS, dan batasi akses.',
  ),
  8086: PortSecurity(
    risk: PortRisk.medium,
    issue: 'InfluxDB terbuka dapat membocorkan metrik dan data sensitif.',
    advice: 'Aktifkan autentikasi dan batasi ke jaringan internal.',
  ),
  8200: PortSecurity(
    risk: PortRisk.high,
    title: 'HashiCorp Vault Terbuka',
    issue: 'Vault terbuka membuka akses ke manajemen rahasia; jangan sampai tanpa TLS/terbatas.',
    advice: 'Batasi ke jaringan manajemen, wajibkan TLS, dan gunakan seal yang kuat.',
  ),
  8443: PortSecurity(
    risk: PortRisk.low,
    title: 'Panel Admin HTTPS Alternatif',
    issue: 'HTTPS-alt terenkripsi, tetapi panel admin dengan kredensial bawaan tetap rentan.',
    advice: 'Ganti kredensial bawaan, perbarui aplikasi, dan batasi akses.',
  ),
  8883: PortSecurity(
    risk: PortRisk.low,
    issue: 'MQTT over TLS terenkripsi, tetapi kredensial default masih berisiko.',
    advice: 'Gunakan autentikasi kuat dan matikan akun anonim.',
  ),
  9000: PortSecurity(
    risk: PortRisk.high,
    title: 'Port 9000 (Portainer / PHP-FPM) Terbuka',
    cves: ['CVE-2019-11043'],
    issue: 'Port 9000 sering dipakai Portainer/SonarQube/PHP-FPM; PHP-FPM tanpa batas dapat berujung RCE.',
    advice: 'Batasi port 9000 ke localhost/jaringan internal dan aktifkan autentikasi.',
  ),
  9042: PortSecurity(
    risk: PortRisk.high,
    title: 'Cassandra Tanpa Autentikasi',
    issue: 'Cassandra terbuka secara default tanpa autentikasi dan membocorkan seluruh data.',
    advice: 'Aktifkan autentikasi, batasi listen_address, dan gunakan firewall.',
  ),
  9090: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Prometheus/Cockpit dapat membocorkan metrik atau panel admin tanpa autentikasi kuat.',
    advice: 'Aktifkan autentikasi/TLS dan batasi akses ke jaringan manajemen.',
  ),
  9100: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Printer RAW dapat menerima perintah cetak dari siapa pun di jaringan.',
    advice: 'Batasi akses printer dan nonaktifkan protokol RAW bila tidak dipakai.',
  ),
  9200: PortSecurity(
    risk: PortRisk.high,
    title: 'Elasticsearch Terbuka Tanpa Autentikasi',
    issue: 'Elasticsearch terbuka sering tanpa autentikasi dan membocorkan seluruh indeks data.',
    advice: 'Aktifkan keamanan (X-Pack/autentikasi), TLS, dan batasi akses.',
  ),
  11211: PortSecurity(
    risk: PortRisk.high,
    title: 'Memcached Tanpa Autentikasi',
    issue: 'Memcached tanpa autentikasi dapat membocorkan data dan dipakai untuk DDoS amplification.',
    advice: 'Ikat ke localhost, nonaktifkan UDP, dan batasi akses dengan firewall.',
  ),
  15672: PortSecurity(
    risk: PortRisk.medium,
    issue: 'Panel manajemen RabbitMQ terbuka; akun guest/guest bawaan berbahaya.',
    advice: 'Hapus akun guest dan batasi panel ke jaringan manajemen.',
  ),
  27017: PortSecurity(
    risk: PortRisk.high,
    title: 'MongoDB Terbuka Tanpa Autentikasi',
    issue: 'MongoDB lama terbuka tanpa autentikasi sehingga data dapat dibaca dan dihapus.',
    advice: 'Aktifkan autentikasi, ikat ke localhost, dan batasi akses.',
  ),
  32400: PortSecurity(
    risk: PortRisk.low,
    issue: 'Plex Media Server terbuka; rentan bila tidak diperbarui atau tanpa autentikasi.',
    advice: 'Perbarui Plex, aktifkan autentikasi, dan batasi akses.',
  ),
  5357: PortSecurity(
    risk: PortRisk.low,
    issue: 'Web Services (WSD) membocorkan informasi perangkat/printer di jaringan.',
    advice: 'Batasi WSD ke jaringan lokal atau nonaktifkan bila tidak dipakai.',
  ),
};

/// Potensi celah keamanan untuk sebuah port. Port yang tidak ada di katalog
/// tetap dianggap berisiko rendah karena memperluas permukaan serangan.
PortSecurity securityForPort(int port) {
  final known = kPortSecurity[port];
  if (known != null) return known;
  return PortSecurity(
    risk: PortRisk.low,
    issue:
        'Port TCP $port terbuka dan belum dikenali sebagai layanan standar. '
        'Setiap port terbuka memperluas permukaan serangan.',
    advice:
        'Pastikan layanan yang berjalan memang diperlukan, lalu tutup atau '
        'batasi dengan firewall.',
  );
}
