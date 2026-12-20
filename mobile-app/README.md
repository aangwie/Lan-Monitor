# LAN Monitor — Android

Versi Android dari aplikasi desktop LAN Monitor (Flutter). Aplikasi ini
memantau perangkat yang tersambung ke jaringan lokal (Wi-Fi/router yang sama)
langsung dari ponsel, tanpa perlu login ke admin router.

**Versi 26.12.1 · Dev By Aang Wirawan**

## Fitur

- **Deteksi perangkat otomatis** di subnet lokal: probe TCP ke port umum,
  ICMP ping (bila diizinkan perangkat), probe UDP, NetBIOS Node Status
  (NBNS UDP 137, murni Dart), reverse DNS, dan pembacaan tabel ARP
  (`/proc/net/arp` bila dapat diakses).
- **Identitas perangkat**: IP, MAC (dari ARP/NetBIOS bila tersedia), vendor
  IEEE OUI, hostname, tipe perangkat, dan port terbuka.
- **Pemindaian ulang otomatis** dengan interval pilihan dan hitung mundur.
- **Deteksi perangkat baru** (banner + tanda `BARU`) dan status `Offline`.
- **Filter & pencarian**: Semua, Online, Offline, Baru.
- **Detail perangkat**: ping/probe TCP, salin IP/MAC, hapus dari daftar.
- **Port Scanner & analisis celah keamanan**: preset Cepat, Standar,
  Layanan dan Resiko Tinggi, Kustom, scan UDP penting, banner/versi, latency,
  pengecekan TLS (murni Dart), riwayat per IP, salin peringatan, dan ekspor
  laporan Markdown/HTML.
- **Blokir perangkat otomatis via router ZTE F672Y** (Access Control Wi-Fi)
  melalui HTTP lokal ke gateway router, termasuk buka blokir dan login ulang
  otomatis saat sesi habis.
- **Ekspor CSV** ke folder dokumen aplikasi di penyimpanan Android.
- **Tema gelap/terang** dan tata letak responsif untuk layar ponsel.

## Perbedaan dengan versi Windows

| Fitur | Windows | Android |
|---|---|---|
| Deteksi antarmuka/gateway | PowerShell / ipconfig | `ConnectivityManager` + `LinkProperties` (Kotlin) |
| Status Wi-Fi (SSID/sinyal) | `netsh wlan` | `WifiManager` / `NetworkCapabilities` |
| Host discovery | ICMP + ARP | ICMP (best effort) + probe TCP + ARP `/proc/net/arp` |
| NetBIOS | `nbtstat -A` | Query NBNS UDP 137 murni Dart |
| Pengecekan TLS | PowerShell `SslStream` | `SecureSocket` Dart |
| "Tambal Sekarang" (firewall Windows) | Tersedia | Tidak tersedia (khusus Windows) |
| Lokasi data | `%APPDATA%\LANMonitor` | folder data aplikasi (`filesDir`) |
| Lokasi ekspor | `Dokumen\LAN Monitor` | `Android/data/id.aangwie.lanmonitor/files/Documents` |

Catatan: Android 10+ membatasi akses aplikasi ke tabel ARP, sehingga MAC
perangkat sering tidak diketahui (perangkat dikunci berdasarkan IP). Untuk
sebagian perangkat Windows/Samba, MAC tetap didapat dari balasan NetBIOS.
Fitur blokir otomatis router membutuhkan MAC perangkat.

## Izin Android

- `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE` — pemindaian jaringan
  dan akses web admin router lokal.
- `ACCESS_FINE_LOCATION` / `NEARBY_WIFI_DEVICES` — membaca nama SSID dan sinyal
  Wi-Fi (opsional; bila ditolak aplikasi tetap berjalan).
- `usesCleartextTraffic="true"` — diperlukan untuk HTTP ke gateway router lokal
  (mis. `http://192.168.1.1/`).

## Menjalankan & membangun

```powershell
cd "D:\LARAVEL PROJECT\lanmonitor\mobile-app"
flutter pub get
flutter analyze
flutter test
flutter run -d android            # butuh perangkat/emulator terhubung
```

Build rilis 3 arsitektur (armeabi-v7a / arm64-v8a / x86_64):

```powershell
flutter build apk --release --split-per-abi
# hasil:
#   build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk  (versi 7 / 32-bit)
#   build\app\outputs\flutter-apk\app-arm64-v8a-release.apk    (versi 8 / 64-bit)
#   build\app\outputs\flutter-apk\app-x86_64-release.apk       (x64 / emulator)
```

Atau satu perintah untuk build + menyalin ke `..\dist\android` + checksum:

```powershell
powershell -ExecutionPolicy Bypass -File tool\build_android_release.ps1
```

APK rilis ditandatangani dengan keystore self-signed lokal
(`android/app/lanmonitor-release.jks`, konfigurasi di `android/key.properties`,
keduanya tidak di-commit). Bila `key.properties` tidak ada, Gradle memakai
debug signing.

## Struktur tambahan khusus Android

```
lib/main.dart                         Inisialisasi folder data via native bridge
lib/services/native_bridge.dart       MethodChannel ke kode Kotlin
lib/services/netbios_probe.dart       Query NBNS UDP 137 murni Dart
lib/services/dart_tls_inspector.dart  Pengecekan TLS murni Dart
lib/services/lan_scanner.dart         Strategi pemindaian Android
android/app/src/main/kotlin/id/aangwie/lanmonitor/MainActivity.kt
                                      Info jaringan, Wi-Fi, ARP, buka URL, folder data
tool/build_android_release.ps1        Build 3 ABI + checksum
```
