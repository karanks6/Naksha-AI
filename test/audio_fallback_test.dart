import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/narrator/narrator_screen.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/services/narration_service.dart';
import 'package:naksha_ai/services/tts_service.dart';

class _FakeResolver implements NarrationAudioResolver {
  _FakeResolver({
    this.availableFiles = const {},
    this.availableAssets = const {},
  });

  final Set<String> availableFiles;
  final Set<String> availableAssets;

  @override
  Future<String?> resolveFilePath({
    required String siteId,
    required String relativePath,
  }) async {
    return availableFiles.contains(relativePath)
        ? '/tmp/packs/$siteId/$relativePath'
        : null;
  }

  @override
  Future<String?> resolveAssetPath({
    required String siteId,
    required String relativePath,
  }) async {
    return availableAssets.contains(relativePath)
        ? 'assets/seed/sites/$siteId/$relativePath'
        : null;
  }
}

class _FakeAudioPlayer implements AudioFilePlayer {
  final StreamController<void> _interruptions =
      StreamController<void>.broadcast();
  final List<String> playedSources = <String>[];
  final List<double> setSpeeds = <double>[];
  VoidCallback? activeOnComplete;
  bool paused = false;
  bool stopped = false;

  void triggerInterruption() => _interruptions.add(null);

  void completeCurrentTrack() {
    final cb = activeOnComplete;
    activeOnComplete = null;
    cb?.call();
  }

  @override
  Stream<void> get interruptionStream => _interruptions.stream;

  @override
  Future<bool> playFile(
    String filePath, {
    required double speed,
    required VoidCallback onComplete,
  }) async {
    playedSources.add('file:$filePath');
    setSpeeds.add(speed);
    paused = false;
    stopped = false;
    activeOnComplete = onComplete;
    return true;
  }

  @override
  Future<bool> playAsset(
    String assetPath, {
    required double speed,
    required VoidCallback onComplete,
  }) async {
    playedSources.add('asset:$assetPath');
    setSpeeds.add(speed);
    paused = false;
    stopped = false;
    activeOnComplete = onComplete;
    return true;
  }

  @override
  Future<void> setSpeed(double speed) async {
    setSpeeds.add(speed);
  }

  @override
  Future<void> pause() async {
    paused = true;
  }

  @override
  Future<void> resume() async {
    paused = false;
  }

  @override
  Future<void> stop() async {
    stopped = true;
    activeOnComplete = null;
  }

  @override
  Future<void> dispose() async {
    await _interruptions.close();
  }
}

class _FakeTtsService extends TtsService {
  _FakeTtsService({Set<String>? supportedLangs})
      : _supportedLangs = supportedLangs ?? {'en'};

  final Set<String> _supportedLangs;
  final List<String> spokenLog = <String>[];
  VoidCallback? lastOnComplete;

  @override
  Future<bool> isLanguageAvailable(String languageCode) async =>
      _supportedLangs.contains(languageCode);

  @override
  Future<TtsSpeakOutcome> speak(
    String text, {
    required String languageCode,
    double speed = 1.0,
    bool allowEnglishFallback = true,
    VoidCallback? onComplete,
  }) async {
    if (_supportedLangs.contains(languageCode)) {
      spokenLog.add('$languageCode@$speed:$text');
      lastOnComplete = onComplete;
      return const TtsSpeakOutcome(started: true, usedEnglishFallback: false);
    }
    if (allowEnglishFallback && _supportedLangs.contains('en')) {
      spokenLog.add('en-fallback@$speed:$text');
      lastOnComplete = onComplete;
      return const TtsSpeakOutcome(started: true, usedEnglishFallback: true);
    }
    return TtsSpeakOutcome(
      started: false,
      usedEnglishFallback: languageCode != 'en',
    );
  }

  @override
  Future<void> stop() async {
    lastOnComplete = null;
  }
}

const Site _testSite = Site(
  id: 'shore-temple-mahabalipuram',
  name: {'en': 'Shore Temple', 'ta': 'கடற்கரைக் கோயில்'},
  city: 'Mamallapuram',
  state: 'Tamil Nadu',
  lat: 12.6165,
  lng: 80.1993,
  type: 'temple',
  thumbnail: 'assets/images/shore_temple.jpg',
  imageAttribution: 'Wikimedia Commons, CC BY-SA',
  pois: [_testPoi],
);

