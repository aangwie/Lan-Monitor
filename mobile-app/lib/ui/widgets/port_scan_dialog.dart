import 'dart:io' show Directory, Platform;

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:lanmonitor/models/port_catalog.dart';
import 'package:lanmonitor/models/port_scan_history.dart';
import 'package:lanmonitor/services/port_hardening.dart';
import 'package:lanmonitor/services/port_scan_service.dart';
import 'package:lanmonitor/services/tls_inspector.dart';
import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/theme.dart';
import 'package:lanmonitor/ui/widgets/common.dart';
import 'package:lanmonitor/utils/formatters.dart';
import 'package:lanmonitor/utils/port_scan_report.dart';
import 'package:lanmonitor/utils/port_spec.dart';
import 'package:material_ui/material_ui.dart';

/// Pilihan kumpulan port yang dipindai pada dialog Port Scanner.
enum PortScanPreset { quick, standard, highRisk, custom }

/// Dialog fitur Port Scanning: memindai port TCP pada satu host, menampilkan
/// port yang terbuka beserta tingkat risiko dan potensi celah keamanannya.
class PortScanDialog extends StatefulWidget {
  const PortScanDialog({
    super.key,
    required this.controller,
    this.initialHost,
    this.deviceName,
    this.service,
    this.hardeningService,
  });

  final MonitorController controller;
  final String? initialHost;
  final String? deviceName;

  /// Opsional untuk pengujian; default memakai [MonitorController.scanner].
  final PortScanService? service;

  /// Opsional untuk pengujian; default memakai PowerShell + folder backup
  /// di dalam folder data aplikasi.
  final PortHardeningService? hardeningService;

  @override
  State<PortScanDialog> createState() => _PortScanDialogState();
}

class _PortScanDialogState extends State<PortScanDialog> {
  late final TextEditingController _hostController;
  late final TextEditingController _customPortsController;

  PortScanPreset _preset = PortScanPreset.quick;
  bool _scanUdp = false;
  bool _scanning = false;
  bool _cancelRequested = false;
  bool _fixing = false;
  String? _error;
  PortScanResult? _result;
  PortScanDiff? _diff;
  int _progressDone = 0;
  int _progressTotal = 0;
  List<int> _progressOpen = const [];
  int _generation = 0;

  PortScanService get _service =>
      widget.service ??
      PortScanService(portScanner: widget.controller.scanner.portScanner);

  PortHardeningService get _hardening =>
      widget.hardeningService ??
      PortHardeningService(
        backupDirectory: Directory(
          '${widget.controller.storage.dataPath}${Platform.pathSeparator}firewall_backup',
        ),
      );

  @override
  void initState() {
    super.initState();
    final def = widget.initialHost?.trim();
    final fallback = widget.controller.selectedInterface?.ip ?? '';
    _hostController = TextEditingController(
      text: (def == null || def.isEmpty) ? fallback : def,
    );
    _customPortsController = TextEditingController(
      text: '22,80,443,445,3389,8080',
    );
  }

  @override
  void dispose() {
    _generation++;
    _hostController.dispose();
    _customPortsController.dispose();
    super.dispose();
  }

  List<int> _selectedPorts() {
    switch (_preset) {
      case PortScanPreset.quick:
        return [for (final info in kQuickScanPorts) info.port];
      case PortScanPreset.standard:
        return [for (var p = 1; p <= 1024; p++) p];
      case PortScanPreset.highRisk:
        return [for (final info in kHighRiskServicePorts) info.port];
      case PortScanPreset.custom:
        return parsePortSpec(_customPortsController.text);
    }
  }

