import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:lanmonitor/app_info.dart';
import 'package:lanmonitor/models/device.dart';
import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/theme.dart';
import 'package:lanmonitor/ui/widgets/common.dart';
import 'package:lanmonitor/ui/widgets/device_detail_dialog.dart';
import 'package:lanmonitor/ui/widgets/overview.dart';
import 'package:lanmonitor/ui/widgets/radar_logo.dart';
import 'package:lanmonitor/ui/widgets/settings_dialog.dart';
import 'package:lanmonitor/ui/widgets/top_bar.dart';
import 'package:lanmonitor/utils/formatters.dart';
import 'package:material_ui/material_ui.dart';

enum DeviceFilter { all, online, offline, newDevices }

/// Tata letak kolom daftar perangkat sesuai lebar jendela.
class DeviceListLayout {
  const DeviceListLayout({
    required this.deviceFlex,
    required this.ipFlex,
    required this.macFlex,
    required this.kindFlex,
    required this.portsFlex,
    required this.statusFlex,
    required this.showMac,
    required this.showKind,
    required this.showPorts,
    required this.compact,
  });

  final int deviceFlex;
  final int ipFlex;
  final int macFlex;
  final int kindFlex;
  final int portsFlex;
  final int statusFlex;
  final bool showMac;
  final bool showKind;
  final bool showPorts;
  final bool compact;

  static const wide = DeviceListLayout(
    deviceFlex: 30,
    ipFlex: 12,
    macFlex: 16,
    kindFlex: 14,
    portsFlex: 15,
    statusFlex: 13,
    showMac: true,
    showKind: true,
    showPorts: true,
    compact: false,
  );

  static const medium = DeviceListLayout(
    deviceFlex: 34,
    ipFlex: 16,
    macFlex: 0,
    kindFlex: 16,
    portsFlex: 18,
    statusFlex: 16,
    showMac: false,
    showKind: true,
    showPorts: true,
    compact: false,
  );

  static const narrow = DeviceListLayout(
    deviceFlex: 46,
    ipFlex: 24,
    macFlex: 0,
    kindFlex: 0,
    portsFlex: 0,
    statusFlex: 30,
    showMac: false,
    showKind: false,
    showPorts: false,
    compact: true,
  );

