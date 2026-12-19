import 'package:lanmonitor/state/monitor_controller.dart';
import 'package:lanmonitor/ui/theme.dart';
import 'package:lanmonitor/ui/widgets/common.dart';
import 'package:lanmonitor/utils/formatters.dart';
import 'package:material_ui/material_ui.dart';

/// Kartu ringkasan jaringan aktif: SSID/antarmuka, IP, subnet, gateway,
/// sinyal Wi-Fi, dan status pemindaian otomatis.
class NetworkOverviewCard extends StatelessWidget {
  const NetworkOverviewCard({super.key, required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final iface = controller.selectedInterface;
    if (iface == null) return const SizedBox.shrink();

    final isWifi = controller.selectedIsWifi;
    final wifi = isWifi ? controller.wifiStatus : null;
    final cidr = controller.currentNetworkKey ?? '${iface.ip}/${iface.prefixLength}';
    final title = wifi?.ssid ?? iface.profileName ?? iface.alias;

    final infoPills = <Widget>[
      InfoPill(
        icon: isWifi ? Icons.wifi_rounded : Icons.lan_rounded,
        value: 'Antarmuka',
        label: iface.alias,
      ),
      InfoPill(
        icon: Icons.my_location_rounded,
        value: 'IP Lokal',
        label: iface.ip,
        mono: true,
      ),
      InfoPill(
        icon: Icons.hub_rounded,
        value: 'Subnet',
        label: cidr,
        mono: true,
      ),
      if (iface.gateway != null)
        InfoPill(
          icon: Icons.router_rounded,
          value: 'Gateway',
          label: iface.gateway!,
          mono: true,
        ),
      if (wifi?.signalPercent != null)
        InfoPill(
          icon: Icons.network_wifi_rounded,
          value: 'Sinyal',
          label: '${wifi!.signalPercent}%',
        ),
      if (wifi?.radioType != null)
        InfoPill(
          icon: Icons.settings_input_antenna_rounded,
          value: 'Radio',
          label: wifi!.radioType!,
        ),
    ];

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                c.accent.withValues(alpha: 0.22),
                c.accent2.withValues(alpha: 0.16),
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: c.accent.withValues(alpha: 0.3)),
          ),
          alignment: Alignment.center,
          child: Icon(
            isWifi ? Icons.wifi_rounded : Icons.lan_rounded,
            color: c.accent,
            size: 28,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionLabel('Jaringan Aktif'),
              const SizedBox(height: 4),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: c.textPrimary,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: infoPills,
              ),
            ],
          ),
        ),
      ],
    );

    return PanelCard(
      padding: const EdgeInsets.all(20),
      color: c.tintedSurface(c.accent, darkAlpha: 0.11, lightAlpha: 0.08),
      borderColor: c.tintedBorder(c.accent, darkAlpha: 0.32, lightAlpha: 0.26),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final status = _ScanStatusBlock(controller: controller);
          if (constraints.maxWidth < 860) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: 14),
                Divider(color: c.border, height: 1),
                const SizedBox(height: 12),
                status,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: header),
              const SizedBox(width: 20),
              status,
            ],
          );
        },
      ),
    );
  }
}

class _ScanStatusBlock extends StatelessWidget {
  const _ScanStatusBlock({required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final scanning = controller.scanning;
    final interval = controller.settings.intervalSeconds;
    final nextIn = controller.nextScanIn;
    final String autoText;
    if (interval <= 0) {
      autoText = 'Pemindaian otomatis nonaktif';
    } else if (scanning) {
      autoText = 'Sedang memindai jaringan…';
    } else if (nextIn != null) {
      autoText = 'Pemindaian berikutnya dalam ${formatDurationShort(nextIn)}';
    } else {
      autoText = 'Pemindaian otomatis aktif';
    }

    final lastScan = controller.lastScanAt;
    final outcome = controller.lastOutcome;
    String lastText;
    if (lastScan == null || outcome == null) {
      lastText = 'Belum ada pemindaian yang selesai';
    } else {
      final durationMs =
          outcome.finishedAt.difference(outcome.startedAt).inMilliseconds;
      final duration = (durationMs / 1000).toStringAsFixed(1);
      lastText =
          'Terakhir ${formatClock(lastScan)} · ${outcome.devices.length} perangkat · $duration dtk';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: (scanning ? c.accent : c.accent2).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: (scanning ? c.accent : c.accent2).withValues(alpha: 0.28),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                scanning
                    ? Icons.radar_rounded
                    : interval > 0
                        ? Icons.timer_outlined
                        : Icons.timer_off_outlined,
                size: 16,
                color: scanning ? c.accent : c.accent2,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  autoText,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          lastText,
          style: TextStyle(fontSize: 11.5, color: c.textSecondary),
        ),
      ],
    );
  }
}

