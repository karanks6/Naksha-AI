import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/core/permissions.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/catalogue_repo.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/features/voice_qa/voice_qa_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/services/qa_engine.dart';
import 'package:naksha_ai/services/speech_service.dart';
import 'package:naksha_ai/services/tts_service.dart';

class _FakeRecognizerAdapter implements SpeechRecognizerAdapter {
  _FakeRecognizerAdapter({
    this.failOnDevice = false,
    this.failOnDeviceAsyncError,
    this.hangLocales = false,
  });

  final List<String> locales = const ['en_IN', 'hi_IN', 'ta_IN'];
  final bool failOnDevice;
  final String? failOnDeviceAsyncError;
  final bool hangLocales;
  String? lastLocaleId;
  bool? lastOnDevice;
  int listenCallCount = 0;
  SpeechTranscriptCallback? activeOnResult;
  void Function(String status)? activeOnStatus;
  void Function(String error)? activeOnError;

  @override
  Future<bool> initialize({
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    activeOnStatus = onStatus;
    activeOnError = onError;
    return true;
  }

  @override
  Future<List<String>> availableLocales() async {
    if (hangLocales) {
      await Future<void>.delayed(const Duration(seconds: 5));
    }
    return locales;
  }

  @override
  Future<void> listen({
    required String localeId,
    required Duration listenFor,
    required Duration pauseFor,
    required bool onDevice,
    required SpeechTranscriptCallback onResult,
  }) async {
    listenCallCount++;
    if (onDevice && failOnDevice) {
      throw Exception('offline recognizer unavailable');
    }
    lastLocaleId = localeId;
    lastOnDevice = onDevice;
    activeOnResult = onResult;
    if (onDevice && failOnDeviceAsyncError != null) {
      Future<void>.microtask(() {
        activeOnError?.call(failOnDeviceAsyncError!);
      });
    }
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> cancel() async {}
}

class _FakeSpeechService extends SpeechService {
  _FakeSpeechService({
    this.simulatedTranscript = 'What are the timings?',
    this.emitFinal = true,
  });

  final PermissionOutcome permission = PermissionOutcome.granted;
  final String simulatedTranscript;
  final bool emitFinal;
  int startCount = 0;
  int stopCount = 0;

  @override
  Future<PermissionOutcome> checkPermission() async => permission;

  @override
  Future<PermissionOutcome> requestPermission() async => permission;

  @override
  Future<bool> startListening({
    required String languageCode,
    required SpeechTranscriptCallback onResult,
    VoidCallback? onDone,
    ValueChanged<String>? onError,
  }) async {
    startCount++;
    Future<void>.microtask(() {
      onResult(simulatedTranscript, emitFinal);
      onDone?.call();
    });
    return true;
  }

  @override
  Future<void> stopListening() async {
    stopCount++;
  }
}

class _FakeTtsService extends TtsService {
  final List<String> spoken = <String>[];

  @override
  Future<bool> isLanguageAvailable(String languageCode) async => true;

  @override
  Future<TtsSpeakOutcome> speak(
    String text, {
    required String languageCode,
    double speed = 1.0,
    bool allowEnglishFallback = true,
    VoidCallback? onComplete,
  }) async {
    spoken.add(text);
    return const TtsSpeakOutcome(started: true, usedEnglishFallback: false);
  }

  @override
  Future<void> stop() async {}
}

class _FakeQaMissRepo implements CatalogueRepo {
  final List<QaMiss> loggedMisses = <QaMiss>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<void> logQaMiss(QaMiss miss) async {
    loggedMisses.add(miss);
  }
}

const Site _qaTestSite = Site(
  id: 'meenakshi-temple-madurai',
  name: {
    'en': 'Meenakshi Amman Temple',
    'hi': 'मीनाक्षी अम्मन मंदिर',
    'ta': 'மதுரை மீனாட்சி அம்மன் கோயில்',
  },
  city: 'Madurai',
  state: 'Tamil Nadu',
  lat: 9.9195,
  lng: 78.1193,
  type: 'temple',
  timings: '05:00-12:30, 16:00-21:30',
  sources: ['https://en.wikipedia.org/wiki/Meenakshi_Temple'],
  qa: [
    QaEntry(
      id: 'site-built',
      siteId: 'meenakshi-temple-madurai',
      intents: ['who built', 'kisne banwaya', 'किसने बनवाया', 'yaar kattina'],
      answer: {
        'en': 'Expanded largely by Madurai Nayak rulers after earlier Pandya foundations.',
        'hi': 'प्रारंभिक पांड्य नींव के बाद मदुरै नायक शासकों द्वारा इसका विस्तार किया गया।',
        'ta': 'பாண்டிய அடித்தளத்திற்குப் பிறகு மதுரை நாயக்க மன்னர்களால் விரிவுபடுத்தப்பட்டது.',
      },
      source: 'Wikipedia (Meenakshi Temple)',
    ),
    QaEntry(
      id: 'site-age',
      siteId: 'meenakshi-temple-madurai',
      intents: ['how old', 'kitna purana', 'कितना पुराना'],
      answer: {
        'en': 'Most standing stone masonry dates between the 12th and 17th centuries.',
        'hi': 'मौजूदा पत्थर की संरचनाएँ मुख्य रूप से 12वीं से 17वीं सदी के बीच की हैं।',
      },
      source: 'Wikipedia (Meenakshi Temple)',
    ),
  ],
  pois: [
    Poi(
      id: 'meenakshi-gopuram-south',
      siteId: 'meenakshi-temple-madurai',
      order: 1,
      name: {'en': 'South Gopuram', 'hi': 'दक्षिण गोपुरम', 'ta': 'தெற்கு கோபுரம்'},
      lat: 9.9188,
      lng: 78.1193,
      shortFact: {'en': 'Tallest 52-metre nine-storey tower.'},
      facts: {
        'builtBy': 'Madurai Nayak rulers',
        'period': 'Late 16th century CE',
        'style': 'Dravidian nine-storey gopuram',
        'source': 'Wikipedia (Meenakshi Temple)',
      },
      qa: [
        QaEntry(
          id: 'poi-height',
          siteId: 'meenakshi-temple-madurai',
          poiId: 'meenakshi-gopuram-south',
          intents: ['how tall', 'height', 'uyaram', 'कितना ऊँचा'],
          answer: {
            'en': 'The South Gopuram is 52 metres tall with over 1,500 stucco figures.',
          },
          source: 'Wikipedia (Meenakshi Temple)',
        ),
      ],
    ),
    Poi(
      id: 'meenakshi-golden-lotus-tank',
      siteId: 'meenakshi-temple-madurai',
      order: 2,
      name: {'en': 'Golden Lotus Tank'},
      lat: 9.9191,
      lng: 78.1191,
      shortFact: {'en': 'Sacred step tank inside the courtyard.'},
    ),
  ],
);

void main() {
  late AppStrings enStrings;
  late AppStrings hiStrings;
  late AppStrings taStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
    hiStrings = await AppStrings.load('hi');
    taStrings = await AppStrings.load('ta');
  });

