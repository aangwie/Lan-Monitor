import 'platform_shell.dart';

/// Hasil pengecekan TLS ringan pada satu port HTTPS.
class TlsInfo {
  const TlsInfo({
    this.legacyProtocols = const [],
    this.negotiatedProtocol,
    this.certificateExpired,
    this.certificateTrusted,
    this.certificatePolicyErrors,
    this.certificateNotAfter,
    this.certificateSubject,
    this.certificateIssuer,
    this.error,
  });

  /// Protokol lama yang masih diterima server, mis. `['TLS 1.0', 'TLS 1.1']`.
  final List<String> legacyProtocols;

  /// Protokol yang dinegosiasikan pada handshake bawaan (TLS modern).
  final String? negotiatedProtocol;

  /// `true` bila sertifikat sudah melewati masa berlaku, `null` bila tidak diketahui.
  final bool? certificateExpired;

  /// `true` bila rantai sertifikat dan nama host valid tanpa error.
  final bool? certificateTrusted;

  final String? certificatePolicyErrors;
  final DateTime? certificateNotAfter;
  final String? certificateSubject;
  final String? certificateIssuer;

  /// Pesan bila handshake/pemeriksaan gagal (mis. port bukan TLS).
  final String? error;

  bool get hasLegacyProtocol => legacyProtocols.isNotEmpty;

  bool get hasWeakConfiguration =>
      hasLegacyProtocol || certificateExpired == true;

  String get certificateStatusLabel {
    if (certificateExpired == true) return 'Kedaluwarsa';
    if (certificateExpired == false) return 'Valid';
    return 'Tidak diketahui';
  }

  Map<String, dynamic> toJson() => {
        'legacyProtocols': legacyProtocols,
        if (negotiatedProtocol != null) 'negotiatedProtocol': negotiatedProtocol,
        if (certificateExpired != null) 'certificateExpired': certificateExpired,
        if (certificateTrusted != null) 'certificateTrusted': certificateTrusted,
        if (certificatePolicyErrors != null)
          'certificatePolicyErrors': certificatePolicyErrors,
        if (certificateNotAfter != null)
          'certificateNotAfter': certificateNotAfter!.toIso8601String(),
        if (certificateSubject != null) 'certificateSubject': certificateSubject,
        if (certificateIssuer != null) 'certificateIssuer': certificateIssuer,
        if (error != null) 'error': error,
      };

  factory TlsInfo.fromJson(Map<String, dynamic> json) => TlsInfo(
        legacyProtocols: [
          for (final item in (json['legacyProtocols'] as List? ?? const []))
            if (item is String) item,
        ],
        negotiatedProtocol: json['negotiatedProtocol'] as String?,
        certificateExpired: json['certificateExpired'] as bool?,
        certificateTrusted: json['certificateTrusted'] as bool?,
        certificatePolicyErrors: json['certificatePolicyErrors'] as String?,
        certificateNotAfter: DateTime.tryParse(
          json['certificateNotAfter'] as String? ?? '',
        ),
        certificateSubject: json['certificateSubject'] as String?,
        certificateIssuer: json['certificateIssuer'] as String?,
        error: json['error'] as String?,
      );
}

/// Abstraksi pengecekan TLS agar mudah diganti saat pengujian.
abstract class TlsInspector {
  Future<TlsInfo?> inspect(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  });
}

/// Tidak melakukan pengecekan TLS (dipakai bila scanner bukan scanner nyata).
class DisabledTlsInspector implements TlsInspector {
  const DisabledTlsInspector();

  @override
  Future<TlsInfo?> inspect(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  }) async =>
      null;
}

/// Pengecekan TLS ringan memakai PowerShell + `System.Net.Security.SslStream`.
///
/// Hanya melakukan handshake dan membaca metadata sertifikat; tidak mengirim
/// data aplikasi apa pun ke server.
class PowerShellTlsInspector implements TlsInspector {
  const PowerShellTlsInspector({this.runner = const SystemProcessRunner()});

  final ProcessRunner runner;