/// Empat kartu statistik: Online, Offline, Baru, Total.
class StatCards extends StatelessWidget {
  const StatCards({super.key, required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final items = [
      (
        label: 'Online',
        value: controller.onlineCount,
        icon: Icons.wifi_tethering_rounded,
        color: c.online,
      ),
      (
        label: 'Offline',
        value: controller.offlineCount,
        icon: Icons.cloud_off_rounded,
        color: c.offline,
      ),
      (
        label: 'Perangkat Baru',
        value: controller.newCount,
        icon: Icons.fiber_new_rounded,
        color: c.warning,
      ),
      (
        label: 'Total Perangkat',
        value: controller.totalCount,
        icon: Icons.devices_rounded,
        color: c.isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < 720) {
          final itemWidth = ((width - 12) / 2).clamp(140.0, double.infinity);
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final item in items)
                SizedBox(
                  width: itemWidth,
                  child: _StatCard(
                    label: item.label,
                    value: item.value,
                    icon: item.icon,
                    color: item.color,
                  ),
                ),
            ],
          );
        }
        return Row(
          spacing: 12,
          children: [
            for (final item in items)
              Expanded(
                child: _StatCard(
                  label: item.label,
                  value: item.value,
                  icon: item.icon,
                  color: item.color,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PanelCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 18,
      color: c.tintedSurface(color, darkAlpha: 0.15, lightAlpha: 0.11),
      borderColor: c.tintedBorder(color),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(13),
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$value',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                    height: 1.1,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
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
}

/// Panel kemajuan saat pemindaian berlangsung.
class ScanProgressCard extends StatelessWidget {
  const ScanProgressCard({super.key, required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final progress = controller.progress;
    final label = progress?.label ?? 'Memindai jaringan…';
    final fraction = progress?.fraction;
    final counter = progress == null || progress.total <= 0
        ? ''
        : '${progress.done}/${progress.total}';
    return PanelCard(
      padding: const EdgeInsets.all(16),
      borderRadius: 18,
      color: c.tintedSurface(
        const Color(0xFF0EA5E9),
        darkAlpha: 0.10,
        lightAlpha: 0.09,
      ),
      borderColor: c.tintedBorder(const Color(0xFF0EA5E9)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: c.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ),
              if (counter.isNotEmpty)
                Text(
                  counter,
                  style: kMono.copyWith(
                    fontSize: 12,
                    color: c.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 7,
              backgroundColor: c.surfaceAlt,
              color: c.accent,
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner peringatan untuk perangkat baru yang belum dilihat.
class NewDeviceBanner extends StatelessWidget {
  const NewDeviceBanner({super.key, required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final devices = controller.newDevices;
    if (devices.isEmpty) return const SizedBox.shrink();
    final names = devices.map((d) => d.displayName).toList();
    final preview = names.length <= 4
        ? names.join(', ')
        : '${names.take(4).join(', ')}, dan ${names.length - 4} lainnya';
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
      borderRadius: 18,
      color: c.tintedSurface(c.warning, darkAlpha: 0.13, lightAlpha: 0.11),
      borderColor: c.tintedBorder(c.warning, darkAlpha: 0.42, lightAlpha: 0.36),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.warning.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(Icons.notification_add_rounded, color: c.warning, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${devices.length} perangkat baru terdeteksi',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: controller.markAllSeen,
            child: const Text('Tandai dilihat'),
          ),
          IconButton(
            tooltip: 'Tutup',
            onPressed: controller.dismissNewBanner,
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

/// Banner kesalahan pemindaian dengan tombol coba lagi.
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final message = controller.error;
    if (message == null) return const SizedBox.shrink();
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      borderRadius: 18,
      color: c.tintedSurface(c.danger, darkAlpha: 0.13, lightAlpha: 0.10),
      borderColor: c.tintedBorder(c.danger, darkAlpha: 0.42, lightAlpha: 0.36),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: c.danger, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.textPrimary,
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              if (controller.selectedInterface == null) {
                controller.refreshInterfaces();
              } else {
                controller.scanNow();
              }
            },
            child: const Text('Coba Lagi'),
          ),
        ],
      ),
    );
  }
}
