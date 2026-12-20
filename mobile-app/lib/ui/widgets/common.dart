import 'package:material_ui/material_ui.dart';

import '../../models/device.dart';
import '../../models/port_catalog.dart';
import '../theme.dart';

/// Warna & ikon untuk setiap jenis perangkat.
({IconData icon, Color color}) deviceVisual(DeviceKind kind, bool isDark) {
  Color adjust(Color base) => isDark ? base : Color.lerp(base, Colors.black, 0.28)!;
  switch (kind) {
    case DeviceKind.router:
      return (icon: Icons.router_rounded, color: adjust(const Color(0xFF38BDF8)));
    case DeviceKind.computer:
      return (icon: Icons.computer_rounded, color: adjust(const Color(0xFF818CF8)));
    case DeviceKind.mobile:
      return (
        icon: Icons.smartphone_rounded,
        color: adjust(const Color(0xFFF472B6))
      );
    case DeviceKind.printer:
      return (icon: Icons.print_rounded, color: adjust(const Color(0xFFA78BFA)));
    case DeviceKind.tv:
      return (icon: Icons.tv_rounded, color: adjust(const Color(0xFFFB923C)));
    case DeviceKind.nas:
      return (
        icon: Icons.storage_rounded,
        color: adjust(const Color(0xFF2DD4BF))
      );
    case DeviceKind.camera:
      return (
        icon: Icons.videocam_rounded,
        color: adjust(const Color(0xFFF87171))
      );
    case DeviceKind.console:
      return (
        icon: Icons.sports_esports_rounded,
        color: adjust(const Color(0xFFC084FC))
      );
    case DeviceKind.iot:
      return (icon: Icons.sensors_rounded, color: adjust(const Color(0xFFFBBF24)));
    case DeviceKind.server:
      return (icon: Icons.dns_rounded, color: adjust(const Color(0xFF60A5FA)));
    case DeviceKind.unknown:
      return (
        icon: Icons.devices_other_rounded,
        color: adjust(const Color(0xFF94A3B8))
      );
  }
}

/// Kartu panel standar dengan latar permukaan & garis tepi tipis.
class PanelCard extends StatelessWidget {
  const PanelCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.borderRadius = 20,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? c.surface,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor ?? c.border),
      ),
      child: child,
    );
  }
}

class DeviceIconBubble extends StatelessWidget {
  const DeviceIconBubble({
    super.key,
    required this.kind,
    this.size = 42,
    this.online = true,
  });

  final DeviceKind kind;
  final double size;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final visual = deviceVisual(kind, c.isDark);
    final tint = online ? visual.color : c.offline;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: tint.withValues(alpha: 0.22)),
      ),
      alignment: Alignment.center,
      child: Icon(
        visual.icon,
        size: size * 0.5,
        color: online ? tint : tint.withValues(alpha: 0.8),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.online, this.dense = false});

  final bool online;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = online ? c.online : c.offline;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              online ? 'Online' : 'Offline',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: dense ? 11 : 12,
                fontWeight: FontWeight.w700,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class KindChip extends StatelessWidget {
  const KindChip({super.key, required this.kind, this.dense = false});

  final DeviceKind kind;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final visual = deviceVisual(kind, c.isDark);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 10,
        vertical: dense ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: visual.color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: visual.color.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: visual.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              kind.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: dense ? 11 : 12,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Warna untuk setiap tingkat risiko port.
Color portRiskColor(BuildContext context, PortRisk risk) {
  final c = context.colors;
  switch (risk) {
    case PortRisk.low:
      return c.online;
    case PortRisk.medium:
      return c.warning;
    case PortRisk.high:
      return c.isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
    case PortRisk.critical:
      return c.danger;
  }
}

/// Lencana tingkat risiko potensi celah keamanan port.
class RiskBadge extends StatelessWidget {
  const RiskBadge({super.key, required this.risk, this.dense = false});

  final PortRisk risk;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final color = portRiskColor(context, risk);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 7 : 9,
        vertical: dense ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            risk == PortRisk.critical
                ? Icons.dangerous_rounded
                : risk == PortRisk.high
                    ? Icons.warning_amber_rounded
                    : risk == PortRisk.medium
                        ? Icons.error_outline_rounded
                        : Icons.verified_user_outlined,
            size: dense ? 12 : 13,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            'Risiko ${risk.label}',
            style: TextStyle(
              fontSize: dense ? 10 : 11,
              fontWeight: FontWeight.w700,
              color: color,
              height: 1.15,
            ),
          ),
        ],
      ),
    );
  }
}

/// Chip kecil berisi nomor port (dan opsional nama layanan).
class PortChip extends StatelessWidget {
  const PortChip({super.key, required this.port, this.showService = false});

  final int port;
  final bool showService;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final service = serviceForPort(port);
    final text = showService && service != null ? '$port · $service' : '$port';
    return Tooltip(
      message: service == null ? 'Port TCP $port' : 'Port $port — $service',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: c.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.border),
        ),
        child: Text(
          text,
          style: kMono.copyWith(
            fontSize: 11.5,
            color: showService ? c.textPrimary : c.textSecondary,
            fontWeight: FontWeight.w600,
            height: 1.15,
          ),
        ),
      ),
    );
  }
}

/// Chip informasi jaringan (ikon + teks).
class InfoPill extends StatelessWidget {
  const InfoPill({
    super.key,
    required this.icon,
    required this.label,
    this.mono = false,
    this.value,
  });

  final IconData icon;
  final String label;
  final bool mono;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: c.textSecondary),
          const SizedBox(width: 6),
          if (value != null) ...[
            Flexible(
              child: Text(
                value!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: c.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (mono ? kMono : const TextStyle()).copyWith(
                fontSize: mono ? 12 : 12.5,
                color: c.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Label bagian huruf kapital kecil.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.1,
        color: color ?? c.textSecondary,
      ),
    );
  }
}

/// Badge kecil "BARU".
class NewBadge extends StatelessWidget {
  const NewBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.warning.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: c.warning.withValues(alpha: 0.4)),
      ),
      child: Text(
        'BARU',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: c.warning,
          height: 1.2,
        ),
      ),
    );
  }
}
