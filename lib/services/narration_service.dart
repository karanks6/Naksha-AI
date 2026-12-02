import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app.dart';
import '../data/models.dart';
import '../l10n/strings.dart';
import 'tts_service.dart';

/// Which playback backend supplied the active narration segment (Section 7).
enum NarrationBackend {
  none,
  packOrBundledAudio,
  targetDeviceTts,
  englishFallbackAudio,
  englishFallbackTts,
}

/// Immutable UI & playback state for [NarrationController] and S6 screen.
@immutable
class NarrationState {
  const NarrationState({
    this.site,
    this.poi,
    this.languageCode = 'en',
    this.currentSegmentIndex = 0,
    this.isPlaying = false,
    this.isLoading = false,
    this.speed = 1.0,
    this.activeBackend = NarrationBackend.none,
    this.showFallbackNotice = false,
  });

  final Site? site;
  final Poi? poi;
  final String languageCode;
  final int currentSegmentIndex;
  final bool isPlaying;
  final bool isLoading;
  final double speed;
  final NarrationBackend activeBackend;
  final bool showFallbackNotice;

  List<Segment> get segments {
    final currentPoi = poi;
    if (currentPoi == null) return const <Segment>[];
    final sorted = [...currentPoi.segments]
      ..sort((a, b) => a.order.compareTo(b.order));
    return sorted;
  }

  int get totalSegments => segments.length;

  Segment? get currentSegment {
    final list = segments;
    if (list.isEmpty) return null;
    final clamped = currentSegmentIndex.clamp(0, list.length - 1);
    return list[clamped];
  }

  bool get hasPrevious => currentSegmentIndex > 0;

  bool get hasNext =>
      segments.isNotEmpty && currentSegmentIndex + 1 < segments.length;

  double get progress {
    if (segments.isEmpty) return 0.0;
    return (currentSegmentIndex + 1) / segments.length;
  }

  bool get isUsingAudioFile =>
      activeBackend == NarrationBackend.packOrBundledAudio ||
      activeBackend == NarrationBackend.englishFallbackAudio;

  String captionTextFor(String code) {
    return currentSegment?.textFor(code) ?? '';
  }

  NarrationState copyWith({
    Site? site,
    Poi? poi,
    String? languageCode,
    int? currentSegmentIndex,
    bool? isPlaying,
    bool? isLoading,
    double? speed,
    NarrationBackend? activeBackend,
    bool? showFallbackNotice,
  }) {
    return NarrationState(
      site: site ?? this.site,
      poi: poi ?? this.poi,
      languageCode: languageCode ?? this.languageCode,
      currentSegmentIndex: currentSegmentIndex ?? this.currentSegmentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isLoading: isLoading ?? this.isLoading,
      speed: speed ?? this.speed,
      activeBackend: activeBackend ?? this.activeBackend,
      showFallbackNotice: showFallbackNotice ?? this.showFallbackNotice,
    );
  }
}

/// Resolves whether a pre-generated narration file exists on disk or in assets.
abstract class NarrationAudioResolver {
  Future<String?> resolveFilePath({
    required String siteId,
    required String relativePath,
  });

  Future<String?> resolveAssetPath({
    required String siteId,
    required String relativePath,
  });
}

class DefaultNarrationAudioResolver implements NarrationAudioResolver {
  DefaultNarrationAudioResolver({
    Future<Directory> Function()? docsDirProvider,
    AssetBundle? assetBundle,
  })  : _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory,
        _assetBundle = assetBundle ?? rootBundle;

  final Future<Directory> Function() _docsDirProvider;
  final AssetBundle _assetBundle;

  @override
  Future<String?> resolveFilePath({
    required String siteId,
    required String relativePath,
  }) async {
    try {
      final docsDir = await _docsDirProvider();
      final candidate = File(p.join(docsDir.path, 'packs', siteId, relativePath));
      if (await candidate.exists() && await candidate.length() > 0) {
        return candidate.path;
      }
    } catch (_) {
      // Missing documents plugin or filesystem access in tests.
    }
    return null;
  }

  @override
  Future<String?> resolveAssetPath({
    required String siteId,
    required String relativePath,
  }) async {
    final normalized = relativePath.startsWith('assets/')
        ? relativePath
        : 'assets/seed/sites/$siteId/$relativePath';
    try {
      await _assetBundle.load(normalized);
      return normalized;
    } catch (_) {
      return null;
    }
  }
}

