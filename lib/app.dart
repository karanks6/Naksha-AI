import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/constants.dart';
import 'core/motion.dart';
import 'core/theme.dart';
import 'features/home/home_screen.dart';
import 'features/map/site_map_screen.dart';
import 'features/narrator/narrator_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/place/place_detail_screen.dart';
import 'features/scanner/qr_parser.dart';
import 'features/scanner/scanner_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/voice_qa/voice_qa_screen.dart';
import 'l10n/strings.dart';

/// App-wide presentation and accessibility preferences (Sections 12, 21, 22).
class DisplaySettings {
  const DisplaySettings({
    this.textScale = 1.0,
    this.highContrast = false,
    this.reducedMotion = false,
    this.themeMode = ThemeMode.system,
  });

  final double textScale;
  final bool highContrast;
  final bool reducedMotion;
  final ThemeMode themeMode;

  DisplaySettings copyWith({
    double? textScale,
    bool? highContrast,
    bool? reducedMotion,
    ThemeMode? themeMode,
  }) {
    return DisplaySettings(
      textScale: textScale ?? this.textScale,
      highContrast: highContrast ?? this.highContrast,
      reducedMotion: reducedMotion ?? this.reducedMotion,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}

/// Whether the user has completed initial language selection (S1).
final initialOnboardingCompleteProvider = Provider<bool>((ref) => true);

/// Initial display accessibility settings loaded from SQLite at startup.
final initialDisplaySettingsProvider = Provider<DisplaySettings>(
  (ref) => const DisplaySettings(),
);

/// Manages [DisplaySettings] state across the widget tree.
class DisplaySettingsNotifier extends Notifier<DisplaySettings> {
  @override
  DisplaySettings build() => ref.watch(initialDisplaySettingsProvider);

  void setTextScale(double scale) {
    state = state.copyWith(
      textScale: scale.clamp(
        AppConstants.minTextScale,
        AppConstants.maxTextScale,
      ),
    );
  }

  void setHighContrast(bool enabled) {
    state = state.copyWith(highContrast: enabled);
  }

  void setReducedMotion(bool enabled) {
    state = state.copyWith(reducedMotion: enabled);
  }

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
  }
}

final displaySettingsProvider =
    NotifierProvider<DisplaySettingsNotifier, DisplaySettings>(
      DisplaySettingsNotifier.new,
    );

/// Resolves custom `naksha://site/<id>` and `https://naksha.app/s/<id>` URIs.
String? resolveSiteDeepLink(Uri uri) {
  final siteId = parseNakshaSiteId(uri.toString(), allowBareId: false);
  return siteId != null ? '/site/$siteId' : null;
}

/// Tracks whether the user has completed initial onboarding (S1).
class OnboardingCompleteNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(initialOnboardingCompleteProvider);

  void markCompleted() {
    state = true;
  }
}

final onboardingCompleteProvider =
    NotifierProvider<OnboardingCompleteNotifier, bool>(
      OnboardingCompleteNotifier.new,
    );

/// Tour arrival behavior preferences persisted on-device.
class TourPreferences {
  const TourPreferences({this.autoNarration = true, this.vibration = true});

  final bool autoNarration;
  final bool vibration;

  TourPreferences copyWith({bool? autoNarration, bool? vibration}) {
    return TourPreferences(
      autoNarration: autoNarration ?? this.autoNarration,
      vibration: vibration ?? this.vibration,
    );
  }
}

final initialTourPreferencesProvider = Provider<TourPreferences>(
  (ref) => const TourPreferences(),
);

class TourPreferencesNotifier extends Notifier<TourPreferences> {
  @override
  TourPreferences build() => ref.watch(initialTourPreferencesProvider);

  void setAutoNarration(bool enabled) {
    state = state.copyWith(autoNarration: enabled);
  }

  void setVibration(bool enabled) {
    state = state.copyWith(vibration: enabled);
  }
}

final tourPreferencesProvider =
    NotifierProvider<TourPreferencesNotifier, TourPreferences>(
      TourPreferencesNotifier.new,
    );

/// Initial playback speed loaded from SQLite at startup.
final initialVoiceSpeedProvider = Provider<double>((ref) => 1.0);

