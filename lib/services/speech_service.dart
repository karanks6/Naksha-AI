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
  }) async {
    final options = <SpeechConfigOption>[
      SpeechToText.androidNoBluetooth,
      SpeechToText.androidIntentLookup,
    ];
    try {
      return await _stt.initialize(
        onStatus: onStatus,
        onError: (e) => onError?.call(e.errorMsg),
        finalTimeout: const Duration(milliseconds: 800),
        options: options,
      );
    } catch (_) {
      return _stt.initialize(
        onStatus: onStatus,
        onError: (e) => onError?.call(e.errorMsg),
        finalTimeout: const Duration(milliseconds: 800),
      );
    }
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

/// Manages contextual microphone permission and resilient on-device-first STT bursts.
class SpeechService {
  SpeechService({SpeechRecognizerAdapter? adapter})
      : _adapter = adapter ?? DeviceSpeechRecognizerAdapter();

  final SpeechRecognizerAdapter _adapter;
  bool _initialized = false;
  bool _available = false;
  bool _isListening = false;
  List<String> _cachedLocales = const <String>[];
  String? _lastErrorCode;

  int _sessionSeq = 0;
  bool _sessionUsingOnDevice = false;
  bool _sessionRetriedNetworkMode = false;
  bool _sessionHadWords = false;
  bool _nextListenHoldMode = false;
  DateTime? _sessionStartedAt;
  String? _activeLocaleId;
  Duration _activeListenFor = AppConstants.sttListenBurst;
  Duration _activePauseFor = AppConstants.sttPauseTimeout;
  SpeechTranscriptCallback? _activeOnResult;
  VoidCallback? _activeOnDone;
  ValueChanged<String>? _activeOnError;

  bool get isListening => _isListening;
  String? get lastErrorCode => _lastErrorCode;

  /// Whether [code] indicates the Android recognition service itself is missing/disabled.
  static bool isServiceUnavailableError(String code) {
    return code == 'recognizerNotAvailable' ||
        code == 'error_speech_recognizer_disabled' ||
        code == 'error_permission';
  }

  /// Whether [code] simply indicates no audible speech was captured before timeout.
  static bool isNoSpeechError(String code) {
    return code == 'error_speech_timeout' || code == 'error_no_match';
  }

  static bool _shouldFallbackToNetworkStt(String errorCode) {
    return errorCode == 'error_language_unavailable' ||
        errorCode == 'error_language_not_supported' ||
        errorCode == 'error_client' ||
        errorCode == 'error_network' ||
        errorCode == 'error_network_timeout' ||
        errorCode == 'error_server' ||
        errorCode == 'error_server_disconnected' ||
        errorCode == 'error_recognizer_busy' ||
        errorCode == 'error_busy' ||
        errorCode.startsWith('error_unknown');
  }

  Future<PermissionOutcome> checkPermission() async {
    try {
      return await AppPermissions.check(AppPermissionType.microphone);
    } catch (_) {
      return PermissionOutcome.denied;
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

  Future<void> _ensureInitialized() async {
    if (_initialized && _available) return;
    _lastErrorCode = null;
    try {
      _available = await _adapter.initialize(
        onStatus: _handleAdapterStatus,
        onError: _handleAdapterError,
      );
      _initialized = _available;
      if (_available && _cachedLocales.isEmpty) {
        try {
          // On Android 13+ MIUI devices, SpeechToTextPlugin.locales() can hang
          // indefinitely if on-device recognition support is missing.
          _cachedLocales = await _adapter
              .availableLocales()
              .timeout(const Duration(milliseconds: 350));
        } catch (_) {
          // Safe fallback: resolveLocaleId uses supported BCP-47 tags.
        }
      }
    } catch (e) {
      _available = false;
      _initialized = false;
      _lastErrorCode = '$e'.contains('recognizerNotAvailable')
          ? 'recognizerNotAvailable'
          : 'error_initialize_failed';
    }
  }

  void _handleAdapterStatus(String status) {
    if (status != 'done' && status != 'notListening' && status != 'doneNoResult') {
      return;
    }
    if (!_isListening) return;

    // Some Android 12+ devices immediately report doneNoResult on onDevice:true.
    if (_sessionUsingOnDevice &&
        !_sessionRetriedNetworkMode &&
        !_sessionHadWords &&
        _sessionStartedAt != null &&
        DateTime.now().difference(_sessionStartedAt!).inMilliseconds < 1200) {
      unawaited(_retryWithNetworkStt(_sessionSeq));
      return;
    }

    _isListening = false;
    _activeOnDone?.call();
  }

  void _handleAdapterError(String msg) {
    _lastErrorCode = msg;
    if (!_isListening) return;

    if (_sessionUsingOnDevice &&
        !_sessionRetriedNetworkMode &&
        !_sessionHadWords &&
        _shouldFallbackToNetworkStt(msg)) {
      unawaited(_retryWithNetworkStt(_sessionSeq));
      return;
    }

    _isListening = false;
    _activeOnError?.call(msg);
  }

  Future<void> _retryWithNetworkStt(int sessionSeq) async {
    if (sessionSeq != _sessionSeq || _sessionRetriedNetworkMode) return;
    _sessionRetriedNetworkMode = true;
    _sessionUsingOnDevice = false;
    final localeId = _activeLocaleId;
    final onResult = _activeOnResult;
    if (localeId == null || onResult == null) return;

    try {
      await _adapter.cancel();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 40));
    if (sessionSeq != _sessionSeq) return;

    try {
      await _startListenAttempt(
        sessionSeq: sessionSeq,
        localeId: localeId,
        onDevice: false,
        onResult: onResult,
      );
    } catch (e) {
      if (sessionSeq != _sessionSeq) return;
      _isListening = false;
      _lastErrorCode = '$e';
      _activeOnError?.call('error_listen_failed');
    }
  }

  Future<void> _startListenAttempt({
    required int sessionSeq,
    required String localeId,
    required bool onDevice,
    required SpeechTranscriptCallback onResult,
  }) {
    return _adapter.listen(
      localeId: localeId,
      listenFor: _activeListenFor,
      pauseFor: _activePauseFor,
      onDevice: onDevice,
      onResult: (words, isFinal) {
        if (sessionSeq != _sessionSeq) return;
        if (words.trim().isNotEmpty) {
          _sessionHadWords = true;
        }
        onResult(words, isFinal);
        if (isFinal) {
          _isListening = false;
          _activeOnDone?.call();
        }
      },
    );
  }

  /// Convenience wrapper configuring longer pause tolerance for press-and-hold speech.
  Future<bool> startHoldListening({
    required String languageCode,
    required SpeechTranscriptCallback onResult,
    VoidCallback? onDone,
    ValueChanged<String>? onError,
  }) {
    _nextListenHoldMode = true;
    return startListening(
      languageCode: languageCode,
      onResult: onResult,
      onDone: onDone,
      onError: onError,
    );
  }

  /// Starts a speech recognition session preferring on-device STT, with
  /// seamless synchronous + asynchronous fallback to system recognition.
  Future<bool> startListening({
    required String languageCode,
    required SpeechTranscriptCallback onResult,
    VoidCallback? onDone,
    ValueChanged<String>? onError,
  }) async {
    final holdMode = _nextListenHoldMode;
    _nextListenHoldMode = false;
    try {
      if (_isListening) {
        await cancelListening();
      }

      await _ensureInitialized();
      if (!_available) {
        return false;
      }

      final sessionSeq = ++_sessionSeq;
      final localeId = resolveLocaleId(languageCode);
      _activeLocaleId = localeId;
      _activeListenFor = AppConstants.sttListenBurst;
      _activePauseFor = holdMode
          ? AppConstants.sttHoldPauseTimeout
          : AppConstants.sttPauseTimeout;
      _activeOnResult = onResult;
      _activeOnDone = onDone;
      _activeOnError = onError;
      _sessionHadWords = false;
      _sessionRetriedNetworkMode = false;
      _sessionUsingOnDevice = true;
      _sessionStartedAt = DateTime.now();
      _lastErrorCode = null;
      _isListening = true;

      try {
        await _startListenAttempt(
          sessionSeq: sessionSeq,
          localeId: localeId,
          onDevice: true,
          onResult: onResult,
        );
        return true;
      } catch (_) {
        if (sessionSeq != _sessionSeq) return false;
        // Fallback when on-device-only mode throws synchronously.
        _sessionRetriedNetworkMode = true;
        _sessionUsingOnDevice = false;
        await _startListenAttempt(
          sessionSeq: sessionSeq,
          localeId: localeId,
          onDevice: false,
          onResult: onResult,
        );
        return true;
      }
    } catch (e) {
      _isListening = false;
      _lastErrorCode ??= '$e';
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
    _sessionSeq++;
    _isListening = false;
    _activeOnDone = null;
    _activeOnError = null;
    _activeOnResult = null;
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
