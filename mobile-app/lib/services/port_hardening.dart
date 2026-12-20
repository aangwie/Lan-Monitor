import 'dart:convert';
import 'dart:io';

import 'port_scan_service.dart';
import 'platform_shell.dart';

/// Port yang memiliki template hardening otomatis untuk tombol "Tambal
/// Sekarang". Port lain tetap bisa disalin perintah PowerShell-nya, tetapi
/// tidak ditawarkan perbaikan otomatis.
const Set<int> kHardeningTemplatePorts = {
  21, 22, 23, 53, 80, 135, 137, 138, 139, 161, 443, 445, 554,
  1433, 1883, 1900, 3306, 3389, 5000, 5432, 5900, 6379, 8080,
  8291, 8443, 27017,
};

/// Rencana hardening untuk satu port: daftar perubahan, perintah salin, dan
/// nama aturan firewall yang akan dibuat.
class HardeningPlan {
  const HardeningPlan({
    required this.port,
    required this.protocol,
    required this.title,
    required this.description,
    required this.changes,
    required this.command,
    required this.ruleName,
    this.disablesSmb1 = false,
    this.enforcesSmbSigning = false,
    this.disablesNetbios = false,
  });

  final int port;
  final PortProtocol protocol;
  final String title;
  final String description;
  final List<String> changes;

  /// Skrip PowerShell siap tempel (dijalankan manual sebagai Administrator).
  final String command;

  final String ruleName;
  final bool disablesSmb1;
  final bool enforcesSmbSigning;
  final bool disablesNetbios;

  String get protocolLabel => protocol == PortProtocol.tcp ? 'TCP' : 'UDP';

  bool get hasWindowsHardening =>
      disablesSmb1 || enforcesSmbSigning || disablesNetbios;

  /// `true` bila port ini punya template hardening sehingga boleh ditambal
  /// otomatis lewat tombol "Tambal Sekarang".
  bool get autoFixable => kHardeningTemplatePorts.contains(port);
}

/// Hasil eksekusi "Tambal Sekarang" atau rollback.
class HardeningResult {
  const HardeningResult({
    required this.success,
    required this.message,
    this.exitCode,
    this.backupPath,
    this.rollbackPath,
    this.scriptPath,
  });

  final bool success;
  final String message;
  final int? exitCode;
  final String? backupPath;
  final String? rollbackPath;
  final String? scriptPath;
}

/// Menyusun dan menjalankan perbaikan keamanan port Windows lewat PowerShell.
class PortHardeningService {
  const PortHardeningService({
    this.runner = const SystemProcessRunner(),
    this.backupDirectory,
  });

  final ProcessRunner runner;
  final Directory? backupDirectory;

