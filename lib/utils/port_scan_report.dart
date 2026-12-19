import '../models/port_scan_history.dart';
import '../services/port_scan_service.dart';
import 'formatters.dart';

/// Teks ringkas untuk tombol "Salin Hasil".
String buildPortScanClipboardText(
  PortScanResult result, {
  String? deviceName,
  PortScanDiff? diff,
}) {
  final buffer = StringBuffer()
    ..writeln('PORT SCANNER — LAN MONITOR')
    ..writeln('Host: ${result.host}')
    ..writeln(
      'Waktu: ${formatDateTime(result.finishedAt)} '
      '(${(result.finishedAt.difference(result.startedAt).inMilliseconds / 1000).toStringAsFixed(1)} dtk)',
    )
    ..writeln(
      'Port diperiksa: ${result.scannedCount}'
      '${result.cancelled ? ' (dihentikan lebih awal dari ${result.totalCount})' : ''}',
    )
    ..writeln('Port terbuka: ${result.confirmedOpenCount}')
    ..writeln('Potensi celah: ${result.potentialVulnerabilities.length}');

  if (result.findings.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('PORT TERBUKA');
    for (final f in result.findings) {
      final tech = <String>[
        'Port ${f.port}/${f.protocolLabel}',
        f.service,
        'Status: ${f.statusLabel}',
        if (f.banner != null) 'Banner/Versi: ${f.banner}',
        if (f.latencyMs != null) 'Latency: ${f.latencyMs} ms',
        if (_tlsSummary(f) != null) 'TLS: ${_tlsSummary(f)}',
      ];
      buffer.writeln('- ${tech.join(' · ')}');
    }
  }

  final vulns = result.potentialVulnerabilities;
  if (vulns.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('POTENSI CELAH KEAMANAN');
    for (final f in vulns) {
      buffer
        ..writeln('- [${f.security.risk.label}] ${f.title} '
            '(Port ${f.port}/${f.protocolLabel} · ${f.service})')
        ..writeln('  Dampak: ${f.security.issue}')
        ..writeln('  Saran: ${f.security.advice}');
      if (f.security.cves.isNotEmpty) {
        buffer.writeln('  Referensi CVE: ${f.security.cves.join(', ')}');
      }
    }
  }

  if (diff != null && !diff.isEmpty) {
    buffer
      ..writeln()
      ..writeln('PERUBAHAN SEJAK PEMINDAIAN TERAKHIR');
    for (final f in diff.newOpen) {
      buffer.writeln('- Baru Terbuka: Port ${f.port}/${f.protocolLabel} (${f.service})');
    }
    for (final c in diff.nowClosed) {
      buffer.writeln(
        '- Sudah Ditutup: Port ${c.finding.port}/${c.finding.protocolLabel} '
        '(${c.finding.service})',
      );
    }
  }
  return buffer.toString();
}

/// Pesan peringatan ringkas siap kirim ke WhatsApp pemilik perangkat.
String buildWarningMessage(
  PortScanResult result, {
  String? deviceName,
  PortScanDiff? diff,
}) {
  final highest = result.highestRisk;
  final vulns = result.potentialVulnerabilities;
  final name = (deviceName == null || deviceName.trim().isEmpty)
      ? result.host
      : deviceName.trim();
  final buffer = StringBuffer()
    ..writeln('⚠️ *PERINGATAN KEAMANAN JARINGAN*')
    ..writeln('Perangkat: $name (${result.host})')
    ..writeln('Waktu cek: ${formatDateTime(result.finishedAt)}')
    ..writeln('Risiko tertinggi: ${highest?.label ?? 'Aman'}')
    ..writeln('Port terbuka: ${result.confirmedOpenCount}');

  if (vulns.isEmpty) {
    buffer
      ..writeln()
      ..writeln(
        'Tidak ditemukan potensi celah berisiko sedang ke atas, namun tetap '
        'disarankan menjaga perangkat tetap diperbarui.',
      );
  } else {
    buffer
      ..writeln()
      ..writeln('*${vulns.length} potensi celah perlu ditindaklanjuti:*');
    for (var i = 0; i < vulns.length; i++) {
      final f = vulns[i];
      buffer
        ..writeln(
          '${i + 1}. *Port ${f.port}/${f.protocolLabel} · ${f.service}* '
          '(${f.security.risk.label})',
        )
        ..writeln('   ${f.title}')
        ..writeln('   Dampak: ${_shorten(f.security.issue, 180)}')
        ..writeln('   Saran: ${_shorten(f.security.advice, 180)}');
      if (f.security.cves.isNotEmpty) {
        buffer.writeln('   CVE: ${f.security.cves.join(', ')}');
      }
    }
  }

  if (diff != null && !diff.isEmpty) {
    buffer.writeln();
    if (diff.newOpen.isNotEmpty) {
      buffer.writeln(
        '🆕 Baru Terbuka: ${diff.newOpen.map((f) => '${f.port}/${f.protocolLabel}').join(', ')}',
      );
    }
    if (diff.nowClosed.isNotEmpty) {
      buffer.writeln(
        '✅ Sudah Ditutup: ${diff.nowClosed.map((c) => '${c.finding.port}/${c.finding.protocolLabel}').join(', ')}',
      );
    }
  }

  buffer
    ..writeln()
    ..writeln(
      'Mohon segera menutup port/hardening perangkat. Balas pesan ini bila '
      'perlu bantuan teknis.',
    )
    ..writeln('— LAN Monitor');
  return buffer.toString();
}

