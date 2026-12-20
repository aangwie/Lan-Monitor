import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:lanmonitor/models/device.dart';
import 'package:lanmonitor/models/port_catalog.dart';
import 'package:lanmonitor/models/router_state.dart';
import 'package:lanmonitor/services/network_parser.dart';
import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/theme.dart';
import 'package:lanmonitor/ui/widgets/common.dart';
import 'package:lanmonitor/ui/widgets/port_scan_dialog.dart';
import 'package:lanmonitor/utils/formatters.dart';
import 'package:lanmonitor/utils/mac_utils.dart';
import 'package:material_ui/material_ui.dart';

/// Dialog detail satu perangkat: informasi lengkap, daftar port terbuka,
/// ping, salin IP/MAC, dan hapus dari daftar.
class DeviceDetailDialog extends StatefulWidget {
  const DeviceDetailDialog({
    super.key,
    required this.controller,
    required this.device,
  });

  final MonitorController controller;
  final Device device;

  @override
  State<DeviceDetailDialog> createState() => _DeviceDetailDialogState();
}

class _DeviceDetailDialogState extends State<DeviceDetailDialog> {
  bool _pinging = false;
  String? _pingOutput;
  bool? _pingOk;

  Future<void> _ping() async {
    setState(() {
      _pinging = true;
      _pingOutput = null;
      _pingOk = null;
    });
    String output;
    try {
      output = await widget.controller.pingHost(widget.device.ip);
    } catch (e) {
      output = 'Ping gagal: $e';
    }
    if (!mounted) return;
    setState(() {
      _pinging = false;
      _pingOutput = output;
      _pingOk = pingSucceeded(output);
    });
  }

