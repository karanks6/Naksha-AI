import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:naksha_ai/core/constants.dart';
import 'package:naksha_ai/core/permissions.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/map/site_map_screen.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/services/location_service.dart';
import 'package:naksha_ai/services/tile_cache.dart';

class _TileStubHttpAdapter implements HttpClientAdapter {
  _TileStubHttpAdapter(this.handler);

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

class _FakeLocationService extends LocationService {
  @override
  Future<PermissionOutcome> checkPermission() async => PermissionOutcome.denied;

  @override
  Future<PermissionOutcome> requestPermission() async =>
      PermissionOutcome.denied;

  @override
  Future<bool> isServiceEnabled() async => false;

  @override
  Future<void> triggerArrivalVibration() async {}
}

List<Poi> _buildSamplePois() {
  return const [
    Poi(
      id: 'poi-1',
      siteId: 'test-site',
      order: 1,
      name: {'en': 'East Entrance'},
      lat: 9.91950,
      lng: 78.11930,
      triggerRadiusM: 25,
      shortFact: {'en': 'Main gateway on the eastern side.'},
    ),
    Poi(
      id: 'poi-2',
      siteId: 'test-site',
      order: 2,
      name: {'en': 'Golden Tank'},
      // ~60 m east of poi-1
      lat: 9.91950,
      lng: 78.11985,
      triggerRadiusM: 25,
      shortFact: {'en': 'Sacred water basin.'},
    ),
    Poi(
      id: 'poi-3',
      siteId: 'test-site',
      order: 3,
      name: {'en': 'Pillared Hall'},
      // ~140 m east of poi-1
      lat: 9.91950,
      lng: 78.12058,
      triggerRadiusM: 25,
      shortFact: {'en': 'Carved stone mandapam.'},
    ),
  ];
}

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  group('GeofenceEngine (Section 17 rules)', () {
    test('triggers unvisited POI within 25 m when accuracy <= 40 m', () {
      final engine = GeofenceEngine();
      final pois = _buildSamplePois();
      final t0 = DateTime(2026, 1, 1, 10, 0, 0);

      // ~11 m north of poi-1
      final eval = engine.evaluate(
        pois: pois,
        lat: 9.91960,
        lng: 78.11930,
        accuracyM: 12,
        now: t0,
      );

      expect(eval.triggeredPoi?.id, 'poi-1');
      expect(engine.visitedPoiIds, contains('poi-1'));
      expect(eval.nearestUnvisitedPoi?.id, 'poi-2');
      expect(eval.manualMode, isFalse);
    });

    test('ignores poor-accuracy GPS (> 40 m) and degrades after 30 s', () {
      final engine = GeofenceEngine();
      final pois = _buildSamplePois();
      final t0 = DateTime(2026, 1, 1, 10, 0, 0);

      // Stand directly on poi-1, but GPS accuracy is 65 m
      final eval1 = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.11930,
        accuracyM: 65,
        now: t0,
      );
      expect(eval1.triggeredPoi, isNull);
      expect(eval1.manualMode, isFalse);

      // Still > 40 m at 31 s -> enters manual mode automatically
      final eval2 = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.11930,
        accuracyM: 55,
        now: t0.add(const Duration(seconds: 31)),
      );
      expect(eval2.triggeredPoi, isNull);
      expect(eval2.manualMode, isTrue);
      expect(eval2.enteredManualMode, isTrue);

      // Accuracy improves to 10 m -> recovers out of manual mode & triggers poi-1
      final eval3 = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.11930,
        accuracyM: 10,
        now: t0.add(const Duration(seconds: 35)),
      );
      expect(eval3.manualMode, isFalse);
      expect(eval3.recoveredFromManualMode, isTrue);
      expect(eval3.triggeredPoi?.id, 'poi-1');
    });

    test('enforces 20 s global cooldown and once-per-visit rule', () {
      final engine = GeofenceEngine();
      final pois = _buildSamplePois();
      final t0 = DateTime(2026, 1, 1, 10, 0, 0);

      // Trigger poi-1 at t0
      final e1 = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.11930,
        accuracyM: 8,
        now: t0,
      );
      expect(e1.triggeredPoi?.id, 'poi-1');

      // Re-standing at poi-1 even after 60 s does not re-trigger once-per-visit
      final eRepeat = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.11930,
        accuracyM: 8,
        now: t0.add(const Duration(seconds: 60)),
      );
      expect(eRepeat.triggeredPoi, isNull);

      // Move to poi-2 only 10 s after t0 -> blocked by 20 s global cooldown
      final eCooldown = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.11985,
        accuracyM: 8,
        now: t0.add(const Duration(seconds: 10)),
      );
      expect(eCooldown.triggeredPoi, isNull);
      expect(engine.visitedPoiIds, isNot(contains('poi-2')));

      // At 21 s after t0 -> cooldown elapsed -> poi-2 triggers
      final e2 = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.11985,
        accuracyM: 8,
        now: t0.add(const Duration(seconds: 21)),
      );
      expect(e2.triggeredPoi?.id, 'poi-2');
      expect(engine.visitedPoiIds, containsAll(['poi-1', 'poi-2']));
    });

    test('supports out-of-order POI arrival and updates nearest unvisited', () {
      final engine = GeofenceEngine();
      final pois = _buildSamplePois();
      final t0 = DateTime(2026, 1, 1, 10, 0, 0);

      // Tourist jumps directly to stop 3 first
      final eval = engine.evaluate(
        pois: pois,
        lat: 9.91950,
        lng: 78.12058,
        accuracyM: 10,
        now: t0,
      );
      expect(eval.triggeredPoi?.id, 'poi-3');
      expect(engine.visitedPoiIds, equals({'poi-3'}));
      // Nearest remaining unvisited stop from poi-3 is poi-2 (not poi-1)
      expect(eval.nearestUnvisitedPoi?.id, 'poi-2');
    });
  });

  group('NakshaTileProvider (offline cache priority)', () {
    test('prefers pack tiles, then disk cache, then transparent fallback',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('naksha_tile_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final offlineDio = Dio(
        BaseOptions(
          connectTimeout: const Duration(milliseconds: 100),
          receiveTimeout: const Duration(milliseconds: 100),
        ),
      );

      final provider = NakshaTileProvider(
        siteId: 'meenakshi-temple-madurai',
        dio: offlineDio,
        rootDirOverride: tempDir,
      );

      const coords = TileCoordinates(17, 94000, 62000);
      final rel = NakshaTileProvider.relativeTilePath(coords);

      // Neither exists and unreachable URL -> transparent PNG fallback
      final fallbackBytes =
          await provider.loadTileBytes(coords, 'http://127.0.0.1:1/tile.png');
      expect(fallbackBytes, equals(kTransparentTileBytes));

      // Write disk cache file -> disk cache wins
      final cacheFile = File(p.join(tempDir.path, 'tile_cache', rel));
      await cacheFile.parent.create(recursive: true);
      await cacheFile.writeAsBytes([10, 20, 30]);
      final cachedBytes =
          await provider.loadTileBytes(coords, 'http://127.0.0.1:1/tile.png');
      expect(cachedBytes, equals([10, 20, 30]));

      // Write pack tile -> pack tile takes priority over disk cache
      final packFile = File(
        p.join(tempDir.path, 'packs', 'meenakshi-temple-madurai', 'tiles', rel),
      );
      await packFile.parent.create(recursive: true);
      await packFile.writeAsBytes([99, 88, 77]);
      final packBytes =
          await provider.loadTileBytes(coords, 'http://127.0.0.1:1/tile.png');
      expect(packBytes, equals([99, 88, 77]));

      expect(
        NakshaTileProvider.formatTileUrl(
          'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}',
          const TileCoordinates(46989, 30953, 16),
        ),
        'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/16/30953/46989',
      );
    });

    test('promotes working fallback mirror sticky across subsequent tiles (Brihadeeswara coords)',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('naksha_mirror_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      NakshaTileProvider.resetStickyMirrorForTest();
      addTearDown(NakshaTileProvider.resetStickyMirrorForTest);

      final fakePngBytes = Uint8List.fromList(<int>[
        ...kTransparentTileBytes,
        0,
        0,
        0,
        1,
      ]);
      final requestedUrls = <String>[];
      final dio = Dio(BaseOptions(responseType: ResponseType.bytes));
      dio.httpClientAdapter = _TileStubHttpAdapter((options) {
        final url = options.uri.toString();
        requestedUrls.add(url);
        if (url.contains('openstreetmap.de')) {
          return ResponseBody.fromString('Mirror stalled', 503);
        }
        return ResponseBody.fromBytes(
          fakePngBytes,
          200,
          headers: const {
            Headers.contentTypeHeader: ['image/png'],
          },
        );
      });

      final provider = NakshaTileProvider(
        siteId: 'brihadeeswara-temple-thanjavur',
        dio: dio,
        rootDirOverride: tempDir,
      );

      // Tile 1 around Brihadeeswara (10.7828, 79.1318 at z=16): mirror 0 fails -> promotes mirror 1 (ArcGIS).
      final first = await provider.loadTileBytes(
        const TileCoordinates(47171, 30804, 16),
        NakshaTileProvider.formatTileUrl(
          AppConstants.osmTileUrlTemplate,
          const TileCoordinates(47171, 30804, 16),
        ),
      );
      expect(first, equals(fakePngBytes));
      expect(
        requestedUrls.where((u) => u.contains('openstreetmap.de')).length,
        1,
      );

      // Tile 2: sticky mirror skips mirror 0 cleanly on first try.
      requestedUrls.clear();
      final second = await provider.loadTileBytes(
        const TileCoordinates(47172, 30804, 16),
        NakshaTileProvider.formatTileUrl(
          AppConstants.osmTileUrlTemplate,
          const TileCoordinates(47172, 30804, 16),
        ),
      );
      expect(second, equals(fakePngBytes));
      expect(
        requestedUrls.any((u) => u.contains('openstreetmap.de')),
        isFalse,
      );
      expect(
        requestedUrls.any((u) => u.contains('arcgisonline.com')),
        isTrue,
      );
    });
  });

  group('SiteMapScreen (S4 UI)', () {
    testWidgets(
      'renders numbered pins, OSM attribution, peek sheet, and manual tour mode',
      (tester) async {
        const fakeSite = Site(
          id: 'test-site',
          name: {'en': 'Test Heritage Complex'},
          city: 'Madurai',
          state: 'Tamil Nadu',
          lat: 9.91950,
          lng: 78.11950,
          type: 'temple',
          durationMin: 45,
          pois: [
            Poi(
              id: 'p1',
              siteId: 'test-site',
              order: 1,
              name: {'en': 'East Tower'},
              lat: 9.91950,
              lng: 78.11950,
              shortFact: {'en': 'Historic gateway facing east.'},
            ),
            Poi(
              id: 'p2',
              siteId: 'test-site',
              order: 2,
              name: {'en': 'Lotus Tank'},
              lat: 9.91970,
              lng: 78.11970,
              shortFact: {'en': 'Sacred step tank.'},
            ),
          ],
        );

        tester.view.physicalSize = const Size(412, 892);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              initialAppStringsProvider.overrideWithValue(enStrings),
              locationServiceProvider.overrideWithValue(_FakeLocationService()),
              siteDetailProvider('test-site')
                  .overrideWith((ref) async => fakeSite),
            ],
            child: const MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: true),
                child: SiteMapScreen(siteId: 'test-site'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Test Heritage Complex'), findsOneWidget);
        expect(find.text(AppConstants.osmAttribution), findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        expect(find.byIcon(Icons.remove), findsOneWidget);
        expect(find.text('1'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.text(enStrings.get('map_start_tour')), findsOneWidget);

        // Tap pin 1 -> peek card shows shortFact, Details, and Listen buttons
        await tester.tap(find.text('1'));
        await tester.pumpAndSettle();
        expect(find.text('East Tower'), findsOneWidget);
        expect(find.text('Historic gateway facing east.'), findsOneWidget);
        expect(find.text(enStrings.get('map_listen')), findsOneWidget);
        expect(find.text(enStrings.get('route_place_title')), findsOneWidget);

        // Tap Start tour -> explains location reason, choose Tap-pin mode
        await tester.tap(find.text(enStrings.get('map_start_tour')));
        await tester.pumpAndSettle();
        expect(
          find.text(enStrings.get('permission_location_reason')),
          findsOneWidget,
        );

        await tester.tap(find.text(enStrings.get('map_manual_mode')));
        await tester.pumpAndSettle();
        expect(
          find.text(enStrings.get('map_gps_weak_banner')),
          findsOneWidget,
        );
        expect(find.text(enStrings.get('map_end_tour')), findsOneWidget);

        // Tap End tour -> summary dialog shows title and stop exploration stats
        await tester.tap(find.text(enStrings.get('map_end_tour')));
        await tester.pumpAndSettle();
        expect(find.text(enStrings.get('summary_title')), findsOneWidget);
      },
    );
  });
}
