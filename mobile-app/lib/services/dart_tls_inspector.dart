import 'dart:async';
import 'dart:io';

import 'tls_inspector.dart';

/// Pengecekan TLS murni Dart (dipakai di Android karena PowerShell tidak ada).
///
/// Melakukan handshake TLS dan membaca metadata sertifikat. Protokol lama
/// (SSLv3/TLS 1.0/1.1) tidak dapat dipaksa lewat API Dart, sehingga daftar
/// [TlsInfo.legacyProtocols] dibiarkan kosong; masa berlaku sertifikat tetap
/// diperiksa.
class DartTlsInspector implements TlsInspector {
  const DartTlsInspector();

  @override
  Future<TlsInfo?> inspect(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final trimmed = host.trim();
    if (trimmed.isEmpty) return null;

    X509Certificate? cert;
    var badCertificate = false;
    SecureSocket? socket;
    try {
      socket = await SecureSocket.connect(
        trimmed,
        port,
        timeout: timeout,
        onBadCertificate: (certificate) {
          cert = certificate;
          badCertificate = true;
          return true;
        },
      );
      cert ??= socket.peerCertificate;
      final notAfter = cert?.endValidity;
      final expired = notAfter?.toUtc().isBefore(DateTime.now().toUtc());
      return TlsInfo(
        negotiatedProtocol: null,
        certificateExpired: expired,
        certificateTrusted: cert == null ? null : !badCertificate,
        certificatePolicyErrors:
            cert == null ? null : (badCertificate ? 'Certificate error' : 'None'),
        certificateNotAfter: notAfter,
        certificateSubject: cert?.subject,
        certificateIssuer: cert?.issuer,
      );
    } on TimeoutException {
      return const TlsInfo(error: 'Pemeriksaan TLS melewati batas waktu.');
    } on HandshakeException catch (e) {
      return TlsInfo(error: 'Handshake TLS gagal: ${e.message}');
    } on SocketException catch (e) {
      return TlsInfo(error: 'Koneksi TLS gagal: ${e.message}');
    } catch (e) {
      return TlsInfo(error: 'Handshake TLS gagal atau port bukan layanan TLS.');
    } finally {
      socket?.destroy();
    }
  }
}