  Future<void> _startScan() async {
    if (_scanning || _fixing) return;
    final host = _hostController.text.trim();
    if (host.isEmpty) {
      setState(() => _error = 'Host / alamat IP wajib diisi.');
      return;
    }
    if (RegExp(r'\s').hasMatch(host)) {
      setState(() => _error = 'Host / alamat IP tidak boleh mengandung spasi.');
      return;
    }

    List<int> ports;
    try {
      ports = _selectedPorts();
    } on FormatException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (ports.isEmpty) {
      setState(() => _error = 'Tidak ada port untuk dipindai.');
      return;
    }
    final udpPorts = _scanUdp
        ? [for (final info in kImportantUdpPorts) info.port]
        : const <int>[];

    PortScanSnapshot? previous;
    try {
      previous = widget.controller.storage.loadPortScanSnapshot(host);
    } catch (_) {
      previous = null;
    }

    final gen = ++_generation;
    setState(() {
      _scanning = true;
      _cancelRequested = false;
      _error = null;
      _result = null;
      _diff = null;
      _progressDone = 0;
      _progressTotal = ports.length + udpPorts.length;
      _progressOpen = const [];
    });

    final timeoutMs = widget.controller.settings.portTimeoutMs.clamp(200, 2000);
    try {
      final result = await _service.scan(
        host: host,
        ports: ports,
        udpPorts: udpPorts,
        timeout: Duration(milliseconds: timeoutMs),
        isCancelled: () =>
            _cancelRequested || gen != _generation || !mounted,
        onProgress: (done, total, open) {
          if (!mounted || gen != _generation) return;
          setState(() {
            _progressDone = done;
            _progressTotal = total;
            _progressOpen = List.unmodifiable(open);
          });
        },
      );
      if (!mounted || gen != _generation) return;
      PortScanDiff? diff;
      if (!result.cancelled) {
        if (previous != null) {
          diff = PortScanDiff.compare(previous: previous, current: result);
        }
        try {
          widget.controller.storage.savePortScanSnapshot(
            PortScanSnapshot.fromResult(result),
          );
        } catch (_) {}
      }
      setState(() {
        _scanning = false;
        _result = result;
        _diff = diff;
      });
    } catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _scanning = false;
        _error = 'Pemindaian gagal: $e';
      });
    }
  }

  void _stopScan() {
    if (!_scanning) return;
    setState(() => _cancelRequested = true);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _copyResult() async {
    final result = _result;
    if (result == null) return;
    await Clipboard.setData(
      ClipboardData(
        text: buildPortScanClipboardText(
          result,
          deviceName: widget.deviceName,
          diff: _diff,
        ),
      ),
    );
    _showSnack('Hasil port scanning disalin ke clipboard.');
  }

  Future<void> _copyWarning() async {
    final result = _result;
    if (result == null) return;
    await Clipboard.setData(
      ClipboardData(
        text: buildWarningMessage(
          result,
          deviceName: widget.deviceName,
          diff: _diff,
        ),
      ),
    );
    _showSnack('Pesan peringatan disalin ke clipboard.');
  }

  Future<void> _copyHardeningCommand(OpenPortFinding finding) async {
    final plan = _hardening.planFor(
      port: finding.port,
      protocol: finding.protocol,
    );
    await Clipboard.setData(ClipboardData(text: plan.command));
    _showSnack(
      'Perintah PowerShell untuk port ${finding.port} disalin ke clipboard.',
    );
  }

  bool _isLocalHost(String host) {
    final h = host.trim().toLowerCase();
    if (h.isEmpty) return false;
    if (h == 'localhost' ||
        h == '127.0.0.1' ||
        h == '::1' ||
        h == '[::1]') {
      return true;
    }
    final selected = widget.controller.selectedInterface;
    if (selected != null && selected.ip.trim().toLowerCase() == h) return true;
    for (final iface in widget.controller.interfaces) {
      if (iface.ip.trim().toLowerCase() == h) return true;
    }
    return false;
  }

  Future<void> _confirmFixNow(OpenPortFinding finding) async {
    if (_fixing) return;
    final plan = _hardening.planFor(
      port: finding.port,
      protocol: finding.protocol,
    );
    if (!plan.autoFixable) return;
    final host = _result?.host ?? _hostController.text.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.build_circle_outlined, color: c.warning, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Tambal Sekarang · Port ${finding.port}'),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Perbaikan akan dijalankan di komputer ini ($host) melalui '
                  'PowerShell dengan hak Administrator (UAC). Setujui dialog '
                  'UAC Windows untuk melanjutkan.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  plan.description,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Perubahan yang akan dilakukan:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                for (final change in plan.changes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      '• $change',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'Backup aturan firewall dibuat otomatis sebelum perubahan dan '
                  'skrip rollback disimpan di folder data LAN Monitor.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton.icon(
              key: const ValueKey('portscan-fix-confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
              label: const Text('Ya, Tambal Sekarang'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _fixing = true);
    final result = await _hardening.apply(plan);
    if (!mounted) return;
    setState(() => _fixing = false);
    await _showHardeningResult(result);
  }

  Future<void> _showHardeningResult(HardeningResult result) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.colors;
        final color = result.success ? c.online : c.danger;
        return AlertDialog(
          title: Row(
            children: [
              Icon(
                result.success
                    ? Icons.verified_user_rounded
                    : Icons.error_outline_rounded,
                color: color,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  result.success ? 'Perbaikan Selesai' : 'Perbaikan Gagal',
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.message,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: c.textPrimary,
                  ),
                ),
                if (result.backupPath != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Backup firewall: ${result.backupPath}',
                    style: kMono.copyWith(
                      fontSize: 11,
                      height: 1.4,
                      color: c.textSecondary,
                    ),
                  ),
                ],
                if (result.rollbackPath != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Skrip rollback: ${result.rollbackPath}',
                    style: kMono.copyWith(
                      fontSize: 11,
                      height: 1.4,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (result.success && result.rollbackPath != null)
              TextButton.icon(
                key: const ValueKey('portscan-rollback'),
                onPressed: () {
                  final path = result.rollbackPath!;
                  Navigator.of(ctx).pop();
                  _runRollback(path);
                },
                icon: const Icon(Icons.undo_rounded, size: 17),
                label: const Text('Rollback'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _runRollback(String rollbackPath) async {
    if (_fixing) return;
    setState(() => _fixing = true);
    final result = await _hardening.rollback(rollbackPath);
    if (!mounted) return;
    setState(() => _fixing = false);
    _showSnack(result.message);
  }

  Future<void> _showExportDialog() async {
    final result = _result;
    if (result == null) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ekspor Laporan'),
        content: Text(
          'Pilih format laporan Port Scanner untuk host ${result.host}:',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('portscan-export-markdown'),
            onPressed: () => Navigator.of(ctx).pop('md'),
            icon: const Icon(Icons.description_outlined, size: 17),
            label: const Text('Markdown (.md)'),
          ),
          FilledButton.icon(
            key: const ValueKey('portscan-export-html'),
            onPressed: () => Navigator.of(ctx).pop('html'),
            icon: const Icon(Icons.html_rounded, size: 17),
            label: const Text('HTML (.html)'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final content = choice == 'html'
        ? buildHtmlReport(
            result,
            deviceName: widget.deviceName,
            diff: _diff,
          )
        : buildMarkdownReport(
            result,
            deviceName: widget.deviceName,
            diff: _diff,
          );
    try {
      final path = await widget.controller.storage.exportPortScanReport(
        host: result.host,
        extension: choice,
        content: content,
      );
      _showSnack(
        'Laporan ${choice == 'html' ? 'HTML' : 'Markdown'} disimpan: $path',
      );
    } catch (e) {
      _showSnack('Gagal mengekspor laporan: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final screen = MediaQuery.sizeOf(context);
    final maxHeight = (screen.height - 48).clamp(320.0, 920.0);

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 860, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
              child: Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          c.accent.withValues(alpha: 0.24),
                          c.accent2.withValues(alpha: 0.18),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: c.accent.withValues(alpha: 0.35),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.security_rounded, color: c.accent, size: 24),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Port Scanner',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: c.textPrimary,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.deviceName == null
                              ? 'Pindai port terbuka & potensi celah keamanan'
                              : 'Pindai port terbuka & celah keamanan · ${widget.deviceName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup port scanner',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTargetCard(context),
                    if (_scanning) ...[
                      const SizedBox(height: 12),
                      _buildProgress(context),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      _ErrorBox(message: _error!),
                    ],
                    const SizedBox(height: 16),
                    if (_result != null)
                      _buildResults(context, _result!)
                    else if (!_scanning)
                      _buildIntro(context),
                    const SizedBox(height: 16),
                    _buildFooter(context),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTargetCard(BuildContext context) {
    final c = context.colors;
    final host = _hostController.text.trim();
    final choices = _targetChoices();

    final hostField = TextField(
      key: const ValueKey('portscan-host'),
      controller: _hostController,
      enabled: !_scanning,
      style: kMono.copyWith(fontSize: 13.5, color: c.textPrimary),
      onChanged: (_) {
        if (_result != null || _error != null) {
          setState(() {
            _result = null;
            _diff = null;
            _error = null;
          });
        }
      },
      onSubmitted: (_) {
        if (!_scanning) _startScan();
      },
      decoration: const InputDecoration(
        labelText: 'Host / Alamat IP',
        hintText: 'mis. 192.168.1.1',
        prefixIcon: Icon(Icons.dns_rounded, size: 19),
      ),
    );

    final picker = PopupMenuButton<String>(
      tooltip: 'Pilih perangkat terdeteksi',
      enabled: !_scanning && choices.isNotEmpty,
      position: PopupMenuPosition.under,
      onSelected: (ip) {
        setState(() {
          _hostController.text = ip;
          _result = null;
          _diff = null;
          _error = null;
        });
      },
      itemBuilder: (context) => [
        for (final item in choices)
          PopupMenuItem<String>(
            value: item.ip,
            child: Row(
              children: [
                Icon(item.icon, size: 18, color: c.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        item.ip,
                        style: kMono.copyWith(
                          fontSize: 11.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (item.ip == host)
                  Icon(Icons.check_rounded, size: 17, color: c.accent),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: c.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.devices_rounded, size: 18, color: c.accent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Pilih Perangkat',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.expand_more_rounded, size: 18, color: c.textSecondary),
          ],
        ),
      ),
    );

    final customSelected = _preset == PortScanPreset.custom;
    final selectedPreview = customSelected
        ? null
        : (() {
            try {
              return summarizePortList(_selectedPorts());
            } catch (_) {
              return null;
            }
          })();

    return PanelCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 18,
      color: c.tintedSurface(c.accent, darkAlpha: 0.09, lightAlpha: 0.07),
      borderColor: c.tintedBorder(c.accent, darkAlpha: 0.34, lightAlpha: 0.28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 540) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: hostField),
                    const SizedBox(width: 10),
                    picker,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  hostField,
                  const SizedBox(height: 8),
                  Align(alignment: Alignment.centerLeft, child: picker),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          const SectionLabel('Pilihan Port'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PresetChoice(
                key: const ValueKey('portscan-preset-quick'),
                label: 'Cepat (${kQuickScanPorts.length} port)',
                selected: _preset == PortScanPreset.quick,
                enabled: !_scanning,
                icon: Icons.bolt_rounded,
                onTap: () => setState(() => _preset = PortScanPreset.quick),
              ),
              _PresetChoice(
                key: const ValueKey('portscan-preset-standard'),
                label: 'Standar (1–1024)',
                selected: _preset == PortScanPreset.standard,
                enabled: !_scanning,
                icon: Icons.tune_rounded,
                onTap: () => setState(() => _preset = PortScanPreset.standard),
              ),
              _PresetChoice(
                key: const ValueKey('portscan-preset-high-risk'),
                label:
                    'Layanan dan Resiko Tinggi (${kHighRiskServicePorts.length} port)',
                selected: _preset == PortScanPreset.highRisk,
                enabled: !_scanning,
                icon: Icons.gpp_maybe_rounded,
                onTap: () => setState(() => _preset = PortScanPreset.highRisk),
              ),
              _PresetChoice(
                key: const ValueKey('portscan-preset-custom'),
                label: 'Kustom',
                selected: customSelected,
                enabled: !_scanning,
                icon: Icons.edit_rounded,
                onTap: () => setState(() => _preset = PortScanPreset.custom),
              ),
            ],
          ),
          if (customSelected) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('portscan-custom-ports'),
              controller: _customPortsController,
              enabled: !_scanning,
              style: kMono.copyWith(fontSize: 13, color: c.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Daftar port kustom',
                hintText: 'mis. 22,80,443,8000-8010',
                helperText: 'Pisahkan dengan koma atau rentang (1–65535)',
                helperMaxLines: 1,
                prefixIcon: Icon(Icons.tag_rounded, size: 19),
              ),
            ),
          ] else if (selectedPreview != null) ...[
            const SizedBox(height: 8),
            Text(
              'Port yang diperiksa: $selectedPreview',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: kMono.copyWith(
                fontSize: 11.5,
                color: c.textSecondary,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: c.surfaceAlt.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
            ),
            child: InkWell(
              key: const ValueKey('portscan-udp-toggle'),
              borderRadius: BorderRadius.circular(12),
              onTap: _scanning
                  ? null
                  : () => setState(() => _scanUdp = !_scanUdp),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: Checkbox(
                        key: const ValueKey('portscan-udp-checkbox'),
                        value: _scanUdp,
                        onChanged: _scanning
                            ? null
                            : (value) => setState(
                                  () => _scanUdp = value ?? false,
                                ),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Scan UDP Penting',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'UDP 53 (DNS), 137 (NetBIOS), 161 (SNMP), 1900 '
                            '(SSDP/UPnP). Status UDP hanya "Merespons" atau '
                            '"Tidak ada respons (terbuka/terfilter)".',
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.4,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: (_scanning || _fixing) ? null : _startScan,
                icon: _scanning
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 20),
                label: Text(_scanning ? 'Memindai…' : 'Mulai Scan'),
              ),
              if (_scanning)
                OutlinedButton.icon(
                  key: const ValueKey('portscan-stop'),
                  onPressed: _cancelRequested ? null : _stopScan,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.danger,
                    side: BorderSide(color: c.danger.withValues(alpha: 0.45)),
                  ),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(
                    _cancelRequested ? 'Menghentikan…' : 'Stop Scan',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<({String ip, String label, IconData icon})> _targetChoices() {
    final choices = <({String ip, String label, IconData icon})>[];
    final seen = <String>{};
    final iface = widget.controller.selectedInterface;
    if (iface != null) {
      if (seen.add(iface.ip)) {
        choices.add((
          ip: iface.ip,
          label: 'Komputer ini · ${iface.alias}',
          icon: Icons.computer_rounded,
        ));
      }
      final gateway = iface.gateway;
      if (gateway != null && gateway.isNotEmpty && seen.add(gateway)) {
        choices.add((
          ip: gateway,
          label: 'Gateway / Router',
          icon: Icons.router_rounded,
        ));
      }
    }
    for (final d in widget.controller.devices) {
      if (choices.length >= 16) break;
      if (!seen.add(d.ip)) continue;
      choices.add((
        ip: d.ip,
        label: '${d.displayName} · ${d.kind.label}',
        icon: Icons.devices_rounded,
      ));
    }
    return choices;
  }

  Widget _buildProgress(BuildContext context) {
    final c = context.colors;
    final fraction = _progressTotal > 0 ? _progressDone / _progressTotal : null;
    return PanelCard(
      padding: const EdgeInsets.all(14),
      borderRadius: 16,
      color: c.tintedSurface(const Color(0xFF0EA5E9), darkAlpha: 0.10, lightAlpha: 0.08),
      borderColor: c.tintedBorder(const Color(0xFF0EA5E9)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Memeriksa $_progressDone dari $_progressTotal port…',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              Text(
                '${_progressOpen.length} terbuka',
                style: kMono.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 8,
              backgroundColor: c.surfaceAlt,
              color: c.accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIntro(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.tintedSurface(const Color(0xFF8B5CF6), darkAlpha: 0.09, lightAlpha: 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.tintedBorder(const Color(0xFF8B5CF6))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: const Icon(
              Icons.travel_explore_rounded,
              size: 20,
              color: Color(0xFFA78BFA),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pindai port terbuka & potensi celah keamanan',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Pilih host (perangkat terdeteksi, gateway, atau ketik alamat IP), '
                  'tentukan cakupan port, lalu tekan Mulai Scan. Hasil akan '
                  'menampilkan port yang terbuka, layanan, tingkat risiko, '
                  'potensi celah keamanan, dan saran penanganannya.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(BuildContext context, PortScanResult result) {
    final c = context.colors;
    final findings = result.findings;
    final vulnerabilities = result.potentialVulnerabilities;
    final highest = result.highestRisk;
    final diff = _diff;
    final localHost = _isLocalHost(result.host);
    final durationMs =
        result.finishedAt.difference(result.startedAt).inMilliseconds;
    final duration = (durationMs / 1000).toStringAsFixed(1);

    final riskColor = highest == null
        ? c.online
        : portRiskColor(context, highest);

    final summary = [
      (
        label: 'Port Diperiksa',
        value: '${result.scannedCount}',
        icon: Icons.manage_search_rounded,
        color: const Color(0xFF38BDF8),
      ),
      (
        label: 'Port Terbuka',
        value: '${result.confirmedOpenCount}',
        icon: Icons.lock_open_rounded,
        color: const Color(0xFF2DD4BF),
      ),
      (
        label: 'Potensi Celah',
        value: '${vulnerabilities.length}',
        icon: Icons.report_problem_rounded,
        color: const Color(0xFFF59E0B),
      ),
      (
        label: 'Risiko Tertinggi',
        value: highest?.label ?? 'Aman',
        icon: highest == null
            ? Icons.verified_user_rounded
            : Icons.gpp_maybe_rounded,
        color: riskColor,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const SectionLabel('Hasil Pemindaian'),
            Text(
              '${result.host} · ${formatClock(result.finishedAt)} · $duration dtk',
              style: kMono.copyWith(
                fontSize: 11.5,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('portscan-copy-warning'),
              onPressed: _copyWarning,
              icon: const Icon(Icons.chat_rounded, size: 16),
              label: const Text('Salin Pesan Peringatan'),
            ),
            OutlinedButton.icon(
              key: const ValueKey('portscan-export-report'),
              onPressed: _showExportDialog,
              icon: const Icon(Icons.file_download_outlined, size: 16),
              label: const Text('Ekspor Laporan'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (result.cancelled) ...[
          _NoticeBox(
            color: c.warning,
            icon: Icons.info_outline_rounded,
            message:
                'Pemindaian dihentikan lebih awal. Hasil di bawah berdasarkan '
                '${result.scannedCount} dari ${result.totalCount} port yang selesai diperiksa.',
          ),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 620) {
              return Row(
                spacing: 10,
                children: [
                  for (final item in summary)
                    Expanded(
                      child: _SummaryCard(
                        label: item.label,
                        value: item.value,
                        icon: item.icon,
                        color: item.color,
                      ),
                    ),
                ],
              );
            }
            final itemWidth = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final item in summary)
                  SizedBox(
                    width: itemWidth,
                    child: _SummaryCard(
                      label: item.label,
                      value: item.value,
                      icon: item.icon,
                      color: item.color,
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        _SectionHeading(
          title: 'Port Terbuka',
          count: findings.length,
          color: const Color(0xFF2DD4BF),
        ),
        const SizedBox(height: 10),
        if (findings.isEmpty)
          _NoticeBox(
            color: c.online,
            icon: Icons.verified_user_rounded,
            title: 'Tidak ada port terbuka yang terdeteksi',
            message: result.cancelled
                ? 'Pemindaian dihentikan sebelum selesai. Belum ada port terbuka dari ${result.scannedCount} port yang sempat diperiksa.'
                : 'Dari ${result.scannedCount} port TCP yang diperiksa, tidak ada yang menerima koneksi. Host mungkin dilindungi firewall atau layanan tidak aktif.',
          )
        else
          Column(
            children: [
              for (final f in findings) ...[
                _OpenPortCard(
                  finding: f,
                  isNew: diff?.isNewOpen(f) ?? false,
                ),
                if (f != findings.last) const SizedBox(height: 8),
              ],
            ],
          ),
        if (diff != null && diff.nowClosed.isNotEmpty) ...[
          const SizedBox(height: 10),
          _ClosedPortsBox(changes: diff.nowClosed),
        ],
        if (findings.isNotEmpty) ...[
          const SizedBox(height: 18),
          _SectionHeading(
            title: 'Potensi Celah Keamanan',
            count: vulnerabilities.length,
            color: const Color(0xFFF59E0B),
          ),
          const SizedBox(height: 10),
          if (vulnerabilities.isEmpty)
            _NoticeBox(
              color: c.online,
              icon: Icons.info_outline_rounded,
              message:
                  'Port yang terbuka hanya memiliki risiko rendah. Tetap '
                  'perbarui layanan, gunakan kata sandi kuat, dan batasi akses '
                  'ke jaringan lokal.',
            )
          else
            Column(
              children: [
                for (final f in vulnerabilities) ...[
                  _VulnerabilityCard(
                    finding: f,
                    isNew: diff?.isNewOpen(f) ?? false,
                    isLocalHost: Platform.isWindows &&
                        localHost &&
                        _hardening
                            .planFor(port: f.port, protocol: f.protocol)
                            .autoFixable,
                    fixing: _fixing,
                    onCopyCommand: () => _copyHardeningCommand(f),
                    onFixNow: () => _confirmFixNow(f),
                  ),
                  if (f != vulnerabilities.last) const SizedBox(height: 8),
                ],
              ],
            ),
        ],
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    final c = context.colors;
    final result = _result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: c.warning.withValues(alpha: c.isDark ? 0.08 : 0.09),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.warning.withValues(alpha: 0.28)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.gavel_rounded, size: 16, color: c.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Gunakan pemindaian port hanya pada perangkat/jaringan yang '
                  'Anda miliki atau berwenang mengelolanya. Hasil adalah '
                  'perkiraan risiko, bukan bukti pasti adanya kerentanan.',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    color: c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (result != null)
              OutlinedButton.icon(
                onPressed: _copyResult,
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: const Text('Salin Hasil'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Tutup'),
            ),
          ],
        ),
      ],
    );
  }
}

class _PresetChoice extends StatelessWidget {
  const _PresetChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? c.accent.withValues(alpha: 0.16)
                : c.surfaceAlt.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? c.accent : c.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_circle_rounded : icon,
                size: 15,
                color: selected ? c.accent : c.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? c.textPrimary : c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.tintedSurface(color, darkAlpha: 0.15, lightAlpha: 0.11),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.tintedBorder(color)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
              height: 1.1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.count,
    required this.color,
  });

  final String title;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SectionLabel(title),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: color.withValues(alpha: 0.38)),
          ),
          child: Text(
            '$count',
            style: kMono.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _CompareBadge extends StatelessWidget {
  const _CompareBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
          color: color,
          height: 1.1,
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: color,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: c.surfaceAlt.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.3,
          color: c.textSecondary,
        ),
      ),
    );
  }
}

String _tlsTechnicalText(TlsInfo tls) {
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
    parts.add('Pemeriksaan gagal: ${tls.error}');
  }
  return 'TLS: ${parts.isEmpty ? 'tidak ada data' : parts.join(' · ')}';
}

class _OpenPortCard extends StatelessWidget {
  const _OpenPortCard({required this.finding, this.isNew = false});

  final OpenPortFinding finding;
  final bool isNew;

  Color _accent(BuildContext context) {
    final c = context.colors;
    switch (finding.status) {
      case PortStatus.open:
        return c.online;
      case PortStatus.udpResponding:
        return c.accent;
      case PortStatus.udpNoResponse:
        return c.textSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accent = _accent(context);
    final banner = finding.banner?.trim();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.tintedSurface(accent, darkAlpha: 0.07, lightAlpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.tintedBorder(accent)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 56),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withValues(alpha: 0.42)),
            ),
            alignment: Alignment.center,
            child: Text(
              '${finding.port}',
              style: kMono.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: accent,
                height: 1.1,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      finding.service,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    _StatusPill(
                      label: finding.statusLabel.toUpperCase(),
                      color: accent,
                    ),
                    if (isNew)
                      _CompareBadge(label: 'Baru Terbuka', color: c.online),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    _MetaChip(label: 'Protokol', value: finding.protocolLabel),
                    if (finding.latencyMs != null)
                      _MetaChip(
                        label: 'Latency (ms)',
                        value: '${finding.latencyMs}',
                      ),
                    if (banner != null && banner.isNotEmpty)
                      _MetaChip(label: 'Banner/Versi', value: banner),
                  ],
                ),
                if (finding.tls != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _tlsTechnicalText(finding.tls!),
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VulnField extends StatelessWidget {
  const _VulnField({
    required this.label,
    required this.value,
    required this.color,
    this.mono = false,
    this.emphasize = false,
    this.icon,
  });

  final String label;
  final String value;
  final Color color;
  final bool mono;
  final bool emphasize;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: mono
              ? kMono.copyWith(
                  fontSize: 11.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                )
              : TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  fontWeight: emphasize ? FontWeight.w600 : FontWeight.w400,
                  color: emphasize
                      ? c.textPrimary.withValues(alpha: 0.9)
                      : c.textSecondary,
                ),
        ),
      ],
    );
  }
}

class _ClosedPortsBox extends StatelessWidget {
  const _ClosedPortsBox({required this.changes});

  final List<ClosedPortChange> changes;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.tintedSurface(c.online, darkAlpha: 0.07, lightAlpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.tintedBorder(c.online)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < changes.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.check_circle_outline_rounded,
                    size: 16,
                    color: c.online,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _CompareBadge(label: 'Sudah Ditutup', color: c.online),
                      Text(
                        'Port ${changes[i].finding.port} · ${changes[i].finding.service}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        '${changes[i].finding.protocolLabel} · sebelumnya risiko '
                        '${changes[i].previousRisk.label}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _VulnerabilityCard extends StatelessWidget {
  const _VulnerabilityCard({
    required this.finding,
    required this.isNew,
    required this.isLocalHost,
    required this.fixing,
    required this.onCopyCommand,
    required this.onFixNow,
  });

  final OpenPortFinding finding;
  final bool isNew;
  final bool isLocalHost;
  final bool fixing;
  final VoidCallback onCopyCommand;
  final VoidCallback onFixNow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final risk = finding.security.risk;
    final color = portRiskColor(context, risk);
    final cves = finding.security.cves;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.tintedSurface(color, darkAlpha: 0.10, lightAlpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.tintedBorder(color)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(
              risk == PortRisk.critical
                  ? Icons.dangerous_rounded
                  : risk == PortRisk.high
                      ? Icons.warning_amber_rounded
                      : Icons.error_outline_rounded,
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      finding.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    RiskBadge(risk: risk, dense: true),
                    if (isNew)
                      _CompareBadge(label: 'Baru Terbuka', color: c.online),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Port ${finding.port} · ${finding.protocolLabel}',
                  style: kMono.copyWith(
                    fontSize: 11,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 9),
                _VulnField(
                  label: 'Dampak Risiko',
                  value: finding.security.issue,
                  color: color,
                ),
                if (cves.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _VulnField(
                    label: 'Referensi CVE',
                    value: cves.join(', '),
                    color: color,
                    mono: true,
                  ),
                ],
                const SizedBox(height: 8),
                _VulnField(
                  label: 'Saran Perbaikan',
                  value: finding.security.advice,
                  color: color,
                  emphasize: true,
                  icon: Icons.lightbulb_outline_rounded,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: ValueKey(
                        'portscan-copy-command-${finding.protocol.name}-${finding.port}',
                      ),
                      onPressed: onCopyCommand,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Salin Perintah'),
                    ),
                    if (isLocalHost)
                      FilledButton.tonalIcon(
                        key: ValueKey(
                          'portscan-fix-now-${finding.protocol.name}-${finding.port}',
                        ),
                        onPressed: fixing ? null : onFixNow,
                        icon: fixing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.build_circle_outlined, size: 16),
                        label: Text(fixing ? 'Memproses…' : 'Tambal Sekarang'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeBox extends StatelessWidget {
  const _NoticeBox({
    required this.color,
    required this.icon,
    required this.message,
    this.title,
  });

  final Color color;
  final IconData icon;
  final String message;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: c.tintedSurface(color, darkAlpha: 0.11, lightAlpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.tintedBorder(color)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: title != null ? c.textSecondary : c.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.tintedSurface(c.danger, darkAlpha: 0.13, lightAlpha: 0.09),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.tintedBorder(c.danger)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
