import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/constants.dart';
import '../core/permissions.dart';

/// Callback signature receiving recognized speech text and finalization status.
typedef SpeechTranscriptCallback = void Function(String text, bool isFinal);

/// Platform STT abstraction enabling deterministic unit/widget testing.
abstract class SpeechRecognizerAdapter {
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  });

  Future<List<String>> availableLocales();

  Future<void> listen({
    required String localeId,
    required Duration listenFor,
    required Duration pauseFor,
    required bool onDevice,
    required SpeechTranscriptCallback onResult,
  });

  Future<void> stop();
  Future<void> cancel();
}

class DeviceSpeechRecognizerAdapter implements SpeechRecognizerAdapter {
  DeviceSpeechRecognizerAdapter({SpeechToText? stt})
      : _stt = stt ?? SpeechToText();

  final SpeechToText _stt;

  @override
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) {
    return _stt.initialize(
      onStatus: onStatus,
      onError: (e) => onError?.call(e.errorMsg),
    );
  }

  @override
  Future<List<String>> availableLocales() async {
    final list = await _stt.locales();
    return list.map((l) => l.localeId).toList(growable: false);
  }

  @override
  Future<void> listen({
    required String localeId,
    required Duration listenFor,
    required Duration pauseFor,
    required bool onDevice,
    required SpeechTranscriptCallback onResult,
  }) {
    return _stt.listen(
      onResult: (result) => onResult(result.recognizedWords, result.finalResult),
      listenOptions: SpeechListenOptions(
        listenFor: listenFor,
        pauseFor: pauseFor,
        localeId: localeId,
        partialResults: true,
        onDevice: onDevice,
        listenMode: ListenMode.search,
        cancelOnError: false,
      ),
    );
  }

  @override
  Future<void> stop() => _stt.stop();

  @override
  Future<void> cancel() => _stt.cancel();
}

/// Manages contextual microphone permission and short on-device-first STT bursts.
class SpeechService {
  SpeechService({SpeechRecognizerAdapter? adapter})
      : _adapter = adapter ?? DeviceSpeechRecognizerAdapter();

  final SpeechRecognizerAdapter _adapter;
  bool _initialized = false;
  bool _available = false;
  bool _isListening = false;
  List<String> _cachedLocales = const <String>[];

  bool get isListening => _isListening;

  Future<PermissionOutcome> checkPermission() {
    try {
      return AppPermissions.check(AppPermissionType.microphone);
    } catch (_) {
      return Future.value(PermissionOutcome.denied);
    }
  }

  Future<PermissionOutcome> requestPermission() async {
    try {
      return await AppPermissions.request(AppPermissionType.microphone);
    } catch (_) {
      return PermissionOutcome.denied;
    }
  }

  /// Resolves the best matching recognizer locale ID for [languageCode].
  String resolveLocaleId(String languageCode) {
    final target = languageByCode(languageCode);
    if (_cachedLocales.isEmpty) return target.bcp47;

    final targetNorm = target.bcp47.toLowerCase().replaceAll('_', '-');
    for (final loc in _cachedLocales) {
      if (loc.toLowerCase().replaceAll('_', '-') == targetNorm) {
        return loc;
      }
    }
    final prefix = '${target.code.toLowerCase()}-';
    for (final loc in _cachedLocales) {
      if (loc.toLowerCase().replaceAll('_', '-').startsWith(prefix)) {
        return loc;
      }
    }
    return target.bcp47;
  }

  /// Starts an 8-second speech burst (`1.5 s` pause timeout) preferring on-device STT.
  Future<bool> startListening({
    required String languageCode,
    required SpeechTranscriptCallback onResult,
    VoidCallback? onDone,
    ValueChanged<String>? onError,
  }) async {
    try {
      if (!_initialized) {
        _available = await _adapter.initialize(
          onStatus: (status) {
            if (status == 'done' || status == 'notListening') {
              if (_isListening) {
                _isListening = false;
                onDone?.call();
              }
            }
          },
          onError: (msg) {
            _isListening = false;
            onError?.call(msg);
          },
        );
        _initialized = true;
        if (_available) {
          try {
            _cachedLocales = await _adapter.availableLocales();
          } catch (_) {}
        }
      }

      if (!_available) {
        return false;
      }

      final localeId = resolveLocaleId(languageCode);
      _isListening = true;

      try {
        await _adapter.listen(
          localeId: localeId,
          listenFor: AppConstants.sttListenBurst,
          pauseFor: AppConstants.sttPauseTimeout,
          onDevice: true,
          onResult: (words, isFinal) {
            onResult(words, isFinal);
            if (isFinal) {
              _isListening = false;
              onDone?.call();
            }
          },
        );
        return true;
      } catch (_) {
        // Fallback when on-device-only mode isn't downloaded for this locale.
        await _adapter.listen(
          localeId: localeId,
          listenFor: AppConstants.sttListenBurst,
          pauseFor: AppConstants.sttPauseTimeout,
          onDevice: false,
          onResult: (words, isFinal) {
            onResult(words, isFinal);
            if (isFinal) {
              _isListening = false;
              onDone?.call();
            }
          },
        );
        return true;
      }
    } catch (_) {
      _isListening = false;
      return false;
    }
  }

  Future<void> stopListening() async {
    _isListening = false;
    try {
      await _adapter.stop();
    } catch (_) {}
  }

  Future<void> cancelListening() async {
    _isListening = false;
    try {
      await _adapter.cancel();
    } catch (_) {}
  }
}

final speechServiceProvider = Provider<SpeechService>((ref) {
  final service = SpeechService();
  ref.onDispose(service.cancelListening);
  return service;
});
