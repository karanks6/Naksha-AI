import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import '../core/constants.dart';
import 'gemini_config.dart';
import 'gemini_service.dart';

/// Resolves expressive neural audio on disk (cached/synthesized) for [text].
typedef NeuralAudioResolver = Future<String?> Function({
  required String text,
  required String languageCode,
});

/// Result of attempting to speak via neural voice pack or on-device TTS.
class TtsSpeakOutcome {
  const TtsSpeakOutcome({
    required this.started,
    required this.usedEnglishFallback,
  });

  final bool started;
  final bool usedEnglishFallback;
}

/// Hybrid Text-to-Speech player:
/// 1. When Gemini expressive voice is configured & resolved (cached/synthesized WAV),
///    plays natural voice audio via `just_audio` at the requested speed.
/// 2. Falls back seamlessly to on-device Android TTS (`en-IN` fallback if needed).
class TtsService {
  TtsService({
    FlutterTts? tts,
    NeuralAudioResolver? neuralAudioResolver,
    AudioPlayer? audioPlayer,
  })  : _tts = tts ?? FlutterTts(),
        _neuralAudioResolver = neuralAudioResolver,
        _injectedAudioPlayer = audioPlayer;

  final FlutterTts _tts;
  final NeuralAudioResolver? _neuralAudioResolver;
  final AudioPlayer? _injectedAudioPlayer;
  AudioPlayer? _audioPlayer;
  StreamSubscription<PlayerState>? _audioSub;
  bool _initialized = false;
  VoidCallback? _onComplete;
  VoidCallback? _onAudioComplete;
  bool _audioCompletedFired = false;
  int _speakToken = 0;

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.awaitSpeakCompletion(true);
      _tts.setCompletionHandler(() {
        _onComplete?.call();
      });
    } catch (_) {
      // Ignore in headless/widget-test environments without a platform channel.
    }
  }

  AudioPlayer _ensureAudioPlayer() {
    final existing = _audioPlayer ?? _injectedAudioPlayer;
    if (existing != null) {
      _audioPlayer = existing;
      _audioSub ??= existing.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed &&
            !_audioCompletedFired) {
          _audioCompletedFired = true;
          final cb = _onAudioComplete;
          _onAudioComplete = null;
          cb?.call();
        }
      });
      return existing;
    }

    final created = AudioPlayer();
    _audioPlayer = created;
    _audioSub = created.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed &&
          !_audioCompletedFired) {
        _audioCompletedFired = true;
        final cb = _onAudioComplete;
        _onAudioComplete = null;
        cb?.call();
      }
    });
    return created;
  }

  /// Maps user playback multiplier (`0.75`, `1.0`, `1.25`) to Android TTS rate.
  static double mapPlaybackSpeedToTtsRate(double speed) {
    if (speed <= 0.85) return 0.40;
    if (speed >= 1.15) return 0.62;
    return 0.50;
  }

  /// Checks whether a voice (neural Gemini or on-device TTS) exists for [languageCode].
  Future<bool> isLanguageAvailable(String languageCode) async {
    if (_neuralAudioResolver != null) {
      return true;
    }
    await _ensureInitialized();
    final target = languageByCode(languageCode);
    try {
      final dynamic available = await _tts.isLanguageAvailable(target.bcp47);
      return available == true || available == 1;
    } catch (_) {
      return false;
    }
  }

  /// Speaks [text] in [languageCode], preferring cached/neural Gemini voice if active,
  /// otherwise falling back to Android TTS (`en-IN` fallback if allowed).
  Future<TtsSpeakOutcome> speak(
    String text, {
    required String languageCode,
    double speed = 1.0,
    bool allowEnglishFallback = true,
    VoidCallback? onComplete,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return const TtsSpeakOutcome(started: false, usedEnglishFallback: false);
    }

    final token = ++_speakToken;
    await _stopActiveOutputs();
    if (token != _speakToken) {
      return const TtsSpeakOutcome(started: false, usedEnglishFallback: false);
    }

    final neuralResolver = _neuralAudioResolver;
    if (neuralResolver != null) {
      try {
        final wavPath = await neuralResolver(
          text: trimmed,
          languageCode: languageCode,
        );
        if (token != _speakToken) {
          return const TtsSpeakOutcome(
            started: false,
            usedEnglishFallback: false,
          );
        }
        if (wavPath != null && wavPath.isNotEmpty) {
          final player = _ensureAudioPlayer();
          _audioCompletedFired = false;
          _onAudioComplete = onComplete;
          await player.setFilePath(wavPath);
          await player.setSpeed(speed.clamp(0.75, 1.5));
          unawaited(player.play());
          return const TtsSpeakOutcome(
            started: true,
            usedEnglishFallback: false,
          );
        }
      } catch (_) {
        _onAudioComplete = null;
        // Fall through seamlessly to offline device TTS.
      }
    }

    await _ensureInitialized();
    if (token != _speakToken) {
      return const TtsSpeakOutcome(started: false, usedEnglishFallback: false);
    }

    _onComplete = onComplete;
    final target = languageByCode(languageCode);
    var usedFallback = false;

    try {
      await _tts.stop();
      await _tts.setSpeechRate(mapPlaybackSpeedToTtsRate(speed));

      var resolvedLocale = target.bcp47;
      if (target.code != 'en') {
        final dynamic available = await _tts.isLanguageAvailable(target.bcp47);
        final isAvailable = available == true || available == 1;
        if (!isAvailable) {
          if (!allowEnglishFallback) {
            _onComplete = null;
            return const TtsSpeakOutcome(
              started: false,
              usedEnglishFallback: true,
            );
          }
          resolvedLocale = 'en-IN';
          usedFallback = true;
        }
      }

      await _tts.setLanguage(resolvedLocale);
      await _tts.speak(trimmed);
      return TtsSpeakOutcome(
        started: true,
        usedEnglishFallback: usedFallback,
      );
    } catch (_) {
      _onComplete = null;
      return TtsSpeakOutcome(
        started: false,
        usedEnglishFallback: usedFallback,
      );
    }
  }

  Future<void> _stopActiveOutputs() async {
    _onComplete = null;
    _onAudioComplete = null;
    _audioCompletedFired = true;
    try {
      await _audioPlayer?.stop();
    } catch (_) {}
    try {
      await _tts.stop();
    } catch (_) {
      // Ignore missing platform implementation in tests.
    }
  }

  Future<void> stop() async {
    _speakToken++;
    await _stopActiveOutputs();
  }

  Future<void> dispose() async {
    await stop();
    await _audioSub?.cancel();
    if (_injectedAudioPlayer == null) {
      try {
        await _audioPlayer?.dispose();
      } catch (_) {}
    }
  }
}

final ttsServiceProvider = Provider<TtsService>((ref) {
  final aiConfig = ref.watch(aiVoiceConfigProvider);
  final gemini = ref.watch(geminiServiceProvider);

  final service = TtsService(
    neuralAudioResolver: aiConfig.shouldUseGeminiVoice
        ? ({required String text, required String languageCode}) =>
            gemini.synthesizeSpeechCached(
              apiKey: aiConfig.apiKey,
              text: text,
              languageCode: languageCode,
              voiceName: aiConfig.voiceName,
            )
        : null,
  );
  ref.onDispose(service.dispose);
  return service;
});
