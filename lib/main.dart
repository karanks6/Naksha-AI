import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/constants.dart';
import 'core/naksha_crest.dart';
import 'core/theme.dart';
import 'data/catalogue_repo.dart';
import 'data/db.dart';
import 'data/seed_loader.dart';
import 'l10n/strings.dart';
import 'services/gemini_config.dart';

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
    required this.aiVoiceConfig,
  });

  final AppDatabase database;
  final String language;
  final AppStrings strings;
  final bool onboardingComplete;
  final DisplaySettings displaySettings;
  final TourPreferences tourPreferences;
  final double voiceSpeed;
  final AiVoiceConfig aiVoiceConfig;
}

class _NakshaBootstrapRoot extends StatefulWidget {
  const _NakshaBootstrapRoot();

  @override
  State<_NakshaBootstrapRoot> createState() => _NakshaBootstrapRootState();
}

class _NakshaBootstrapRootState extends State<_NakshaBootstrapRoot>
    with SingleTickerProviderStateMixin {
  static const Duration _minimumSplashDuration = Duration(milliseconds: 900);

  late final AnimationController _splashIntroController;
  _BootstrapResult? _result;
  double _progress = 0.0;
  String _currentSite = '';
  String _preparingLabel = 'Preparing your guide...';
  String _tagline = 'Audio & map guide for living heritage';

  @override
  void initState() {
    super.initState();
    _splashIntroController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..forward();
    _init();
  }

  @override
  void dispose() {
    _splashIntroController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final minDelayFuture = Future<void>.delayed(_minimumSplashDuration);

    final db = await AppDatabase.open();
    final savedLang = (await db.getSetting('language')) ?? 'en';
    final strings = await AppStrings.load(savedLang);
    if (mounted) {
      setState(() {
        _preparingLabel = strings.get('home_preparing_guide');
        _tagline = strings.get('splash_tagline');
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

    final onboardingDone =
        (await db.getSetting('onboarding_complete')) == 'true';
    final textScale =
        double.tryParse((await db.getSetting('text_scale')) ?? '') ?? 1.0;
    final highContrast = (await db.getSetting('high_contrast')) == 'true';
    final reducedMotion = (await db.getSetting('reduced_motion')) == 'true';
    final savedThemeMode = await db.getSetting('theme_mode');
    final themeMode = switch (savedThemeMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final autoNarrationSetting = await db.getSetting('auto_narration');
    final vibrationSetting = await db.getSetting('vibration_enabled');
    final voiceSpeed =
        (double.tryParse((await db.getSetting('voice_speed')) ?? '') ?? 1.0)
            .clamp(0.75, 1.25);

    final storedKey = await DeviceSecureKeyStore().readApiKey();
    final defineKey = kDartDefineGeminiApiKey.trim();
    final effectiveKey = (storedKey != null && storedKey.trim().isNotEmpty)
        ? storedKey.trim()
        : defineKey;
    final fromDartDefine =
        (storedKey == null || storedKey.trim().isEmpty) && defineKey.isNotEmpty;
    final useGeminiVoiceSetting = await db.getSetting(
      AiVoiceConfigNotifier.useGeminiVoiceSettingKey,
    );
    final savedVoiceName = await db.getSetting(
      AiVoiceConfigNotifier.geminiVoiceNameSettingKey,
    );
    final searchSetting = await db.getSetting(
      AiVoiceConfigNotifier.useSearchGroundingSettingKey,
    );

    final aiConfig = AiVoiceConfig(
      apiKey: effectiveKey,
      fromDartDefine: fromDartDefine,
      useGeminiVoice: useGeminiVoiceSetting == null
          ? true
          : useGeminiVoiceSetting == 'true',
      voiceName: (savedVoiceName != null && savedVoiceName.trim().isNotEmpty)
          ? savedVoiceName.trim()
          : 'Sadaltager',
      useSearchGrounding: searchSetting == null
          ? true
          : searchSetting == 'true',
    );

    if (!reducedMotion) {
      await minDelayFuture;
    }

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
          themeMode: themeMode,
        ),
        tourPreferences: TourPreferences(
          autoNarration: autoNarrationSetting == null
              ? true
              : autoNarrationSetting == 'true',
          vibration: vibrationSetting == null
              ? true
              : vibrationSetting == 'true',
        ),
        voiceSpeed: voiceSpeed,
        aiVoiceConfig: aiConfig,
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
          initialAiVoiceConfigProvider.overrideWithValue(ready.aiVoiceConfig),
        ],
        child: const NakshaApp(),
      );
    }

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: NakshaTheme.light(),
      darkTheme: NakshaTheme.dark(),
      home: NakshaSplashView(
        introAnimation: _splashIntroController,
        preparingLabel: _preparingLabel,
        tagline: _tagline,
        currentSite: _currentSite,
        progress: _progress,
      ),
    );
  }
}

/// Architectural launch splash displayed while SQLite and seed packs prepare.
class NakshaSplashView extends StatelessWidget {
  const NakshaSplashView({
    super.key,
    required this.introAnimation,
    required this.preparingLabel,
    required this.tagline,
    required this.currentSite,
    required this.progress,
  });

  final Animation<double> introAnimation;
  final String preparingLabel;
  final String tagline;
  final String currentSite;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final curved = CurvedAnimation(
      parent: introAnimation,
      curve: Curves.easeOutCubic,
    );

    final content = SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 24),
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          shape: BoxShape.circle,
                          border: Border.all(color: theme.colorScheme.outline),
                        ),
                        child: const NakshaCrest(size: 92),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        AppConstants.appName,
                        style: theme.textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.6,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tagline,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 44),
                      SizedBox(
                        width: 196,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            value: progress > 0 && progress < 1
                                ? progress
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        preparingLabel,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (currentSite.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          currentSite,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Scaffold(
      body: reduceMotion
          ? content
          : FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(curved),
                child: content,
              ),
            ),
    );
  }
}
