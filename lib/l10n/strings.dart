import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/catalogue_repo.dart';

/// Asset-backed UI string table loaded from `assets/i18n/<lang>.json` (Section 7).
class AppStrings {
  const AppStrings({
    required this.languageCode,
    required Map<String, String> values,
    required Map<String, String> fallbackValues,
  }) : _values = values,
       _fallbackValues = fallbackValues;

  final String languageCode;
  final Map<String, String> _values;
  final Map<String, String> _fallbackValues;

  static const AppStrings empty = AppStrings(
    languageCode: 'en',
    values: <String, String>{},
    fallbackValues: <String, String>{},
  );

  /// Loads [languageCode] strings with `en.json` as guaranteed fallback.
  static Future<AppStrings> load(String languageCode) async {
    final fallback = await _loadJsonMap('assets/i18n/en.json');
    final Map<String, String> target;
    if (languageCode == 'en') {
      target = fallback;
    } else {
      target = await _loadJsonMap('assets/i18n/$languageCode.json');
    }
    return AppStrings(
      languageCode: languageCode,
      values: target,
      fallbackValues: fallback,
    );
  }

  static Future<Map<String, String>> _loadJsonMap(String assetPath) async {
    try {
      final raw = await rootBundle.loadString(assetPath);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const <String, String>{};
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return const <String, String>{};
    }
  }

  /// Resolves [key], interpolating `{name}` tokens from [params].
  String get(String key, [Map<String, Object?> params = const {}]) {
    var text = _values[key] ?? _fallbackValues[key] ?? key;
    for (final entry in params.entries) {
      text = text.replaceAll('{${entry.key}}', '${entry.value ?? ''}');
    }
    return text;
  }
}

/// Initial language code populated from SQLite settings during app bootstrap.
final initialLanguageProvider = Provider<String>((ref) => 'en');

/// Optional preloaded [AppStrings] populated during bootstrap to avoid frame-1 flashes.
final initialAppStringsProvider = Provider<AppStrings?>((ref) => null);

/// Active UI/narration language code (single setting per Section 7).
class LanguageNotifier extends Notifier<String> {
  @override
  String build() => ref.watch(initialLanguageProvider);

  Future<void> setLanguage(String code) async {
    state = code;
    try {
      await ref.read(appDatabaseProvider).setSetting('language', code);
    } catch (_) {
      // Allow language switching in isolated widget tests without SQLite.
    }
  }
}

final languageProvider = NotifierProvider<LanguageNotifier, String>(
  LanguageNotifier.new,
);

/// Loaded [AppStrings] for the active language.
final appStringsProvider = FutureProvider<AppStrings>((ref) async {
  final lang = ref.watch(languageProvider);
  final preloaded = ref.watch(initialAppStringsProvider);
  if (preloaded != null && preloaded.languageCode == lang) {
    return preloaded;
  }
  return AppStrings.load(lang);
});

/// Synchronous UI string accessor backed by [appStringsProvider] and
/// [initialAppStringsProvider] so frame 1 never flashes raw i18n keys.
final stringsProvider = Provider<AppStrings>((ref) {
  final lang = ref.watch(languageProvider);
  final asyncStrings = ref.watch(appStringsProvider).value;
  if (asyncStrings != null && asyncStrings.languageCode == lang) {
    return asyncStrings;
  }
  final preloaded = ref.watch(initialAppStringsProvider);
  if (preloaded != null && preloaded.languageCode == lang) {
    return preloaded;
  }
  return AppStrings.empty;
});
