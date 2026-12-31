import 'package:material_ui/material_ui.dart';

/// Monetra-inspired high-contrast Obsidian + Pure White + Electric Cobalt tokens.
@immutable
class MonetraColors extends ThemeExtension<MonetraColors> {
  final Color canvas;
  final Color surface;
  final Color surfaceSubtle;
  final Color obsidian;
  final Color obsidianSurface;
  final Color obsidianPill;
  final Color cobalt;
  final Color cobaltLight;
  final Color cobaltTint;
  final Color hairline;
  final Color textPrimary;
  final Color textSecondary;
  final Color positive;
  final Color positiveBg;
  final Color negative;
  final Color negativeBg;

  const MonetraColors({
    required this.canvas,
    required this.surface,
    required this.surfaceSubtle,
    required this.obsidian,
    required this.obsidianSurface,
    required this.obsidianPill,
    required this.cobalt,
    required this.cobaltLight,
    required this.cobaltTint,
    required this.hairline,
    required this.textPrimary,
    required this.textSecondary,
    required this.positive,
    required this.positiveBg,
    required this.negative,
    required this.negativeBg,
  });

  static const lightTokens = MonetraColors(
    canvas: Color(0xFFF5F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFEEEFF4),
    obsidian: Color(0xFF0D0E12),
    obsidianSurface: Color(0xFF151821),
    obsidianPill: Color(0xFF1E222E),
    cobalt: Color(0xFF2563EB),
    cobaltLight: Color(0xFF4F8BFF),
    cobaltTint: Color(0xFFEAF0FF),
    hairline: Color(0xFFE5E7EF),
    textPrimary: Color(0xFF0D0E12),
    textSecondary: Color(0xFF4B5563),
    positive: Color(0xFF15803D),
    positiveBg: Color(0xFFDCFCE7),
    negative: Color(0xFFB91C1C),
    negativeBg: Color(0xFFFEE2E2),
  );

  static const darkTokens = MonetraColors(
    canvas: Color(0xFF0D0E12),
    surface: Color(0xFF151821),
    surfaceSubtle: Color(0xFF1C202B),
    obsidian: Color(0xFF090A0D),
    obsidianSurface: Color(0xFF1B1F2A),
    obsidianPill: Color(0xFF262B38),
    cobalt: Color(0xFF3B82F6),
    cobaltLight: Color(0xFF60A5FA),
    cobaltTint: Color(0xFF172554),
    hairline: Color(0xFF262B38),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFA1A8B8),
    positive: Color(0xFF4ADE80),
    positiveBg: Color(0xFF143523),
    negative: Color(0xFFF87171),
    negativeBg: Color(0xFF3D171B),
  );

  @override
  MonetraColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceSubtle,
    Color? obsidian,
    Color? obsidianSurface,
    Color? obsidianPill,
    Color? cobalt,
    Color? cobaltLight,
    Color? cobaltTint,
    Color? hairline,
    Color? textPrimary,
    Color? textSecondary,
    Color? positive,
    Color? positiveBg,
    Color? negative,
    Color? negativeBg,
  }) {
    return MonetraColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      obsidian: obsidian ?? this.obsidian,
      obsidianSurface: obsidianSurface ?? this.obsidianSurface,
      obsidianPill: obsidianPill ?? this.obsidianPill,
      cobalt: cobalt ?? this.cobalt,
      cobaltLight: cobaltLight ?? this.cobaltLight,
      cobaltTint: cobaltTint ?? this.cobaltTint,
      hairline: hairline ?? this.hairline,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      positive: positive ?? this.positive,
      positiveBg: positiveBg ?? this.positiveBg,
      negative: negative ?? this.negative,
      negativeBg: negativeBg ?? this.negativeBg,
    );
  }

  @override
  MonetraColors lerp(ThemeExtension<MonetraColors>? other, double t) {
    if (other is! MonetraColors) return this;
    return MonetraColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      obsidian: Color.lerp(obsidian, other.obsidian, t)!,
      obsidianSurface: Color.lerp(obsidianSurface, other.obsidianSurface, t)!,
      obsidianPill: Color.lerp(obsidianPill, other.obsidianPill, t)!,
      cobalt: Color.lerp(cobalt, other.cobalt, t)!,
      cobaltLight: Color.lerp(cobaltLight, other.cobaltLight, t)!,
      cobaltTint: Color.lerp(cobaltTint, other.cobaltTint, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      positive: Color.lerp(positive, other.positive, t)!,
      positiveBg: Color.lerp(positiveBg, other.positiveBg, t)!,
      negative: Color.lerp(negative, other.negative, t)!,
      negativeBg: Color.lerp(negativeBg, other.negativeBg, t)!,
    );
  }
}

/// App-wide Monetra Material 3 themes + WCAG 2.1 AA semantic color helpers.
class AppTheme {
  AppTheme._();

  static const Color seedColor = Color(0xFF2563EB);
  static const Color obsidian = Color(0xFF0D0E12);
  static const Color cobalt = Color(0xFF2563EB);

  static MonetraColors tokensOf(BuildContext context) {
    final ext = Theme.of(context).extension<MonetraColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? MonetraColors.darkTokens
        : MonetraColors.lightTokens;
  }

