import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/core/permissions.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/features/settings/settings_screen.dart';
import 'package:naksha_ai/features/voice_qa/voice_qa_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/services/audio_capture_service.dart';
import 'package:naksha_ai/services/gemini_config.dart';
import 'package:naksha_ai/services/gemini_service.dart';
import 'package:naksha_ai/services/speech_service.dart';
import 'package:naksha_ai/services/tts_service.dart';

class _StubGeminiHttpAdapter implements HttpClientAdapter {
  _StubGeminiHttpAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _InMemorySecureKeyStore implements SecureKeyStore {
  String? _key;

  @override
  Future<void> deleteApiKey() async {
    _key = null;
  }

  @override
  Future<String?> readApiKey() async => _key;

  @override
  Future<void> writeApiKey(String apiKey) async {
    _key = apiKey;
  }
}

class _FakeAudioRecorderAdapter implements AudioRecorderAdapter {
  String? recordedPath;
  bool cancelled = false;

  @override
  Future<void> startWav(String path) async {
    recordedPath = path;
    final bytes = Uint8List(64);
    bytes[0] = 0x52; // R
    bytes[1] = 0x49; // I
    bytes[2] = 0x46; // F
    bytes[3] = 0x46; // F
    File(path).writeAsBytesSync(bytes, flush: true);
  }

  @override
  Future<String?> stop() async => recordedPath;

  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Future<void> dispose() async {}
}

class _GrantedSpeechService extends SpeechService {
  @override
  Future<PermissionOutcome> checkPermission() async =>
      PermissionOutcome.granted;