  @override
  Future<TlsInfo?> inspect(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final trimmed = host.trim();
    if (trimmed.isEmpty) return null;
    final safeHost = trimmed.replaceAll("'", "''");
    final script = _scriptTemplate
        .replaceAll('__HOST__', safeHost)
        .replaceAll('__PORT__', '$port');
    final result = await runner.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        script,
      ],
      timeout: timeout,
    );
    return parseOutput(result);
  }

  /// Mem-parsing keluaran skrip [PowerShellTlsInspector] (terpisah agar
  /// mudah diuji tanpa menjalankan proses).
  static TlsInfo? parseOutput(ShellResult result) {
    final output = '${result.stdout}\n${result.stderr}';
    final legacy = <String>[];
    String? negotiated;
    DateTime? notAfter;
    String? policyErrors;
    String? subject;
    String? issuer;
    String? error;
    var sawDefault = false;

    for (final rawLine in output.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('LEGACY|')) {
        final parts = line.split('|');
        if (parts.length >= 3 && parts[2].toLowerCase() == 'true') {
          legacy.add(parts[1]);
        }
      } else if (line.startsWith('DEFAULT|')) {
        final parts = line.split('|');
        if (parts.length < 6) continue;
        sawDefault = true;
        negotiated = _protocolLabel(parts[1]);
        notAfter = DateTime.tryParse(parts[2]);
        policyErrors = parts[3].trim();
        subject = parts[4].trim().isEmpty ? null : parts[4].trim();
        issuer = parts[5].trim().isEmpty ? null : parts[5].trim();
      } else if (line.startsWith('ERROR|')) {
        final message = line.substring('ERROR|'.length).trim();
        if (message.isNotEmpty) error = message;
      }
    }

    if (!sawDefault && legacy.isEmpty) {
      if (result.exitCode == -1) {
        return const TlsInfo(error: 'Pemeriksaan TLS melewati batas waktu.');
      }
      if (error == null) {
        final detail = result.stderr.trim();
        error = detail.isNotEmpty
            ? detail
            : 'Handshake TLS gagal atau port bukan layanan TLS.';
      }
      return TlsInfo(error: error);
    }

    final expired = notAfter?.toUtc().isBefore(DateTime.now().toUtc());
    bool? trusted;
    if (policyErrors != null) {
      trusted = policyErrors.toLowerCase() == 'none';
    }

    return TlsInfo(
      legacyProtocols: List.unmodifiable(legacy),
      negotiatedProtocol: negotiated,
      certificateExpired: expired,
      certificateTrusted: trusted,
      certificatePolicyErrors: policyErrors,
      certificateNotAfter: notAfter,
      certificateSubject: subject,
      certificateIssuer: issuer,
      error: error,
    );
  }

  static String _protocolLabel(String raw) {
    switch (raw.trim()) {
      case 'Ssl3':
        return 'SSLv3';
      case 'Tls':
        return 'TLS 1.0';
      case 'Tls11':
        return 'TLS 1.1';
      case 'Tls12':
        return 'TLS 1.2';
      case 'Tls13':
        return 'TLS 1.3';
      case 'None':
      case '':
        return 'TLS (default)';
      default:
        return raw.trim();
    }
  }
}

const String _scriptTemplate = r'''
Add-Type -AssemblyName System
$code = @'
using System;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography.X509Certificates;
using System.Text;

public static class LanMonitorTlsProbe {
  public static string Run(string hostName, int port) {
    var sb = new StringBuilder();
    try {
      using (var client = new TcpClient()) {
        var ar = client.BeginConnect(hostName, port, null, null);
        if (!ar.AsyncWaitHandle.WaitOne(800)) {
          sb.AppendLine("ERROR|connect-timeout");
        } else {
          client.EndConnect(ar);
          string policy = "None";
          string notAfter = "";
          string subject = "";
          string issuer = "";
          using (var ssl = new SslStream(client.GetStream(), false, (s, c, ch, e) => {
            policy = e == SslPolicyErrors.None ? "None" : e.ToString();
            try {
              var x = new X509Certificate2(c);
              notAfter = x.NotAfter.ToUniversalTime().ToString("o");
              subject = (x.Subject ?? "").Replace('|', '/');
              issuer = (x.Issuer ?? "").Replace('|', '/');
            } catch {}
            return true;
          })) {
            var ar2 = ssl.BeginAuthenticateAsClient(hostName, null, (SslProtocols)0, false, null, null);
            if (!ar2.AsyncWaitHandle.WaitOne(2500)) {
              sb.AppendLine("ERROR|handshake-timeout");
            } else {
              ssl.EndAuthenticateAsClient(ar2);
              sb.AppendLine(string.Format("DEFAULT|{0}|{1}|{2}|{3}|{4}", ssl.SslProtocol, notAfter, policy, subject, issuer));
            }
          }
        }
      }
    } catch (Exception ex) {
      sb.AppendLine("ERROR|" + (ex.Message ?? "").Replace('|', ' ').Replace('\r', ' ').Replace('\n', ' '));
    }

    var protos = new[] { SslProtocols.Ssl3, SslProtocols.Tls, SslProtocols.Tls11 };
    var names = new[] { "SSLv3", "TLS 1.0", "TLS 1.1" };
    for (int i = 0; i < protos.Length; i++) {
      bool ok = false;
      try {
        using (var client = new TcpClient()) {
          var ar = client.BeginConnect(hostName, port, null, null);
          if (ar.AsyncWaitHandle.WaitOne(800)) {
            client.EndConnect(ar);
            using (var ssl = new SslStream(client.GetStream(), false, (s, c, ch, e) => true)) {
              var ar2 = ssl.BeginAuthenticateAsClient(hostName, null, protos[i], false, null, null);
              if (ar2.AsyncWaitHandle.WaitOne(900)) {
                ssl.EndAuthenticateAsClient(ar2);
                ok = true;
              }
            }
          }
        }
      } catch {
        ok = false;
      }
      sb.AppendLine(string.Format("LEGACY|{0}|{1}", names[i], ok ? "True" : "False"));
    }
    return sb.ToString();
  }
}
'@
Add-Type -TypeDefinition $code -ReferencedAssemblies System
$hostName = '__HOST__'
$port = __PORT__
Write-Output ([LanMonitorTlsProbe]::Run($hostName, $port))
''';