  /// Rencana hardening untuk [port]. Port Windows umum (445, 135, 139, 137,
  /// 3389) mendapat hardening spesifik; port lain mendapat aturan blokir
  /// firewall inbound.
  HardeningPlan planFor({
    required int port,
    PortProtocol protocol = PortProtocol.tcp,
  }) {
    final ruleName = 'LAN Monitor - Blokir ${protocol == PortProtocol.tcp ? 'TCP' : 'UDP'} $port';
    final isTcp = protocol == PortProtocol.tcp;
    final firewallChange =
        'Buat aturan firewall inbound blokir ${isTcp ? 'TCP' : 'UDP'} $port '
        'bernama "$ruleName"';

    var title = 'Blokir Port ${isTcp ? 'TCP' : 'UDP'} $port dengan Firewall';
    var description =
        'Menambahkan aturan firewall Windows untuk memblokir koneksi masuk '
        '${isTcp ? 'TCP' : 'UDP'} port $port dari jaringan.';
    final changes = <String>[firewallChange];
    var disablesSmb1 = false;
    var enforcesSmbSigning = false;
    var disablesNetbios = false;

    if (isTcp && port == 445) {
      title = 'Hardening SMB (Port 445)';
      description =
          'Menonaktifkan SMBv1, mewajibkan SMB signing, menonaktifkan NetBIOS '
          'over TCP/IP, dan memblokir koneksi masuk TCP 445.';
      disablesSmb1 = true;
      enforcesSmbSigning = true;
      disablesNetbios = true;
      changes
        ..clear()
        ..addAll([
          'Nonaktifkan SMBv1 (EnableSMB1Protocol = \$false)',
          'Wajibkan SMB signing (RequireSecuritySignature & EnableSecuritySignature = \$true)',
          'Nonaktifkan NetBIOS over TCP/IP pada semua adapter (NetbiosOptions = 2)',
          firewallChange,
        ]);
    } else if (isTcp && port == 135) {
      title = 'Blokir Microsoft RPC (Port 135)';
      description =
          'Memblokir koneksi masuk TCP 135 dari jaringan. Layanan RPC tetap '
          'berjalan lokal; pasang juga pembaruan keamanan Windows.';
    } else if (isTcp && port == 139) {
      title = 'Nonaktifkan NetBIOS Session & Blokir Port 139';
      description =
          'Menonaktifkan NetBIOS over TCP/IP pada semua adapter dan memblokir '
          'koneksi masuk TCP 139.';
      disablesNetbios = true;
      changes
        ..clear()
        ..addAll([
          'Nonaktifkan NetBIOS over TCP/IP pada semua adapter (NetbiosOptions = 2)',
          firewallChange,
        ]);
    } else if (!isTcp && port == 137) {
      title = 'Nonaktifkan NetBIOS & Blokir UDP 137';
      description =
          'Menonaktifkan NetBIOS over TCP/IP pada semua adapter dan memblokir '
          'koneksi masuk UDP 137.';
      disablesNetbios = true;
      changes
        ..clear()
        ..addAll([
          'Nonaktifkan NetBIOS over TCP/IP pada semua adapter (NetbiosOptions = 2)',
          firewallChange,
        ]);
    } else if (isTcp && port == 3389) {
      title = 'Blokir Remote Desktop (Port 3389)';
      description =
          'Memblokir koneksi masuk TCP 3389. Koneksi Remote Desktop dari '
          'perangkat lain ke komputer ini akan terputus.';
    }

    final draft = HardeningPlan(
      port: port,
      protocol: protocol,
      title: title,
      description: description,
      changes: List.unmodifiable(changes),
      command: '',
      ruleName: ruleName,
      disablesSmb1: disablesSmb1,
      enforcesSmbSigning: enforcesSmbSigning,
      disablesNetbios: disablesNetbios,
    );
    return HardeningPlan(
      port: draft.port,
      protocol: draft.protocol,
      title: draft.title,
      description: draft.description,
      changes: draft.changes,
      command: _buildCopyCommand(draft),
      ruleName: draft.ruleName,
      disablesSmb1: draft.disablesSmb1,
      enforcesSmbSigning: draft.enforcesSmbSigning,
      disablesNetbios: draft.disablesNetbios,
    );
  }

  /// Menjalankan [plan] dengan hak Administrator (UAC). Sebelum perubahan,
  /// kebijakan firewall dan konfigurasi terkait dibackup ke folder cadangan;
  /// skrip rollback dibuat berdampingan dengan backup.
  Future<HardeningResult> apply(HardeningPlan plan) async {
    final dir = _resolveBackupDir();
    try {
      await dir.create(recursive: true);
      final stamp = _timestamp(DateTime.now());
      final base = 'port_${plan.port}_${plan.protocol.name}_$stamp';
      final sep = Platform.pathSeparator;
      final wfwPath = '${dir.path}$sep$base.wfw';
      final smbBeforePath = '${dir.path}$sep${base}_smb.json';
      final netbiosBeforePath = '${dir.path}$sep${base}_netbios.json';
      final scriptPath = '${dir.path}$sep' 'apply_$base.ps1';
      final rollbackPath = '${dir.path}$sep' 'rollback_$base.ps1';

      await File(scriptPath).writeAsString(
        _buildApplyScript(
          plan,
          wfwPath: wfwPath,
          smbBeforePath: smbBeforePath,
          netbiosBeforePath: netbiosBeforePath,
        ),
        encoding: utf8,
        flush: true,
      );
      await File(rollbackPath).writeAsString(
        _buildRollbackScript(
          plan,
          wfwPath: wfwPath,
          smbBeforePath: smbBeforePath,
          netbiosBeforePath: netbiosBeforePath,
        ),
        encoding: utf8,
        flush: true,
      );

      final result = await _runElevated(
        scriptPath,
        timeout: const Duration(minutes: 2),
      );
      if (result.exitCode == 0) {
        return HardeningResult(
          success: true,
          exitCode: result.exitCode,
          message: 'Perbaikan "${plan.title}" berhasil diterapkan.',
          backupPath: wfwPath,
          rollbackPath: rollbackPath,
          scriptPath: scriptPath,
        );
      }
      return HardeningResult(
        success: false,
        exitCode: result.exitCode,
        message: _describeFailure(result),
        backupPath: wfwPath,
        rollbackPath: rollbackPath,
        scriptPath: scriptPath,
      );
    } catch (e) {
      return HardeningResult(
        success: false,
        message: 'Gagal menyiapkan perbaikan: $e',
      );
    }
  }

