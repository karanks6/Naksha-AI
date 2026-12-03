import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/features/scanner/qr_parser.dart';
import 'package:naksha_ai/services/site_registry_service.dart';

class _StubRegistryAdapter implements HttpClientAdapter {
  _StubRegistryAdapter(this.handler);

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

void main() {
  group('SiteRegistryService (Naksha AI Register live sync)', () {
    test('parses Firebase Hosting QR links and decodes Firestore approved site JSON',
        () async {
      expect(
        parseNakshaSiteId(
          'https://naksha-ai-register.web.app/s/kailasanathar-temple',
        ),
        'kailasanathar-temple',
      );
      expect(
        parseNakshaSiteId(
          'https://naksha-ai-register.firebaseapp.com/s/kailasanathar-temple',
        ),
        'kailasanathar-temple',
      );

      final dio = Dio();
      dio.httpClientAdapter = _StubRegistryAdapter((options) {
        if (options.uri.path.endsWith('/approved_sites/kailasanathar-temple')) {
          return ResponseBody.fromString(
            jsonEncode({
              'name': 'projects/naksha-ai-register/databases/(default)/documents/approved_sites/kailasanathar-temple',
              'fields': {
                'slug': {'stringValue': 'kailasanathar-temple'},
                'status': {'stringValue': 'approved'},
                'version': {'integerValue': '2'},
                'city': {'stringValue': 'Kanchipuram'},
                'state': {'stringValue': 'Tamil Nadu'},
                'type': {'stringValue': 'temple'},
                'unesco': {'booleanValue': false},
                'lat': {'doubleValue': 12.8424},
                'lng': {'doubleValue': 79.6897},
                'radiusM': {'integerValue': 450},
                'timings': {'stringValue': '6:00 AM - 7:30 PM'},
                'thumbnail': {
                  'stringValue': 'https://example.org/kailasanathar.jpg',
                },
                'imageAttribution': {'stringValue': 'Verified Authority Photo'},
                'entryFeeInr': {
                  'mapValue': {
                    'fields': {
                      'indian': {'integerValue': '0'},
                      'foreigner': {'integerValue': '0'},
                    },
                  },
                },
                'name': {
                  'mapValue': {
                    'fields': {
                      'en': {'stringValue': 'Kailasanathar Temple'},
                      'ta': {'stringValue': 'கைலாசநாதர் கோவில்'},
                    },
                  },
                },
                'summary': {
                  'mapValue': {
                    'fields': {
                      'en': {
                        'stringValue':
                            'Oldest surviving Pallava sandstone temple in Kanchipuram.',
                      },
                    },
                  },
                },
                'pois': {
                  'arrayValue': {
                    'values': <dynamic>[],
                  },
                },
                'qa': {
                  'arrayValue': {
                    'values': [
                      {
                        'mapValue': {
                          'fields': {
                            'id': {'stringValue': 'qa-1'},
                            'question': {
                              'mapValue': {
                                'fields': {
                                  'en': {'stringValue': 'Who built it?'},
                                },
                              },
                            },
                            'answer': {
                              'mapValue': {
                                'fields': {
                                  'en': {
                                    'stringValue':
                                        'Pallava King Narasimhavarman II (Rajasimha).',
                                  },
                                },
                              },
                            },
                          },
                        },
                      },
                    ],
                  },
                },
              },
            }),
            200,
            headers: const {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }

        if (options.uri.path.endsWith('/approved_sites/unapproved-draft')) {
          return ResponseBody.fromString(
            jsonEncode({
              'fields': {
                'slug': {'stringValue': 'unapproved-draft'},
                'status': {'stringValue': 'pending'},
              },
            }),
            200,
            headers: const {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }

        return ResponseBody.fromString('{}', 404);
      });

      final service = SiteRegistryService(dio: dio);
      final liveSite = await service.fetchApprovedSite('kailasanathar-temple');
      expect(liveSite, isNotNull);
      expect(liveSite!.nameFor('en'), 'Kailasanathar Temple');
      expect(liveSite.nameFor('ta'), 'கைலாசநாதர் கோவில்');
      expect(liveSite.packVersion, 2);
      expect(liveSite.installed, isTrue);
      expect(liveSite.pois, hasLength(1));
      expect(liveSite.pois.first.segments.first.textFor('en'), contains('Pallava'));
      expect(liveSite.qa.first.answerFor('en'), contains('Rajasimha'));

      // Non-approved docs are rejected strictly client-side too.
      expect(await service.fetchApprovedSite('unapproved-draft'), isNull);

      // siteDetailProvider falls back to SiteRegistryService seamlessly.
      final container = ProviderContainer(
        overrides: [
          siteRegistryServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final loadedViaProvider =
          await container.read(siteDetailProvider('kailasanathar-temple').future);
      expect(loadedViaProvider?.id, 'kailasanathar-temple');
      expect(
        container.read(discoveredSitesCacheProvider)['kailasanathar-temple'],
        isA<Site>(),
      );
    });
  });
}
