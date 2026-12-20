import 'package:lanmonitor/models/scan_settings.dart';
import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/theme.dart';
import 'package:lanmonitor/ui/widgets/common.dart';
import 'package:lanmonitor/utils/subnet.dart';
import 'package:material_ui/material_ui.dart';

/// Dialog pengaturan pemindaian, notifikasi, subnet manual, dan data.
class SettingsDialog extends StatefulWidget {
  const SettingsDialog({super.key, required this.controller});

  final MonitorController controller;

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late ScanSettings _draft;
  late final TextEditingController _subnetController;
  String? _subnetError;

  @override
  void initState() {
    super.initState();
    _draft = widget.controller.settings;
    _subnetController = TextEditingController(text: _draft.subnetOverride ?? '');
  }

  @override
  void dispose() {
    _subnetController.dispose();
    super.dispose();
  }

  void _save() {
    final text = _subnetController.text.trim();
    if (text.isNotEmpty && parseCidr(text) == null) {
      setState(() {
        _subnetError =
            'Format tidak valid. Gunakan IP/prefix, misalnya 192.168.1.0/24.';
      });
      return;
    }
    final next = _draft.copyWith(subnetOverride: text.isEmpty ? null : text);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    widget.controller.updateSettings(next);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Pengaturan disimpan. Pemindaian ulang dimulai…'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _forgetOffline() {
    final removed = widget.controller.forgetOffline();
    setState(() {});
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          removed > 0
              ? '$removed perangkat offline dihapus dari daftar.'
              : 'Tidak ada perangkat offline untuk dihapus.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _resetAll() async {
    final c = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset semua data?'),
        content: const Text(
          'Riwayat perangkat dan pengaturan akan dikembalikan ke bawaan, '
          'lalu LAN Monitor memindai ulang jaringan dari awal.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    navigator.pop();
    await widget.controller.resetAllData();
    await widget.controller.updateSettings(const ScanSettings());
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(content: Text('Semua data telah direset.')),
    );
  }

  String _intervalLabel(int seconds) {
    if (seconds == 0) return 'Nonaktif';
    if (seconds < 60) return '$seconds dtk';
    return '${seconds ~/ 60} mnt';
  }