const Poi _testPoi = Poi(
  id: 'shore-main-shrine',
  siteId: 'shore-temple-mahabalipuram',
  order: 1,
  name: {'en': 'Seaward Shrine', 'ta': 'கடல் நோக்கிய கருவறை'},
  lat: 12.6165,
  lng: 80.1993,
  shortFact: {
    'en': 'Granite shrine facing the Bay of Bengal.',
    'ta': 'வங்காள விரிகுடாவை நோக்கிய கருங்கல் சந்நிதி.',
  },
  segments: [
    Segment(
      id: 's1',
      poiId: 'shore-main-shrine',
      order: 1,
      text: {
        'en': 'This eighth-century Pallava shrine overlooks the sea.',
        'ta': 'எட்டாம் நூற்றாண்டு பல்லவர் கோயில் கடலை நோக்கி உள்ளது.',
      },
      audio: {
        'en': 'audio/en/s1.mp3',
        'ta': 'audio/ta/s1.mp3',
      },
    ),
    Segment(
      id: 's2',
      poiId: 'shore-main-shrine',
      order: 2,
      text: {
        'en': 'Walk carefully around the coastal plinth stones.',
        'ta': 'கடற்கரை அடித்தளக் கற்களை சுற்றி கவனமாக நடக்கவும்.',
      },
      audio: {
        'en': 'audio/en/s2.mp3',
        'ta': 'audio/ta/s2.mp3',
      },
    ),
  ],
);