/// Laporan Markdown lengkap.
String buildMarkdownReport(
  PortScanResult result, {
  String? deviceName,
  PortScanDiff? diff,
}) {
  final buffer = StringBuffer()
    ..writeln('# Laporan Port Scanner — LAN Monitor')
    ..writeln()
    ..writeln('- **Host:** `${result.host}`')
    ..writeln(
      '- **Perangkat:** ${(deviceName == null || deviceName.trim().isEmpty) ? '-' : deviceName.trim()}',
    )
    ..writeln('- **Waktu:** ${formatDateTime(result.finishedAt)}')
    ..writeln(
      '- **Durasi:** ${(result.finishedAt.difference(result.startedAt).inMilliseconds / 1000).toStringAsFixed(1)} dtk',
    )
    ..writeln(
      '- **Port diperiksa:** ${result.scannedCount}/${result.totalCount}'
      '${result.cancelled ? ' (dihentikan lebih awal)' : ''}',
    )
    ..writeln('- **Port terkonfirmasi terbuka/merespons:** ${result.confirmedOpenCount}')
    ..writeln('- **Potensi celah:** ${result.potentialVulnerabilities.length}')
    ..writeln('- **Risiko tertinggi:** ${result.highestRisk?.label ?? 'Aman'}');

  buffer
    ..writeln()
    ..writeln('## Port Terbuka & Hasil UDP')
    ..writeln();
  if (result.findings.isEmpty) {
    buffer.writeln('_Tidak ada port terbuka yang terdeteksi._');
  } else {
    buffer
      ..writeln('| Port | Layanan | Protokol | Status | Banner/Versi | Latency (ms) | TLS |')
      ..writeln('| --- | --- | --- | --- | --- | --- | --- |');
    for (final f in result.findings) {
      buffer.writeln(
        '| ${f.port} | ${_md(f.service)} | ${f.protocolLabel} | ${_md(f.statusLabel)} '
        '| ${_md(f.banner ?? '-')} | ${f.latencyMs ?? '-'} | ${_md(_tlsSummary(f) ?? '-')} |',
      );
    }
  }

  buffer
    ..writeln()
    ..writeln('## Potensi Celah Keamanan')
    ..writeln();
  final vulns = result.potentialVulnerabilities;
  if (vulns.isEmpty) {
    buffer.writeln('_Tidak ada potensi celah berisiko sedang ke atas._');
  } else {
    for (final f in vulns) {
      buffer
        ..writeln('### ${_md(f.title)} — Risiko ${f.security.risk.label}')
        ..writeln()
        ..writeln('- **Port:** ${f.port}/${f.protocolLabel} (${_md(f.service)})')
        ..writeln('- **Dampak Risiko:** ${_md(f.security.issue)}')
        ..writeln(
          '- **Referensi CVE:** ${f.security.cves.isEmpty ? '-' : f.security.cves.join(', ')}',
        )
        ..writeln('- **Saran Perbaikan:** ${_md(f.security.advice)}')
        ..writeln();
    }
  }

  if (diff != null && !diff.isEmpty) {
    buffer
      ..writeln('## Perubahan Sejak Pemindaian Terakhir')
      ..writeln();
    if (diff.previousFinishedAt != null) {
      buffer.writeln(
        'Dibandingkan dengan pemindaian ${formatDateTime(diff.previousFinishedAt!)}.',
      );
      buffer.writeln();
    }
    for (final f in diff.newOpen) {
      buffer.writeln('- **Baru Terbuka:** ${f.port}/${f.protocolLabel} — ${_md(f.service)}');
    }
    for (final c in diff.nowClosed) {
      buffer.writeln(
        '- **Sudah Ditutup:** ${c.finding.port}/${c.finding.protocolLabel} — '
        '${_md(c.finding.service)} (sebelumnya risiko ${c.previousRisk.label})',
      );
    }
    buffer.writeln();
  }

  buffer.writeln(
    '> Gunakan pemindaian port hanya pada perangkat/jaringan yang Anda miliki '
    'atau berwenang mengelolanya. Hasil adalah perkiraan risiko, bukan bukti '
    'pasti adanya kerentanan.',
  );
  return buffer.toString();
}

