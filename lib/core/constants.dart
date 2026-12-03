/// Application-wide constants, language definitions, and runtime bounds.
class AppConstants {
  const AppConstants._();

  static const String appName = 'Naksha AI';
  static const String packageId = 'com.naksha.naksha_ai';
  static const String appVersion = '1.0.0+1';

  /// Deep link prefixes encoded on printed Naksha QR signboards.
  static const String customScheme = 'naksha';
  static const String customSiteHost = 'site';
  static const String webLinkHost = 'naksha.app';
  static const Set<String> webLinkHosts = <String>{
    'naksha.app',
    'www.naksha.app',
    'naksha-ai-register.web.app',
    'naksha-ai-register.firebaseapp.com',
  };
  static const String webLinkPathPrefix = '/s/';
  static const String registerPortalOrigin =
      'https://naksha-ai-register.web.app';
  static const String approvedRegistryCollectionUrl =
      'https://firestore.googleapis.com/v1/projects/naksha-ai-register/databases/(default)/documents/approved_sites';

  /// OpenStreetMap-compatible tile endpoint, fast mirrors, and compliant User-Agent.
  static const String osmTileUrlTemplate =
      'https://tile.openstreetmap.de/{z}/{x}/{y}.png';
  static const List<String> tileMirrorUrlTemplates = <String>[
    'https://tile.openstreetmap.de/{z}/{x}/{y}.png',
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  ];
  static const String osmUserAgent =
      'NakshaAI/1.0 (+https://github.com/karanks6/Naksha-AI; heritage-guide)';
  static const String osmAttribution = '© OpenStreetMap contributors';

  /// Static catalogue URL (Section 9B — silently falls back offline).
  static const String remoteCatalogueUrl =
      'https://raw.githubusercontent.com/naksha-ai/catalogue/main/catalogue.json';

  /// Geofencing and battery-aware location thresholds (Section 17 & 25).
  static const double defaultPoiTriggerRadiusM = 25.0;
  static const double defaultSiteRadiusM = 600.0;
  static const double maxAcceptableGpsAccuracyM = 40.0;
  static const double weakGpsBannerAccuracyM = 30.0;
  static const Duration geofenceCooldown = Duration(seconds: 20);
  static const Duration weakGpsManualFallbackDelay = Duration(seconds: 30);
  static const int locationDistanceFilterM = 5;
  static const Duration homeDistanceThrottle = Duration(seconds: 2);
  static const Duration homeSiteBannerCheckInterval = Duration(seconds: 30);

  /// Voice interaction timings (Section 14 & 16).
  static const Duration sttListenBurst = Duration(seconds: 15);
  static const Duration sttPauseTimeout = Duration(milliseconds: 1800);
  static const Duration sttHoldPauseTimeout = Duration(seconds: 4);
  static const Duration qaFollowUpWindow = Duration(seconds: 5);

  /// Map zoom bounds (Section 12 S4 & Section 18).
  static const double siteMapMinZoom = 12.0;
  static const double siteMapDefaultZoom = 17.0;
  static const double siteMapMaxZoom = 18.0;

  /// Accessible text scaling bounds (Section 22).
  static const double minTextScale = 1.0;
  static const double maxTextScale = 1.6;
}

/// Supported language metadata (Section 7).
class SupportedLanguage {
  const SupportedLanguage({
    required this.code,
    required this.bcp47,
    required this.nativeName,
    required this.englishName,
    required this.samplePhrase,
    required this.bundledAtLaunch,
  });

  final String code;
  final String bcp47;
  final String nativeName;
  final String englishName;
  final String samplePhrase;
  final bool bundledAtLaunch;
}

/// Launch and downloadable languages in exact Section 7 priority order.
const List<SupportedLanguage> kSupportedLanguages = [
  SupportedLanguage(
    code: 'en',
    bcp47: 'en-IN',
    nativeName: 'English',
    englishName: 'English',
    samplePhrase: 'Namaste! I will be your guide.',
    bundledAtLaunch: true,
  ),
  SupportedLanguage(
    code: 'hi',
    bcp47: 'hi-IN',
    nativeName: 'हिन्दी',
    englishName: 'Hindi',
    samplePhrase: 'नमस्ते! मैं आपका मार्गदर्शक हूँ।',
    bundledAtLaunch: true,
  ),
  SupportedLanguage(
    code: 'ta',
    bcp47: 'ta-IN',
    nativeName: 'தமிழ்',
    englishName: 'Tamil',
    samplePhrase: 'வணக்கம்! நான் உங்கள் வழிகாட்டி.',
    bundledAtLaunch: true,
  ),
  SupportedLanguage(
    code: 'te',
    bcp47: 'te-IN',
    nativeName: 'తెలుగు',
    englishName: 'Telugu',
    samplePhrase: 'నమస్కారం! నేను మీ గైడ్‌ని.',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'kn',
    bcp47: 'kn-IN',
    nativeName: 'ಕನ್ನಡ',
    englishName: 'Kannada',
    samplePhrase: 'ನಮಸ್ಕಾರ! ನಾನು ನಿಮ್ಮ ಮಾರ್ಗದರ್ಶಿ.',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'ml',
    bcp47: 'ml-IN',
    nativeName: 'മലയാളം',
    englishName: 'Malayalam',
    samplePhrase: 'നമസ്കാരം! ഞാൻ നിങ്ങളുടെ വഴികാട്ടിയാണ്.',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'bn',
    bcp47: 'bn-IN',
    nativeName: 'বাংলা',
    englishName: 'Bengali',
    samplePhrase: 'নমস্কার! আমি আপনার গাইড।',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'mr',
    bcp47: 'mr-IN',
    nativeName: 'मराठी',
    englishName: 'Marathi',
    samplePhrase: 'नमस्कार! मी तुमचा मार्गदर्शक आहे.',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'gu',
    bcp47: 'gu-IN',
    nativeName: 'ગુજરાતી',
    englishName: 'Gujarati',
    samplePhrase: 'નમસ્તે! હું તમારો માર્ગદર્શક છું.',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'pa',
    bcp47: 'pa-IN',
    nativeName: 'ਪੰਜਾਬੀ',
    englishName: 'Punjabi',
    samplePhrase: 'ਸਤ ਸ੍ਰੀ ਅਕਾਲ! ਮੈਂ ਤੁਹਾਡਾ ਗਾਈਡ ਹਾਂ।',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'de',
    bcp47: 'de-DE',
    nativeName: 'Deutsch',
    englishName: 'German',
    samplePhrase: 'Namaste! Ich bin Ihr Reiseführer.',
    bundledAtLaunch: false,
  ),
  SupportedLanguage(
    code: 'fr',
    bcp47: 'fr-FR',
    nativeName: 'Français',
    englishName: 'French',
    samplePhrase: 'Namaste ! Je serai votre guide.',
    bundledAtLaunch: false,
  ),
];

SupportedLanguage languageByCode(String code) {
  return kSupportedLanguages.firstWhere(
    (lang) => lang.code == code,
    orElse: () => kSupportedLanguages.first,
  );
}
