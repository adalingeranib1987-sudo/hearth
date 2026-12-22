import 'package:material_ui/material_ui.dart';

/// Custom Hearth design tokens matching `docs/05-UI-DESIGN-SYSTEM.md`.
@immutable
class HearthColors extends ThemeExtension<HearthColors> {
  const HearthColors({
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgSubtle,
    required this.borderHairline,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accentPrimary,
    required this.accentPrimaryHover,
    required this.accentPrimarySoft,
    required this.statusLive,
    required this.statusLiveSoft,
    required this.statusWarn,
    required this.statusWarnSoft,
    required this.statusDanger,
    required this.statusDangerSoft,
  });

  final Color bgCanvas;
  final Color bgSurface;
  final Color bgSubtle;
  final Color borderHairline;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accentPrimary;
  final Color accentPrimaryHover;
  final Color accentPrimarySoft;
  final Color statusLive;
  final Color statusLiveSoft;
  final Color statusWarn;
  final Color statusWarnSoft;
  final Color statusDanger;
  final Color statusDangerSoft;

  static const light = HearthColors(
    bgCanvas: Color(0xFFFAF9F7),
    bgSurface: Color(0xFFFFFFFF),
    bgSubtle: Color(0xFFF2EFE9),
    borderHairline: Color(0xFFE4DFD5),
    borderStrong: Color(0xFFCFC7B9),
    textPrimary: Color(0xFF1C1A17),
    textSecondary: Color(0xFF57524A),
    textTertiary: Color(0xFF767067),
    accentPrimary: Color(0xFFB2462E),
    accentPrimaryHover: Color(0xFF953823),
    accentPrimarySoft: Color(0xFFF9EBE7),
    statusLive: Color(0xFF246A56),
    statusLiveSoft: Color(0xFFE6F2EE),
    statusWarn: Color(0xFF9A5A0A),
    statusWarnSoft: Color(0xFFFCF2E3),
    statusDanger: Color(0xFFA42828),
    statusDangerSoft: Color(0xFFFCEBEB),
  );

  static const dark = HearthColors(
    bgCanvas: Color(0xFF131210),
    bgSurface: Color(0xFF1C1A18),
    bgSubtle: Color(0xFF252320),
    borderHairline: Color(0xFF312E29),
    borderStrong: Color(0xFF47423B),
    textPrimary: Color(0xFFF3F0EA),
    textSecondary: Color(0xFFABA59B),
    textTertiary: Color(0xFF847E75),
    accentPrimary: Color(0xFFDA6C52),
    accentPrimaryHover: Color(0xFFE58068),
    accentPrimarySoft: Color(0xFF34201B),
    statusLive: Color(0xFF48A88D),
    statusLiveSoft: Color(0xFF172B25),
    statusWarn: Color(0xFFE09A43),
    statusWarnSoft: Color(0xFF2E2315),
    statusDanger: Color(0xFFE06464),
    statusDangerSoft: Color(0xFF311A1A),
  );

  @override
  HearthColors copyWith({
    Color? bgCanvas,
    Color? bgSurface,
    Color? bgSubtle,
    Color? borderHairline,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accentPrimary,
    Color? accentPrimaryHover,
    Color? accentPrimarySoft,
    Color? statusLive,
    Color? statusLiveSoft,
    Color? statusWarn,
    Color? statusWarnSoft,
    Color? statusDanger,
    Color? statusDangerSoft,
  }) {
    return HearthColors(
      bgCanvas: bgCanvas ?? this.bgCanvas,
      bgSurface: bgSurface ?? this.bgSurface,
      bgSubtle: bgSubtle ?? this.bgSubtle,
      borderHairline: borderHairline ?? this.borderHairline,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentPrimaryHover: accentPrimaryHover ?? this.accentPrimaryHover,
      accentPrimarySoft: accentPrimarySoft ?? this.accentPrimarySoft,
      statusLive: statusLive ?? this.statusLive,
      statusLiveSoft: statusLiveSoft ?? this.statusLiveSoft,
      statusWarn: statusWarn ?? this.statusWarn,
      statusWarnSoft: statusWarnSoft ?? this.statusWarnSoft,
      statusDanger: statusDanger ?? this.statusDanger,
      statusDangerSoft: statusDangerSoft ?? this.statusDangerSoft,
    );
  }

  @override
  HearthColors lerp(ThemeExtension<HearthColors>? other, double t) {
    if (other is! HearthColors) return this;
    return HearthColors(
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgSubtle: Color.lerp(bgSubtle, other.bgSubtle, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentPrimaryHover:
          Color.lerp(accentPrimaryHover, other.accentPrimaryHover, t)!,
      accentPrimarySoft:
          Color.lerp(accentPrimarySoft, other.accentPrimarySoft, t)!,
      statusLive: Color.lerp(statusLive, other.statusLive, t)!,
      statusLiveSoft: Color.lerp(statusLiveSoft, other.statusLiveSoft, t)!,
      statusWarn: Color.lerp(statusWarn, other.statusWarn, t)!,
      statusWarnSoft: Color.lerp(statusWarnSoft, other.statusWarnSoft, t)!,
      statusDanger: Color.lerp(statusDanger, other.statusDanger, t)!,
      statusDangerSoft: Color.lerp(statusDangerSoft, other.statusDangerSoft, t)!,
    );
  }
}

/// Spacing constants following the 4px base grid.
abstract final class HearthSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// Corner radii matching the Warm Editorial Salon design system.
abstract final class HearthRadius {
  static const double control = 8;
  static const double card = 12;
  static const double modal = 16;
  static const double pill = 9999;
}

extension HearthThemeContext on BuildContext {
  HearthColors get hearthColors =>
      Theme.of(this).extension<HearthColors>() ?? HearthColors.light;

