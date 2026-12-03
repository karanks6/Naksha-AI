import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/app.dart';
import 'package:naksha_ai/core/permissions.dart';
import 'package:naksha_ai/core/site_image.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/home/home_screen.dart';
import 'package:naksha_ai/features/onboarding/onboarding_screen.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/features/scanner/qr_parser.dart';
import 'package:naksha_ai/features/scanner/scanner_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/services/location_service.dart';
import 'package:naksha_ai/services/tile_cache.dart';

class _DeniedLocationService extends LocationService {
  @override
  Future<PermissionOutcome> checkPermission() async => PermissionOutcome.denied;

  @override
  Future<PermissionOutcome> requestPermission() async =>
      PermissionOutcome.denied;
}

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  test('parseNakshaSiteId parses custom scheme, https, and bare test IDs', () {
    expect(
      parseNakshaSiteId('naksha://site/meenakshi-temple-madurai'),
      'meenakshi-temple-madurai',
    );
    expect(
      parseNakshaSiteId('https://naksha.app/s/brihadeeswara-temple-thanjavur'),
      'brihadeeswara-temple-thanjavur',
    );
    expect(
      parseNakshaSiteId(
        'https://naksha-ai-register.web.app/s/airavatesvara-temple',
      ),
      'airavatesvara-temple',
    );
    expect(
      parseNakshaSiteId('shore-temple-mahabalipuram'),
      'shore-temple-mahabalipuram',
    );
    expect(
      parseNakshaSiteId('https://example.com/random-qr'),
      isNull,
    );
    expect(parseNakshaSiteId('hello world'), isNull);
  });

  testWidgets('OnboardingScreen lists native scripts and sample audio icons',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
        ],
        child: const MaterialApp(home: OnboardingScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('English'), findsOneWidget);
    expect(find.text('हिन्दी'), findsOneWidget);
    expect(find.text('தமிழ்'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_outlined), findsWidgets);
  });

  testWidgets('HomeScreen displays all 3 seed sites and filters by query',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
          initialOnboardingCompleteProvider.overrideWithValue(true),
        ],
        child: const NakshaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Meenakshi Amman Temple'), findsWidgets);
    expect(find.text('Brihadeeswara Temple'), findsWidgets);
    expect(find.text('Shore Temple'), findsWidgets);

    // Search in Hindi script matches Madurai Meenakshi
    final mainScroll = find.byType(Scrollable).first;
    await tester.drag(mainScroll, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'मीनाक्षी');
    await tester.pumpAndSettle();

    expect(find.text('Meenakshi Amman Temple'), findsWidgets);

    // Filter to Forts -> friendly empty state shown
    await tester.ensureVisible(find.text('Forts'));
    await tester.tap(find.text('Forts'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byIcon(Icons.search_off));
    expect(find.byIcon(Icons.search_off), findsOneWidget);
  });

  testWidgets('PlaceDetailScreen displays POI narration, facts, and Next stop',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
        ],
        child: const MaterialApp(
          home: PlaceDetailScreen(
            siteId: 'meenakshi-temple-madurai',
            poiId: 'meenakshi-gopuram-south',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('South Gopuram'), findsOneWidget);
    expect(find.textContaining('52 metres'), findsWidgets);
    await tester.drag(find.byType(Scrollable), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text('Next stop: Golden Lotus Tank'), findsOneWidget);
  });

  testWidgets('HomeScreen displays live location prompt when GPS permission missing',
      (tester) async {
    const sampleSite = Site(
      id: 'meenakshi-temple-madurai',
      name: {'en': 'Meenakshi Amman Temple'},
      city: 'Madurai',
      state: 'Tamil Nadu',
      lat: 9.9195,
      lng: 78.1193,
      type: 'temple',
      installed: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
          locationServiceProvider.overrideWithValue(_DeniedLocationService()),
          safeHomeSitesProvider.overrideWith((ref) async => [sampleSite]),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(enStrings.get('home_gps_prompt_title')), findsOneWidget);
    expect(find.text(enStrings.get('home_gps_enable_btn')), findsOneWidget);
  });

  testWidgets('ScannerScreen demo codes sheet scrolls cleanly across all 21+ sites without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(412, 840);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final sites22 = <Site>[
      const Site(
        id: 'meenakshi-temple-madurai',
        name: {'en': 'Meenakshi Amman Temple'},
        city: 'Madurai',
        state: 'Tamil Nadu',
        lat: 9.9195,
        lng: 78.1193,
        type: 'temple',
        installed: true,
      ),
      for (var i = 2; i <= 22; i++)
        Site(
          id: 'site-$i',
          name: {'en': 'Heritage Site #$i'},
          city: 'India',
          state: 'India',
          lat: 10.0 + i * 0.1,
          lng: 78.0 + i * 0.1,
          type: 'monument',
          installed: true,
        ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
          safeHomeSitesProvider.overrideWith((ref) async => sites22),
        ],
        child: const MaterialApp(home: ScannerScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(enStrings.get('scanner_demo_codes')).first);
    await tester.pumpAndSettle();

    expect(find.text('Meenakshi Amman Temple'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Heritage Site #22'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Heritage Site #22'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SiteImage resolves Wikipedia thumbnail and persists disk cache',
      (tester) async {
    final tempDir = Directory.systemTemp.createTempSync('naksha_img_cache_');
    addTearDown(() {
      SiteImage.dioOverride = null;
      SiteImage.docsDirOverride = null;
      SiteImage.clearMemoryCacheForTest();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    var apiCalls = 0;
    var imgCalls = 0;
    final stubDio = Dio();
    stubDio.httpClientAdapter = _ImageStubAdapter((options) {
      if (options.uri.toString().contains('api.php')) {
        apiCalls++;
        return ResponseBody.fromString(
          jsonEncode({
            'query': {
              'pages': {
                '99': {
                  'title': 'Brihadisvara Temple',
                  'thumbnail': {
                    'source': 'https://example.org/brihadeeswara_800.png',
                  },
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
      imgCalls++;
      return ResponseBody.fromBytes(
        kTransparentTileBytes,
        200,
        headers: const {
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    });

    SiteImage.dioOverride = stubDio;
    SiteImage.docsDirOverride = () async => tempDir;
    SiteImage.clearMemoryCacheForTest();

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 120,
            child: SiteImage(
              path: '',
              fallbackQuery: 'Brihadeeswara Temple',
              width: 180,
              height: 120,
            ),
          ),
        ),
      ),
    );

    for (var i = 0; i < 30 && find.byType(Image).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();

    expect(apiCalls, 1);
    expect(imgCalls, 1);
    expect(find.byType(Image), findsOneWidget);
    final cacheDir = Directory('${tempDir.path}${Platform.pathSeparator}image_cache');
    expect(cacheDir.existsSync(), isTrue);
    expect(cacheDir.listSync().where((e) => e.path.endsWith('.img')).length, 1);
  });
}

class _ImageStubAdapter implements HttpClientAdapter {
  _ImageStubAdapter(this.handler);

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