  factory DeviceListLayout.forWidth(double width) {
    if (width >= 1180) return wide;
    if (width >= 900) return medium;
    return narrow;
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.controller,
    required this.themeMode,
    required this.onToggleTheme,
  });

  final MonitorController controller;
  final ThemeMode themeMode;
  final VoidCallback onToggleTheme;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _searchController = TextEditingController();
  DeviceFilter _filter = DeviceFilter.all;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
    unawaited(widget.controller.init());
  }

  void _onSearchChanged() {
    final q = _searchController.text;
    if (q != _query) setState(() => _query = q);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  void _resetFilter() {
    _searchController.clear();
    setState(() {
      _filter = DeviceFilter.all;
      _query = '';
    });
  }

  Future<void> _openSettings() async {
    await showDialog<void>(
      context: context,
      builder: (_) => SettingsDialog(controller: widget.controller),
    );
  }

  Future<void> _openDevice(Device device) async {
    widget.controller.markSeen(device.id);
    await showDialog<void>(
      context: context,
      builder: (_) => DeviceDetailDialog(
        controller: widget.controller,
        device: device,
      ),
    );
  }

  Future<void> _exportCsv() async {
    final ctrl = widget.controller;
    final messenger = ScaffoldMessenger.of(context);
    if (ctrl.devices.isEmpty) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(content: Text('Belum ada perangkat untuk diekspor.')),
      );
      return;
    }
    try {
      final path = await ctrl.exportCsv();
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('CSV berhasil diekspor ke:\n$path'),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: 'Salin Path',
            onPressed: () => Clipboard.setData(ClipboardData(text: path)),
          ),
        ),
      );
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text('Gagal mengekspor CSV: $e')),
      );
    }
  }

  List<Device> _filteredDevices(MonitorController ctrl) {
    final q = _query.trim().toLowerCase();
    return ctrl.devices.where((d) {
      switch (_filter) {
        case DeviceFilter.all:
          break;
        case DeviceFilter.online:
          if (!d.online) return false;
          break;
        case DeviceFilter.offline:
          if (d.online) return false;
          break;
        case DeviceFilter.newDevices:
          if (!d.isNew) return false;
          break;
      }
      if (q.isEmpty) return true;
      final haystack = [
        d.displayName,
        d.hostname ?? '',
        d.ip,
        d.mac ?? '',
        d.vendor ?? '',
        d.kind.label,
      ].join(' ').toLowerCase();
      return haystack.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Scaffold(
          backgroundColor: c.background,
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [c.backgroundTop, c.background],
                stops: const [0.0, 0.45],
              ),
            ),
            child: SafeArea(
              child: Column(
                children: [
                  TopBar(
                    controller: ctrl,
                    themeMode: widget.themeMode,
                    onToggleTheme: widget.onToggleTheme,
                    onOpenSettings: _openSettings,
                  ),
                  Expanded(
                    child: !ctrl.ready
                        ? const _LoadingView()
                        : _buildContent(context, ctrl),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, MonitorController ctrl) {
    if (ctrl.selectedInterface == null) {
      return _NoNetworkView(controller: ctrl);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final pageWidth = constraints.maxWidth;
        final hPad = pageWidth >= 1300 ? 32.0 : 18.0;
        final layout = DeviceListLayout.forWidth(pageWidth);
        final devices = _filteredDevices(ctrl);
        final hasActiveFilter =
            _filter != DeviceFilter.all || _query.trim().isNotEmpty;

        Widget box(Widget child, {EdgeInsets? padding}) => SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1380),
                  child: Padding(
                    padding: padding ??
                        EdgeInsets.symmetric(horizontal: hPad),
                    child: child,
                  ),
                ),
              ),
            );

        return Scrollbar(
          child: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
              box(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ctrl.showNewBanner) ...[
                      NewDeviceBanner(controller: ctrl),
                      const SizedBox(height: 14),
                    ],
                    if (ctrl.error != null) ...[
                      ErrorBanner(controller: ctrl),
                      const SizedBox(height: 14),
                    ],
                    NetworkOverviewCard(controller: ctrl),
                    const SizedBox(height: 14),
                    StatCards(controller: ctrl),
                    if (ctrl.scanning) ...[
                      const SizedBox(height: 14),
                      ScanProgressCard(controller: ctrl),
                    ],
                  ],
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 22)),
              box(
                _DevicePanelHeader(
                  controller: ctrl,
                  layout: layout,
                  filter: _filter,
                  query: _query,
                  searchController: _searchController,
                  onFilterChanged: (f) => setState(() => _filter = f),
                  onExport: _exportCsv,
                  shownCount: devices.length,
                ),
              ),
              if (devices.isEmpty)
                box(
                  _EmptyDevicePanel(
                    controller: ctrl,
                    hasActiveFilter: hasActiveFilter,
                    onResetFilter: _resetFilter,
                  ),
                )
              else
                SliverList.builder(
                  itemCount: devices.length,
                  itemBuilder: (context, index) {
                    final device = devices[index];
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1380),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: hPad),
                          child: _DeviceRow(
                            device: device,
                            layout: layout,
                            isLast: index == devices.length - 1,
                            onTap: () => _openDevice(device),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              box(
                const Padding(
                  padding: EdgeInsets.only(top: 14),
                  child: _FooterNote(),
                ),
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 26),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const RadarLogo(active: true, size: 64),
          const SizedBox(height: 18),
          Text(
            'Menyiapkan pemantau jaringan…',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _NoNetworkView extends StatelessWidget {
  const _NoNetworkView({required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: c.surfaceAlt,
                  borderRadius: BorderRadius.circular(26),
                  border: Border.all(color: c.border),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.wifi_off_rounded, size: 38, color: c.textSecondary),
              ),
              const SizedBox(height: 20),
              Text(
                'Tidak ada koneksi jaringan',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'LAN Monitor tidak menemukan antarmuka jaringan aktif. '
                'Sambungkan perangkat ini ke Wi-Fi atau kabel LAN, lalu deteksi ulang.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, height: 1.5, color: c.textSecondary),
              ),
              if (controller.error != null) ...[
                const SizedBox(height: 12),
                Text(
                  controller.error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: c.danger),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: controller.refreshInterfaces,
                icon: const Icon(Icons.refresh_rounded, size: 19),
                label: const Text('Deteksi Ulang'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DevicePanelHeader extends StatelessWidget {
  const _DevicePanelHeader({
    required this.controller,
    required this.layout,
    required this.filter,
    required this.query,
    required this.searchController,
    required this.onFilterChanged,
    required this.onExport,
    required this.shownCount,
  });

  final MonitorController controller;
  final DeviceListLayout layout;
  final DeviceFilter filter;
  final String query;
  final TextEditingController searchController;
  final ValueChanged<DeviceFilter> onFilterChanged;
  final VoidCallback onExport;
  final int shownCount;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final total = controller.totalCount;

    final titleBlock = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: c.accent.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: Icon(Icons.devices_rounded, color: c.accent, size: 20),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Perangkat Terdeteksi',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: c.textPrimary,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$total tercatat · $shownCount ditampilkan',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: c.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );

    final filters = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _FilterTab(
          key: const ValueKey('filter-semua'),
          label: 'Semua',
          count: total,
          selected: filter == DeviceFilter.all,
          color: c.accent,
          onTap: () => onFilterChanged(DeviceFilter.all),
        ),
        _FilterTab(
          key: const ValueKey('filter-online'),
          label: 'Online',
          count: controller.onlineCount,
          selected: filter == DeviceFilter.online,
          color: c.online,
          onTap: () => onFilterChanged(DeviceFilter.online),
        ),
        _FilterTab(
          key: const ValueKey('filter-offline'),
          label: 'Offline',
          count: controller.offlineCount,
          selected: filter == DeviceFilter.offline,
          color: c.offline,
          onTap: () => onFilterChanged(DeviceFilter.offline),
        ),
        _FilterTab(
          key: const ValueKey('filter-baru'),
          label: 'Baru',
          count: controller.newCount,
          selected: filter == DeviceFilter.newDevices,
          color: c.warning,
          onTap: () => onFilterChanged(DeviceFilter.newDevices),
        ),
      ],
    );

    final searchField = TextField(
      controller: searchController,
      style: TextStyle(fontSize: 13, color: c.textPrimary),
      decoration: InputDecoration(
        hintText: 'Cari nama, IP, MAC…',
        prefixIcon: Icon(Icons.search_rounded, size: 19, color: c.textSecondary),
        prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 38),
        suffixIcon: query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Hapus pencarian',
                icon: const Icon(Icons.close_rounded, size: 17),
                onPressed: searchController.clear,
              ),
        suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      ),
    );

    final exportButton = Tooltip(
      message: 'Ekspor daftar perangkat ke berkas CSV',
      child: OutlinedButton.icon(
        onPressed: onExport,
        icon: const Icon(Icons.file_download_outlined, size: 18),
        label: const Text('Ekspor CSV'),
      ),
    );

    final panelTint = const Color(0xFF6366F1);
    return Container(
      decoration: BoxDecoration(
        color: c.tintedSurface(panelTint, darkAlpha: 0.10, lightAlpha: 0.07),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(
          top: BorderSide(color: c.tintedBorder(panelTint)),
          left: BorderSide(color: c.tintedBorder(panelTint)),
          right: BorderSide(color: c.tintedBorder(panelTint)),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final wideEnough = constraints.maxWidth >= 620;
              if (wideEnough) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: titleBlock),
                        const SizedBox(width: 12),
                        exportButton,
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: filters),
                        const SizedBox(width: 12),
                        SizedBox(width: 240, child: searchField),
                      ],
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  titleBlock,
                  const SizedBox(height: 12),
                  SizedBox(width: double.infinity, child: searchField),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: filters),
                      const SizedBox(width: 8),
                      exportButton,
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  flex: layout.deviceFlex,
                  child: const _ColumnLabel('Perangkat'),
                ),
                if (layout.ipFlex > 0) ...[
                  const SizedBox(width: 12),
                  Expanded(flex: layout.ipFlex, child: const _ColumnLabel('Alamat IP')),
                ],
                if (layout.showMac) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: layout.macFlex,
                    child: const _ColumnLabel('Alamat MAC'),
                  ),
                ],
                if (layout.showKind) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: layout.kindFlex,
                    child: const _ColumnLabel('Tipe'),
                  ),
                ],
                if (layout.showPorts) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: layout.portsFlex,
                    child: const _ColumnLabel('Port Terbuka'),
                  ),
                ],
                const SizedBox(width: 12),
                Expanded(
                  flex: layout.statusFlex,
                  child: const _ColumnLabel('Status'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ColumnLabel extends StatelessWidget {
  const _ColumnLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Text(
      text.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
        color: c.textSecondary,
      ),
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? color.withValues(alpha: 0.45) : c.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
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
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: selected
                      ? color.withValues(alpha: 0.22)
                      : c.surfaceAlt,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? c.textPrimary : c.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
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

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.device,
    required this.layout,
    required this.isLast,
    required this.onTap,
  });

  final Device device;
  final DeviceListLayout layout;
  final bool isLast;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = device;
    const panelTint = Color(0xFF6366F1);
    final radius = isLast
        ? const BorderRadius.vertical(bottom: Radius.circular(20))
        : BorderRadius.zero;

    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
          color: c.tintedSurface(panelTint, darkAlpha: 0.055, lightAlpha: 0.04),
          borderRadius: radius,
          border: Border(
            left: BorderSide(color: c.tintedBorder(panelTint)),
            right: BorderSide(color: c.tintedBorder(panelTint)),
            bottom: BorderSide(color: c.tintedBorder(panelTint)),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          hoverColor: c.surfaceAlt.withValues(alpha: c.isDark ? 0.55 : 0.7),
          splashColor: c.accent.withValues(alpha: 0.08),
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            child: Row(
              children: [
                Expanded(
                  flex: layout.deviceFlex,
                  child: _DeviceNameCell(device: d, layout: layout),
                ),
                if (layout.ipFlex > 0) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: layout.ipFlex,
                    child: Text(
                      d.ip,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kMono.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: d.online ? c.textPrimary : c.textSecondary,
                      ),
                    ),
                  ),
                ],
                if (layout.showMac) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: layout.macFlex,
                    child: Text(
                      d.mac ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kMono.copyWith(
                        fontSize: 12.5,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                ],
                if (layout.showKind) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: layout.kindFlex,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: KindChip(kind: d.kind, dense: true),
                    ),
                  ),
                ],
                if (layout.showPorts) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    flex: layout.portsFlex,
                    child: _PortsCell(ports: d.openPorts),
                  ),
                ],
                const SizedBox(width: 12),
                Expanded(
                  flex: layout.statusFlex,
                  child: _StatusCell(device: d),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DeviceNameCell extends StatelessWidget {
  const _DeviceNameCell({required this.device, required this.layout});

  final Device device;
  final DeviceListLayout layout;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = device;
    final vendor = d.vendorLabel;
    final String secondary;
    if (layout.showKind) {
      secondary = d.hostname != null ? vendor : 'Tanpa nama host · $vendor';
    } else {
      secondary = '${d.kind.label} · $vendor';
    }

    return Row(
      children: [
        DeviceIconBubble(
          kind: d.kind,
          size: layout.compact ? 36 : 40,
          online: d.online,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      d.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: d.online ? c.textPrimary : c.textSecondary,
                        height: 1.2,
                      ),
                    ),
                  ),
                  if (d.isNew) ...[
                    const SizedBox(width: 6),
                    const NewBadge(),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              Text(
                secondary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: c.textSecondary,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PortsCell extends StatelessWidget {
  const _PortsCell({required this.ports});

  final List<int> ports;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (ports.isEmpty) {
      return Text('—', style: TextStyle(fontSize: 13, color: c.textSecondary));
    }
    const maxVisible = 2;
    final visible = ports.take(maxVisible).toList();
    final hidden = ports.skip(maxVisible).toList();
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final port in visible) PortChip(port: port),
        if (hidden.isNotEmpty)
          Tooltip(
            message: 'Port lain: ${hidden.join(', ')}',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              decoration: BoxDecoration(
                color: c.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.accent.withValues(alpha: 0.3)),
              ),
              child: Text(
                '+${hidden.length}',
                style: kMono.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                  height: 1.15,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StatusCell extends StatelessWidget {
  const _StatusCell({required this.device});

  final Device device;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusBadge(online: device.online, dense: true),
        const SizedBox(height: 4),
        Text(
          formatRelative(device.lastSeen),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: c.textSecondary),
        ),
      ],
    );
  }
}

class _EmptyDevicePanel extends StatelessWidget {
  const _EmptyDevicePanel({
    required this.controller,
    required this.hasActiveFilter,
    required this.onResetFilter,
  });

  final MonitorController controller;
  final bool hasActiveFilter;
  final VoidCallback onResetFilter;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget content;
    if (hasActiveFilter) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: c.surfaceAlt,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.border),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.search_off_rounded, size: 30, color: c.textSecondary),
          ),
          const SizedBox(height: 16),
          Text(
            'Tidak ada perangkat yang cocok',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Coba ubah kata kunci pencarian atau pilih filter lain.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.45),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onResetFilter,
            icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
            label: const Text('Hapus Filter'),
          ),
        ],
      );
    } else if (controller.scanning) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const RadarLogo(active: true, size: 64),
          const SizedBox(height: 18),
          Text(
            'Memindai jaringan…',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Mencari perangkat di ${controller.currentNetworkKey ?? 'jaringan lokal'}. '
            'Hasil akan muncul otomatis.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.45),
          ),
        ],
      );
    } else {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: c.surfaceAlt,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.border),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.travel_explore_rounded,
                size: 30, color: c.textSecondary),
          ),
          const SizedBox(height: 16),
          Text(
            'Belum ada perangkat terdeteksi',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Pastikan perangkat lain terhubung ke router yang sama, lalu mulai pemindaian.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.45),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: controller.scanNow,
            icon: const Icon(Icons.radar_rounded, size: 18),
            label: const Text('Mulai Pemindaian'),
          ),
        ],
      );
    }

    const panelTint = Color(0xFF6366F1);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      decoration: BoxDecoration(
        color: c.tintedSurface(panelTint, darkAlpha: 0.055, lightAlpha: 0.04),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
        border: Border(
          left: BorderSide(color: c.tintedBorder(panelTint)),
          right: BorderSide(color: c.tintedBorder(panelTint)),
          bottom: BorderSide(color: c.tintedBorder(panelTint)),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: content,
        ),
      ),
    );
  }
}

