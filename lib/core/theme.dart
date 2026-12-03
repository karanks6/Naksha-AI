import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Naksha AI Material 3 design tokens and light/dark/high-contrast themes (Section 21).
/// Palette: Limestone & Obsidian editorial neutral ground with Mineral Pine &
/// Burnished Clay accents — zero neon or fluorescent highlights.
class NakshaTheme {
  const NakshaTheme._();

  // Refined mineral & earthen architectural palette (zero neon).
  static const Color primaryTeal = Color(0xFF164E46);
  static const Color primaryTealDark = Color(0xFF7FB5AD);
  static const Color terracottaAccent = Color(0xFFA63A14);
  static const Color terracottaAccentDark = Color(0xFFD28A69);

  static const Color lightBackground = Color(0xFFF6F3EC);
  static const Color lightSurface = Color(0xFFFCFBF8);
  static const Color lightSurfaceLow = Color(0xFFF0ECE2);
  static const Color lightSurfaceAlt = Color(0xFFE6E0D3);
  static const Color lightInk = Color(0xFF181A18);
  static const Color lightMutedInk = Color(0xFF575B56);

  static const Color darkBackground = Color(0xFF111311);
  static const Color darkSurface = Color(0xFF191C19);
  static const Color darkSurfaceLow = Color(0xFF202420);
  static const Color darkSurfaceAlt = Color(0xFF282D28);
  static const Color darkInk = Color(0xFFEBE8E1);
  static const Color darkMutedInk = Color(0xFFA8ADA6);

  static const Color visitedGreen = Color(0xFF246B43);
  static const Color visitedGreenDark = Color(0xFF79AF8D);

  static const double cardRadius = 16.0;
  static const double minTouchTarget = 48.0;
  static const double primaryButtonHeight = 56.0;
  static const Duration transitionDuration = Duration(milliseconds: 220);

  static const List<String> _indicFallbacks = <String>[
    'Noto Sans',
    'Noto Sans Devanagari',
    'Noto Sans Tamil',
    'Noto Sans Telugu',
    'Noto Sans Kannada',
    'Noto Sans Malayalam',
    'Noto Sans Bengali',
    'Noto Sans Gujarati',
    'Noto Sans Gurmukhi',
    'sans-serif',
  ];

  /// Controls whether runtime `google_fonts` loading is invoked.
  /// Tests set this to `false` in `setUpAll` to avoid `TestWidgetsFlutterBinding`
  /// HTTP-400 font-fetch rejections when Manrope is not bundled in assets.
  static bool enableGoogleFonts = true;

  /// Keeps backward compatibility with Phase 0 startup call sites.
  static void configureOfflineFontFallback() {
    // Allow google_fonts to cache Manrope when online and fall back to Noto/system offline.
    GoogleFonts.config.allowRuntimeFetching = true;
  }

