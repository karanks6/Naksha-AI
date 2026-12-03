import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';
import '../data/models.dart';
import 'qa_engine.dart';

/// Result of verifying a user-supplied Gemini API key.
class GeminiKeyCheckResult {
  const GeminiKeyCheckResult({
    required this.ok,
    required this.message,
  });

  final bool ok;
  final String message;
}

/// Client for Gemini Interactions API v1beta:
/// - Grounded cultural Q&A (`gemini-3.8-flash` + optional `google_search`)
/// - Audio hold-to-talk transcription (`models/gemini-3.5-transcribe` with flash fallback)
/// - Expressive cached neural TTS (`gemini-3.8-flash-lite-tts` -> WAV disk cache)
class GeminiService {
  GeminiService({
    Dio? dio,
    Future<Directory> Function()? docsDirProvider,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 25),
              ),
            ),
        _docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory;

  final Dio _dio;
  final Future<Directory> Function() _docsDirProvider;

  static const String interactionsEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/interactions';
  static const String modelsListEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';
  static const String qaModel = 'gemini-3.5-flash-lite';
  static const List<String> qaFallbackModels = <String>[
    'gemini-3.5-flash-lite',
    'gemini-3-flash-preview',
    'gemini-3.8-flash',
  ];
  static const String transcribeModel = 'models/gemini-3.5-transcribe';
  static const String ttsModel = 'gemini-3.8-flash-lite-tts';
  static const List<String> ttsFallbackModels = <String>[
    'gemini-3.8-flash-lite-tts',
    'gemini-3.8-flash-tts',
  ];
  static const String apiRevisionHeader = '2026-05-20';

  Future<Map<String, dynamic>?> _postInteraction({
    required String apiKey,
    required Map<String, dynamic> body,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) return null;
    final response = await _dio.post<dynamic>(
      interactionsEndpoint,
      data: body,
      options: Options(
        headers: <String, String>{
          'x-goog-api-key': trimmedKey,
          'Content-Type': 'application/json',
          'Api-Revision': apiRevisionHeader,
        },
      ),
    );
    return _decodeMap(response.data);
  }

  /// Checks candidate Gemini models and `/v1beta/models` to confirm [apiKey] is active.
  Future<GeminiKeyCheckResult> verifyApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      return const GeminiKeyCheckResult(
        ok: false,
        message: 'Enter a Gemini API key first.',
      );
    }

    DioException? lastDioError;
    for (final model in qaFallbackModels) {
      try {
        final res = await _postInteraction(
          apiKey: trimmed,
          body: <String, dynamic>{
            'model': model,
            'input': 'Reply with OK.',
            'store': false,
            'generation_config': const <String, dynamic>{
              'max_output_tokens': 8,
              'temperature': 0.0,
            },
          },
        );
        if (res != null) {
          return const GeminiKeyCheckResult(
            ok: true,
            message: 'Gemini API key verified and ready.',
          );
        }
      } on DioException catch (e) {
        lastDioError = e;
        final code = e.response?.statusCode;
        final serverMessage = _extractErrorMessage(e.response?.data);
        if (code == 400 || code == 401 || code == 403) {
          return GeminiKeyCheckResult(
            ok: false,
            message: serverMessage.isNotEmpty
                ? serverMessage
                : 'API key rejected (HTTP $code). Check AI Studio permissions.',
          );
        }
        // Try the next candidate model on 404/429/503 transient errors.
      } catch (e) {
        return GeminiKeyCheckResult(
          ok: false,
          message: 'Verification failed: $e',
        );
      }
    }

    // Fallback: verify directly against `/v1beta/models` if all chat models had transient load.
    try {
      final res = await _dio.get<dynamic>(
        modelsListEndpoint,
        queryParameters: <String, dynamic>{'pageSize': 1, 'key': trimmed},
      );
      final map = _decodeMap(res.data);
      if (map.isNotEmpty) {
        return const GeminiKeyCheckResult(
          ok: true,
          message: 'Gemini API key verified and ready.',
        );
      }
    } on DioException catch (e) {
      lastDioError = e;
    } catch (_) {}

    final code = lastDioError?.response?.statusCode;
    final serverMessage = _extractErrorMessage(lastDioError?.response?.data);
    if (code == 400 || code == 401 || code == 403) {
      return GeminiKeyCheckResult(
        ok: false,
        message: serverMessage.isNotEmpty
            ? serverMessage
            : 'API key rejected (HTTP $code). Check AI Studio permissions.',
      );
    }
    return GeminiKeyCheckResult(
      ok: false,
      message: serverMessage.isNotEmpty
          ? serverMessage
          : 'Network error (${lastDioError?.message ?? "connection failed"}).',
    );
  }

  /// Answers a visitor question scoped to [site] & optional [activePoi] using
  /// fast Gemini models with automatic Search-grounding & high-demand fallbacks.
  Future<QaMatchResult?> askHeritageQuestion({
    required String apiKey,
    required String question,
    required Site site,
    Poi? activePoi,
    required String languageCode,
    bool useSearchGrounding = true,
  }) async {
    final trimmedQ = question.trim();
    if (apiKey.trim().isEmpty || trimmedQ.isEmpty) return null;

    final lang = languageByCode(languageCode);
    final poiContext = activePoi == null
        ? ''
        : 'Current stop: ${activePoi.order}. ${activePoi.nameFor("en")}. '
            'Stop notes: ${activePoi.shortFactFor("en")}.';
    final siteFacts = [
      if (site.city.isNotEmpty || site.state.isNotEmpty)
        'Location: ${[site.city, site.state].where((e) => e.isNotEmpty).join(', ')}.',
      if (site.timings.isNotEmpty) 'Timings: ${site.timings}.',
      if (site.bestTimeToVisit.isNotEmpty)
        'Best time: ${site.bestTimeToVisit}.',
      if (site.summaryFor('en').isNotEmpty)
        'Site summary: ${site.summaryFor('en')}',
    ].join(' ');

    final systemInstruction =
        'You are Naksha AI, a knowledgeable, warm heritage and city tour guide speaking to a visitor on-site. '
        'Answer strictly with accurate, verified history, architecture, and practical visitor guidance. '
        'Respond in ${lang.englishName} (${lang.nativeName}, BCP-47 ${lang.bcp47}). '
        'Keep answers concise (2 to 4 natural spoken sentences, under 75 words) as plain spoken text without exclamation marks, asterisks, bullet points, or markdown links.';

    final prompt = [
      'Site: ${site.nameFor('en')}.',
      siteFacts,
      if (poiContext.isNotEmpty) poiContext,
      'Visitor question: $trimmedQ',
    ].join('\n');

    final attempts = <({String model, bool withSearch})>[
      if (useSearchGrounding)
        for (final m in qaFallbackModels) (model: m, withSearch: true),
      for (final m in qaFallbackModels) (model: m, withSearch: false),
    ];

    for (final attempt in attempts) {
      final body = <String, dynamic>{
        'model': attempt.model,
        'system_instruction': systemInstruction,
        'input': prompt,
        'store': false,
        'generation_config': const <String, dynamic>{
          'temperature': 0.35,
          'max_output_tokens': 320,
        },
        if (attempt.withSearch)
          'tools': const [
            {'type': 'google_search'},
          ],
      };

      try {
        final response = await _postInteraction(apiKey: apiKey, body: body);
        if (response == null) continue;
        final extracted = _extractTextAndCitations(response);
        final cleaned = _cleanSpokenText(extracted.text);
        if (cleaned.isEmpty) continue;

        final sourceNote = extracted.citations.isNotEmpty
            ? 'Gemini Flash · ${extracted.citations.take(2).join(', ')}'
            : (attempt.withSearch
                  ? 'Gemini Flash · Google Search'
                  : 'Gemini Flash (${site.nameFor('en')})');

        return QaMatchResult(
          matched: true,
          answerText: cleaned,
          sourceAttribution: sourceNote,
          matchedEntryId: 'gemini-${DateTime.now().millisecondsSinceEpoch}',
        );
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        // Invalid credentials stop retries immediately; quota/load issues fall back cleanly.
        if (code == 401 || (code == 403 && !attempt.withSearch)) {
          return null;
        }
      } catch (_) {
        // Continue to next fallback attempt.
      }
    }
    return null;
  }

  /// Transcribes a recorded WAV/audio file directly on Gemini (`models/gemini-3.5-transcribe`,
  /// falling back to `gemini-3.8-flash` audio input if needed), bypassing flaky OS STT.
  Future<String?> transcribeAudioFile({
    required String apiKey,
    required String filePath,
    required String languageCode,
    String mimeType = 'audio/wav',
  }) async {
    try {
      final file = File(filePath);
      if (!file.existsSync()) return null;
      final bytes = file.readAsBytesSync();
      if (bytes.length <= 44) return null;
      return transcribeAudioBytes(
        apiKey: apiKey,
        audioBytes: bytes,
        languageCode: languageCode,
        mimeType: mimeType,
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> transcribeAudioBytes({
    required String apiKey,
    required Uint8List audioBytes,
    required String languageCode,
    String mimeType = 'audio/wav',
  }) async {
    if (apiKey.trim().isEmpty || audioBytes.isEmpty) return null;
    final lang = languageByCode(languageCode);
    final b64 = base64Encode(audioBytes);

    try {
      final res = await _postInteraction(
        apiKey: apiKey,
        body: <String, dynamic>{
          'model': transcribeModel,
          'input': [
            {
              'type': 'audio',
              'data': b64,
              'mime_type': mimeType,
            },
          ],
          'generation_config': {
            'transcription_config': {
              'language_codes': [lang.bcp47],
            },
          },
          'store': false,
        },
      );
      if (res != null) {
        final text = _extractTextAndCitations(res).text.trim();
        if (text.isNotEmpty) return text;
      }
    } catch (_) {
      // Fallback to multimodal Gemini Flash transcription below.
    }

    for (final fallbackModel in qaFallbackModels) {
      try {
        final fallbackRes = await _postInteraction(
          apiKey: apiKey,
          body: <String, dynamic>{
            'model': fallbackModel,
            'input': [
              {
                'type': 'text',
                'text':
                    'Transcribe the spoken speech verbatim in ${lang.englishName} (or the spoken Indian language). '
                    'Return only the transcript words without commentary or quotes.',
              },
              {
                'type': 'audio',
                'data': b64,
                'mime_type': mimeType,
              },
            ],
            'store': false,
            'generation_config': const <String, dynamic>{
              'temperature': 0.0,
              'max_output_tokens': 160,
            },
          },
        );
        if (fallbackRes == null) continue;
        final text = _extractTextAndCitations(fallbackRes).text.trim();
        if (text.isNotEmpty) return text;
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 401 || code == 403) return null;
      } catch (_) {}
    }
    return null;
  }

  /// Computes a stable cache filename for `(model, voice, lang, text)`.
  @visibleForTesting
  static String ttsCacheKey({
    required String voiceName,
    required String languageCode,
    required String text,
  }) {
    final normalized = '$ttsModel|$voiceName|$languageCode|${text.trim()}';
    // 64-bit FNV-1a hex digest avoids extra crypto dependency while keeping keys tiny.
    var hash = 0xcbf29ce484222325;
    const fnvPrime = 0x100000001b3;
    for (final unit in utf8.encode(normalized)) {
      hash ^= unit;
      hash = (hash * fnvPrime) & 0xFFFFFFFFFFFFFFFF;
    }
    final hex = hash.toRadixString(16).padLeft(16, '0');
    return '${voiceName.toLowerCase()}_${languageCode}_$hex.wav';
  }

  /// Synthesizes or retrieves cached expressive WAV audio via `gemini-3.8-flash-lite-tts`.
  /// Returns local `.wav` file path on success, or `null` when unavailable/offline.
  Future<String?> synthesizeSpeechCached({
    required String apiKey,
    required String text,
    required String languageCode,
    String voiceName = 'Sadaltager',
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final fileName = ttsCacheKey(
      voiceName: voiceName,
      languageCode: languageCode,
      text: trimmed,
    );
    File? cacheFile;
    try {
      final docsDir = await _docsDirProvider();
      cacheFile = File(p.join(docsDir.path, 'gemini_tts_cache', fileName));
      if (await cacheFile.exists() && await cacheFile.length() > 44) {
        return cacheFile.path;
      }
    } catch (_) {}

    if (apiKey.trim().isEmpty) return null;

    final lang = languageByCode(languageCode);
    Map<String, dynamic> buildTtsBody({
      required String model,
      required String speechConfigKey,
    }) =>
        {
          'model': model,
          'input': [
            {
              'type': 'user_input',
              'content': [
                {
                  'type': 'text',
                  'text': trimmed,
                  'annotations': const [
                    {
                      'type': 'speech_metadata',
                      'style':
                          'warm, calm, articulate cultural audio guide narration',
                    },
                  ],
                },
              ],
            },
          ],
          'response_format': const {'type': 'audio'},
          'generation_config': {
            speechConfigKey: [
              {
                'voice': voiceName,
                'language': lang.bcp47,
              },
            ],
          },
          'store': false,
        };

    Map<String, dynamic>? response;
    for (final ttsCandidate in ttsFallbackModels) {
      try {
        response = await _postInteraction(
          apiKey: apiKey,
          body: buildTtsBody(
            model: ttsCandidate,
            speechConfigKey: 'speech_config',
          ),
        );
        if (response != null) break;
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 400) {
          try {
            response = await _postInteraction(
              apiKey: apiKey,
              body: buildTtsBody(
                model: ttsCandidate,
                speechConfigKey: 'structured_speech_config',
              ),
            );
            if (response != null) break;
          } catch (_) {}
        } else if (code == 401 || code == 403) {
          return null;
        }
      } catch (_) {}
    }

    if (response == null) return null;
    final audioBytes = _extractAudioBytes(response);
    if (audioBytes == null || audioBytes.length <= 44) return null;

    try {
      final targetFile = cacheFile ??
          File(
            p.join((await _docsDirProvider()).path, 'gemini_tts_cache', fileName),
          );
      await targetFile.parent.create(recursive: true);
      final tmp = File('${targetFile.path}.tmp');
      await tmp.writeAsBytes(audioBytes, flush: true);
      await tmp.rename(targetFile.path);
      return targetFile.path;
    } catch (_) {
      return null;
    }
  }

  static ({String text, List<String> citations}) _extractTextAndCitations(
    Map<String, dynamic> json,
  ) {
    final textParts = <String>[];
    final citations = <String>{};

    final steps = json['steps'];
    if (steps is List) {
      for (final step in steps) {
        if (step is! Map<String, dynamic>) continue;
        if (step['type'] != 'model_output') continue;
        final content = step['content'];
        if (content is! List) continue;
        for (final item in content) {
          if (item is! Map<String, dynamic>) continue;
          if (item['type'] == 'text') {
            final t = item['text']?.toString().trim() ?? '';
            if (t.isNotEmpty) textParts.add(t);
            final annotations = item['annotations'];
            if (annotations is List) {
              for (final ann in annotations) {
                if (ann is Map<String, dynamic> &&
                    ann['type'] == 'url_citation') {
                  final title = ann['title']?.toString().trim() ?? '';
                  if (title.isNotEmpty) citations.add(title);
                }
              }
            }
          }
        }
      }
    }

    if (textParts.isEmpty) {
      final outputs = json['outputs'];
      if (outputs is List) {
        for (final out in outputs) {
          if (out is Map<String, dynamic> && out['type'] == 'text') {
            final t = out['text']?.toString().trim() ?? '';
            if (t.isNotEmpty) textParts.add(t);
          }
        }
      }
    }

    return (
      text: textParts.join(' ').trim(),
      citations: citations.toList(growable: false),
    );
  }

  static Uint8List? _extractAudioBytes(Map<String, dynamic> json) {
    String? base64Audio;

    final steps = json['steps'];
    if (steps is List) {
      for (final step in steps) {
        if (step is! Map<String, dynamic>) continue;
        if (step['type'] != 'model_output') continue;
        final content = step['content'];
        if (content is! List) continue;
        for (final item in content) {
          if (item is Map<String, dynamic> && item['type'] == 'audio') {
            final data = item['data']?.toString().trim();
            if (data != null && data.isNotEmpty) {
              base64Audio = data;
            }
          }
        }
      }
    }

    if (base64Audio == null) {
      final outputs = json['outputs'];
      if (outputs is List) {
        for (final out in outputs) {
          if (out is Map<String, dynamic> && out['type'] == 'audio') {
            final data = out['data']?.toString().trim();
            if (data != null && data.isNotEmpty) {
              base64Audio = data;
            }
          }
        }
      }
    }

    if (base64Audio == null || base64Audio.isEmpty) return null;
    try {
      return Uint8List.fromList(base64Decode(base64Audio));
    } catch (_) {
      return null;
    }
  }

  static String _cleanSpokenText(String raw) {
    return raw
        .replaceAll('**', '')
        .replaceAll('*', '')
        .replaceAll('!', '.')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Map<String, dynamic> _decodeMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is String && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    return const <String, dynamic>{};
  }

  static String _extractErrorMessage(dynamic raw) {
    try {
      final map = _decodeMap(raw);
      final err = map['error'];
      if (err is Map<String, dynamic>) {
        return err['message']?.toString().trim() ?? '';
      }
    } catch (_) {}
    return '';
  }
}

final geminiServiceProvider = Provider<GeminiService>((ref) {
  return GeminiService();
});
