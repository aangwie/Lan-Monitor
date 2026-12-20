import 'package:material_ui/material_ui.dart';

/// Warna khusus aplikasi di luar ColorScheme Material.
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.isDark,
    required this.background,
    required this.backgroundTop,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accent2,
    required this.online,
    required this.offline,
    required this.warning,
    required this.danger,
  });

  final bool isDark;
  final Color background;
  final Color backgroundTop;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accent2;
  final Color online;
  final Color offline;
  final Color warning;
  final Color danger;

  static const AppColors dark = AppColors(
    isDark: true,
    background: Color(0xFF070D19),
    backgroundTop: Color(0xFF0C1729),
    surface: Color(0xFF0F1B2F),
    surfaceAlt: Color(0xFF16253F),
    border: Color(0xFF1E3050),
    textPrimary: Color(0xFFE7EFF9),
    textSecondary: Color(0xFF8FA4C0),
    accent: Color(0xFF2DD4BF),
    accent2: Color(0xFF38BDF8),
    online: Color(0xFF34D399),
    offline: Color(0xFF7C8DA6),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
  );

  static const AppColors light = AppColors(
    isDark: false,
    background: Color(0xFFEEF3F9),
    backgroundTop: Color(0xFFE2ECF7),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFF1F5FB),
    border: Color(0xFFD5DFEC),
    textPrimary: Color(0xFF0F1E33),
    textSecondary: Color(0xFF5B6D86),
    accent: Color(0xFF0D9488),
    accent2: Color(0xFF0284C7),
    online: Color(0xFF059669),
    offline: Color(0xFF64748B),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
  );

  /// Latar kartu bernuansa [tint] agar tiap kartu punya warna berbeda namun
  /// teks tetap kontras di tema gelap maupun terang.
  Color tintedSurface(
    Color tint, {
    double darkAlpha = 0.13,
    double lightAlpha = 0.10,
  }) {
    return Color.alphaBlend(
      tint.withValues(alpha: isDark ? darkAlpha : lightAlpha),
      surface,
    );
  }

  /// Warna garis tepi yang selaras dengan [tintedSurface].
  Color tintedBorder(
    Color tint, {
    double darkAlpha = 0.34,
    double lightAlpha = 0.30,
  }) {
    return Color.alphaBlend(
      tint.withValues(alpha: isDark ? darkAlpha : lightAlpha),
      border,
    );
  }

  @override
  AppColors copyWith({
    bool? isDark,
    Color? background,
    Color? backgroundTop,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? accent2,
    Color? online,
    Color? offline,
    Color? warning,
    Color? danger,
  }) {
    return AppColors(
      isDark: isDark ?? this.isDark,
      background: background ?? this.background,
      backgroundTop: backgroundTop ?? this.backgroundTop,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      accent2: accent2 ?? this.accent2,
      online: online ?? this.online,
      offline: offline ?? this.offline,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
    );
  }

  @override
  AppColors lerp(covariant ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      isDark: t < 0.5 ? isDark : other.isDark,
      background: Color.lerp(background, other.background, t)!,
      backgroundTop: Color.lerp(backgroundTop, other.backgroundTop, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accent2: Color.lerp(accent2, other.accent2, t)!,
      online: Color.lerp(online, other.online, t)!,
      offline: Color.lerp(offline, other.offline, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get colors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.dark;
}

const TextStyle kMono = TextStyle(
  fontFamily: 'Consolas',
  fontFamilyFallback: ['Courier New', 'monospace'],
  fontFeatures: [FontFeature.tabularFigures()],
);

ThemeData buildAppTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final scheme = ColorScheme.fromSeed(
    seedColor: c.accent,
    brightness: brightness,
  ).copyWith(
    primary: c.accent,
    onPrimary: c.isDark ? const Color(0xFF04201D) : Colors.white,
    secondary: c.accent2,
    surface: c.surface,
    onSurface: c.textPrimary,
    onSurfaceVariant: c.textSecondary,
    outline: c.border,
    outlineVariant: c.border,
    error: c.danger,
    surfaceContainerHighest: c.surfaceAlt,
    surfaceContainerHigh: c.surfaceAlt,
    surfaceContainer: c.surface,
    surfaceContainerLow: c.surface,
    surfaceContainerLowest: c.background,
  );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.background,
    fontFamily: 'Segoe UI',
    visualDensity: VisualDensity.standard,
    splashFactory: InkSparkle.splashFactory,
  );

  return base.copyWith(
    extensions: [c],
    textTheme: base.textTheme.apply(
      bodyColor: c.textPrimary,
      displayColor: c.textPrimary,
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 24,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: c.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surfaceAlt,
      isDense: true,
      hintStyle: TextStyle(color: c.textSecondary, fontSize: 13.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c.danger, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.isDark ? const Color(0xFF04201D) : Colors.white,
        disabledBackgroundColor: c.surfaceAlt,
        disabledForegroundColor: c.textSecondary,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.border),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.textSecondary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.isDark ? const Color(0xFF1B2C49) : const Color(0xFF14243C),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
      actionTextColor: c.isDark ? const Color(0xFF5EEAD4) : const Color(0xFF7DD3FC),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.border.withValues(alpha: 0.6)),
      ),
      elevation: 8,
      insetPadding: const EdgeInsets.all(20),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.border),
      ),
      textStyle: TextStyle(color: c.textPrimary, fontSize: 13.5),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: c.isDark ? const Color(0xFF1F3354) : const Color(0xFF14243C),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? (c.isDark ? const Color(0xFF04201D) : Colors.white)
            : c.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? c.accent
            : c.surfaceAlt,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? c.accent
            : c.border,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.surfaceAlt,
      linearMinHeight: 6,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(8),
      radius: const Radius.circular(8),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.dragged)
            ? c.textSecondary.withValues(alpha: 0.55)
            : c.textSecondary.withValues(alpha: 0.3),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: c.accent,
      selectionColor: c.accent.withValues(alpha: 0.3),
      selectionHandleColor: c.accent,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      side: BorderSide(color: c.border, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.accent : Colors.transparent,
      ),
      checkColor: WidgetStateProperty.all(c.isDark ? const Color(0xFF04201D) : Colors.white),
    ),
  );
}