/// Laporan HTML mandiri (tanpa aset eksternal).
String buildHtmlReport(
  PortScanResult result, {
  String? deviceName,
  PortScanDiff? diff,
}) {
  final title = 'Laporan Port Scanner — ${result.host}';
  final buffer = StringBuffer()
    ..writeln('<!DOCTYPE html>')
    ..writeln('<html lang="id">')
    ..writeln('<head>')
    ..writeln('<meta charset="utf-8">')
    ..writeln('<title>${_html(title)}</title>')
    ..writeln('<style>')
    ..writeln(
      'body{font-family:Segoe UI,Arial,sans-serif;background:#0f172a;color:#e2e8f0;'
      'margin:0;padding:28px;line-height:1.5}'
      'main{max-width:980px;margin:0 auto}h1{font-size:24px;margin:0 0 4px}'
      'h2{font-size:17px;margin:26px 0 10px;color:#5eead4}'
      'h3{font-size:15px;margin:0 0 6px}'
      '.meta{color:#94a3b8;font-size:13px;margin-bottom:16px}'
      '.cards{display:flex;flex-wrap:wrap;gap:10px;margin:14px 0}'
      '.card{background:#1e293b;border:1px solid #334155;border-radius:10px;padding:10px 14px;min-width:140px}'
      '.card b{display:block;font-size:20px;color:#f8fafc}'
      'table{width:100%;border-collapse:collapse;font-size:13px}'
      'th,td{border:1px solid #334155;padding:7px 9px;text-align:left;vertical-align:top}'
      'th{background:#1e293b;color:#cbd5e1}'
      '.vuln{background:#1e293b;border:1px solid #334155;border-left:4px solid #f59e0b;'
      'border-radius:10px;padding:12px 14px;margin:10px 0}'
      '.critical{border-left-color:#ef4444}.high{border-left-color:#f97316}'
      '.medium{border-left-color:#f59e0b}.low{border-left-color:#22c55e}'
      '.badge{display:inline-block;font-size:11px;font-weight:700;padding:2px 8px;'
      'border-radius:999px;background:#334155;margin-left:6px}'
      '.label{font-size:11px;text-transform:uppercase;letter-spacing:.06em;color:#94a3b8;margin-top:8px}'
      '.cve{font-family:Consolas,monospace;font-size:12px;color:#fca5a5}'
      '.new{color:#34d399;font-weight:700}.closed{color:#94a3b8;font-weight:700}'
      'footer{margin-top:24px;color:#94a3b8;font-size:12px}'
      '</style>')
    ..writeln('</head>')
    ..writeln('<body><main>')
    ..writeln('<h1>Laporan Port Scanner — LAN Monitor</h1>')
    ..writeln(
      '<div class="meta">Host: <b>${_html(result.host)}</b> · '
      'Perangkat: ${_html((deviceName == null || deviceName.trim().isEmpty) ? '-' : deviceName.trim())} · '
      'Waktu: ${_html(formatDateTime(result.finishedAt))} · '
      'Durasi: ${(result.finishedAt.difference(result.startedAt).inMilliseconds / 1000).toStringAsFixed(1)} dtk'
      '${result.cancelled ? ' · dihentikan lebih awal' : ''}</div>',
    )
    ..writeln('<div class="cards">')
    ..writeln('<div class="card">Port Diperiksa<b>${result.scannedCount}</b></div>')
    ..writeln('<div class="card">Port Terbuka<b>${result.confirmedOpenCount}</b></div>')
    ..writeln(
      '<div class="card">Potensi Celah<b>${result.potentialVulnerabilities.length}</b></div>',
    )
    ..writeln(
      '<div class="card">Risiko Tertinggi<b>${_html(result.highestRisk?.label ?? 'Aman')}</b></div>',
    )
    ..writeln('</div>');

  buffer.writeln('<h2>Port Terbuka &amp; Hasil UDP</h2>');
  if (result.findings.isEmpty) {
    buffer.writeln('<p>Tidak ada port terbuka yang terdeteksi.</p>');
  } else {
    buffer
      ..writeln('<table><thead><tr>')
      ..writeln(
        '<th>Port</th><th>Nama Layanan</th><th>Status</th><th>Protokol</th>'
        '<th>Banner/Versi</th><th>Latency (ms)</th><th>TLS</th>',
      )
      ..writeln('</tr></thead><tbody>');
    for (final f in result.findings) {
      buffer.writeln(
        '<tr><td>${f.port}</td><td>${_html(f.service)}</td>'
        '<td>${_html(f.statusLabel)}</td><td>${f.protocolLabel}</td>'
        '<td>${_html(f.banner ?? '-')}</td><td>${f.latencyMs ?? '-'}</td>'
        '<td>${_html(_tlsSummary(f) ?? '-')}</td></tr>',
      );
    }
    buffer.writeln('</tbody></table>');
  }

  buffer.writeln('<h2>Potensi Celah Keamanan</h2>');
  final vulns = result.potentialVulnerabilities;
  if (vulns.isEmpty) {
    buffer.writeln('<p>Tidak ada potensi celah berisiko sedang ke atas.</p>');
  } else {
    for (final f in vulns) {
      final riskClass = f.security.risk.name;
      buffer
        ..writeln('<div class="vuln $riskClass">')
        ..writeln(
          '<h3>${_html(f.title)} <span class="badge">Risiko ${_html(f.security.risk.label)}</span></h3>',
        )
        ..writeln(
          '<div class="meta">Port ${f.port}/${f.protocolLabel} · ${_html(f.service)}</div>',
        )
        ..writeln('<div class="label">Dampak Risiko</div>')
        ..writeln('<div>${_html(f.security.issue)}</div>');
      if (f.security.cves.isNotEmpty) {
        buffer
          ..writeln('<div class="label">Referensi CVE</div>')
          ..writeln(
            '<div class="cve">${_html(f.security.cves.join(', '))}</div>',
          );
      }
      buffer
        ..writeln('<div class="label">Saran Perbaikan</div>')
        ..writeln('<div>${_html(f.security.advice)}</div>')
        ..writeln('</div>');
    }
  }

  if (diff != null && !diff.isEmpty) {
    buffer.writeln('<h2>Perubahan Sejak Pemindaian Terakhir</h2><ul>');
    for (final f in diff.newOpen) {
      buffer.writeln(
        '<li><span class="new">Baru Terbuka:</span> ${f.port}/${f.protocolLabel} — ${_html(f.service)}</li>',
      );
    }
    for (final c in diff.nowClosed) {
      buffer.writeln(
        '<li><span class="closed">Sudah Ditutup:</span> ${c.finding.port}/${c.finding.protocolLabel} — '
        '${_html(c.finding.service)} (sebelumnya risiko ${c.previousRisk.label})</li>',
      );
    }
    buffer.writeln('</ul>');
  }

  buffer
    ..writeln(
      '<footer>Gunakan pemindaian port hanya pada perangkat/jaringan yang Anda '
      'miliki atau berwenang mengelolanya. Hasil adalah perkiraan risiko, '
      'bukan bukti pasti adanya kerentanan.</footer>',
    )
    ..writeln('</main></body></html>');
  return buffer.toString();
}

String? _tlsSummary(OpenPortFinding finding) {
  final tls = finding.tls;
  if (tls == null) return null;
  final parts = <String>[];
  if (tls.negotiatedProtocol != null) {
    parts.add('Negosiasi ${tls.negotiatedProtocol}');
  }
  if (tls.certificateExpired != null || tls.certificateNotAfter != null) {
    final until = tls.certificateNotAfter == null
        ? ''
        : ' s/d ${formatDateTime(tls.certificateNotAfter!.toLocal())}';
    parts.add('Sertifikat ${tls.certificateStatusLabel}$until');
  }
  if (tls.hasLegacyProtocol) {
    parts.add('Protokol lama diterima: ${tls.legacyProtocols.join(', ')}');
  }
  if (tls.error != null) {
    parts.add('Pemeriksaan gagal: ${_shorten(tls.error!, 120)}');
  }
  return parts.isEmpty ? null : parts.join(' · ');
}

String _shorten(String value, int max) {
  final singleLine = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (singleLine.length <= max) return singleLine;
  return '${singleLine.substring(0, max - 3)}...';
}

String _md(String value) =>
    value.replaceAll('\r', ' ').replaceAll('\n', ' ').replaceAll('|', '\\|');

String _html(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