class _FooterNote extends StatelessWidget {
  const _FooterNote();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final versionColor = c.isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final authorColor = c.isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED);

    Widget badge({
      required Color color,
      required IconData icon,
      required String text,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: c.tintedSurface(color, darkAlpha: 0.15, lightAlpha: 0.10),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.tintedBorder(color)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
                height: 1.15,
              ),
            ),
          ],
        ),
      );
    }

    final isMobile = Platform.isAndroid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isMobile
                    ? 'Pemindaian memakai ICMP/TCP, NetBIOS, reverse DNS, dan probe port '
                        'dari ponsel ini. Perangkat yang sedang tidur, memakai isolasi klien '
                        '(AP isolation), atau berada di VLAN lain mungkin tidak terdeteksi.'
                    : 'Pemindaian memakai ARP, ICMP, NetBIOS, reverse DNS, dan probe port TCP '
                        'dari komputer ini. Perangkat yang sedang tidur, memakai isolasi klien '
                        '(AP isolation), atau berada di VLAN lain mungkin tidak terdeteksi.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: c.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            badge(
              color: versionColor,
              icon: Icons.verified_rounded,
              text: 'Versi $kAppVersion',
            ),
            badge(
              color: authorColor,
              icon: Icons.code_rounded,
              text: kAppAuthor,
            ),
          ],
        ),
      ],
    );
  }
}
