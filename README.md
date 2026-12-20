# LAN Monitor

Aplikasi desktop Windows berbasis Flutter untuk memonitoring perangkat apa saja
yang tersambung ke jaringan lokal (router) yang sama dengan komputer ini —
tanpa perlu login ke admin router. Login admin router (ZTE F672Y) hanya
diperlukan bila Anda ingin memakai fitur blokir perangkat otomatis.

![Flutter](https://img.shields.io/badge/Flutter-3.50+-02569B?logo=flutter)
![Platform](https://img.shields.io/badge/Platform-Windows-0078D6?logo=windows)
![Versi](https://img.shields.io/badge/Versi-26.12.1-2DD4BF)

**Versi 26.12.1 · Dev By Aang Wirawan**

## Fitur

- **Port Scanner & analisis celah keamanan**: tombol **Port Scan** di bilah
  atas (atau **Scan Port** di detail perangkat) membuka pemindai port khusus.
  Pilih host/perangkat, lalu pilih cakupan port: **Cepat** (85 port umum &
  penting), **Standar** (1–1024), **Layanan dan Resiko Tinggi** (3389 RDP,
  5900 VNC, 8080/8443 panel web/CCTV, 8291 Winbox, 3306 MySQL, 5432
  PostgreSQL, 1433 MSSQL, 6379 Redis, 5000 UPnP/NAS, 1883 MQTT, 554 RTSP),
  atau **Kustom** (mis. `22,80,443,8000-8010`). Opsi **Scan UDP Penting**
  memeriksa UDP 53/137/161/1900 dengan status *Merespons* / *Tidak ada
  respons (terbuka/terfilter)*. Untuk port TCP terbuka, scanner mengambil
  **banner/versi** ringan (header `Server` HTTP, SSH/FTP/Telnet, MySQL, Redis)
  dan **latency (ms)**, serta memeriksa **TLS** pada port HTTPS (deteksi
  protokol lama SSLv3/TLS 1.0/1.1 dan status sertifikat valid/kedaluwarsa).
  Hasil dipisah menjadi kartu **Port Terbuka** (data teknis: port, layanan,
  status, protokol, banner/versi, latency) dan **Potensi Celah Keamanan**
  (judul & tingkat risiko, dampak, referensi CVE, saran perbaikan, tombol
  **Salin Perintah** PowerShell). Pada hasil juga tersedia **Salin Pesan
  Peringatan** (siap WhatsApp), **Ekspor Laporan** (Markdown/HTML), tombol
  **Stop Scan** yang menghentikan pemindaian di layer scanner, serta riwayat
  per IP dengan penanda **Baru Terbuka** / **Sudah Ditutup**. **Tambal
  Sekarang** (firewall, SMBv1, SMB signing, NetBIOS) hanya muncul bila target
  adalah IP komputer ini; dijalankan via PowerShell dengan konfirmasi, UAC,
  backup aturan firewall, dan skrip rollback.
- **Deteksi perangkat otomatis** di subnet lokal: ARP, ICMP ping, probe UDP,
  NetBIOS (`nbtstat`), reverse DNS, dan pemindaian port TCP umum.
- **Identitas perangkat**: alamat IP, MAC, vendor (berdasarkan IEEE OUI),
  hostname, tipe perangkat (router, komputer, ponsel, tablet, printer, kamera
  IP, NAS, TV, konsol, IoT), serta daftar port terbuka dan nama layanannya.
- **Pemindaian ulang otomatis** dengan interval pilihan (5 dtk – 30 mnt atau
  nonaktif) dan hitung mundur di layar.
- **Deteksi perangkat baru**: banner + tanda `BARU` saat perangkat yang belum
  pernah terlihat bergabung; perangkat yang hilang ditandai `Offline`.
- **Filter & pencarian**: Semua, Online, Offline, Baru; cari berdasarkan nama,
  hostname, IP, MAC, vendor, atau tipe.
- **Detail perangkat**: ping langsung, salin IP/MAC, hapus dari daftar.
- **Blokir perangkat otomatis via router (ZTE F672Y)**: dari dialog detail
  perangkat, masukkan akun admin router lalu klik **Blokir Sekarang** untuk
  menolak perangkat bergabung ke semua SSID Wi-Fi aktif lewat *Access Control*
  router; **Buka Blokir** menghapus aturannya kembali. Dilengkapi status
  koneksi, konfirmasi, dan login ulang otomatis saat sesi router habis.
- **Panduan manual tetap tersedia**: salin MAC perangkat dan buka halaman
  admin router (gateway) di browser, lengkap dengan langkah pengaturan MAC
  filter / Access Control untuk router mana pun.
- **Pengaturan**: interval scan, batas waktu ping, pemindaian port, NetBIOS,
  reverse DNS, notifikasi perangkat baru, subnet manual (override), hapus
  perangkat offline, dan reset semua data.
- **Multi-antarmuka / multi-jaringan**: perangkat dipisah per subnet (tailnet
  Tailscale tidak diutamakan; Wi-Fi/LAN dengan gateway dipilih otomatis).
- **Ekspor CSV** (pemisah `;`, kompatibel Excel) ke folder `Dokumen`.
- **Tema gelap/terang** dan tata letak responsif (jendela lebar, sedang, sempit).

## Versi Android

Versi Android tersedia di folder [`mobile-app/`](mobile-app/README.md) (Flutter,
project terpisah dengan paket `id.aangwie.lanmonitor`). Fitur utama seperti
deteksi perangkat, Port Scanner, ekspor CSV, dan blokir otomatis router ZTE
F672Y tetap tersedia; pemindaian memakai probe TCP/ICMP, NetBIOS UDP 137,
reverse DNS, dan `/proc/net/arp` alih-alih PowerShell. Fitur *Tambal Sekarang*
(firewall Windows) hanya ada di versi desktop.

Build rilis 3 arsitektur (APK `armeabi-v7a`, `arm64-v8a`, `x86_64`):

```powershell
cd mobile-app
powershell -ExecutionPolicy Bypass -File tool\build_android_release.ps1
# hasil: dist\android\LANMonitor-26.12.1-{armeabi-v7a,arm64-v8a,x86_64}.apk
#        dist\android\SHA256SUMS.txt
```

## Prasyarat

1. **Flutter SDK** 3.50 atau lebih baru (Dart 3.14+).
2. **Visual Studio 2022** dengan komponen *Desktop development with C++*
   (MSVC v143, Windows SDK, dan CMake). Ini wajib untuk membangun aplikasi
   Windows — cek dengan `flutter doctor`.

## Menjalankan

```powershell
cd "D:\LARAVEL PROJECT\lanmonitor"
flutter pub get
flutter doctor -v          # pastikan "Visual Studio" bertanda centang
flutter run -d windows     # mode debug
```

Membangun versi rilis lengkap (portable ZIP + installer EXE + installer MSI,
tanda tangan digital, dan checksum) dengan satu perintah:

```powershell
# butuh Inno Setup 7 (ISCC.exe) dan WiX Toolset v5 (wix.exe)
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 `
  -Iscc "C:\path\ke\InnoSetup\ISCC.exe" -Wix "C:\path\ke\wix5\wix.exe"
# hasil:
#   dist\LANMonitor-Portable\  + dist\LANMonitor-Portable.zip
#   dist\installer\LANMonitor-Setup-<versi>.exe   (Inno Setup 7)
#   dist\installer\LANMonitor-<versi>-x64.msi     (WiX Toolset v5)
#   dist\SHA256SUMS.txt
```

Cara memasang tool build tanpa hak admin:

```powershell
# Inno Setup 7 (per-pengguna)
innosetup-7.1.1-x64.exe /VERYSILENT /CURRENTUSER /DIR="$env:LOCALAPPDATA\Programs\InnoSetup"
# WiX Toolset v5 (dotnet tool)
dotnet tool install wix --version 5.0.2 --tool-path C:\tools\wix5
wix extension add WixToolset.UI.wixext/5.0.2
```

Atau bangun manual setelah `flutter build windows --release` + menyusun
`dist\LANMonitor-Portable` (lihat `tool\build_release.ps1`):

```powershell
ISCC.exe "--define=AppVersion=26.12.1" installer\windows\LANMonitor.iss
wix.exe build -arch x64 -ext WixToolset.UI.wixext -d Version=26.12.1 ^
  installer\windows\LANMonitor.wxs -o dist\installer\LANMonitor-26.12.1-x64.msi
```

### Versi portable (tanpa installer)

Paket siap pakai tersedia lokal dan di
[GitHub Releases](https://github.com/aangwie/Lan-Monitor/releases):

- Folder: `dist\LANMonitor-Portable\lanmonitor.exe`
- Arsip ZIP: `dist\LANMonitor-Portable.zip` (±13,8 MB)

Ekstrak ZIP ke folder mana pun lalu jalankan `lanmonitor.exe`. Paket ini sudah
menyertakan `flutter_windows.dll`, folder `data\`, serta runtime Visual C++
(`msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`), sehingga tidak perlu
instalasi dan tidak menulis ke folder `Program Files`. Data tetap disimpan di
`%APPDATA%\LANMonitor\`.

### Versi installer (EXE & MSI)

Aset rilis di GitHub Releases:

| Berkas | Format | Keterangan |
|---|---|---|
| `LANMonitor-Setup-26.12.1.exe` | Installer EXE (Inno Setup 7) | Wizard, opsi shortcut Desktop, uninstaller |
| `LANMonitor-26.12.1-x64.msi` | Installer MSI (WiX Toolset v5) | Paket Windows Installer x64, UI `WixUI_InstallDir` |
| `LANMonitor-Portable.zip` | Portable ZIP | Ekstrak lalu jalankan `lanmonitor.exe` |
| `SHA256SUMS.txt` | Checksum SHA-256 | Verifikasi integritas unduhan |

Perilaku kedua installer:

- Default memasang untuk semua pengguna di `C:\Program Files\LAN Monitor`
  (perlu hak Administrator / persetujuan UAC). Installer EXE juga mendukung
  mode per-pengguna tanpa admin lewat `/CURRENTUSER` atau halaman pilihan.
- Menyalin `lanmonitor.exe`, `flutter_windows.dll`, `data\`, runtime VC++,
  `lanmonitor-codesign.cer`, dan `BACA SAYA.txt`; membuat shortcut Start Menu
  bernama **LAN Monitor** (MSI juga membuat shortcut Desktop).
- Uninstall lewat **Settings > Apps** / **Control Panel > Programs**, atau
  `unins000.exe` untuk installer EXE. Data & pengaturan di
  `%APPDATA%\LANMonitor\` **tidak dihapus** saat uninstall.
- Memasang versi baru akan meng-upgrade versi lama (AppId/UpgradeCode tetap).
- Ketiga artefak (aplikasi, installer EXE, installer MSI) ditandatangani
  dengan sertifikat self-signed yang sama (SHA-256 + timestamp DigiCert).

## Pengujian

```powershell
flutter analyze
flutter test
```

- `test/subnet_test.dart` — konversi IP, mask/prefix, rentang scan, CIDR.
- `test/network_parser_test.dart` — parser PowerShell, `ipconfig` (EN/ID),
  `netsh wlan`, tabel ARP, NetBIOS, dan hasil ping.
- `test/mac_vendor_test.dart` — utilitas MAC, OUI vendor, database OUI asset.
- `test/device_classifier_test.dart` — heuristik klasifikasi jenis perangkat.
- `test/lan_scanner_test.dart` — orkestrasi scanner dengan proses palsu.
- `test/monitor_controller_test.dart` — state controller: persistensi, deteksi
  perangkat baru/offline, multi-jaringan, scan otomatis, ekspor CSV, dan sesi
  admin router (login, blokir/buka blokir, login ulang otomatis, penyimpanan
  kredensial).
- `test/widget_test.dart` — widget test layar utama, dialog Port Scanner
  (port terbuka, potensi celah keamanan), dialog detail, panduan blokir
  manual, dialog blokir otomatis router, pengaturan, logo, warna kartu,
  serta footer versi & pembuat.
- `test/crypto_test.dart` — SHA-256, `encodeURIComponent`, dan RSA PKCS#1 v1.5
  (header `Check` web API ZTE).
- `test/port_scan_test.dart` — parser daftar port kustom, katalog risiko port,
  dan layanan `PortScanService` (port terbuka, urutan risiko, pembatalan).
- `test/router_transport_test.dart` — transport HTTP lokal (cookie, header,
  timeout) dengan server loopback.
- `test/zte_router_client_test.dart` — klien web API ZTE F672Y terhadap tiruan
  router (login, token halaman, header `Check`, blokir/buka blokir, rollback,
  sesi kedaluwarsa) tanpa menyentuh jaringan.

### Uji asap (smoke test) ke router asli

`tool/router_smoke.dart` memakai klien yang sama dengan aplikasi untuk
memverifikasi protokol terhadap router sungguhan:

```powershell
# Mode baca saja (tidak mengubah konfigurasi router)
dart run tool\router_smoke.dart 192.168.1.1 user user

# Tambah blokir MAC uji, verifikasi, lalu buka blokir lagi dan pulihkan policy
dart run tool\router_smoke.dart 192.168.1.1 user user --block 02:00:00:00:00:ee
```

Jangan memakai MAC perangkat yang sedang Anda pakai untuk mengakses router.

## Cara kerja deteksi

Semua dilakukan dari sisi komputer ini, tanpa akses admin router:

1. **Pemetaan subnet** — antarmuka aktif dideteksi lewat PowerShell
   `Get-NetIPConfiguration` (fallback `ipconfig`), lalu dipilih yang paling
   mungkin jaringan LAN (punya gateway, privat, Wi-Fi/Ethernet). Rentang scan
   dibatasi maksimal 254 alamat (`/24`).
2. **Sapuan ICMP** — `ping -n 1 -w <timeout>` paralel ke seluruh host dalam
   rentang. Balasan apa pun (termasuk *Destination host unreachable*) menandakan
   host hidup.
3. **Probe UDP** — paket UDP kecil dikirim ke port umum agar ARP entry perangkat
   terisi, lalu **tabel ARP** (`arp -a`) dibaca untuk mendapatkan MAC dan
   perangkat yang tidak menjawab ping.
4. **Identifikasi paralel** — `nbtstat -A` (nama NetBIOS), reverse DNS, lookup
   vendor OUI IEEE (database tertanam `assets/oui.json`, 40 ribu+ entri;
   MAC acak/private dikenali sebagai `MAC Acak / Privat`).
5. **Pemindaian port TCP** — 26 port umum diperiksa paralel; port terbuka
   dipetakan ke nama layanan dan dipakai untuk menebak tipe perangkat.
6. **Penggabungan state** — perangkat dikunci berdasarkan MAC (atau `ip:<ip>`
   bila MAC belum diketahui). `firstSeen` dipertahankan, `lastSeen` dan status
   online diperbarui. Scan pertama untuk sebuah jaringan dijadikan baseline
   sehingga perangkat yang sudah ada tidak langsung ditandai baru.

## Lokasi data

- Data perangkat & pengaturan: `%APPDATA%\LANMonitor\`
  (`devices.json`, `settings.json`).
- Akun admin router: `%APPDATA%\LANMonitor\router.json` (username selalu
  disimpan; kata sandi hanya ditulis bila opsi *Ingat akun & kata sandi*
  dicentang — tanpa enkripsi).
- Riwayat Port Scanner: `%APPDATA%\LANMonitor\port_scan_history.json`
  (snapshot hasil terakhir per IP untuk perbandingan **Baru Terbuka** /
  **Sudah Ditutup**).
- Backup & rollback hardening firewall: `%APPDATA%\LANMonitor\firewall_backup\`
  (backup `.wfw` dari `netsh advfirewall export`, backup konfigurasi SMB/
  NetBIOS, skrip `apply_*.ps1`, dan `rollback_*.ps1`).
- Ekspor CSV: `Dokumen\LAN Monitor\perangkat_<tanggal>.csv`; ekspor laporan
  Port Scanner: `Dokumen\LAN Monitor\laporan_port_<host>_<tanggal>.md/.html`
  (keduanya dapat diubah lewat variabel lingkungan `LANMONITOR_EXPORT_DIR`).

## Blokir perangkat otomatis via router

Pada dialog detail perangkat, klik **Blokir di Router**. Dialog menampilkan
form login admin router (alamat gateway antarmuka yang sedang dipantau,
mis. `http://192.168.1.1/`), status SSID aktif, status blokir perangkat, serta
panduan manual. Setelah terhubung:

- **Blokir Sekarang** menambahkan aturan MAC perangkat ke Access Control
  (`wlan_macfilterrule_lua.lua`) untuk setiap SSID Wi-Fi yang aktif, lalu
  mengubah kebijakan Access Control SSID tersebut menjadi `Ban`
  (`wlan_macfilteraclpolicy_lua.lua`). SSID nonaktif tidak diubah.
- **Buka Blokir** menghapus aturan MAC perangkat dan mengembalikan kebijakan
  SSID menjadi `Disabled` bila tidak ada lagi aturan lain di SSID itu.
- Jika router menolak di tengah jalan, perubahan yang sempat terkirim
  di-rollback (aturan yang baru ditambahkan dihapus lagi) dan status router
  dibaca ulang untuk verifikasi.
- Bila sesi router kedaluwarsa, aplikasi login ulang otomatis satu kali
  memakai kredensial yang sedang dipakai, lalu mengulang operasinya.

Protokol yang dipakai (terverifikasi pada ZTE F672Y):

1. Login: `GET ?_type=loginData&_tag=login_entry` (token sesi), `GET
   ?_type=loginData&_tag=login_token` (token acak), lalu `POST
   ?_type=loginData&_tag=login_entry` dengan `Password =
   SHA-256(password + token)` — kata sandi tidak dikirim apa adanya.
2. Setiap perubahan dikirim lewat `POST ?_type=menuData&_tag=...` dengan
   `_sessionTOKEN` dari halaman `menuView` terbaru, `Referer` halaman menu,
   `X-Requested-With: XMLHttpRequest`, `Origin`, dan header `Check` berisi
   SHA-256 body yang dienkripsi RSA PKCS#1 v1.5 memakai kunci publik dari
   halaman admin router.
3. Pembacaan status memakai `menuData` GET untuk konfigurasi SSID, kebijakan
   Access Control, dan daftar aturan ACL.

Batasan blokir otomatis:

- Hanya untuk router **ZTE F672Y** (web UI ZTE) yang protokolnya sudah
  terverifikasi; router lain tetap bisa memakai panduan manual.
- Hanya mencakup perangkat yang terhubung lewat **Wi-Fi** (Access Control per
  SSID), **bukan** perangkat yang terhubung lewat kabel LAN; filter MAC
  firewall global tidak tersedia di router ini.
- Perangkat dengan **MAC acak/privat** dapat lolos dengan berganti alamat MAC.
- **Komputer ini sendiri dan router/gateway** tidak dapat diblokir dari
  aplikasi (tombol dinonaktifkan dan controller menolak permintaannya).
- Blokir tetap berlaku di router sampai dibuka kembali dari aplikasi (atau
  lewat halaman admin router).

Keamanan kredensial:

- Kredensial hanya dikirim lewat HTTP lokal ke gateway router, tidak pernah
  ke server lain.
- Kata sandi hanya disimpan (di `router.json`, tanpa enkripsi) bila opsi
  *Ingat akun & kata sandi di komputer ini* dicentang. Bila tidak dicentang,
  kata sandi hanya disimpan di memori selama aplikasi berjalan.
- Sesi router diakhiri saat menekan **Putuskan**, berganti antarmuka jaringan,
  atau menutup aplikasi.

Aplikasi sengaja **tidak** memakai teknik ARP spoofing/MITM karena tidak
andal, mudah di-bypass, dan mengganggu kestabilan jaringan.

## Tanda tangan digital

Exe rilis, installer EXE, dan installer MSI ditandatangani dengan sertifikat
*code signing* self-signed (`CN=LAN Monitor (Self-Signed)`) memakai
`signtool.exe` dan timestamp SHA-256. Skrip tanda tangan aplikasi:
`tool/sign_windows.ps1`; build rilis + tanda tangan installer:
`tool/build_release.ps1`. Sertifikat publik:
`windows/certs/lanmonitor-codesign.cer` (juga disalin ke paket portabel dan
folder instalasi `C:\Program Files\LAN Monitor`).

```powershell
# Bangun ulang + tanda tangani aplikasi
flutter build windows --release
powershell -ExecutionPolicy Bypass -File tool\sign_windows.ps1

# Bangun portable ZIP + installer EXE/MSI + tanda tangani + checksum
powershell -ExecutionPolicy Bypass -File tool\build_release.ps1 `
  -Iscc "C:\path\ke\InnoSetup\ISCC.exe" -Wix "C:\path\ke\wix5\wix.exe"
```

Karena sertifikat ini self-signed (gratis), Windows di PC lain akan menganggap
penerbitnya belum dikenal sampai sertifikat publiknya dipercaya:

```powershell
Import-Certificate -FilePath .\windows\certs\lanmonitor-codesign.cer -CertStoreLocation Cert:\CurrentUser\Root
Import-Certificate -FilePath .\windows\certs\lanmonitor-codesign.cer -CertStoreLocation Cert:\CurrentUser\TrustedPublisher
```

Untuk menghilangkan peringatan SmartScreen di semua PC tanpa langkah manual
diperlukan sertifikat code signing komersial (OV/EV) dari CA terpercaya.

## Batasan & catatan

- **Tidak butuh login router**, tetapi konsekuensinya perangkat tidak bisa
  diidentifikasi sempurna: perangkat yang sedang tidur, memakai *AP/client
  isolation*, firewall yang memblokir ping, atau berada di VLAN terpisah
  mungkin tidak terdeteksi atau hanya terdeteksi sebagian.
- Sebagian perangkat memakai **MAC acak** (iOS/Android modern) sehingga vendor
  tidak diketahui; identitasnya bisa berubah sewaktu-waktu.
- Nama perangkat bergantung pada NetBIOS/reverse DNS yang aktif di jaringan.
  Perangkat tanpa keduanya ditampilkan sebagai `Perangkat 192.168.x.x`.
- Aplikasi hanya **mengamati** jaringan dari komputer ini secara pasif, kecuali
  fitur blokir otomatis router yang mengirim perubahan konfigurasi Access
  Control ke gateway router **hanya setelah** Anda memasukkan akun admin
  router dan menekan tombol blokir. Tidak ada data yang dikirim ke internet.
- Pengujian `flutter test` memakai proses/jaringan palsu (`FakeProcessRunner`,
  `FakeRouterClient`), jadi aman dijalankan tanpa jaringan.

## Struktur proyek

```
lib/
  main.dart                     Titik masuk: muat OUI, rakit controller, runApp
  app.dart                      MaterialApp + tema
  models/                       Device, NetworkInterfaceInfo, ScanSettings,
                                RouterSettings, RouterSnapshot, ...
  services/
    platform_shell.dart         Abstraksi menjalankan proses sistem
    network_parser.dart         Parser keluaran PowerShell/ipconfig/netsh/arp/nbtstat
    network_info_service.dart   Deteksi antarmuka & status Wi-Fi
    oui_service.dart            Lookup vendor IEEE OUI
    port_scanner.dart           Koneksi TCP paralel + probe banner & latency
    tls_inspector.dart          Pengecekan TLS ringan (protokol lama & sertifikat)
    udp_port_scanner.dart       Probe UDP penting (DNS/NetBIOS/SNMP/SSDP)
    port_scan_service.dart      Pemindaian port per host + analisis risiko
    port_hardening.dart         Template & eksekusi hardening firewall/SMB/NetBIOS
    device_classifier.dart      Tebakan jenis perangkat
    lan_scanner.dart            Orkestrasi satu kali pemindaian
    storage_service.dart        Persistensi JSON, riwayat scan & ekspor laporan/CSV
    router_transport.dart       Transport HTTP lokal + cookie jar untuk router
    router_client.dart          Klien web API ZTE F672Y (login, ACL, blokir)
  state/monitor_controller.dart State global (ChangeNotifier)
  ui/                           Tema, halaman utama, widget, dialog
  utils/crypto.dart             SHA-256, encodeURIComponent, RSA PKCS#1 v1.5
  utils/port_spec.dart          Parser daftar/rentang port kustom
  utils/port_scan_report.dart   Laporan clipboard/WhatsApp/Markdown/HTML
assets/oui.json                 Database vendor OUI IEEE
assets/images/lan_monitor_logo.jpeg  Logo aplikasi (dari img/LanMonitor.jpeg)
tool/build_oui.dart             Skrip pembangkit assets/oui.json
tool/router_smoke.dart          Uji asap klien router ke router asli
tool/sign_windows.ps1           Tanda tangan digital exe rilis
tool/build_release.ps1          Build rilis: portable ZIP, installer EXE, MSI, checksum
installer/BACA SAYA.txt         Panduan yang disertakan di paket portable/instalasi
installer/windows/LANMonitor.iss  Skrip installer EXE (Inno Setup 7)
installer/windows/LANMonitor.wxs  Skrip installer MSI (WiX Toolset v5)
test/                           Unit test & widget test
```

## Keamanan & privasi

Tidak ada koneksi keluar ke server pihak ketiga. Semua data tersimpan lokal.
Probe UDP dan ping hanya ditujukan ke alamat dalam subnet yang dipindai.
Koneksi HTTP fitur blokir otomatis hanya menuju gateway router di jaringan
lokal (mis. `http://192.168.1.1/`). Kata sandi router tidak dikirim apa adanya
saat login (di-hash SHA-256 dengan token dari router) dan hanya disimpan ke
`router.json` bila opsi *Ingat akun & kata sandi* dicentang.