  TextTheme get textTheme => Theme.of(this).textTheme;
}

abstract final class HearthTheme {
  static ThemeData light() => _buildTheme(Brightness.light, HearthColors.light);

  static ThemeData dark() => _buildTheme(Brightness.dark, HearthColors.dark);

  static ThemeData _buildTheme(Brightness brightness, HearthColors c) {
    final isDark = brightness == Brightness.dark;
    final onPrimary = isDark ? const Color(0xFF1A120F) : Colors.white;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: c.accentPrimary,
      onPrimary: onPrimary,
      primaryContainer: c.accentPrimarySoft,
      onPrimaryContainer: c.accentPrimary,
      secondary: c.statusLive,
      onSecondary: isDark ? const Color(0xFF0E1B17) : Colors.white,
      secondaryContainer: c.statusLiveSoft,
      onSecondaryContainer: c.statusLive,
      tertiary: c.statusWarn,
      onTertiary: isDark ? const Color(0xFF1F160A) : Colors.white,
      tertiaryContainer: c.statusWarnSoft,
      onTertiaryContainer: c.statusWarn,
      error: c.statusDanger,
      onError: isDark ? const Color(0xFF220E0E) : Colors.white,
      errorContainer: c.statusDangerSoft,
      onErrorContainer: c.statusDanger,
      surface: c.bgSurface,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      outline: c.borderStrong,
      outlineVariant: c.borderHairline,
      shadow: const Color(0x141C1A17),
      scrim: const Color(0x661C1A17),
      inverseSurface: c.textPrimary,
      onInverseSurface: c.bgCanvas,
      inversePrimary: c.accentPrimaryHover,
      surfaceContainerLowest: c.bgCanvas,
      surfaceContainerLow: c.bgCanvas,
      surfaceContainer: c.bgSurface,
      surfaceContainerHigh: c.bgSubtle,
      surfaceContainerHighest: c.bgSubtle,
    );

    final baseText = isDark
        ? Typography.material2021().white
        : Typography.material2021().black;

    final textTheme = baseText.copyWith(
      displaySmall: TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w700,
        height: 1.12,
        letterSpacing: -0.8,
        color: c.textPrimary,
      ),
      headlineMedium: TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        height: 1.18,
        letterSpacing: -0.56,
        color: c.textPrimary,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        height: 1.25,
        letterSpacing: -0.35,
        color: c.textPrimary,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.3,
        color: c.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: c.textPrimary,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: c.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.55,
        color: c.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: c.textSecondary,
      ),
      bodySmall: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.4,
        color: c.textSecondary,
      ),
      labelLarge: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: c.textPrimary,
      ),
      labelMedium: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: c.textSecondary,
      ),
      labelSmall: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.25,
        letterSpacing: 0.24,
        color: c.textTertiary,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: c.bgCanvas,
      canvasColor: c.bgCanvas,
      textTheme: textTheme,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.bgCanvas,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
        shape: Border(bottom: BorderSide(color: c.borderHairline, width: 1)),
      ),
      cardTheme: CardThemeData(
        color: c.bgSurface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HearthRadius.card),
          side: BorderSide(color: c.borderHairline),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: c.borderHairline,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.bgSubtle,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: HearthSpacing.md,
          vertical: 14,
        ),
        hintStyle: textTheme.bodyLarge?.copyWith(color: c.textTertiary),
        labelStyle: textTheme.bodyMedium?.copyWith(color: c.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearthRadius.card),
          borderSide: BorderSide(color: c.borderHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearthRadius.card),
          borderSide: BorderSide(color: c.borderHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearthRadius.card),
          borderSide: BorderSide(color: c.accentPrimary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearthRadius.card),
          borderSide: BorderSide(color: c.statusDanger),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(HearthRadius.card),
          borderSide: BorderSide(color: c.statusDanger, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.bgSubtle,
        selectedColor: c.accentPrimarySoft,
        side: BorderSide(color: c.borderHairline),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HearthRadius.pill),
        ),
        labelStyle: textTheme.labelMedium!,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.bgSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: c.accentPrimarySoft,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.accentPrimary : c.textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? c.accentPrimary : c.textSecondary,
            size: 24,
          );
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.bgSurface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(HearthRadius.modal),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.bgSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HearthRadius.modal),
          side: BorderSide(color: c.borderHairline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? c.bgSubtle : c.textPrimary,
        contentTextStyle: TextStyle(
          color: isDark ? c.textPrimary : c.bgCanvas,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HearthRadius.card),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          backgroundColor: c.accentPrimary,
          foregroundColor: onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(HearthRadius.card),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: c.textPrimary,
          side: BorderSide(color: c.borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(HearthRadius.card),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: c.accentPrimary,
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    );
  }
}