  group('QaEngine offline intent matcher (Section 15)', () {
    const engine = QaEngine();

    test('matches active POI Q&A, Hindi script without stripping matras, and Tanglish', () {
      final poiMatch = engine.answer(
        question: 'How tall is this tower?',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'en',
        strings: enStrings,
      );
      expect(poiMatch.matched, isTrue);
      expect(poiMatch.answerText, contains('52 metres'));
      expect(poiMatch.sourceAttribution, contains('Wikipedia'));

      final hindiMatch = engine.answer(
        question: 'इसे किसने बनवाया?',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'hi',
        strings: hiStrings,
      );
      expect(hindiMatch.matched, isTrue);
      expect(hindiMatch.answerText, contains('मदुरै नायक'));

      final tanglishMatch = engine.answer(
        question: 'yaar kattina?',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'ta',
        strings: taStrings,
      );
      expect(tanglishMatch.matched, isTrue);
      expect(tanglishMatch.answerText, contains('மதுரை நாயக்க'));
    });

    test('resolves navigation next-stop intent and structured metadata fallbacks', () {
      final nextStop = engine.answer(
        question: 'What is next?',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'en',
        strings: enStrings,
      );
      expect(nextStop.matched, isTrue);
      expect(nextStop.answerText, contains('Golden Lotus Tank'));

      final styleMatch = engine.answer(
        question: 'What architectural style is this?',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'en',
        strings: enStrings,
      );
      expect(styleMatch.matched, isTrue);
      expect(styleMatch.answerText, contains('Dravidian nine-storey gopuram'));

      final timingsMatch = engine.answer(
        question: 'What are the opening timings?',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'en',
        strings: enStrings,
      );
      expect(timingsMatch.matched, isTrue);
      expect(timingsMatch.answerText, contains('05:00-12:30'));
    });

    test('returns honest no_match on unknown query and reprompts on silence', () {
      final unknown = engine.answer(
        question: 'Where is the closest pizza shop?',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'en',
        strings: enStrings,
      );
      expect(unknown.matched, isFalse);
      expect(unknown.answerText, contains('South Gopuram'));

      final empty = engine.answer(
        question: '   ',
        site: _qaTestSite,
        activePoi: _qaTestSite.pois.first,
        languageCode: 'en',
        strings: enStrings,
      );
      expect(empty.matched, isFalse);
      expect(empty.answerText, enStrings.get('reprompt_silence'));
    });
  });