  Future<void> _openRouterGuide() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _RouterBlockDialog(
        controller: widget.controller,
        device: widget.device,
      ),
    );
  }

  Future<void> _openPortScan() async {
    await showDialog<void>(
      context: context,
      builder: (_) => PortScanDialog(
        controller: widget.controller,
        initialHost: widget.device.ip,
        deviceName: widget.device.displayName,
      ),
    );
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text('$label disalin: $text'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = widget.device;
    final screenSize = MediaQuery.sizeOf(context);
    final screenWidth = screenSize.width;
    final dialogMaxHeight = screenSize.height < 560
        ? double.infinity
        : screenSize.height - 40;

    final infoItems = <({String label, String value, bool mono})>[
      (label: 'Alamat IP', value: d.ip, mono: true),
      (label: 'Alamat MAC', value: d.mac ?? 'Tidak diketahui', mono: true),
      (label: 'Vendor', value: d.vendor ?? 'Tidak diketahui', mono: false),
      (label: 'Hostname', value: d.hostname ?? '—', mono: false),
      (label: 'Jaringan', value: d.network.isEmpty ? '—' : d.network, mono: true),
      (label: 'Tipe Perangkat', value: d.kind.label, mono: false),
      (label: 'Pertama Terlihat', value: formatDateTime(d.firstSeen), mono: false),
      (
        label: 'Terakhir Terlihat',
        value: '${formatDateTime(d.lastSeen)} · ${formatRelative(d.lastSeen)}',
        mono: false
      ),
    ];

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 600,
          maxHeight: screenWidth < 700 ? double.infinity : dialogMaxHeight,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DeviceIconBubble(kind: d.kind, size: 56, online: d.online),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: c.textPrimary,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusBadge(online: d.online),
                            KindChip(kind: d.kind),
                            if (d.isNew) const NewBadge(),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              // Grid informasi
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 430 ? 2 : 1;
                  final width = columns == 2
                      ? (constraints.maxWidth - 10) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final item in infoItems)
                        SizedBox(
                          width: width,
                          child: _InfoTile(
                            label: item.label,
                            value: item.value,
                            mono: item.mono,
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              // Port terbuka
              Row(
                children: [
                  const SectionLabel('Port Terbuka'),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.surfaceAlt,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.border),
                    ),
                    child: Text(
                      '${d.openPorts.length}',
                      style: kMono.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (d.openPorts.isEmpty)
                Text(
                  widget.controller.settings.scanPorts
                      ? 'Tidak ada port umum yang terbuka. Perangkat bisa jadi dilindungi firewall.'
                      : 'Pemindaian port sedang dinonaktifkan di Pengaturan.',
                  style: TextStyle(fontSize: 12.5, color: c.textSecondary, height: 1.4),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final port in d.openPorts)
                      PortChip(port: port, showService: true),
                  ],
                ),
              if (d.openPorts.any((p) => serviceForPort(p) == null)) ...[
                const SizedBox(height: 8),
                Text(
                  'Port tanpa nama layanan adalah port TCP umum yang tidak ada di katalog layanan.',
                  style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                ),
              ],
              if (d.openPorts.isNotEmpty)
                Builder(
                  builder: (context) {
                    final risky = d.openPorts
                        .map((p) => (port: p, security: securityForPort(p)))
                        .where(
                          (e) => e.security.risk.rank >= PortRisk.medium.rank,
                        )
                        .toList()
                      ..sort((a, b) {
                        final byRisk = b.security.risk.rank
                            .compareTo(a.security.risk.rank);
                        return byRisk != 0 ? byRisk : a.port.compareTo(b.port);
                      });
                    if (risky.isEmpty) return const SizedBox.shrink();
                    final worstColor =
                        portRiskColor(context, risky.first.security.risk);
                    final preview = risky
                        .take(3)
                        .map(
                          (e) =>
                              '${e.port} ${portServiceLabel(e.port)} (${e.security.risk.label})',
                        )
                        .join(', ');
                    return Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: c.tintedSurface(
                            worstColor,
                            darkAlpha: 0.10,
                            lightAlpha: 0.07,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: c.tintedBorder(worstColor)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: worstColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.gpp_maybe_rounded,
                                size: 17,
                                color: worstColor,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 7,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        'Potensi Celah Keamanan (${risky.length})',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                      RiskBadge(
                                        risk: risky.first.security.risk,
                                        dense: true,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '$preview${risky.length > 3 ? ', +${risky.length - 3} lainnya' : ''}. '
                                    'Tekan Scan Port untuk detail & saran perbaikan.',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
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
                    );
                  },
                ),
              if (_pingOutput != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 190),
                  decoration: BoxDecoration(
                    color: c.surfaceAlt,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: (_pingOk == true ? c.online : c.danger)
                          .withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                        child: Row(
                          children: [
                            Icon(
                              _pingOk == true
                                  ? Icons.check_circle_rounded
                                  : Icons.cancel_rounded,
                              size: 17,
                              color: _pingOk == true ? c.online : c.danger,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _pingOk == true
                                  ? 'Host merespons ping'
                                  : 'Tidak ada balasan ping',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: c.border),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(
                            _pingOutput!,
                            style: kMono.copyWith(
                              fontSize: 11.5,
                              height: 1.45,
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: c.warning,
                      side: BorderSide(color: c.warning.withValues(alpha: 0.45)),
                    ),
                    onPressed: _openRouterGuide,
                    icon: const Icon(Icons.block_rounded, size: 17),
                    label: const Text('Blokir di Router'),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: c.danger),
                    onPressed: () {
                      widget.controller.forgetDevice(d.id);
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Hapus dari Daftar'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        d.mac == null ? null : () => _copy(d.mac!, 'Alamat MAC'),
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    label: const Text('Salin MAC'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pinging ? null : _ping,
                    icon: _pinging
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_ping_rounded, size: 17),
                    label: Text(_pinging ? 'Melakukan ping…' : 'Ping'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openPortScan,
                    icon: const Icon(Icons.security_rounded, size: 17),
                    label: const Text('Scan Port'),
                  ),
                  FilledButton.icon(
                    onPressed: () => _copy(d.ip, 'Alamat IP'),
                    icon: const Icon(Icons.copy_all_rounded, size: 17),
                    label: const Text('Salin IP'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value, required this.mono});

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: (mono ? kMono : const TextStyle()).copyWith(
              fontSize: mono ? 12.5 : 13,
              fontWeight: FontWeight.w600,
              color: c.textPrimary,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog blokir perangkat lewat router:
/// - login akun admin router (ZTE F672Y) dan blokir/buka blokir otomatis
///   memakai Access Control Wi-Fi (kebijakan `Ban` + aturan MAC per SSID);
/// - panduan manual (salin MAC, buka halaman admin router di browser).
class _RouterBlockDialog extends StatefulWidget {
  const _RouterBlockDialog({required this.controller, required this.device});

  final MonitorController controller;
  final Device device;

  @override
  State<_RouterBlockDialog> createState() => _RouterBlockDialogState();
}

class _RouterBlockDialogState extends State<_RouterBlockDialog> {
  late final TextEditingController _userController;
  late final TextEditingController _passwordController;
  bool _obscurePassword = true;
  late bool _remember;
  bool _opening = false;
  String? _formError;

  @override
  void initState() {
    super.initState();
    final settings = widget.controller.routerSettings;
    _userController = TextEditingController(text: settings.username);
    _passwordController = TextEditingController(text: settings.password);
    _remember = settings.rememberPassword;
  }

  @override
  void dispose() {
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  Future<void> _connect() async {
    final user = _userController.text.trim();
    final pass = _passwordController.text;
    if (user.isEmpty || pass.isEmpty) {
      setState(() {
        _formError = 'Nama pengguna dan kata sandi admin router wajib diisi.';
      });
      return;
    }
    setState(() => _formError = null);
    final ok = await widget.controller.connectRouter(
      username: user,
      password: pass,
      rememberPassword: _remember,
    );
    if (!mounted) return;
    if (ok) {
      final active = widget.controller.routerSnapshot?.activeAps.length ?? 0;
      _showSnack('Terhubung ke router. $active SSID Wi-Fi aktif terdeteksi.');
    } else {
      final error = widget.controller.routerError;
      if (error != null) _showSnack(error);
    }
  }

  Future<void> _disconnect() async {
    await widget.controller.disconnectRouter();
  }

  Future<void> _refresh() async {
    final ok = await widget.controller.refreshRouter();
    if (!mounted) return;
    if (!ok) {
      final error = widget.controller.routerError;
      if (error != null) _showSnack(error);
    }
  }

  Future<void> _block() async {
    final c = context.colors;
    final d = widget.device;
    final active =
        widget.controller.routerSnapshot?.activeAps ?? const <RouterApInfo>[];
    final ssidList = active.map((ap) => ap.ssidLabel).toSet().join(', ');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Blokir perangkat di router?'),
        content: Text(
          '${d.displayName} (${d.mac ?? 'MAC tidak diketahui'}) akan ditolak '
          'bergabung ke Wi-Fi router'
          '${ssidList.isEmpty ? '' : ' ($ssidList)'} dan tidak bisa mengakses '
          'internet sampai blokirnya dibuka.\n\n'
          'Perangkat yang terhubung lewat kabel LAN tidak terpengaruh. '
          'Anda dapat membuka blokirnya kembali kapan saja dari dialog ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: c.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, Blokir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await widget.controller.blockDeviceAtRouter(d);
    if (!mounted) return;
    if (ok) {
      _showSnack('${d.displayName} diblokir di router.');
    } else {
      final error = widget.controller.routerError;
      if (error != null) _showSnack(error);
    }
  }

  Future<void> _unblock() async {
    final d = widget.device;
    final ok = await widget.controller.unblockDeviceAtRouter(d);
    if (!mounted) return;
    if (ok) {
      _showSnack('Blokir ${d.displayName} dibuka di router.');
    } else {
      final error = widget.controller.routerError;
      if (error != null) _showSnack(error);
    }
  }

  Future<void> _openAdmin() async {
    setState(() => _opening = true);
    final ok = await widget.controller.openRouterAdmin();
    if (!mounted) return;
    setState(() => _opening = false);
    _showSnack(
      ok
          ? 'Membuka ${widget.controller.routerAdminUrl} di browser…'
          : 'Tidak dapat membuka browser. Buka alamat admin router secara manual.',
    );
  }

  void _copyMac() {
    final mac = widget.device.mac;
    if (mac == null) return;
    Clipboard.setData(ClipboardData(text: mac));
    _showSnack('Alamat MAC disalin: $mac');
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              final c = context.colors;
              final connected = controller.routerConnected;
              final busy = controller.routerBusy;
              final connecting = busy && controller.routerBusyAction == 'connect';
              final error = _formError ?? controller.routerError;
              final adminUrl = controller.routerAdminUrl;
              final gateway = controller.routerGateway;

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeader(context),
                  const SizedBox(height: 16),
                  _buildDeviceCard(context),
                  const SizedBox(height: 16),
                  if (connected)
                    ..._buildConnectedSection(context, error: error)
                  else
                    ..._buildLoginSection(
                      context,
                      error: error,
                      busy: busy,
                      connecting: connecting,
                      adminUrl: adminUrl,
                      gateway: gateway,
                    ),
                  const SizedBox(height: 18),
                  Divider(height: 1, color: c.border),
                  const SizedBox(height: 14),
                  ..._buildManualGuide(context, adminUrl: adminUrl),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final c = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: c.warning.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.warning.withValues(alpha: 0.3)),
          ),
          alignment: Alignment.center,
          child: Icon(Icons.block_rounded, color: c.warning, size: 23),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Blokir Perangkat di Router',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Blokir otomatis via Access Control Wi-Fi router ZTE, '
                'atau panduan manual',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Tutup panduan',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }

  Widget _buildDeviceCard(BuildContext context) {
    final c = context.colors;
    final d = widget.device;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            d.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              Text(
                'IP ${d.ip}',
                style: kMono.copyWith(fontSize: 12, color: c.textSecondary),
              ),
              Text(
                d.mac == null ? 'MAC tidak diketahui' : 'MAC ${d.mac}',
                style: kMono.copyWith(fontSize: 12, color: c.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _errorBox(BuildContext context, String message) {
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.danger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 17, color: c.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildLoginSection(
    BuildContext context, {
    required String? error,
    required bool busy,
    required bool connecting,
    required String? adminUrl,
    required String? gateway,
  }) {
    final c = context.colors;
    return [
      Row(
        children: [
          Icon(Icons.admin_panel_settings_rounded, size: 18, color: c.accent),
          const SizedBox(width: 8),
          Text(
            'Akun Admin Router',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        'Masukkan nama pengguna dan kata sandi admin router untuk login '
        'dari aplikasi. Kredensial hanya dikirim ke router di alamat bawah.',
        style: TextStyle(
          fontSize: 12.5,
          height: 1.45,
          color: c.textSecondary,
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _userController,
        enabled: !busy,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          labelText: 'Nama pengguna',
          hintText: 'mis. user atau admin',
          prefixIcon: Icon(Icons.person_outline_rounded, size: 19),
          isDense: true,
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _passwordController,
        enabled: !busy,
        obscureText: _obscurePassword,
        onSubmitted: (_) {
          if (!busy) _connect();
        },
        decoration: InputDecoration(
          labelText: 'Kata sandi',
          prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19),
          suffixIcon: IconButton(
            tooltip: _obscurePassword
                ? 'Tampilkan kata sandi'
                : 'Sembunyikan kata sandi',
            onPressed: () {
              setState(() => _obscurePassword = !_obscurePassword);
            },
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 19,
            ),
          ),
          isDense: true,
        ),
      ),
      const SizedBox(height: 6),
      InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: busy
            ? null
            : () => setState(() => _remember = !_remember),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 32,
                height: 32,
                child: Checkbox(
                  value: _remember,
                  onChanged: busy
                      ? null
                      : (value) {
                          setState(() => _remember = value ?? false);
                        },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ingat akun & kata sandi di komputer ini',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        r'Disimpan lokal di %APPDATA%\LANMonitor\router.json '
                        'tanpa enkripsi. Kosongkan centang bila tidak ingin '
                        'kata sandi disimpan.',
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.35,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      if (error != null) ...[
        const SizedBox(height: 8),
        _errorBox(context, error),
      ],
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: busy || adminUrl == null || gateway == null
              ? null
              : _connect,
          icon: connecting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.login_rounded, size: 17),
          label: Text(connecting ? 'Menghubungkan…' : 'Hubungkan ke Router'),
        ),
      ),
      if (gateway == null) ...[
        const SizedBox(height: 6),
        Text(
          'Gateway router tidak diketahui untuk antarmuka ini. Pilih '
          'antarmuka Wi-Fi/LAN yang terhubung ke router.',
          style: TextStyle(fontSize: 11.5, height: 1.4, color: c.danger),
        ),
      ],
      const SizedBox(height: 8),
      Text(
        'Blokir otomatis terverifikasi untuk router ZTE F672Y (web UI ZTE). '
        'Koneksi hanya lewat HTTP lokal ke gateway router.',
        style: TextStyle(
          fontSize: 11,
          height: 1.4,
          color: c.textSecondary,
        ),
      ),
    ];
  }

  List<Widget> _buildConnectedSection(
    BuildContext context, {
    required String? error,
  }) {
    final c = context.colors;
    final d = widget.device;
    final controller = widget.controller;
    final adminUrl = controller.routerAdminUrl;
    final snapshot = controller.routerSnapshot;
    final blockStatus = snapshot?.blockStatusFor(d.mac);
    final active = blockStatus?.activeAps ?? const <RouterApInfo>[];
    final blockedAps = blockStatus?.blockedAps ?? const <RouterApInfo>[];
    final rules = blockStatus?.rules ?? const <RouterAclRule>[];
    final fullyBlocked = blockStatus?.isFullyBlocked ?? false;
    final partiallyBlocked =
        (blockStatus?.isBlocked ?? false) && !fullyBlocked;

    final mac = normalizeMac(d.mac)?.toLowerCase();
    final selfOrGateway = controller.isSelfOrGatewayDevice(d);
    final canBlock = mac != null && !selfOrGateway && active.isNotEmpty;
    final busy = controller.routerBusy;
    final action = controller.routerBusyAction;
    final blocking = action != null && mac != null && action == 'block:$mac';
    final unblocking =
        action != null && mac != null && action == 'unblock:$mac';
    final refreshing = action == 'refresh';
    final ssidLabels = active.map((ap) => ap.ssidLabel).toSet().join(', ');
    final ruleCount = snapshot?.rules.length ?? 0;

    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: BoxDecoration(
          color: c.online.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.online.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(Icons.verified_user_rounded, size: 19, color: c.online),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Terhubung ke router',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${adminUrl ?? 'gateway'} · ${active.length} SSID aktif · '
                    '$ruleCount aturan',
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Muat ulang status router',
              onPressed: busy ? null : _refresh,
              icon: refreshing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 19),
            ),
            TextButton(
              onPressed: busy ? null : _disconnect,
              child: const Text('Putuskan'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      Text(
        'Blokir Otomatis (Access Control Wi-Fi)',
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
        ),
      ),
      const SizedBox(height: 6),
      if (active.isEmpty)
        Text(
          'Tidak ada SSID Wi-Fi yang aktif di router. Aktifkan minimal satu '
          'SSID Wi-Fi agar perangkat dapat diblokir lewat Access Control.',
          style: TextStyle(fontSize: 12.5, height: 1.45, color: c.danger),
        )
      else
        Text(
          'SSID aktif: $ssidLabels',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: c.textSecondary,
          ),
        ),
      const SizedBox(height: 10),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: fullyBlocked || partiallyBlocked
              ? c.danger.withValues(alpha: 0.08)
              : c.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: fullyBlocked || partiallyBlocked
                ? c.danger.withValues(alpha: 0.35)
                : c.border,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              fullyBlocked || partiallyBlocked
                  ? Icons.block_rounded
                  : Icons.shield_outlined,
              size: 19,
              color: fullyBlocked || partiallyBlocked
                  ? c.danger
                  : c.textSecondary,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fullyBlocked
                        ? 'Diblokir di router'
                        : partiallyBlocked
                            ? 'Diblokir sebagian di router'
                            : 'Belum diblokir di router',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    fullyBlocked || partiallyBlocked
                        ? 'Ditolak di ${blockedAps.length} dari '
                            '${active.length} SSID aktif'
                            '${rules.isEmpty ? '' : ' · ${rules.length} aturan MAC'}'
                            '. Perangkat ditolak bergabung ke Wi-Fi sampai '
                            'blokirnya dibuka.'
                        : 'Belum ada aturan Access Control yang menolak MAC '
                            'perangkat ini di SSID aktif.',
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
      const SizedBox(height: 10),
      if (mac == null)
        Text(
          'Alamat MAC perangkat belum diketahui, jadi belum bisa diblokir '
          'otomatis. Lakukan pemindaian ulang saat perangkat aktif.',
          style: TextStyle(fontSize: 11.5, height: 1.4, color: c.danger),
        )
      else if (selfOrGateway)
        Text(
          'Perangkat ini adalah komputer ini sendiri atau router/gateway, '
          'sehingga tidak bisa diblokir dari aplikasi.',
          style: TextStyle(fontSize: 11.5, height: 1.4, color: c.danger),
        )
      else
        Text(
          'Blokir otomatis hanya mencakup perangkat yang terhubung lewat '
          'Wi-Fi (Access Control per SSID). Perangkat kabel LAN, atau '
          'perangkat yang berganti MAC acak, tidak tercakup.',
          style: TextStyle(
            fontSize: 11.5,
            height: 1.4,
            color: c.textSecondary,
          ),
        ),
      if (error != null) ...[
        const SizedBox(height: 10),
        _errorBox(context, error),
      ],
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: c.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: busy || !canBlock || fullyBlocked ? null : _block,
            icon: blocking
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.block_rounded, size: 17),
            label: Text(
              blocking
                  ? 'Memblokir…'
                  : partiallyBlocked
                      ? 'Blokir di SSID Lainnya'
                      : 'Blokir Sekarang',
            ),
          ),
          OutlinedButton.icon(
            onPressed: busy || rules.isEmpty || unblocking ? null : _unblock,
            icon: unblocking
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.lock_open_rounded, size: 17),
            label: Text(unblocking ? 'Membuka blokir…' : 'Buka Blokir'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildManualGuide(
    BuildContext context, {
    required String? adminUrl,
  }) {
    final c = context.colors;
    final d = widget.device;
    return [
      Text(
        'Panduan Manual',
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        'Jika ingin mengatur sendiri lewat browser: pengaturan MAC filter / '
        'Access Control berada di dalam router dan memerlukan login admin. '
        'Ikuti langkah berikut:',
        style: TextStyle(
          fontSize: 12.5,
          height: 1.5,
          color: c.textSecondary,
        ),
      ),
      const SizedBox(height: 10),
      const _GuideStep(
        number: 1,
        text:
            'Buka halaman admin router dengan tombol di bawah, lalu login '
            'memakai akun admin router Anda.',
      ),
      const _GuideStep(
        number: 2,
        text:
            'Di router ZTE: buka WLAN Advanced → Access Control, pilih Black '
            'List (Ban), tambahkan aturan MAC untuk SSID yang aktif. Di router '
            'lain: cari menu Access Control, MAC Filter, Parental Control, '
            'atau Firewall.',
      ),
      const _GuideStep(
        number: 3,
        text:
            'Tambahkan alamat MAC perangkat di atas (gunakan tombol Salin '
            'MAC), lalu simpan pengaturan.',
      ),
      const _GuideStep(
        number: 4,
        text:
            'Perangkat akan kehilangan akses ke jaringan router sampai entri '
            'MAC tersebut dihapus kembali.',
      ),
      const SizedBox(height: 6),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.warning.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.warning.withValues(alpha: 0.3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, size: 17, color: c.warning),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Memblokir MAC memutus akses internet perangkat tersebut dari '
                'seluruh jaringan router, bukan hanya dari komputer ini. '
                'Pastikan Anda berhak mengelola jaringan dan perangkat yang '
                'bersangkutan. Perangkat dengan MAC acak dapat berganti '
                'alamat MAC.',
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
      Text(
        'Alamat admin router:',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: c.textSecondary,
        ),
      ),
      const SizedBox(height: 3),
      SelectableText(
        adminUrl ?? 'Tidak tersedia (gateway tidak diketahui)',
        style: kMono.copyWith(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        ),
      ),
      const SizedBox(height: 16),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: 8,
        runSpacing: 8,
        children: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Tutup'),
          ),
          OutlinedButton.icon(
            onPressed: d.mac == null ? null : _copyMac,
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: const Text('Salin MAC'),
          ),
          FilledButton.icon(
            onPressed: _opening || adminUrl == null ? null : _openAdmin,
            icon: _opening
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.open_in_browser_rounded, size: 17),
            label: Text(_opening ? 'Membuka…' : 'Buka Admin Router'),
          ),
        ],
      ),
    ];
  }
}

class _GuideStep extends StatelessWidget {
  const _GuideStep({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: 0.14),
              shape: BoxShape.circle,
              border: Border.all(color: c.accent.withValues(alpha: 0.35)),
            ),
            alignment: Alignment.center,
            child: Text(
              '$number',
              style: kMono.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: c.textPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
