import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/theme.dart';
import 'data/catalogue_repo.dart';
import 'data/db.dart';
import 'data/seed_loader.dart';
import 'l10n/strings.dart';

void main() {
  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();
      NakshaTheme.configureOfflineFontFallback();
      runApp(const _NakshaBootstrapRoot());
    },
    (_, __) {
      // Prevent offline google_fonts fetch rejections from crashing the app.
    },
  );
}

class _BootstrapResult {
  const _BootstrapResult({
    required this.database,
    required this.language,
    required this.strings,
    required this.onboardingComplete,
    required this.displaySettings,
    required this.tourPreferences,
    required this.voiceSpeed,
  });

  final AppDatabase database;
  final String language;
  final AppStrings strings;
  final bool onboardingComplete;
  final DisplaySettings displaySettings;
  final TourPreferences tourPreferences;
  final double voiceSpeed;
}

class _NakshaBootstrapRoot extends StatefulWidget {
  const _NakshaBootstrapRoot();

  @override
  State<_NakshaBootstrapRoot> createState() => _NakshaBootstrapRootState();
}

class _NakshaBootstrapRootState extends State<_NakshaBootstrapRoot> {
  _BootstrapResult? _result;
  double _progress = 0.0;
  String _currentSite = '';
  String _preparingLabel = 'Preparing your guide...';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final db = await AppDatabase.open();
    final savedLang = (await db.getSetting('language')) ?? 'en';
    final strings = await AppStrings.load(savedLang);
    if (mounted) {
      setState(() {
        _preparingLabel = strings.get('home_preparing_guide');
      });
    }

    final loader = SeedLoader(database: db);
    await loader.ensureSeeded(
      onProgress: (progress, siteName) {
        if (!mounted) return;
        setState(() {
          _progress = progress;
          _currentSite = siteName;
        });
      },
    );

    final onboardingDone = (await db.getSetting('onboarding_complete')) == 'true';
    final textScale =
        double.tryParse((await db.getSetting('text_scale')) ?? '') ?? 1.0;
    final highContrast = (await db.getSetting('high_contrast')) == 'true';
    final reducedMotion = (await db.getSetting('reduced_motion')) == 'true';
    final autoNarrationSetting = await db.getSetting('auto_narration');
    final vibrationSetting = await db.getSetting('vibration_enabled');
    final voiceSpeed =
        (double.tryParse((await db.getSetting('voice_speed')) ?? '') ?? 1.0)
            .clamp(0.75, 1.25);

    if (!mounted) return;
    setState(() {
      _result = _BootstrapResult(
        database: db,
        language: savedLang,
        strings: strings,
        onboardingComplete: onboardingDone,
        displaySettings: DisplaySettings(
          textScale: textScale,
          highContrast: highContrast,
          reducedMotion: reducedMotion,
        ),
        tourPreferences: TourPreferences(
          autoNarration:
              autoNarrationSetting == null ? true : autoNarrationSetting == 'true',
          vibration:
              vibrationSetting == null ? true : vibrationSetting == 'true',
        ),
        voiceSpeed: voiceSpeed,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final ready = _result;
    if (ready != null) {
      return ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(ready.database),
          initialLanguageProvider.overrideWithValue(ready.language),
          initialAppStringsProvider.overrideWithValue(ready.strings),
          initialOnboardingCompleteProvider.overrideWithValue(
            ready.onboardingComplete,
          ),
          initialDisplaySettingsProvider.overrideWithValue(
            ready.displaySettings,
          ),
          initialTourPreferencesProvider.overrideWithValue(
            ready.tourPreferences,
          ),
          initialVoiceSpeedProvider.overrideWithValue(ready.voiceSpeed),
        ],
        child: const NakshaApp(),
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: NakshaTheme.light(),
      darkTheme: NakshaTheme.dark(),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.explore_outlined,
                  size: 56,
                  color: NakshaTheme.primaryTeal,
                ),
                const SizedBox(height: 20),
                Text(
                  _preparingLabel,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: 220,
                  child: LinearProgressIndicator(
                    value: _progress > 0 && _progress < 1 ? _progress : null,
                  ),
                ),
                if (_currentSite.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _currentSite,
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
