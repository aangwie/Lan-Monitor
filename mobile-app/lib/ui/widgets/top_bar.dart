import 'package:lanmonitor/app_info.dart';
import 'package:lanmonitor/models/network_interface_info.dart';
import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/theme.dart';
import 'package:lanmonitor/ui/widgets/port_scan_dialog.dart';
import 'package:lanmonitor/ui/widgets/radar_logo.dart';
import 'package:material_ui/material_ui.dart';

/// Bilah atas: logo, pemilih antarmuka jaringan, tombol pindai, tema, dan
/// pengaturan.
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.controller,
    required this.themeMode,
    required this.onToggleTheme,
    required this.onOpenSettings,
  });

  final MonitorController controller;
  final ThemeMode themeMode;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenSettings;

  void _openPortScanner(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => PortScanDialog(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.isDark
            ? c.background.withValues(alpha: 0.55)
            : c.surface.withValues(alpha: 0.7),
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final compact = width < 760;
                final showPortScanLabel = width >= 900;
                if (width < 560) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          RadarLogo(active: controller.scanning, size: 38),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              kAppName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: c.textPrimary,
                                height: 1.15,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: themeMode == ThemeMode.dark
                                ? 'Ganti ke tema terang'
                                : 'Ganti ke tema gelap',
                            onPressed: onToggleTheme,
                            icon: Icon(
                              themeMode == ThemeMode.dark
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Pengaturan',
                            onPressed: controller.ready ? onOpenSettings : null,
                            icon: const Icon(Icons.settings_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (controller.interfaces.isNotEmpty) ...[
                            Expanded(
                              child: _InterfaceSelector(controller: controller),
                            ),
                            const SizedBox(width: 8),
                          ],
                          IconButton.outlined(
                            tooltip: 'Port Scanner',
                            onPressed: () => _openPortScanner(context),
                            icon: const Icon(Icons.security_rounded, size: 20),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            tooltip: controller.scanning
                                ? 'Sedang memindai…'
                                : 'Pindai sekarang',
                            onPressed: controller.scanning ||
                                    controller.selectedInterface == null
                                ? null
                                : controller.scanNow,
                            style: IconButton.styleFrom(
                              backgroundColor: c.accent,
                              foregroundColor: c.isDark
                                  ? const Color(0xFF04201D)
                                  : Colors.white,
                              disabledBackgroundColor: c.surfaceAlt,
                              disabledForegroundColor: c.textSecondary,
                            ),
                            icon: controller.scanning
                                ? SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: c.textSecondary,
                                    ),
                                  )
                                : const Icon(Icons.radar_rounded),
                          ),
                        ],
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    RadarLogo(active: controller.scanning, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            kAppName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: c.textPrimary,
                              height: 1.15,
                            ),
                          ),
                          if (width >= 540)
                            Text(
                              kAppTagline,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (controller.interfaces.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        flex: compact ? 2 : 3,
                        child: _InterfaceSelector(controller: controller),
                      ),
                    ],
                    const SizedBox(width: 8),
                    if (showPortScanLabel)
                      Tooltip(
                        message: 'Port Scanner',
                        child: OutlinedButton.icon(
                          onPressed: () => _openPortScanner(context),
                          icon: const Icon(Icons.security_rounded, size: 18),
                          label: const Text('Port Scan'),
                        ),
                      )
                    else
                      IconButton(
                        tooltip: 'Port Scanner',
                        onPressed: () => _openPortScanner(context),
                        icon: const Icon(Icons.security_rounded),
                      ),
                    const SizedBox(width: 8),
                    if (compact)
                      IconButton.filled(
                        tooltip: controller.scanning
                            ? 'Sedang memindai…'
                            : 'Pindai sekarang',
                        onPressed: controller.scanning ||
                                controller.selectedInterface == null
                            ? null
                            : controller.scanNow,
                        style: IconButton.styleFrom(
                          backgroundColor: c.accent,
                          foregroundColor: c.isDark
                              ? const Color(0xFF04201D)
                              : Colors.white,
                          disabledBackgroundColor: c.surfaceAlt,
                          disabledForegroundColor: c.textSecondary,
                        ),
                        icon: controller.scanning
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: c.textSecondary,
                                ),
                              )
                            : const Icon(Icons.radar_rounded),
                      )
                    else
                      FilledButton.icon(
                        onPressed: controller.scanning ||
                                controller.selectedInterface == null
                            ? null
                            : controller.scanNow,
                        icon: controller.scanning
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.radar_rounded, size: 19),
                        label: Text(
                          controller.scanning ? 'Memindai…' : 'Pindai Sekarang',
                        ),
                      ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: themeMode == ThemeMode.dark
                          ? 'Ganti ke tema terang'
                          : 'Ganti ke tema gelap',
                      onPressed: onToggleTheme,
                      icon: Icon(
                        themeMode == ThemeMode.dark
                            ? Icons.light_mode_rounded
                            : Icons.dark_mode_rounded,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Pengaturan',
                      onPressed: controller.ready ? onOpenSettings : null,
                      icon: const Icon(Icons.settings_rounded),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _InterfaceSelector extends StatelessWidget {
  const _InterfaceSelector({required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final selected = controller.selectedInterface;
    return PopupMenuButton<NetworkInterfaceInfo>(
      tooltip: 'Pilih antarmuka jaringan',
      position: PopupMenuPosition.under,
      enabled: controller.interfaces.length > 1,
      onSelected: (info) => controller.selectInterface(info),
      itemBuilder: (context) => [
        for (final info in controller.interfaces)
          PopupMenuItem<NetworkInterfaceInfo>(
            value: info,
            child: Row(
              children: [
                Icon(
                  info.alias.toLowerCase().contains('wi-fi') ||
                          info.alias.toLowerCase().contains('wireless')
                      ? Icons.wifi_rounded
                      : Icons.lan_rounded,
                  size: 18,
                  color: info.alias == selected?.alias && info.ip == selected?.ip
                      ? c.accent
                      : c.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        info.displayLabel,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${info.ip}/${info.prefixLength}'
                        '${info.gateway != null ? ' · gateway ${info.gateway}' : ''}',
                        style: kMono.copyWith(
                          fontSize: 11.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (info.alias == selected?.alias && info.ip == selected?.ip)
                  Icon(Icons.check_rounded, size: 18, color: c.accent),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              controller.selectedIsWifi
                  ? Icons.wifi_rounded
                  : Icons.lan_rounded,
              size: 18,
              color: c.accent,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    selected?.alias ?? 'Memilih…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                      height: 1.2,
                    ),
                  ),
                  Text(
                    selected == null
                        ? '-'
                        : '${selected.ip}/${selected.prefixLength}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: kMono.copyWith(
                      fontSize: 10.5,
                      color: c.textSecondary,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            if (controller.interfaces.length > 1) ...[
              const SizedBox(width: 4),
              Icon(Icons.expand_more_rounded, size: 18, color: c.textSecondary),
            ],
          ],
        ),
      ),
    );
  }
}
