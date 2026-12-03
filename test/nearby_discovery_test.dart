import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/catalogue_repo.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/data/seed_loader.dart';
import 'package:naksha_ai/features/home/home_screen.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/services/nearby_discovery_service.dart';

class _StubHttpAdapter implements HttpClientAdapter {
  _StubHttpAdapter(this.handler);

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

class _FakeDiscoveryRepo implements CatalogueRepo {
  final Map<String, Site> savedSites = <String, Site>{};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<Site?> getSiteById(String siteId) async => savedSites[siteId];

  @override
  Future<void> saveDiscoveredSite(Site site) async {
    savedSites[site.id] = site;
  }
}

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  group('NearbyDiscoveryService', () {
    test('merges Wikipedia and Overpass places, filters noise, and survives Overpass 502',
        () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubHttpAdapter((options) {
        if (options.path.contains('overpass-api.de')) {
          return ResponseBody.fromString('Bad Gateway', 502);
        }
        return ResponseBody.fromString(
          jsonEncode({
            'query': {
              'pages': {
                '1': {
                  'title': 'Delhi',
                  'description': 'Megacity and union territory of India',
                  'coordinates': [
                    {'lat': 28.6139, 'lon': 77.2090},
                  ],
                },
                '2': {
                  'title': 'India Gate',
                  'description': 'War memorial arch in New Delhi, India',
                  'extract':
                      'India Gate is a war memorial on Kartavya Path in New Delhi.',
                  'fullurl': 'https://en.wikipedia.org/wiki/India_Gate',
                  'thumbnail': {
                    'source': 'https://upload.wikimedia.org/india_gate.jpg',
                  },
                  'langlinks': [
                    {'*': 'इंडिया गेट'},
                  ],
                  'coordinates': [
                    {'lat': 28.6129, 'lon': 77.2295},
                  ],
                },
                '3': {
                  'title': 'National Museum, New Delhi',
                  'description': 'Museum in New Delhi, India',
                  'extract':
                      'National Museum holds artifacts spanning 5,000 years of Indian heritage.',
                  'coordinates': [
                    {'lat': 28.6119, 'lon': 77.2194},
                  ],
                },
                '4': {
                  'title': 'Red Fort',
                  'description': 'Historic fort in Delhi',
                  'coordinates': [
                    {'lat': 28.6562, 'lon': 77.2410},
                  ],
                },
              },
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = NearbyDiscoveryService(
        dio: dio,
        reverseGeocode: (_, _) async => (city: 'New Delhi', state: 'Delhi'),
      );

      final knownCurated = [
        const Site(
          id: 'red-fort-delhi',
          name: {'en': 'Red Fort (Lal Qila)'},
          city: 'New Delhi',
          state: 'Delhi',
          lat: 28.6562,
          lng: 77.2410,
          type: 'fort',
        ),
      ];

      final sites = await service.discoverNearby(
        lat: 28.6129,
        lng: 77.2295,
        languageCode: 'hi',
        knownSites: knownCurated,
      );

      final ids = sites.map((s) => s.id).toSet();
      expect(ids, isNot(contains('live-delhi'))); // Non-visitable noise excluded
      expect(ids, isNot(contains('live-red-fort'))); // Deduplicated against curated site
      expect(ids, contains('live-india-gate'));
      expect(ids, contains('live-national-museum-new-delhi'));

      final indiaGate = sites.firstWhere((s) => s.id == 'live-india-gate');
      expect(indiaGate.nameFor('hi'), 'इंडिया गेट');
      expect(indiaGate.type, 'monument');
      expect(indiaGate.city, 'New Delhi');
      expect(
        indiaGate.thumbnail,
        'https://upload.wikimedia.org/india_gate.jpg',
      );
    });

    test('hydrates live site into ordered stops, micro-landmarks, and Q&A',
        () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubHttpAdapter((options) {
        if (options.queryParameters['titles'] != null) {
          return ResponseBody.fromString(
            jsonEncode({
              'query': {
                'pages': {
                  '101': {
                    'title': 'India Gate',
                    'description': 'War memorial arch in New Delhi',
                    'fullurl': 'https://en.wikipedia.org/wiki/India_Gate',
                    'thumbnail': {
                      'source': 'https://upload.wikimedia.org/india_gate_hd.jpg',
                    },
                    'extract':
                        'India Gate is a 42-metre sandstone memorial in New Delhi designed by Edwin Lutyens. It was unveiled in 1931 to honour soldiers of the undivided Indian Army. Over 13,300 names are etched onto its pale Bharatpur stone surfaces. The memorial stands along the historic ceremonial avenue leading toward Rashtrapati Bhavan. Visitors gather along the lawns from morning until night.',
                  },
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'query': {
              'pages': {
                '202': {
                  'title': 'National War Memorial',
                  'description': 'War memorial in New Delhi',
                  'extract':
                      'National War Memorial honours soldiers of the Indian Armed Forces.',
                  'coordinates': [
                    {'lat': 28.6129, 'lon': 77.2328},
                  ],
                },
              },
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = NearbyDiscoveryService(
        dio: dio,
        reverseGeocode: (_, _) async => (city: 'New Delhi', state: 'Delhi'),
      );
      final repo = _FakeDiscoveryRepo();

      const summaryStub = Site(
        id: 'live-india-gate',
        name: {'en': 'India Gate'},
        city: 'New Delhi',
        state: 'Delhi',
        lat: 28.6129,
        lng: 77.2295,
        type: 'monument',
      );
      repo.savedSites[summaryStub.id] = summaryStub;

      final container = ProviderContainer(
        overrides: [
          initialLanguageProvider.overrideWithValue('en'),
          catalogueRepoProvider.overrideWithValue(repo),
          nearbyDiscoveryServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final hydrated =
          await container.read(siteDetailProvider('live-india-gate').future);
      expect(hydrated, isNotNull);
      expect(hydrated!.pois.length, greaterThanOrEqualTo(2));
      expect(hydrated.pois.first.segments, isNotEmpty);
      expect(hydrated.qa, isNotEmpty);
      expect(repo.savedSites['live-india-gate']?.pois, isNotEmpty);
    });

    test('falls back to Wikipedia city landmark search and batch-resolves Overpass thumbnails',
        () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubHttpAdapter((options) {
        final uri = options.uri.toString();
        if (options.path.contains('overpass-api.de')) {
          return ResponseBody.fromBytes(
            utf8.encode(
              jsonEncode({
                'elements': [
                  {
                    'lat': 10.7832,
                    'lon': 79.1322,
                    'tags': {
                      'name': 'Thanjavur Maratha Palace',
                      'historic': 'palace',
                    },
                  },
                ],
              }),
            ),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        final gen = options.queryParameters['generator']?.toString();
        if (gen == 'geosearch') {
          return ResponseBody.fromString(
            jsonEncode({'query': {'pages': <String, dynamic>{}}}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        if (gen == 'search') {
          return ResponseBody.fromString(
            jsonEncode({
              'query': {
                'pages': {
                  '301': {
                    'title': 'Saraswathi Mahal Library',
                    'description': 'Historic library in Thanjavur',
                    'extract': 'One of the oldest libraries in Asia.',
                    'coordinates': [
                      {'lat': 10.7905, 'lon': 79.1368},
                    ],
                    'thumbnail': {
                      'source': 'https://upload.wikimedia.org/saraswathi_mahal.jpg',
                    },
                  },
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        if (uri.contains('pageimages') && options.queryParameters['titles'] != null) {
          return ResponseBody.fromString(
            jsonEncode({
              'query': {
                'pages': {
                  '401': {
                    'title': 'Thanjavur Maratha Palace',
                    'thumbnail': {
                      'source': 'https://upload.wikimedia.org/thanjavur_palace.jpg',
                    },
                  },
                },
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

      final service = NearbyDiscoveryService(
        dio: dio,
        reverseGeocode: (_, _) async =>
            (city: 'Thanjavur', state: 'Tamil Nadu'),
      );

      final places = await service.discoverNearby(
        lat: 10.7828,
        lng: 79.1318,
      );
      expect(
        places.any((s) => s.nameFor('en') == 'Saraswathi Mahal Library'),
        isTrue,
      );
      final palace = places.firstWhere(
        (s) => s.nameFor('en') == 'Thanjavur Maratha Palace',
      );
      expect(
        palace.thumbnail,
        'https://upload.wikimedia.org/thanjavur_palace.jpg',
      );
    });

    test('bundled catalogue and Pan-India catalog have all 21 sites with verified thumbnails',
        () async {
      final bundledPacks = await CatalogueRepo.loadBundledCatalogueFromAsset();
      final indiaSites = await SeedLoader.loadBundledIndiaCatalog();
      expect(bundledPacks.length, 3);
      expect(indiaSites.length, 18);
      for (final entry in bundledPacks) {
        expect(
          entry.thumbnail.trim().isNotEmpty,
          isTrue,
          reason: '${entry.id} must define a thumbnail asset or HTTPS URL',
        );
      }
      for (final site in indiaSites) {
        expect(
          site.thumbnail.trim().startsWith('https://'),
          isTrue,
          reason: '${site.id} must define a verified HTTPS Wikimedia thumbnail',
        );
      }
    });
  });

  group('HomeScreen Explorer Map & Live Badges', () {
    testWidgets('toggles interactive Explorer Map and displays live nearby filter',
        (tester) async {
      const liveSite = Site(
        id: 'live-india-gate',
        name: {'en': 'India Gate'},
        city: 'New Delhi',
        state: 'Delhi',
        lat: 28.6129,
        lng: 77.2295,
        type: 'monument',
      );
      const fortSite = Site(
        id: 'red-fort-delhi',
        name: {'en': 'Red Fort'},
        city: 'New Delhi',
        state: 'Delhi',
        lat: 28.6562,
        lng: 77.2410,
        type: 'fort',
        unesco: true,
        installed: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppStringsProvider.overrideWithValue(enStrings),
            safeHomeSitesProvider
                .overrideWith((ref) async => [fortSite, liveSite]),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Explore map'), findsOneWidget);
      expect(find.byType(FlutterMap), findsNothing);

      // Toggle Explorer Map open -> renders FlutterMap with markers
      await tester.tap(find.text('Explore map'));
      await tester.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(find.text('Hide map'), findsOneWidget);

      // Scroll from below the interactive map canvas to inspect filter chips and list cards.
      await tester.dragFrom(const Offset(400, 560), const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text(enStrings.get('home_filter_live')), findsOneWidget);

      await tester.dragFrom(const Offset(400, 560), const Offset(0, -350));
      await tester.pumpAndSettle();
      expect(find.text(enStrings.get('home_live_badge')), findsWidgets);
    });
  });
}
