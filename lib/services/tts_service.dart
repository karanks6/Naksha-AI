import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../core/constants.dart';

/// Result of attempting to speak via on-device TTS (Section 7 fallback chain).
class TtsSpeakOutcome {
  const TtsSpeakOutcome({
    required this.started,
    required this.usedEnglishFallback,
  });

  final bool started;
  final bool usedEnglishFallback;
}

/// On-device Text-to-Speech wrapper with language availability checks and
/// automatic fallback to `en-IN` when a regional voice pack is absent.
class TtsService {
  TtsService({FlutterTts? tts}) : _tts = tts ?? FlutterTts();

  final FlutterTts _tts;
  bool _initialized = false;
  VoidCallback? _onComplete;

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

  /// Maps user playback multiplier (`0.75`, `1.0`, `1.25`) to Android TTS rate.
  static double mapPlaybackSpeedToTtsRate(double speed) {
    if (speed <= 0.85) return 0.40;
    if (speed >= 1.15) return 0.62;
    return 0.50;
  }

  /// Checks whether an on-device TTS voice exists for [languageCode].
  Future<bool> isLanguageAvailable(String languageCode) async {
    await _ensureInitialized();
    final target = languageByCode(languageCode);
    try {
      final dynamic available = await _tts.isLanguageAvailable(target.bcp47);
      return available == true || available == 1;
    } catch (_) {
      return false;
    }
  }

  /// Speaks [text] in [languageCode], optionally falling back to `en-IN`.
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

    await _ensureInitialized();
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

  Future<void> stop() async {
    _onComplete = null;
    try {
      await _tts.stop();
    } catch (_) {
      // Ignore missing platform implementation in tests.
    }
  }
}

final ttsServiceProvider = Provider<TtsService>((ref) {
  final service = TtsService();
  ref.onDispose(service.stop);
  return service;
});