  group('SpeechService', () {
    test('resolves locale, prefers on-device STT, and falls back when unavailable', () async {
      final adapter = _FakeRecognizerAdapter(failOnDevice: true);
      final service = SpeechService(adapter: adapter);

      String? captured;
      final ok = await service.startListening(
        languageCode: 'ta',
        onResult: (words, _) => captured = words,
      );

      expect(ok, isTrue);
      expect(adapter.lastLocaleId, 'ta_IN');
      expect(adapter.lastOnDevice, isFalse);
      adapter.activeOnResult?.call('கடற்கரை', true);
      expect(captured, 'கடற்கரை');
    });

    test('retries async onDevice failure with system recognition and rebinds callbacks', () async {
      final adapter = _FakeRecognizerAdapter(
        failOnDeviceAsyncError: 'error_language_unavailable',
      );
      final service = SpeechService(adapter: adapter);

      var caller1Done = 0;
      var caller2Done = 0;
      final ok1 = await service.startListening(
        languageCode: 'en',
        onResult: (_, _) {},
        onDone: () => caller1Done++,
      );
      expect(ok1, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(adapter.lastOnDevice, isFalse);
      expect(adapter.listenCallCount, greaterThanOrEqualTo(2));

      // Second caller binds new onDone handler instead of keeping caller #1's closure.
      final ok2 = await service.startListening(
        languageCode: 'en',
        onResult: (_, _) {},
        onDone: () => caller2Done++,
      );
      expect(ok2, isTrue);
      adapter.activeOnStatus?.call('done');
      expect(caller1Done, 0);
      expect(caller2Done, 1);
    });

    test('times out stalled availableLocales on Android 13+ instead of hanging', () async {
      final adapter = _FakeRecognizerAdapter(hangLocales: true);
      final service = SpeechService(adapter: adapter);

      final ok = await service.startListening(
        languageCode: 'hi',
        onResult: (_, _) {},
      );
      expect(ok, isTrue);
      expect(adapter.lastLocaleId, 'hi-IN');
    });
  });

  group('VoiceQaScreen (S7 UI)', () {
    testWidgets('handles chip tap, voice transcript, and logs unmatched question locally',
        (tester) async {
      final tts = _FakeTtsService();
      final speech = _FakeSpeechService(
        simulatedTranscript: 'What are the timings?',
      );
      final repo = _FakeQaMissRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppStringsProvider.overrideWithValue(enStrings),
            ttsServiceProvider.overrideWithValue(tts),
            speechServiceProvider.overrideWithValue(speech),
            catalogueRepoProvider.overrideWithValue(repo),
            siteDetailProvider('meenakshi-temple-madurai')
                .overrideWith((ref) async => _qaTestSite),
          ],
          child: const MaterialApp(
            home: VoiceQaScreen(
              siteId: 'meenakshi-temple-madurai',
              poiId: 'meenakshi-gopuram-south',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(enStrings.get('qa_prompt_title')), findsOneWidget);
      expect(find.text(enStrings.get('qa_chip_who_built')), findsOneWidget);

      // 1. Tap suggested chip -> displays curated answer & source attribution
      await tester.tap(find.text(enStrings.get('qa_chip_who_built')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Madurai Nayak'), findsOneWidget);
      expect(
        find.text(enStrings.get('qa_source_prefix', {
          'source': 'Wikipedia (Meenakshi Temple)',
        })),
        findsOneWidget,
      );

      // 2. Tap Mic -> runs voice transcript and speaks answer
      await tester.tap(find.byIcon(Icons.mic));
      await tester.pumpAndSettle();
      expect(find.textContaining('05:00-12:30'), findsOneWidget);
      expect(tts.spoken.length, greaterThanOrEqualTo(2));

      // 3. Submit unknown typed question -> logs QaMiss locally without inventing facts
      await tester.enterText(find.byType(TextField), 'Where is nearest airport');
      await tester.tap(find.text(enStrings.get('qa_send')));
      await tester.pumpAndSettle();

      expect(repo.loggedMisses, hasLength(1));
      expect(repo.loggedMisses.first.question, 'Where is nearest airport');
      expect(find.textContaining('South Gopuram'), findsWidgets);
    });

    testWidgets('supports press-and-hold voice gesture and submits partial transcript onDone',
        (tester) async {
      final tts = _FakeTtsService();
      final speech = _FakeSpeechService(
        simulatedTranscript: 'Who built this?',
        emitFinal: false,
      );
      final repo = _FakeQaMissRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppStringsProvider.overrideWithValue(enStrings),
            ttsServiceProvider.overrideWithValue(tts),
            speechServiceProvider.overrideWithValue(speech),
            catalogueRepoProvider.overrideWithValue(repo),
            siteDetailProvider('meenakshi-temple-madurai')
                .overrideWith((ref) async => _qaTestSite),
          ],
          child: const MaterialApp(
            home: VoiceQaScreen(
              siteId: 'meenakshi-temple-madurai',
              poiId: 'meenakshi-gopuram-south',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final micCenter = tester.getCenter(find.byIcon(Icons.mic));
      final gesture = await tester.startGesture(micCenter);
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(speech.startCount, 1);
      expect(find.textContaining('Madurai Nayak'), findsOneWidget);
    });
  });
}