  @override
  Future<PermissionOutcome> requestPermission() async =>
      PermissionOutcome.granted;
}

class _RecordingTtsService extends TtsService {
  final List<String> spoken = <String>[];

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

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  group('GeminiService (Interactions v1beta)', () {
    test('verifies key and answers heritage questions with Google Search citations',
        () async {
      final dio = Dio();
      Map<String, dynamic>? lastBody;
      String? lastKeyHeader;

      dio.httpClientAdapter = _StubGeminiHttpAdapter((options) {
        lastBody = options.data as Map<String, dynamic>?;
        lastKeyHeader = options.headers['x-goog-api-key']?.toString();
        if (lastKeyHeader == 'bad-key') {
          return ResponseBody.fromString(
            jsonEncode({
              'error': {'message': 'API key not valid'},
            }),
            403,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'steps': [
              {
                'type': 'model_output',
                'content': [
                  {
                    'type': 'text',
                    'text':
                        'Humayun Tomb introduced Persian charbagh gardens in Delhi in the 1560s!',
                    'annotations': [
                      {
                        'type': 'url_citation',
                        'title': 'asi.nic.in',
                        'url': 'https://asi.nic.in',
                      },
                    ],
                  },
                ],
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = GeminiService(dio: dio);

      final bad = await service.verifyApiKey('bad-key');
      expect(bad.ok, isFalse);
      expect(bad.message, contains('API key not valid'));

      final good = await service.verifyApiKey('AIzaTestValidKey');
      expect(good.ok, isTrue);

      const site = Site(
        id: 'humayuns-tomb-delhi',
        name: {'en': "Humayun's Tomb"},
        city: 'New Delhi',
        state: 'Delhi',
        lat: 28.5933,
        lng: 77.2507,
        type: 'monument',
      );
      final qa = await service.askHeritageQuestion(
        apiKey: 'AIzaTestValidKey',
        question: 'Why is this tomb historically important?',
        site: site,
        languageCode: 'en',
        useSearchGrounding: true,
      );

      expect(qa, isNotNull);
      expect(qa!.matched, isTrue);
      expect(qa.answerText.contains('!'), isFalse);
      expect(qa.answerText, contains('charbagh gardens'));
      expect(qa.sourceAttribution, contains('asi.nic.in'));
      expect(lastBody?['tools'], isNotNull);
    });

    test('caches synthesized Gemini TTS WAV on disk and reuses offline without repeat API calls',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('naksha_gemini_tts_');
      addTearDown(() => tempDir.delete(recursive: true));

      final wavHeaderBytes = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, // RIFF
        ...List<int>.filled(60, 1),
      ]);
      var ttsCalls = 0;

      final dio = Dio();
      dio.httpClientAdapter = _StubGeminiHttpAdapter((options) {
        ttsCalls++;
        final body = options.data as Map<String, dynamic>;
        final genConfig = body['generation_config'] as Map<String, dynamic>;
        // Simulate structured_speech_config fallback when speech_config returns 400.
        if (genConfig.containsKey('speech_config')) {
          return ResponseBody.fromString('invalid field', 400);
        }
        return ResponseBody.fromString(
          jsonEncode({
            'steps': [
              {
                'type': 'model_output',
                'content': [
                  {
                    'type': 'audio',
                    'mime_type': 'audio/wav',
                    'data': base64Encode(wavHeaderBytes),
                  },
                ],
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = GeminiService(
        dio: dio,
        docsDirProvider: () async => tempDir,
      );

      final path1 = await service.synthesizeSpeechCached(
        apiKey: 'AIzaTest',
        text: 'Welcome to Humayun Tomb.',
        languageCode: 'en',
        voiceName: 'Sadaltager',
      );
      expect(path1, isNotNull);
      expect(await File(path1!).exists(), isTrue);
      expect(ttsCalls, 2); // 1 primary 400 + 1 structured_speech_config fallback

      // Second identical request hits disk cache with 0 API calls even with empty key.
      final path2 = await service.synthesizeSpeechCached(
        apiKey: '',
        text: 'Welcome to Humayun Tomb.',
        languageCode: 'en',
        voiceName: 'Sadaltager',
      );
      expect(path2, path1);
      expect(ttsCalls, 2);
    });

    test('transcribes WAV audio via gemini-3.5-transcribe with flash fallback',
        () async {
      final dio = Dio();
      final modelsCalled = <String>[];

      dio.httpClientAdapter = _StubGeminiHttpAdapter((options) {
        final body = options.data as Map<String, dynamic>;
        final model = body['model'] as String;
        modelsCalled.add(model);
        if (model == GeminiService.transcribeModel) {
          return ResponseBody.fromString('model unavailable', 404);
        }
        return ResponseBody.fromString(
          jsonEncode({
            'steps': [
              {
                'type': 'model_output',
                'content': [
                  {'type': 'text', 'text': 'Who designed India Gate?'},
                ],
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = GeminiService(dio: dio);
      final transcript = await service.transcribeAudioBytes(
        apiKey: 'AIzaTest',
        audioBytes: Uint8List.fromList(List<int>.filled(80, 3)),
        languageCode: 'en',
      );

      expect(transcript, 'Who designed India Gate?');
      expect(
        modelsCalled,
        equals([GeminiService.transcribeModel, GeminiService.qaModel]),
      );
    });

    test('falls back cleanly when Search grounding returns 429 and strips markdown',
        () async {
      final dio = Dio();
      var calls = 0;

      dio.httpClientAdapter = _StubGeminiHttpAdapter((options) {
        calls++;
        final body = options.data as Map<String, dynamic>;
        if (body.containsKey('tools')) {
          return ResponseBody.fromString(
            jsonEncode({
              'error': {'message': 'Search quota exceeded'},
            }),
            429,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'steps': [
              {
                'type': 'model_output',
                'content': [
                  {
                    'type': 'text',
                    'text': '**Sir Edwin Lutyens** designed India Gate!',
                  },
                ],
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = GeminiService(dio: dio);
      const site = Site(
        id: 'india-gate-delhi',
        name: {'en': 'India Gate'},
        city: 'New Delhi',
        state: 'Delhi',
        lat: 28.6129,
        lng: 77.2295,
        type: 'monument',
      );
      final qa = await service.askHeritageQuestion(
        apiKey: 'AQ.TestKey',
        question: 'Who designed this?',
        site: site,
        languageCode: 'en',
        useSearchGrounding: true,
      );

      expect(qa, isNotNull);
      expect(qa!.matched, isTrue);
      expect(qa.answerText, 'Sir Edwin Lutyens designed India Gate.');
      expect(calls, greaterThanOrEqualTo(2));
    });
  });

  group('VoiceQaScreen Direct Audio + Gemini Hold-to-Talk', () {
    testWidgets('records WAV while held, transcribes on Gemini, and speaks answer',
        (tester) async {
      final tempDir =
          Directory.systemTemp.createTempSync('naksha_wav_capture_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final recorder = _FakeAudioRecorderAdapter();
      final captureService = AudioCaptureService(
        adapter: recorder,
        tempDirProvider: () async => tempDir,
      );
      final tts = _RecordingTtsService();

      final dio = Dio();
      dio.httpClientAdapter = _StubGeminiHttpAdapter((options) {
        final body = options.data as Map<String, dynamic>;
        final model = body['model'] as String;
        if (model == GeminiService.transcribeModel) {
          return ResponseBody.fromString(
            jsonEncode({
              'steps': [
                {
                  'type': 'model_output',
                  'content': [
                    {'type': 'text', 'text': 'Who designed India Gate?'},
                  ],
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'steps': [
              {
                'type': 'model_output',
                'content': [
                  {
                    'type': 'text',
                    'text': 'Sir Edwin Lutyens designed the India Gate memorial arch.',
                  },
                ],
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      const site = Site(
        id: 'india-gate-delhi',
        name: {'en': 'India Gate'},
        city: 'New Delhi',
        state: 'Delhi',
        lat: 28.6129,
        lng: 77.2295,
        type: 'monument',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppStringsProvider.overrideWithValue(enStrings),
            initialAiVoiceConfigProvider.overrideWithValue(
              const AiVoiceConfig(apiKey: 'AIzaWidgetKey'),
            ),
            speechServiceProvider.overrideWithValue(_GrantedSpeechService()),
            audioCaptureServiceProvider.overrideWithValue(captureService),
            geminiServiceProvider.overrideWithValue(GeminiService(dio: dio)),
            ttsServiceProvider.overrideWithValue(tts),
            siteDetailProvider('india-gate-delhi')
                .overrideWith((ref) async => site),
          ],
          child: const MaterialApp(
            home: VoiceQaScreen(siteId: 'india-gate-delhi'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final micCenter = tester.getCenter(find.byIcon(Icons.mic));
      final gesture = await tester.startGesture(micCenter);
      await tester.pump(const Duration(milliseconds: 250));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Who designed India Gate?'), findsOneWidget);
      expect(find.textContaining('Sir Edwin Lutyens'), findsOneWidget);
      expect(tts.spoken.last, contains('Sir Edwin Lutyens'));
    });
  });

  group('SettingsScreen Gemini API Key & Voice Card', () {
    testWidgets('saves verified Gemini API key securely and switches voice persona',
        (tester) async {
      final keyStore = _InMemorySecureKeyStore();
      final dio = Dio();
      dio.httpClientAdapter = _StubGeminiHttpAdapter((_) {
        return ResponseBody.fromString(
          jsonEncode({
            'steps': [
              {
                'type': 'model_output',
                'content': [
                  {'type': 'text', 'text': 'OK'},
                ],
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppStringsProvider.overrideWithValue(enStrings),
            secureKeyStoreProvider.overrideWithValue(keyStore),
            geminiServiceProvider.overrideWithValue(GeminiService(dio: dio)),
          ],
          child: const MaterialApp(
            home: SettingsScreen(initialTab: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollable = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text(enStrings.get('settings_ai_section')),
        220,
        scrollable: scrollable,
      );
      expect(find.text(enStrings.get('settings_ai_section')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text(enStrings.get('settings_ai_key_manage')),
        120,
        scrollable: scrollable,
      );
      await tester.tap(find.text(enStrings.get('settings_ai_key_manage')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'AIzaVerified123');
      await tester.tap(find.text(enStrings.get('settings_ai_key_save')));
      await tester.pumpAndSettle();

      expect(await keyStore.readApiKey(), 'AIzaVerified123');
      expect(find.textContaining('verified and ready'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Sulafat · Warm storyteller'),
        120,
        scrollable: scrollable,
      );
      await tester.tap(find.text('Sulafat · Warm storyteller'));
      await tester.pumpAndSettle();
    });
  });
}
