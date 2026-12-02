import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Naksha AI Material 3 design tokens and light/dark/high-contrast themes (Section 21).
class NakshaTheme {
  const NakshaTheme._();

  // Brand palette (never default Material purple).
  static const Color primaryTeal = Color(0xFF0F766E);
  static const Color primaryTealDark = Color(0xFF2DD4BF);
  static const Color terracottaAccent = Color(0xFFC2410C);
  static const Color terracottaAccentDark = Color(0xFFFB923C);

  static const Color lightBackground = Color(0xFFF7F5F0);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceAlt = Color(0xFFEEEAE1);
  static const Color lightInk = Color(0xFF17211C);
  static const Color lightMutedInk = Color(0xFF4B5A52);

  static const Color darkBackground = Color(0xFF0E1210);
  static const Color darkSurface = Color(0xFF161D19);
  static const Color darkSurfaceAlt = Color(0xFF202A24);
  static const Color darkInk = Color(0xFFEDF3EF);
  static const Color darkMutedInk = Color(0xFFB3C2B9);

  static const Color visitedGreen = Color(0xFF15803D);
  static const Color visitedGreenDark = Color(0xFF4ADE80);

  static const double cardRadius = 12.0;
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
      primary: highContrast ? const Color(0xFF0B5A54) : primaryTeal,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFCCFBF1),
      onPrimaryContainer: const Color(0xFF093B37),
      secondary: highContrast ? const Color(0xFF9A3412) : terracottaAccent,
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFFFEDD5),
      onSecondaryContainer: const Color(0xFF5C1D06),
      tertiary: visitedGreen,
      onTertiary: Colors.white,
      error: const Color(0xFFB91C1C),
      onError: Colors.white,
      surface: highContrast ? Colors.white : lightSurface,
      onSurface: highContrast ? Colors.black : lightInk,
      surfaceContainerHighest: lightSurfaceAlt,
      onSurfaceVariant: highContrast ? Colors.black87 : lightMutedInk,
      outline: highContrast ? Colors.black : const Color(0xFFC5CEC8),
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
      primary: highContrast ? const Color(0xFF5EEAD4) : primaryTealDark,
      onPrimary: const Color(0xFF052E2B),
      primaryContainer: const Color(0xFF115E59),
      onPrimaryContainer: const Color(0xFFCCFBF1),
      secondary: highContrast ? const Color(0xFFFDBA74) : terracottaAccentDark,
      onSecondary: const Color(0xFF3B1203),
      secondaryContainer: const Color(0xFF7C2D12),
      onSecondaryContainer: const Color(0xFFFFEDD5),
      tertiary: visitedGreenDark,
      onTertiary: const Color(0xFF052E16),
      error: const Color(0xFFFCA5A5),
      onError: const Color(0xFF450A0A),
      surface: highContrast ? const Color(0xFF080A09) : darkSurface,
      onSurface: highContrast ? Colors.white : darkInk,
      surfaceContainerHighest: darkSurfaceAlt,
      onSurfaceVariant: highContrast ? Colors.white70 : darkMutedInk,
      outline: highContrast ? Colors.white : const Color(0xFF35443C),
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
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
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
            borderRadius: BorderRadius.circular(cardRadius),
          ),
          textStyle: tunedTextTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cardRadius),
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
        ),
        side: borderSide,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          borderSide: borderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          borderSide: borderSide,
        ),
      ),
    );
  }
}
