import 'package:flutter/material.dart';

/// Shared paper, oxblood ink, and brass palette for the heritage guide.
class NakshaTheme {
  const NakshaTheme._();

  // Public color names are retained for existing callers.
  static const Color primaryTeal = Color(0xFF703830);
  static const Color primaryTealDark = Color(0xFFE4AEA2);
  static const Color terracottaAccent = Color(0xFF805B28);
  static const Color terracottaAccentDark = Color(0xFFDBBA88);

  static const Color lightBackground = Color(0xFFF7F4EE);
  static const Color lightSurface = Color(0xFFFFFCF6);
  static const Color lightSurfaceLow = Color(0xFFEEE8DD);
  static const Color lightSurfaceAlt = Color(0xFFE4D9CA);
  static const Color lightInk = Color(0xFF28251F);
  static const Color lightMutedInk = Color(0xFF625B51);

  static const Color darkBackground = Color(0xFF1C1917);
  static const Color darkSurface = Color(0xFF26221F);
  static const Color darkSurfaceLow = Color(0xFF302A26);
  static const Color darkSurfaceAlt = Color(0xFF3F3731);
  static const Color darkInk = Color(0xFFF4ECE0);
  static const Color darkMutedInk = Color(0xFFC7BDB2);

  static const Color visitedGreen = Color(0xFF246B43);
  static const Color visitedGreenDark = Color(0xFF79AF8D);

  static const double cardRadius = 9.0;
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

  /// Widget tests can select platform fonts instead of bundled font assets.
  static bool enableGoogleFonts = true;

  static ThemeData light({bool highContrast = false}) {
    final scheme = ColorScheme(
      brightness: Brightness.light,
      primary: highContrast ? const Color(0xFF55261E) : primaryTeal,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFEFDFD6),
      onPrimaryContainer: const Color(0xFF4A221A),
      secondary: highContrast ? const Color(0xFF604318) : terracottaAccent,
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFF3E8D4),
      onSecondaryContainer: const Color(0xFF483012),
      tertiary: visitedGreen,
      onTertiary: Colors.white,
      error: const Color(0xFFA92626),
      onError: Colors.white,
      surface: highContrast ? Colors.white : lightSurface,
      onSurface: highContrast ? Colors.black : lightInk,
      surfaceContainerLow: highContrast
          ? const Color(0xFFF5F5F5)
          : lightSurfaceLow,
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
      primary: highContrast ? const Color(0xFFFFD7CC) : primaryTealDark,
      onPrimary: const Color(0xFF402019),
      primaryContainer: const Color(0xFF51342E),
      onPrimaryContainer: const Color(0xFFF4DCD4),
      secondary: highContrast ? const Color(0xFFE3A68A) : terracottaAccentDark,
      onSecondary: const Color(0xFF2D1207),
      secondaryContainer: const Color(0xFF423324),
      onSecondaryContainer: const Color(0xFFEDDFCB),
      tertiary: visitedGreenDark,
      onTertiary: const Color(0xFF0E2918),
      error: const Color(0xFFD98888),
      onError: const Color(0xFF360B0B),
      surface: highContrast ? const Color(0xFF0A0B0A) : darkSurface,
      onSurface: highContrast ? Colors.white : darkInk,
      surfaceContainerLow: highContrast
          ? const Color(0xFF121412)
          : darkSurfaceLow,
      surfaceContainerHighest: darkSurfaceAlt,
      onSurfaceVariant: highContrast ? Colors.white70 : darkMutedInk,
      outline: highContrast ? Colors.white : const Color(0xFF71665D),
      outlineVariant: highContrast ? Colors.white38 : const Color(0xFF4B423C),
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

    final textTheme = enableGoogleFonts
        ? baseText.apply(fontFamily: 'DM Sans')
        : baseText;

    TextStyle? heading(TextStyle? style) => style?.copyWith(
      fontFamily: enableGoogleFonts ? 'Newsreader' : 'serif',
      fontFamilyFallback: _indicFallbacks,
      fontWeight: FontWeight.w500,
      color: scheme.onSurface,
      letterSpacing: -0.6,
      height: 1.13,
    );

    TextStyle? withFallback(
      TextStyle? style, {
      double? minSize,
      FontWeight? weight,
    }) {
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
      displaySmall: heading(textTheme.displaySmall),
      headlineMedium: heading(textTheme.headlineMedium),
      headlineSmall: heading(textTheme.headlineSmall),
      titleLarge: heading(textTheme.titleLarge),
      titleMedium: withFallback(
        textTheme.titleMedium,
        minSize: 17,
        weight: FontWeight.w600,
      ),
      bodyLarge: withFallback(textTheme.bodyLarge, minSize: 16),
      bodyMedium: withFallback(textTheme.bodyMedium, minSize: 15),
      labelLarge: withFallback(
        textTheme.labelLarge,
        minSize: 15,
        weight: FontWeight.w600,
      ),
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
        titleTextStyle: tunedTextTheme.titleLarge,
        shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: tunedTextTheme.labelLarge,
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        dividerColor: scheme.outlineVariant,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: tunedTextTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(minTouchTarget, minTouchTarget),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        side: borderSide,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: borderSide,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(width: 2, color: scheme.primary),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: borderSide,
        ),
      ),
    );
  }
}
