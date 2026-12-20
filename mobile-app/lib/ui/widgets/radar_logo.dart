import 'package:lanmonitor/app_info.dart';
import 'package:material_ui/material_ui.dart';

/// Logo aplikasi LAN Monitor memakai gambar `img/LanMonitor.jpeg`
/// (disalin ke asset `assets/images/lan_monitor_logo.jpeg`).
///
/// Saat [active] bernilai true (mis. sedang memindai), bingkai logo berpendar.
class RadarLogo extends StatefulWidget {
  const RadarLogo({super.key, this.active = false, this.size = 40});

  final bool active;
  final double size;

  @override
  State<RadarLogo> createState() => _RadarLogoState();
}

class _RadarLogoState extends State<RadarLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant RadarLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) {
      if (!_controller.isAnimating) _controller.repeat(reverse: true);
    } else {
      if (_controller.isAnimating) _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final radius = size * 0.24;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = widget.active ? _controller.value : 0.0;
        final glow = 0.26 + 0.28 * t;
        return Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: Color.lerp(
                const Color(0xFF2DD4BF),
                const Color(0xFFF472B6),
                t,
              )!
                  .withValues(alpha: 0.7 + 0.25 * t),
              width: size >= 56 ? 2 : 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2DD4BF).withValues(alpha: glow),
                blurRadius: size * (0.16 + 0.14 * t),
                offset: Offset(0, size * 0.06),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius - 1),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  kAppLogoAsset,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  semanticLabel: 'Logo LAN Monitor',
                  errorBuilder: (context, error, stackTrace) =>
                      _FallbackLogo(size: size),
                ),
                if (widget.active)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white.withValues(alpha: 0.16 * (1 - t)),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FallbackLogo extends StatelessWidget {
  const _FallbackLogo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F766E), Color(0xFF0C4A6E)],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.radar_rounded,
        size: size * 0.55,
        color: Colors.white,
      ),
    );
  }
}