  /// Attaches `FontFeature.tabularFigures()` (`tnum`) and
  /// `FontFeature.slashedZero()` (`zero`) for aligned numeric clarity.
  static TextStyle tabular(TextStyle? base) {
    final style = base ?? const TextStyle();
    final existing = style.fontFeatures ?? const <FontFeature>[];
    final next = List<FontFeature>.from(existing);
    if (!next.any((f) => f.feature == 'tnum')) {
      next.add(const FontFeature.tabularFigures());
    }
    if (!next.any((f) => f.feature == 'zero')) {
      next.add(const FontFeature.slashedZero());
    }
    return style.copyWith(fontFeatures: next);
  }

  static ThemeData light() {
    const t = MonetraColors.lightTokens;
    final scheme = ColorScheme(
      brightness: Brightness.light,
      primary: t.cobalt,
      onPrimary: Colors.white,
      primaryContainer: t.cobaltTint,
      onPrimaryContainer: Color(0xFF1E3A8A),
      secondary: t.obsidian,
      onSecondary: Colors.white,
      secondaryContainer: t.surfaceSubtle,
      onSecondaryContainer: t.textPrimary,
      tertiary: Color(0xFF0369A1),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFE0F2FE),
      onTertiaryContainer: Color(0xFF0C4A6E),
      error: t.negative,
      onError: Colors.white,
      errorContainer: t.negativeBg,
      onErrorContainer: Color(0xFF7F1D1D),
      surface: t.surface,
      onSurface: t.textPrimary,
      surfaceContainerLowest: t.surface,
      surfaceContainerLow: t.canvas,
      surfaceContainer: t.surfaceSubtle,
      surfaceContainerHigh: Color(0xFFE6E8F0),
      surfaceContainerHighest: Color(0xFFDCDFE9),
      onSurfaceVariant: t.textSecondary,
      outline: Color(0xFFD1D5E0),
      outlineVariant: t.hairline,
      shadow: Color(0x140D0E12),
      scrim: Color(0x880D0E12),
      inverseSurface: t.obsidian,
      onInverseSurface: Colors.white,
      inversePrimary: t.cobaltLight,
    );
    return _baseTheme(scheme, t);
  }

  static ThemeData dark() {
    const t = MonetraColors.darkTokens;
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: t.cobalt,
      onPrimary: Colors.white,
      primaryContainer: t.cobaltTint,
      onPrimaryContainer: Color(0xFFDBEAFE),
      secondary: Colors.white,
      onSecondary: t.obsidian,
      secondaryContainer: t.surfaceSubtle,
      onSecondaryContainer: Colors.white,
      tertiary: Color(0xFF38BDF8),
      onTertiary: Color(0xFF082F49),
      tertiaryContainer: Color(0xFF0C4A6E),
      onTertiaryContainer: Color(0xFFE0F2FE),
      error: t.negative,
      onError: Color(0xFF450A0A),
      errorContainer: t.negativeBg,
      onErrorContainer: Color(0xFFFECACA),
      surface: t.surface,
      onSurface: t.textPrimary,
      surfaceContainerLowest: t.obsidian,
      surfaceContainerLow: t.canvas,
      surfaceContainer: t.surface,
      surfaceContainerHigh: t.surfaceSubtle,
      surfaceContainerHighest: Color(0xFF262B38),
      onSurfaceVariant: t.textSecondary,
      outline: Color(0xFF3A4152),
      outlineVariant: t.hairline,
      shadow: Colors.black,
      scrim: Color(0xB3000000),
      inverseSurface: Colors.white,
      onInverseSurface: t.obsidian,
      inversePrimary: Color(0xFF2563EB),
    );
    return _baseTheme(scheme, t);
  }

  static ThemeData _baseTheme(ColorScheme scheme, MonetraColors tokens) {
    final isDark = scheme.brightness == Brightness.dark;
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      scaffoldBackgroundColor: tokens.canvas,
      extensions: <ThemeExtension<dynamic>>[tokens],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: tokens.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          color: tokens.textPrimary,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
        ),
      ),
      cardTheme: CardThemeData(
        color: tokens.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.hairline, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.hairline,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: isDark ? Colors.white : tokens.obsidian,
          foregroundColor: isDark ? tokens.obsidian : Colors.white,
          minimumSize: const Size(64, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
            letterSpacing: -0.2,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.textPrimary,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: tokens.hairline, width: 1.2),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
            letterSpacing: -0.1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tokens.cobalt,
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surface,
        hintStyle: TextStyle(color: tokens.textSecondary),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: tokens.cobalt, width: 1.8),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: tokens.hairline,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? Colors.white : tokens.obsidian,
        contentTextStyle: TextStyle(
          color: isDark ? tokens.obsidian : Colors.white,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  /// High-contrast green for positive balances / success states (>= 4.5:1).
  static Color positiveColor(ThemeData theme) {
    return theme.brightness == Brightness.dark
        ? MonetraColors.darkTokens.positive
        : MonetraColors.lightTokens.positive;
  }

  /// High-contrast crimson for negative balances / owed states (>= 4.5:1).
  static Color negativeColor(ThemeData theme) {
    return theme.brightness == Brightness.dark
        ? MonetraColors.darkTokens.negative
        : MonetraColors.lightTokens.negative;
  }

  /// Accessible tinted background for positive status banners.
  static Color positiveBannerBackground(ThemeData theme) {
    return theme.brightness == Brightness.dark
        ? MonetraColors.darkTokens.positiveBg
        : MonetraColors.lightTokens.positiveBg;
  }
}
