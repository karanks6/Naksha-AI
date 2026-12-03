import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../data/catalogue_repo.dart';

/// Optional build-time Gemini key (`flutter run --dart-define=GEMINI_API_KEY=...`).
const String kDartDefineGeminiApiKey = String.fromEnvironment('GEMINI_API_KEY');

/// Curated Gemini 3.8 Expressive Voice persona.
class GeminiVoiceOption {
  const GeminiVoiceOption({
    required this.id,
    required this.label,
    required this.tone,
  });

  final String id;
  final String label;
  final String tone;
}

const List<GeminiVoiceOption> kGeminiVoiceOptions = <GeminiVoiceOption>[
  GeminiVoiceOption(
    id: 'Sadaltager',
    label: 'Sadaltager',
    tone: 'Knowledgeable guide',
  ),
  GeminiVoiceOption(
    id: 'Sulafat',
    label: 'Sulafat',
    tone: 'Warm storyteller',
  ),
  GeminiVoiceOption(
    id: 'Aoede',
    label: 'Aoede',
    tone: 'Conversational',
  ),
  GeminiVoiceOption(
    id: 'Charon',
    label: 'Charon',
    tone: 'Documentary',
  ),
  GeminiVoiceOption(
    id: 'Kore',
    label: 'Kore',
    tone: 'Clear & crisp',
  ),
];

/// Abstraction over encrypted credential storage so tests avoid platform channels.
abstract class SecureKeyStore {
  Future<String?> readApiKey();
  Future<void> writeApiKey(String apiKey);
  Future<void> deleteApiKey();
}

class DeviceSecureKeyStore implements SecureKeyStore {
  DeviceSecureKeyStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
            );

  static const String _geminiKeyStorageKey = 'naksha_gemini_api_key';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> readApiKey() async {
    try {
      return await _storage.read(key: _geminiKeyStorageKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeApiKey(String apiKey) async {
    try {
      await _storage.write(key: _geminiKeyStorageKey, value: apiKey);
    } catch (_) {}
  }

  @override
  Future<void> deleteApiKey() async {
    try {
      await _storage.delete(key: _geminiKeyStorageKey);
    } catch (_) {}
  }
}

/// Runtime Gemini API key and voice-pack configuration.
class AiVoiceConfig {
  const AiVoiceConfig({
    this.apiKey = '',
    this.fromDartDefine = false,
    this.useGeminiVoice = true,
    this.voiceName = 'Sadaltager',
    this.useSearchGrounding = true,
  });

  final String apiKey;
  final bool fromDartDefine;
  final bool useGeminiVoice;
  final String voiceName;
  final bool useSearchGrounding;

  bool get hasApiKey => apiKey.trim().isNotEmpty;
  bool get shouldUseGeminiVoice => hasApiKey && useGeminiVoice;

  AiVoiceConfig copyWith({
    String? apiKey,
    bool? fromDartDefine,
    bool? useGeminiVoice,
    String? voiceName,
    bool? useSearchGrounding,
  }) {
    return AiVoiceConfig(
      apiKey: apiKey ?? this.apiKey,
      fromDartDefine: fromDartDefine ?? this.fromDartDefine,
      useGeminiVoice: useGeminiVoice ?? this.useGeminiVoice,
      voiceName: voiceName ?? this.voiceName,
      useSearchGrounding: useSearchGrounding ?? this.useSearchGrounding,
    );
  }
}

final secureKeyStoreProvider = Provider<SecureKeyStore>(
  (ref) => DeviceSecureKeyStore(),
);

final initialAiVoiceConfigProvider = Provider<AiVoiceConfig>(
  (ref) => AiVoiceConfig(
    apiKey: kDartDefineGeminiApiKey.trim(),
    fromDartDefine: kDartDefineGeminiApiKey.trim().isNotEmpty,
  ),
);

/// Manages Gemini API key persistence and expressive voice preferences.
class AiVoiceConfigNotifier extends Notifier<AiVoiceConfig> {
  static const String useGeminiVoiceSettingKey = 'use_gemini_voice';
  static const String geminiVoiceNameSettingKey = 'gemini_voice_name';
  static const String useSearchGroundingSettingKey = 'gemini_search_grounding';

  @override
  AiVoiceConfig build() => ref.watch(initialAiVoiceConfigProvider);

  Future<void> saveApiKey(String rawKey) async {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) {
      await clearApiKey();
      return;
    }
    await ref.read(secureKeyStoreProvider).writeApiKey(trimmed);
    state = state.copyWith(apiKey: trimmed, fromDartDefine: false);
  }

  Future<void> clearApiKey() async {
    await ref.read(secureKeyStoreProvider).deleteApiKey();
    final defineKey = kDartDefineGeminiApiKey.trim();
    state = state.copyWith(
      apiKey: defineKey,
      fromDartDefine: defineKey.isNotEmpty,
    );
  }

  Future<void> setUseGeminiVoice(bool enabled) async {
    state = state.copyWith(useGeminiVoice: enabled);
    try {
      await ref
          .read(appDatabaseProvider)
          .setSetting(useGeminiVoiceSettingKey, enabled.toString());
    } catch (_) {}
  }

  Future<void> setVoiceName(String voiceName) async {
    state = state.copyWith(voiceName: voiceName);
    try {
      await ref
          .read(appDatabaseProvider)
          .setSetting(geminiVoiceNameSettingKey, voiceName);
    } catch (_) {}
  }

  Future<void> setUseSearchGrounding(bool enabled) async {
    state = state.copyWith(useSearchGrounding: enabled);
    try {
      await ref
          .read(appDatabaseProvider)
          .setSetting(useSearchGroundingSettingKey, enabled.toString());
    } catch (_) {}
  }
}

final aiVoiceConfigProvider =
    NotifierProvider<AiVoiceConfigNotifier, AiVoiceConfig>(
  AiVoiceConfigNotifier.new,
);