  String _timeoutLabel(int ms) {
    if (ms % 1000 == 0) return '${ms ~/ 1000} dtk';
    return '${(ms / 1000).toStringAsFixed(1).replaceAll('.', ',')} dtk';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final controller = widget.controller;

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 780),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 14, 16),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: c.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: c.accent.withValues(alpha: 0.25)),
                    ),
                    alignment: Alignment.center,
                    child: Icon(Icons.tune_rounded, color: c.accent, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pengaturan',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Sesuaikan cara LAN Monitor memindai jaringan',
                          style: TextStyle(fontSize: 12.5, color: c.textSecondary),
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
            ),
            Divider(height: 1, color: c.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Section(
                      title: 'Pemindaian Otomatis',
                      description:
                          'Seberapa sering jaringan dipindai ulang di latar belakang untuk mendeteksi perangkat yang baru bergabung atau terputus.',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in kIntervalOptions)
                            _ChoicePill(
                              label: _intervalLabel(option),
                              selected: _draft.intervalSeconds == option,
                              onTap: () => setState(() {
                                _draft = _draft.copyWith(intervalSeconds: option);
                              }),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    _Section(
                      title: 'Batas Waktu Ping',
                      description:
                          'Batas waktu menunggu balasan ping per alamat. Nilai lebih besar lebih teliti untuk Wi-Fi lambat, tetapi pemindaian jadi lebih lama.',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final option in kPingTimeoutOptions)
                            _ChoicePill(
                              label: _timeoutLabel(option),
                              selected: _draft.pingTimeoutMs == option,
                              onTap: () => setState(() {
                                _draft = _draft.copyWith(pingTimeoutMs: option);
                              }),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    _Section(
                      title: 'Subnet Manual (opsional)',
                      description:
                          'Kosongkan untuk memakai subnet antarmuka secara otomatis. Isi bila ingin memindai rentang lain, misalnya 192.168.1.0/24. Rentang dibatasi maksimal 254 alamat.',
                      child: TextField(
                        controller: _subnetController,
                        style: kMono.copyWith(
                          fontSize: 13,
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Otomatis — contoh: 192.168.1.0/24',
                          errorText: _subnetError,
                          errorMaxLines: 3,
                          prefixIcon: Icon(
                            Icons.lan_outlined,
                            size: 18,
                            color: c.textSecondary,
                          ),
                          suffixIcon: _subnetController.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Kosongkan',
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () => setState(() {
                                    _subnetController.clear();
                                    _subnetError = null;
                                  }),
                                ),
                        ),
                        onChanged: (_) {
                          if (_subnetError != null) {
                            setState(() => _subnetError = null);
                          } else {
                            setState(() {});
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 22),
                    const SectionLabel('Opsi Pemindaian'),
                    const SizedBox(height: 6),
                    _SwitchRow(
                      icon: Icons.lan_rounded,
                      title: 'Pindai port umum',
                      description:
                          'Memeriksa 26 port TCP umum (HTTP, SSH, SMB, printer, dll.) untuk mengenali jenis perangkat. Sedikit lebih lambat.',
                      value: _draft.scanPorts,
                      onChanged: (v) =>
                          setState(() => _draft = _draft.copyWith(scanPorts: v)),
                    ),
                    _SwitchRow(
                      icon: Icons.badge_outlined,
                      title: 'Deteksi nama NetBIOS',
                      description:
                          'Mengambil nama komputer Windows dari jaringan lokal.',
                      value: _draft.resolveNetbios,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(resolveNetbios: v),
                      ),
                    ),
                    _SwitchRow(
                      icon: Icons.dns_outlined,
                      title: 'Reverse DNS',
                      description:
                          'Mencari nama host perangkat melalui server DNS jaringan.',
                      value: _draft.reverseDns,
                      onChanged: (v) =>
                          setState(() => _draft = _draft.copyWith(reverseDns: v)),
                    ),
                    _SwitchRow(
                      icon: Icons.notification_add_outlined,
                      title: 'Notifikasi perangkat baru',
                      description:
                          'Menampilkan banner dan tanda BARU saat perangkat yang belum pernah terlihat bergabung ke jaringan.',
                      value: _draft.notifyNewDevices,
                      onChanged: (v) => setState(
                        () => _draft = _draft.copyWith(notifyNewDevices: v),
                      ),
                    ),
                    const SizedBox(height: 22),
                    const SectionLabel('Data & Penyimpanan'),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.surfaceAlt,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: controller.offlineCount == 0
                                    ? null
                                    : _forgetOffline,
                                icon: const Icon(Icons.cleaning_services_outlined,
                                    size: 17),
                                label: Text(
                                  'Hapus Offline (${controller.offlineCount})',
                                ),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: c.danger,
                                  side: BorderSide(
                                    color: c.danger.withValues(alpha: 0.4),
                                  ),
                                ),
                                onPressed: _resetAll,
                                icon: const Icon(Icons.restart_alt_rounded, size: 17),
                                label: const Text('Reset Semua Data'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Lokasi data:',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          SelectableText(
                            controller.dataPath,
                            style: kMono.copyWith(
                              fontSize: 11.5,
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
            Divider(height: 1, color: c.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cancelButton = TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Batal'),
                  );
                  final saveButton = FilledButton.icon(
                    onPressed: _save,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Simpan & Pindai'),
                  );
                  if (constraints.maxWidth < 340) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        saveButton,
                        const SizedBox(height: 6),
                        cancelButton,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      cancelButton,
                      const Spacer(),
                      saveButton,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.description,
    required this.child,
  });

  final String title;
  final String description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          description,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: c.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        child,
      ],
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? c.accent.withValues(alpha: 0.16)
                : c.surfaceAlt,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? c.accent : c.border,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.textPrimary : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: c.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.border),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 17, color: c.textSecondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