  static ThemeData light({bool highContrast = false}) {
    final scheme = ColorScheme(
      brightness: Brightness.light,
      primary: highContrast ? const Color(0xFF0E3933) : primaryTeal,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE1ECE9),
      onPrimaryContainer: const Color(0xFF103B35),
      secondary: highContrast ? const Color(0xFF832B0B) : terracottaAccent,
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFF5E7DF),
      onSecondaryContainer: const Color(0xFF5A1E09),
      tertiary: visitedGreen,
      onTertiary: Colors.white,
      error: const Color(0xFFA92626),
      onError: Colors.white,
      surface: highContrast ? Colors.white : lightSurface,
      onSurface: highContrast ? Colors.black : lightInk,
      surfaceContainerLow: highContrast ? const Color(0xFFF5F5F5) : lightSurfaceLow,
      surfaceContainerHighest: lightSurfaceAlt,
      onSurfaceVariant: highContrast ? Colors.black87 : lightMutedInk,
      outline: highContrast ? Colors.black : const Color(0xFFD8D0C2),
      outlineVariant: highContrast ? Colors.black54 : const Color(0xFFE8E1D4),
    );
    return _buildTheme(
      scheme: scheme,
      scaffoldBg: highContrast ? Colors.white : lightBackground,
      highContrast: highContrast,
    );
  }

  static ThemeData dark({bool highContrast = false}) {
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: highContrast ? const Color(0xFFA5D1CA) : primaryTealDark,
      onPrimary: const Color(0xFF0C2420),
      primaryContainer: const Color(0xFF1D3834),
      onPrimaryContainer: const Color(0xFFD4E6E2),
      secondary: highContrast ? const Color(0xFFE3A68A) : terracottaAccentDark,
      onSecondary: const Color(0xFF2D1207),
      secondaryContainer: const Color(0xFF3E241A),
      onSecondaryContainer: const Color(0xFFF0D9CE),
      tertiary: visitedGreenDark,
      onTertiary: const Color(0xFF0E2918),
      error: const Color(0xFFD98888),
      onError: const Color(0xFF360B0B),
      surface: highContrast ? const Color(0xFF0A0B0A) : darkSurface,
      onSurface: highContrast ? Colors.white : darkInk,
      surfaceContainerLow: highContrast ? const Color(0xFF121412) : darkSurfaceLow,
      surfaceContainerHighest: darkSurfaceAlt,
      onSurfaceVariant: highContrast ? Colors.white70 : darkMutedInk,
      outline: highContrast ? Colors.white : const Color(0xFF303630),
      outlineVariant: highContrast ? Colors.white38 : const Color(0xFF252A25),
    );
    return _buildTheme(
      scheme: scheme,
      scaffoldBg: highContrast ? Colors.black : darkBackground,
      highContrast: highContrast,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required Color scaffoldBg,
    required bool highContrast,
  }) {
    final baseText = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
    ).textTheme;

    TextTheme textTheme = baseText;
    if (enableGoogleFonts) {
      try {
        textTheme = GoogleFonts.manropeTextTheme(baseText);
      } catch (_) {
        textTheme = baseText;
      }
    }

    TextStyle? withFallback(TextStyle? style, {double? minSize, FontWeight? weight}) {
      if (style == null) return null;
      final size = minSize != null && (style.fontSize ?? 0) < minSize
          ? minSize
          : style.fontSize;
      return style.copyWith(
        fontSize: size,
        fontWeight: weight ?? style.fontWeight,
        color: scheme.onSurface,
        fontFamilyFallback: _indicFallbacks,
      );
    }

    final tunedTextTheme = textTheme.copyWith(
      displaySmall: withFallback(textTheme.displaySmall, minSize: 30, weight: FontWeight.w700),
      headlineMedium: withFallback(textTheme.headlineMedium, minSize: 28, weight: FontWeight.w700),
      headlineSmall: withFallback(textTheme.headlineSmall, minSize: 22, weight: FontWeight.w700),
      titleLarge: withFallback(textTheme.titleLarge, minSize: 20, weight: FontWeight.w700),
      titleMedium: withFallback(textTheme.titleMedium, minSize: 17, weight: FontWeight.w600),
      bodyLarge: withFallback(textTheme.bodyLarge, minSize: 16),
      bodyMedium: withFallback(textTheme.bodyMedium, minSize: 15),
      labelLarge: withFallback(textTheme.labelLarge, minSize: 15, weight: FontWeight.w600),
    );

    final borderSide = BorderSide(
      color: scheme.outline,
      width: highContrast ? 1.5 : 1.0,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      textTheme: tunedTextTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: borderSide,
        ),
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(minTouchTarget, primaryButtonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: tunedTextTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          side: borderSide,
          textStyle: tunedTextTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(minTouchTarget, minTouchTarget),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surface,
        selectedColor: scheme.primaryContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        side: borderSide,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: borderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: borderSide,
        ),
      ),
    );
  }
}