void main() {
  late AppStrings enStrings;
  late AppStrings taStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
    taStrings = await AppStrings.load('ta');
  });

  group('NarrationController 4-tier fallback chain (Section 7)', () {
    test('1) Plays target-language audio file without fallback banner or TTS',
        () async {
      final player = _FakeAudioPlayer();
      final tts = _FakeTtsService(supportedLangs: {'en', 'ta'});
      final container = ProviderContainer(
        overrides: [
          initialLanguageProvider.overrideWithValue('ta'),
          initialAppStringsProvider.overrideWithValue(taStrings),
          ttsServiceProvider.overrideWithValue(tts),
          narrationDependenciesProvider.overrideWithValue(
            NarrationDependencies(
              resolver: _FakeResolver(availableAssets: {'audio/ta/s1.mp3'}),
              audioPlayer: player,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(narrationProvider.notifier)
          .loadPoi(site: _testSite, poi: _testPoi);

      final st = container.read(narrationProvider);
      expect(st.activeBackend, NarrationBackend.packOrBundledAudio);
      expect(st.showFallbackNotice, isFalse);
      expect(st.isPlaying, isTrue);
      expect(
        player.playedSources,
        ['asset:assets/seed/sites/shore-temple-mahabalipuram/audio/ta/s1.mp3'],
      );
      expect(tts.spokenLog, isEmpty);
    });

    test('2a) Uses chosen-language device TTS before English audio when target file missing',
        () async {
      final player = _FakeAudioPlayer();
      final tts = _FakeTtsService(supportedLangs: {'en', 'ta'});
      final container = ProviderContainer(
        overrides: [
          initialLanguageProvider.overrideWithValue('ta'),
          initialAppStringsProvider.overrideWithValue(taStrings),
          ttsServiceProvider.overrideWithValue(tts),
          narrationDependenciesProvider.overrideWithValue(
            NarrationDependencies(
              resolver: _FakeResolver(availableFiles: {'audio/en/s1.mp3'}),
              audioPlayer: player,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(narrationProvider.notifier)
          .loadPoi(site: _testSite, poi: _testPoi);

      final st = container.read(narrationProvider);
      expect(st.activeBackend, NarrationBackend.targetDeviceTts);
      expect(st.showFallbackNotice, isFalse);
      expect(st.isPlaying, isTrue);
      expect(player.playedSources, isEmpty);
      expect(tts.spokenLog.single, startsWith('ta@1.0:'));
    });

    test('2b) Falls back to English audio file with notice when target audio and target TTS missing',
        () async {
      final player = _FakeAudioPlayer();
      final tts = _FakeTtsService(supportedLangs: {'en'}); // No Tamil TTS
      final container = ProviderContainer(
        overrides: [
          initialLanguageProvider.overrideWithValue('ta'),
          initialAppStringsProvider.overrideWithValue(taStrings),
          ttsServiceProvider.overrideWithValue(tts),
          narrationDependenciesProvider.overrideWithValue(
            NarrationDependencies(
              resolver: _FakeResolver(availableFiles: {'audio/en/s1.mp3'}),
              audioPlayer: player,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(narrationProvider.notifier)
          .loadPoi(site: _testSite, poi: _testPoi);

      final st = container.read(narrationProvider);
      expect(st.activeBackend, NarrationBackend.englishFallbackAudio);
      expect(st.showFallbackNotice, isTrue);
      expect(st.isPlaying, isTrue);
      expect(
        player.playedSources,
        ['file:/tmp/packs/shore-temple-mahabalipuram/audio/en/s1.mp3'],
      );
      expect(tts.spokenLog, isEmpty);
    });

    test('2c) Falls back to English TTS with notice when no audio and no target TTS exist',
        () async {
      final player = _FakeAudioPlayer();
      final tts = _FakeTtsService(supportedLangs: {'en'}); // No Tamil TTS
      final container = ProviderContainer(
        overrides: [
          initialLanguageProvider.overrideWithValue('ta'),
          initialAppStringsProvider.overrideWithValue(taStrings),
          ttsServiceProvider.overrideWithValue(tts),
          narrationDependenciesProvider.overrideWithValue(
            NarrationDependencies(
              resolver: _FakeResolver(), // No files or assets at all
              audioPlayer: player,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(narrationProvider.notifier)
          .loadPoi(site: _testSite, poi: _testPoi);

      final st = container.read(narrationProvider);
      expect(st.activeBackend, NarrationBackend.englishFallbackTts);
      expect(st.showFallbackNotice, isTrue);
      expect(st.isPlaying, isTrue);
      expect(tts.spokenLog.single, startsWith('en@1.0:'));
    });

    test('Pause/resume preserves MP3 auto-advance, handles interruptions & live speed',
        () async {
      final player = _FakeAudioPlayer();
      final tts = _FakeTtsService(supportedLangs: {'en'});
      final container = ProviderContainer(
        overrides: [
          initialLanguageProvider.overrideWithValue('en'),
          initialAppStringsProvider.overrideWithValue(enStrings),
          ttsServiceProvider.overrideWithValue(tts),
          narrationDependenciesProvider.overrideWithValue(
            NarrationDependencies(
              resolver: _FakeResolver(
                availableAssets: {'audio/en/s1.mp3', 'audio/en/s2.mp3'},
              ),
              audioPlayer: player,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(narrationProvider.notifier);
      await notifier.loadPoi(site: _testSite, poi: _testPoi);
      expect(container.read(narrationProvider).currentSegmentIndex, 0);

      // Update speed live on AudioFilePlayer
      await notifier.setSpeed(1.25);
      expect(player.setSpeeds.last, 1.25);

      // Interruption pauses playback cleanly
      player.triggerInterruption();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(narrationProvider).isPlaying, isFalse);
      expect(player.paused, isTrue);

      // Resume and complete track -> auto-advances to segment 1
      await notifier.resume();
      expect(container.read(narrationProvider).isPlaying, isTrue);
      player.completeCurrentTrack();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final afterAdvance = container.read(narrationProvider);
      expect(afterAdvance.currentSegmentIndex, 1);
      expect(afterAdvance.isPlaying, isTrue);
      expect(player.playedSources.length, 2);
    });
  });

  group('NarratorScreen (S6 UI)', () {
    testWidgets('shows synced captions, fallback notice, speed chips, and prev/next controls',
        (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final player = _FakeAudioPlayer();
      final tts = _FakeTtsService(supportedLangs: {'en'});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialLanguageProvider.overrideWithValue('ta'),
            initialAppStringsProvider.overrideWithValue(taStrings),
            ttsServiceProvider.overrideWithValue(tts),
            narrationDependenciesProvider.overrideWithValue(
              NarrationDependencies(
                resolver: _FakeResolver(
                  availableAssets: {'audio/en/s1.mp3', 'audio/en/s2.mp3'},
                ),
                audioPlayer: player,
              ),
            ),
            siteDetailProvider('shore-temple-mahabalipuram')
                .overrideWith((ref) async => _testSite),
          ],
          child: const MaterialApp(
            home: NarratorScreen(
              siteId: 'shore-temple-mahabalipuram',
              poiId: 'shore-main-shrine',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Title, segment counter, caption in Tamil, and English fallback notice shown
      expect(find.textContaining('கடல் நோக்கிய கருவறை'), findsWidgets);
      expect(
        find.text(taStrings.get('narrator_segment_of', {
          'current': '1',
          'total': '2',
        })),
        findsOneWidget,
      );
      expect(
        find.text('எட்டாம் நூற்றாண்டு பல்லவர் கோயில் கடலை நோக்கி உள்ளது.'),
        findsOneWidget,
      );
      expect(
        find.text(taStrings.get('audio_fallback_note', {'language': 'Tamil'})),
        findsOneWidget,
      );

      // Tap Next segment -> advances caption to segment 2 of 2
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.pumpAndSettle();
      expect(
        find.text(taStrings.get('narrator_segment_of', {
          'current': '2',
          'total': '2',
        })),
        findsOneWidget,
      );
      expect(
        find.text('கடற்கரை அடித்தளக் கற்களை சுற்றி கவனமாக நடக்கவும்.'),
        findsOneWidget,
      );

      // Speed selector updates playback rate
      await tester.tap(find.text('1.25x'));
      await tester.pumpAndSettle();
      expect(player.setSpeeds.last, 1.25);

      // Ask button is visible
      expect(find.text(taStrings.get('narrator_ask')), findsOneWidget);
    });
  });
}