/// Abstraction over file/asset audio playback and system interruptions for testability.
abstract class AudioFilePlayer {
  Stream<void> get interruptionStream;

  Future<bool> playFile(
    String filePath, {
    required double speed,
    required VoidCallback onComplete,
  });

  Future<bool> playAsset(
    String assetPath, {
    required double speed,
    required VoidCallback onComplete,
  });

  Future<void> setSpeed(double speed);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> dispose();
}

/// Production [AudioFilePlayer] powered by `just_audio` + `audio_session`.
class JustAudioFilePlayer implements AudioFilePlayer {
  JustAudioFilePlayer() {
    _initAudioSession();
  }

  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _becomingNoisySub;
  final StreamController<void> _interruptionController =
      StreamController<void>.broadcast();
  VoidCallback? _onComplete;
  bool _completedFired = false;
  bool _disposed = false;

  @override
  Stream<void> get interruptionStream => _interruptionController.stream;

  Future<void> _initAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
      _interruptionSub = session.interruptionEventStream.listen((event) {
        if (event.begin && !_disposed) {
          _interruptionController.add(null);
        }
      });
      _becomingNoisySub = session.becomingNoisyEventStream.listen((_) {
        if (!_disposed) {
          _interruptionController.add(null);
        }
      });
    } catch (_) {
      // Headless widget tests lack a platform AudioSession channel.
    }
  }

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = AudioPlayer();
    _playerStateSub = player.playerStateStream.listen((playerState) {
      if (_disposed) return;
      if (playerState.processingState == ProcessingState.completed &&
          !_completedFired) {
        _completedFired = true;
        final cb = _onComplete;
        _onComplete = null;
        cb?.call();
      }
    });
    _player = player;
    return player;
  }

  @override
  Future<bool> playFile(
    String filePath, {
    required double speed,
    required VoidCallback onComplete,
  }) async {
    try {
      final player = _ensurePlayer();
      _completedFired = false;
      _onComplete = onComplete;
      await player.setFilePath(filePath);
      await player.setSpeed(speed);
      unawaited(player.play());
      return true;
    } catch (_) {
      _onComplete = null;
      return false;
    }
  }

  @override
  Future<bool> playAsset(
    String assetPath, {
    required double speed,
    required VoidCallback onComplete,
  }) async {
    try {
      final player = _ensurePlayer();
      _completedFired = false;
      _onComplete = onComplete;
      await player.setAsset(assetPath);
      await player.setSpeed(speed);
      unawaited(player.play());
      return true;
    } catch (_) {
      _onComplete = null;
      return false;
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    try {
      await _player?.setSpeed(speed);
    } catch (_) {}
  }

  @override
  Future<void> pause() async {
    try {
      await _player?.pause();
    } catch (_) {}
  }

  @override
  Future<void> resume() async {
    try {
      final player = _player;
      if (player != null) {
        unawaited(player.play());
      }
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    _onComplete = null;
    _completedFired = true;
    try {
      await _player?.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _onComplete = null;
    await _playerStateSub?.cancel();
    await _interruptionSub?.cancel();
    await _becomingNoisySub?.cancel();
    await _interruptionController.close();
    try {
      await _player?.dispose();
    } catch (_) {}
  }
}

/// Injectable dependencies for [NarrationController].
class NarrationDependencies {
  const NarrationDependencies({
    required this.resolver,
    required this.audioPlayer,
  });

  final NarrationAudioResolver resolver;
  final AudioFilePlayer audioPlayer;
}

final narrationDependenciesProvider = Provider<NarrationDependencies>((ref) {
  final player = JustAudioFilePlayer();
  ref.onDispose(player.dispose);
  return NarrationDependencies(
    resolver: DefaultNarrationAudioResolver(),
    audioPlayer: player,
  );
});

/// Orchestrates Section 7 fallback narration playback, captions, speed, and focus.
class NarrationController extends Notifier<NarrationState> {
  StreamSubscription<void>? _interruptionSub;
  int _sessionToken = 0;

  NarrationDependencies get _deps => ref.read(narrationDependenciesProvider);
  TtsService get _tts => ref.read(ttsServiceProvider);

  @override
  NarrationState build() {
    final initialLang = ref.read(languageProvider);
    final initialSpeed = ref.read(voiceSpeedProvider);
    final deps = ref.watch(narrationDependenciesProvider);

    ref.listen<String>(languageProvider, (_, next) {
      unawaited(syncLanguage(next));
    });
    ref.listen<double>(voiceSpeedProvider, (_, next) {
      unawaited(_applySpeedChange(next));
    });

    _interruptionSub?.cancel();
    _interruptionSub = deps.audioPlayer.interruptionStream.listen((_) {
      unawaited(pause());
    });

    ref.onDispose(() {
      _sessionToken++;
      _interruptionSub?.cancel();
    });

    return NarrationState(
      languageCode: initialLang,
      speed: initialSpeed,
    );
  }

  /// Loads [poi] (optionally auto-playing segment 0 unless already active on it).
  Future<void> loadPoi({
    required Site site,
    required Poi poi,
    bool autoPlay = true,
  }) async {
    final lang = ref.read(languageProvider);
    final speed = ref.read(voiceSpeedProvider);

    // If returning to the currently playing POI, keep position intact.
    if (state.site?.id == site.id &&
        state.poi?.id == poi.id &&
        state.languageCode == lang &&
        (state.isPlaying || state.currentSegmentIndex > 0)) {
      if (autoPlay && !state.isPlaying) {
        await resume();
      }
      return;
    }

    await _stopBackends();
    state = NarrationState(
      site: site,
      poi: poi,
      languageCode: lang,
      currentSegmentIndex: 0,
      isPlaying: false,
      isLoading: false,
      speed: speed,
    );

    if (autoPlay && state.segments.isNotEmpty) {
      await playSegment(0);
    }
  }

  /// Syncs controller when the user changes language on screen or in settings.
  Future<void> syncLanguage(String nextLanguageCode) async {
    if (state.languageCode == nextLanguageCode) return;
    final wasPlaying = state.isPlaying;
    final idx = state.currentSegmentIndex;
    await _stopBackends();
    state = state.copyWith(
      languageCode: nextLanguageCode,
      isPlaying: false,
      activeBackend: NarrationBackend.none,
      showFallbackNotice: false,
    );
    if (wasPlaying && state.segments.isNotEmpty) {
      await playSegment(idx);
    }
  }

  /// Plays segment [index] using the Section 7 4-step fallback chain:
  /// 1. Chosen-language audio file (pack -> bundled asset)
  /// 2. Chosen-language on-device TTS
  /// 3. English audio file (pack -> bundled asset)
  /// 4. English on-device TTS
  Future<void> playSegment(int index) async {
    final site = state.site;
    final poi = state.poi;
    final segments = state.segments;
    if (site == null || poi == null || segments.isEmpty) return;

    final clamped = index.clamp(0, segments.length - 1);
    final segment = segments[clamped];
    final lang = ref.read(languageProvider);
    final speed = ref.read(voiceSpeedProvider);
    final token = ++_sessionToken;

    await _deps.audioPlayer.stop();
    await _tts.stop();
    if (token != _sessionToken) return;

    state = state.copyWith(
      languageCode: lang,
      currentSegmentIndex: clamped,
      isLoading: true,
      isPlaying: false,
      speed: speed,
    );

    void onComplete() {
      unawaited(_handleSegmentCompleted(token));
    }

    // Tier 1: Chosen-language audio file (downloaded pack -> bundled asset)
    final targetAudioRel = segment.audioPathFor(lang);
    if (targetAudioRel != null) {
      final startedTargetAudio = await _tryPlayAudioAssetOrFile(
        siteId: site.id,
        relativePath: targetAudioRel,
        speed: speed,
        onComplete: onComplete,
      );
      if (token != _sessionToken) return;
      if (startedTargetAudio) {
        state = state.copyWith(
          isLoading: false,
          isPlaying: true,
          activeBackend: NarrationBackend.packOrBundledAudio,
          showFallbackNotice: false,
        );
        return;
      }
    }

    // Tier 2 (a): On-device TTS reading text in the chosen language
    final targetText = segment.text[lang]?.trim() ?? '';
    if (targetText.isNotEmpty && lang != 'en') {
      final ttsOutcome = await _tts.speak(
        targetText,
        languageCode: lang,
        speed: speed,
        allowEnglishFallback: false,
        onComplete: onComplete,
      );
      if (token != _sessionToken) return;
      if (ttsOutcome.started && !ttsOutcome.usedEnglishFallback) {
        state = state.copyWith(
          isLoading: false,
          isPlaying: true,
          activeBackend: NarrationBackend.targetDeviceTts,
          showFallbackNotice: false,
        );
        return;
      }
    }

    // Tier 3 (b): English audio file fallback (only when target != en)
    if (lang != 'en') {
      final englishAudioRel = segment.audioPathFor('en');
      if (englishAudioRel != null) {
        final startedEnglishAudio = await _tryPlayAudioAssetOrFile(
          siteId: site.id,
          relativePath: englishAudioRel,
          speed: speed,
          onComplete: onComplete,
        );
        if (token != _sessionToken) return;
        if (startedEnglishAudio) {
          state = state.copyWith(
            isLoading: false,
            isPlaying: true,
            activeBackend: NarrationBackend.englishFallbackAudio,
            showFallbackNotice: true,
          );
          return;
        }
      }
    }

    // Tier 4 (c): English on-device TTS fallback
    final englishText = segment.textFor('en');
    final englishOutcome = await _tts.speak(
      englishText,
      languageCode: 'en',
      speed: speed,
      allowEnglishFallback: true,
      onComplete: onComplete,
    );
    if (token != _sessionToken) return;

    state = state.copyWith(
      isLoading: false,
      isPlaying: englishOutcome.started,
      activeBackend: lang == 'en'
          ? NarrationBackend.targetDeviceTts
          : NarrationBackend.englishFallbackTts,
      showFallbackNotice: lang != 'en',
    );
  }

  Future<bool> _tryPlayAudioAssetOrFile({
    required String siteId,
    required String relativePath,
    required double speed,
    required VoidCallback onComplete,
  }) async {
    final filePath = await _deps.resolver.resolveFilePath(
      siteId: siteId,
      relativePath: relativePath,
    );
    if (filePath != null) {
      final ok = await _deps.audioPlayer.playFile(
        filePath,
        speed: speed,
        onComplete: onComplete,
      );
      if (ok) return true;
    }

    final assetPath = await _deps.resolver.resolveAssetPath(
      siteId: siteId,
      relativePath: relativePath,
    );
    if (assetPath != null) {
      final ok = await _deps.audioPlayer.playAsset(
        assetPath,
        speed: speed,
        onComplete: onComplete,
      );
      if (ok) return true;
    }

    return false;
  }

  Future<void> _handleSegmentCompleted(int token) async {
    if (token != _sessionToken || !state.isPlaying) return;
    if (state.hasNext) {
      await playSegment(state.currentSegmentIndex + 1);
    } else {
      state = state.copyWith(isPlaying: false, isLoading: false);
    }
  }

  Future<void> pause() async {
    if (!state.isPlaying && !state.isLoading) return;
    if (state.isUsingAudioFile) {
      await _deps.audioPlayer.pause();
    } else {
      await _tts.stop();
    }
    state = state.copyWith(isPlaying: false, isLoading: false);
  }

  Future<void> resume() async {
    if (state.segments.isEmpty) return;
    if (state.isUsingAudioFile) {
      final token = _sessionToken;
      await _deps.audioPlayer.resume();
      if (token == _sessionToken) {
        state = state.copyWith(isPlaying: true);
      }
      return;
    }
    await playSegment(state.currentSegmentIndex);
  }

  Future<void> togglePlayPause() async {
    if (state.isPlaying) {
      await pause();
    } else {
      await resume();
    }
  }

  Future<void> previousSegment() async {
    if (!state.hasPrevious) return;
    await playSegment(state.currentSegmentIndex - 1);
  }

  Future<void> nextSegment() async {
    if (!state.hasNext) return;
    await playSegment(state.currentSegmentIndex + 1);
  }

  Future<void> setSpeed(double nextSpeed) async {
    ref.read(voiceSpeedProvider.notifier).setSpeed(nextSpeed);
    await _applySpeedChange(ref.read(voiceSpeedProvider));
  }

  Future<void> _applySpeedChange(double updated) async {
    if ((state.speed - updated).abs() < 0.001) return;
    state = state.copyWith(speed: updated);
    if (state.isUsingAudioFile) {
      await _deps.audioPlayer.setSpeed(updated);
    } else if (state.isPlaying) {
      await playSegment(state.currentSegmentIndex);
    }
  }

  Future<void> stopAll() async {
    await _stopBackends();
    state = state.copyWith(
      isPlaying: false,
      isLoading: false,
      activeBackend: NarrationBackend.none,
    );
  }

  Future<void> _stopBackends() async {
    _sessionToken++;
    await _deps.audioPlayer.stop();
    await _tts.stop();
  }
}

final narrationProvider =
    NotifierProvider<NarrationController, NarrationState>(
  NarrationController.new,
);