/// Controls playback speed (`0.75`, `1.0`, `1.25`) shared across TTS & audio.
class VoiceSpeedNotifier extends Notifier<double> {
  @override
  double build() => ref.watch(initialVoiceSpeedProvider);

  void setSpeed(double value) {
    state = value.clamp(0.75, 1.25);
  }
}

final voiceSpeedProvider = NotifierProvider<VoiceSpeedNotifier, double>(
  VoiceSpeedNotifier.new,
);

/// Application router covering all 8 Naksha AI screens (Sections 8 & 12).
final goRouterProvider = Provider<GoRouter>((ref) {
  final onboardingDone = ref.watch(initialOnboardingCompleteProvider);
  return GoRouter(
    initialLocation: onboardingDone ? '/home' : '/onboarding',
    redirect: (context, state) {
      final deepLink = resolveSiteDeepLink(state.uri);
      if (deepLink != null) return deepLink;
      if (state.uri.path == '/packs') return '/settings?tab=packs';
      if (state.uri.path == '/') return '/home';
      return null;
    },
    routes: [
      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        pageBuilder: (context, state) => buildNakshaTransitionPage(
          context: context,
          key: state.pageKey,
          child: const OnboardingScreen(),
        ),
      ),
      GoRoute(
        path: '/home',
        name: 'home',
        pageBuilder: (context, state) => buildNakshaTransitionPage(
          context: context,
          key: state.pageKey,
          child: const HomeScreen(),
        ),
      ),
      GoRoute(
        path: '/scanner',
        name: 'scanner',
        pageBuilder: (context, state) => buildNakshaTransitionPage(
          context: context,
          key: state.pageKey,
          child: const ScannerScreen(),
        ),
      ),
      GoRoute(
        path: '/site/:siteId',
        name: 'siteMap',
        pageBuilder: (context, state) => buildNakshaTransitionPage(
          context: context,
          key: state.pageKey,
          child: SiteMapScreen(siteId: state.pathParameters['siteId'] ?? ''),
        ),
        routes: [
          GoRoute(
            path: 'poi/:poiId',
            name: 'placeDetail',
            pageBuilder: (context, state) => buildNakshaTransitionPage(
              context: context,
              key: state.pageKey,
              child: PlaceDetailScreen(
                siteId: state.pathParameters['siteId'] ?? '',
                poiId: state.pathParameters['poiId'] ?? '',
              ),
            ),
          ),
          GoRoute(
            path: 'narrator/:poiId',
            name: 'narrator',
            pageBuilder: (context, state) => buildNakshaTransitionPage(
              context: context,
              key: state.pageKey,
              child: NarratorScreen(
                siteId: state.pathParameters['siteId'] ?? '',
                poiId: state.pathParameters['poiId'] ?? '',
              ),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/ask',
        name: 'voiceQa',
        pageBuilder: (context, state) => buildNakshaTransitionPage(
          context: context,
          key: state.pageKey,
          child: VoiceQaScreen(
            siteId: state.uri.queryParameters['siteId'],
            poiId: state.uri.queryParameters['poiId'],
          ),
        ),
      ),
      GoRoute(
        path: '/settings',
        name: 'settings',
        pageBuilder: (context, state) {
          final tab = state.uri.queryParameters['tab'] == 'packs' ? 0 : 1;
          return buildNakshaTransitionPage(
            context: context,
            key: state.pageKey,
            child: SettingsScreen(initialTab: tab),
          );
        },
      ),
    ],
    errorBuilder: (context, state) => const HomeScreen(),
  );
});

/// Root Naksha AI widget configuring Material 3 themes, text scaling, and routing.
class NakshaApp extends ConsumerWidget {
  const NakshaApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(goRouterProvider);
    final display = ref.watch(displaySettingsProvider);
    final strings = ref.watch(stringsProvider);

    return MaterialApp.router(
      title: strings.get('app_name'),
      debugShowCheckedModeBanner: false,
      themeMode: display.themeMode,
      theme: NakshaTheme.light(highContrast: display.highContrast),
      darkTheme: NakshaTheme.dark(highContrast: display.highContrast),
      routerConfig: router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final effectiveScale = display.textScale.clamp(
          AppConstants.minTextScale,
          AppConstants.maxTextScale,
        );
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(effectiveScale),
            disableAnimations: media.disableAnimations || display.reducedMotion,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