  /// Menjalankan kembali skrip rollback yang dibuat oleh [apply] (via UAC).
  Future<HardeningResult> rollback(String rollbackPath) async {
    try {
      if (!await File(rollbackPath).exists()) {
        return const HardeningResult(
          success: false,
          message: 'Skrip rollback tidak ditemukan.',
        );
      }
      final result = await _runElevated(
        rollbackPath,
        timeout: const Duration(minutes: 2),
      );
      if (result.exitCode == 0) {
        return HardeningResult(
          success: true,
          exitCode: result.exitCode,
          message: 'Rollback berhasil. Aturan firewall dan konfigurasi '
              'sebelumnya telah dipulihkan.',
          rollbackPath: rollbackPath,
        );
      }
      return HardeningResult(
        success: false,
        exitCode: result.exitCode,
        message: _describeFailure(result),
        rollbackPath: rollbackPath,
      );
    } catch (e) {
      return HardeningResult(
        success: false,
        message: 'Rollback gagal: $e',
      );
    }
  }

  Directory _resolveBackupDir() {
    final configured = backupDirectory;
    if (configured != null) return configured;
    final sep = Platform.pathSeparator;
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return Directory(
          '$appData${sep}LANMonitor${sep}firewall_backup',
        );
      }
    }
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final root = (home == null || home.isEmpty) ? Directory.current.path : home;
    return Directory('$root$sep.lanmonitor$sep' 'firewall_backup');
  }

  Future<ShellResult> _runElevated(
    String scriptPath, {
    required Duration timeout,
  }) async {
    final escaped = _psQuote(scriptPath);
    final command =
        "\$p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -PassThru "
        "-Wait -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass',"
        "'-File','\"$escaped\"'; exit \$p.ExitCode";
    return runner.run(
      'powershell',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        command,
      ],
      timeout: timeout,
    );
  }

  String _describeFailure(ShellResult result) {
    final output = '${result.stderr}\n${result.stdout}'.trim();
    final lower = output.toLowerCase();
    if (lower.contains('canceled') ||
        lower.contains('cancelled') ||
        lower.contains('dibatalkan')) {
      return 'Permintaan hak Administrator (UAC) dibatalkan atau ditolak.';
    }
    if (result.exitCode == -1) {
      return 'Proses perbaikan melewati batas waktu.';
    }
    if (output.isEmpty) {
      return 'Perbaikan gagal dijalankan (kode keluar ${result.exitCode}).';
    }
    final singleLine = output.replaceAll(RegExp(r'\s+'), ' ').trim();
    final snippet = singleLine.length > 220
        ? '${singleLine.substring(0, 217)}...'
        : singleLine;
    return 'Perbaikan gagal (kode keluar ${result.exitCode}): $snippet';
  }

  String _buildCopyCommand(HardeningPlan plan) {
    final buffer = StringBuffer()
      ..writeln('# ${plan.title} — jalankan di PowerShell sebagai Administrator')
      ..writeln("\$ErrorActionPreference = 'Stop'");
    if (plan.disablesSmb1) {
      buffer.writeln(
        'Set-SmbServerConfiguration -EnableSMB1Protocol \$false -Force',
      );
    }
    if (plan.enforcesSmbSigning) {
      buffer.writeln(
        'Set-SmbServerConfiguration -RequireSecuritySignature \$true '
        '-EnableSecuritySignature \$true -Force',
      );
    }
    if (plan.disablesNetbios) {
      buffer.writeln(
        "Get-ChildItem 'HKLM:\\SYSTEM\\CurrentControlSet\\Services\\NetBT\\Parameters\\Interfaces' "
        '-ErrorAction SilentlyContinue | ForEach-Object { '
        'Set-ItemProperty -Path \$_.PSPath -Name NetbiosOptions -Value 2 }',
      );
    }
    final rule = _psQuote(plan.ruleName);
    final protocol = plan.protocol == PortProtocol.tcp ? 'TCP' : 'UDP';
    buffer
      ..writeln(
        "if (-not (Get-NetFirewallRule -DisplayName '$rule' -ErrorAction SilentlyContinue)) {",
      )
      ..writeln(
        "  New-NetFirewallRule -DisplayName '$rule' -Direction Inbound "
        "-Protocol $protocol -LocalPort ${plan.port} -Action Block -Profile Any | Out-Null",
      )
      ..writeln('}');
    return buffer.toString();
  }

  String _buildApplyScript(
    HardeningPlan plan, {
    required String wfwPath,
    required String smbBeforePath,
    required String netbiosBeforePath,
  }) {
    final buffer = StringBuffer()
      ..writeln("\$ErrorActionPreference = 'Stop'")
      ..writeln('try {')
      ..writeln('  # Backup kebijakan firewall sebelum perubahan')
      ..writeln(
        "  & netsh.exe advfirewall export '${_psQuote(wfwPath)}' | Out-Null",
      )
      ..writeln(
        "  if (\$LASTEXITCODE -ne 0) { throw 'Gagal membuat backup aturan firewall.' }",
      );

    if (plan.disablesSmb1 || plan.enforcesSmbSigning) {
      buffer
        ..writeln('  # Backup konfigurasi SMB')
        ..writeln(
          '  if (Get-Command Get-SmbServerConfiguration -ErrorAction SilentlyContinue) {',
        )
        ..writeln(
          '    Get-SmbServerConfiguration | Select-Object EnableSMB1Protocol,'
          'RequireSecuritySignature,EnableSecuritySignature | ConvertTo-Json | '
          "Set-Content -Path '${_psQuote(smbBeforePath)}' -Encoding UTF8",
        )
        ..writeln('  }');
    }
    if (plan.disablesNetbios) {
      buffer
        ..writeln('  # Backup nilai NetbiosOptions tiap adapter')
        ..writeln('  \$nb = @()')
        ..writeln(
          "  Get-ChildItem 'HKLM:\\SYSTEM\\CurrentControlSet\\Services\\NetBT\\Parameters\\Interfaces' "
          '-ErrorAction SilentlyContinue | ForEach-Object {',
        )
        ..writeln(
          '    \$val = (Get-ItemProperty -Path \$_.PSPath -Name NetbiosOptions '
          '-ErrorAction SilentlyContinue).NetbiosOptions',
        )
        ..writeln(
          '    \$nb += [pscustomobject]@{ Path = \$_.PSPath; NetbiosOptions = \$val }',
        )
        ..writeln('  }')
        ..writeln(
          "  @(\$nb) | ConvertTo-Json -Depth 3 | Set-Content -Path '${_psQuote(netbiosBeforePath)}' -Encoding UTF8",
        );
    }

    if (plan.disablesSmb1) {
      buffer
        ..writeln('  # Nonaktifkan SMBv1')
        ..writeln(
          '  if (Get-Command Set-SmbServerConfiguration -ErrorAction SilentlyContinue) {',
        )
        ..writeln(
          '    try { Set-SmbServerConfiguration -EnableSMB1Protocol \$false -Force -ErrorAction Stop } '
          'catch { Write-Warning \$_.Exception.Message }',
        )
        ..writeln('  }');
    }
    if (plan.enforcesSmbSigning) {
      buffer
        ..writeln('  # Wajibkan SMB signing')
        ..writeln(
          '  if (Get-Command Set-SmbServerConfiguration -ErrorAction SilentlyContinue) {',
        )
        ..writeln(
          '    try { Set-SmbServerConfiguration -RequireSecuritySignature \$true '
          '-EnableSecuritySignature \$true -Force -ErrorAction Stop } '
          'catch { Write-Warning \$_.Exception.Message }',
        )
        ..writeln('  }');
    }
    if (plan.disablesNetbios) {
      buffer
        ..writeln('  # Nonaktifkan NetBIOS over TCP/IP (NetbiosOptions = 2)')
        ..writeln(
          "  Get-ChildItem 'HKLM:\\SYSTEM\\CurrentControlSet\\Services\\NetBT\\Parameters\\Interfaces' "
          '-ErrorAction SilentlyContinue | ForEach-Object {',
        )
        ..writeln(
          '    try { Set-ItemProperty -Path \$_.PSPath -Name NetbiosOptions -Value 2 -ErrorAction Stop } '
          'catch { Write-Warning \$_.Exception.Message }',
        )
        ..writeln('  }');
    }

    final rule = _psQuote(plan.ruleName);
    final protocol = plan.protocol == PortProtocol.tcp ? 'TCP' : 'UDP';
    buffer
      ..writeln('  # Blokir koneksi masuk lewat firewall')
      ..writeln(
        "  if (-not (Get-NetFirewallRule -DisplayName '$rule' -ErrorAction SilentlyContinue)) {",
      )
      ..writeln(
        "    New-NetFirewallRule -DisplayName '$rule' -Direction Inbound "
        "-Protocol $protocol -LocalPort ${plan.port} -Action Block -Profile Any "
        '-ErrorAction Stop | Out-Null',
      )
      ..writeln('  }')
      ..writeln("  Write-Output 'OK'")
      ..writeln('  exit 0')
      ..writeln('} catch {')
      ..writeln('  Write-Error \$_.Exception.Message')
      ..writeln('  exit 1')
      ..writeln('}');
    return buffer.toString();
  }

  String _buildRollbackScript(
    HardeningPlan plan, {
    required String wfwPath,
    required String smbBeforePath,
    required String netbiosBeforePath,
  }) {
    final rule = _psQuote(plan.ruleName);
    final buffer = StringBuffer()
      ..writeln("\$ErrorActionPreference = 'Stop'")
      ..writeln('try {')
      ..writeln(
        "  Remove-NetFirewallRule -DisplayName '$rule' -ErrorAction SilentlyContinue",
      );

    if (plan.disablesSmb1 || plan.enforcesSmbSigning) {
      buffer
        ..writeln("  if (Test-Path '${_psQuote(smbBeforePath)}') {")
        ..writeln(
          "    \$smb = Get-Content -Path '${_psQuote(smbBeforePath)}' -Raw | ConvertFrom-Json",
        )
        ..writeln(
          '    Set-SmbServerConfiguration -EnableSMB1Protocol ([bool]\$smb.EnableSMB1Protocol) '
          '-RequireSecuritySignature ([bool]\$smb.RequireSecuritySignature) '
          '-EnableSecuritySignature ([bool]\$smb.EnableSecuritySignature) -Force -ErrorAction Stop',
        )
        ..writeln('  }');
    }
    if (plan.disablesNetbios) {
      buffer
        ..writeln("  if (Test-Path '${_psQuote(netbiosBeforePath)}') {")
        ..writeln(
          "    \$items = @(Get-Content -Path '${_psQuote(netbiosBeforePath)}' -Raw | ConvertFrom-Json)",
        )
        ..writeln('    foreach (\$item in \$items) {')
        ..writeln(
          '      if (\$null -ne \$item.NetbiosOptions) { '
          'Set-ItemProperty -Path \$item.Path -Name NetbiosOptions -Value ([int]\$item.NetbiosOptions) -ErrorAction SilentlyContinue } '
          'else { Remove-ItemProperty -Path \$item.Path -Name NetbiosOptions -ErrorAction SilentlyContinue }',
        )
        ..writeln('    }')
        ..writeln('  }');
    }

    buffer
      ..writeln("  if (Test-Path '${_psQuote(wfwPath)}') {")
      ..writeln(
        "    & netsh.exe advfirewall import '${_psQuote(wfwPath)}' | Out-Null",
      )
      ..writeln(
        "    if (\$LASTEXITCODE -ne 0) { throw 'Gagal mengimpor backup firewall.' }",
      )
      ..writeln('  }')
      ..writeln("  Write-Output 'ROLLBACK_OK'")
      ..writeln('  exit 0')
      ..writeln('} catch {')
      ..writeln('  Write-Error \$_.Exception.Message')
      ..writeln('  exit 1')
      ..writeln('}');
    return buffer.toString();
  }

  static String _psQuote(String value) => value.replaceAll("'", "''");

  static String _timestamp(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }
}
