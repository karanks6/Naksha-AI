import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:naksha_ai/core/result.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/catalogue_repo.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/packs/packs_tab.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/services/pack_manager.dart';
import 'package:naksha_ai/services/tts_service.dart';

class _FakeConnectivityChecker implements PackConnectivityChecker {
  _FakeConnectivityChecker(this.results);

  List<ConnectivityResult> results;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => results;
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

class _InMemoryCatalogueRepo implements CatalogueRepo {
  _InMemoryCatalogueRepo({
    required List<Site> initialSites,
    required List<Pack> initialPacks,
  })  : _sites = {for (final s in initialSites) s.id: s},
        _packs = {for (final p in initialPacks) p.siteId: p};

  final Map<String, Site> _sites;
  final Map<String, Pack> _packs;
  final Map<String, String> _settings = <String, String>{};
  final List<Visit> _visits = <Visit>[];
  final List<QaMiss> _qaMisses = <QaMiss>[];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<String?> getSetting(String key) async => _settings[key];

  @override
  Future<void> setSetting(String key, String value) async {
    _settings[key] = value;
  }

  @override
  Future<List<CatalogueSiteEntry>> loadBundledCatalogue() async => const [];

  @override
  Future<Result<List<CatalogueSiteEntry>>> refreshCatalogue() async =>
      const Success(<CatalogueSiteEntry>[]);

  @override
  Future<List<Site>> getAllSites({bool includePois = false}) async =>
      _sites.values.toList(growable: false);

  @override
  Future<Site?> getSiteById(String siteId) async => _sites[siteId];

  @override
  Future<List<Pack>> getAllPacks() async =>
      _packs.values.toList(growable: false);

  @override
  Future<Pack?> getPackForSite(String siteId) async => _packs[siteId];

  @override
  Future<void> installSitePack({
    required Site site,
    required PackStatus packStatus,
    required double sizeMB,
    required List<String> languages,
    String? downloadUrl,
  }) async {
    _sites[site.id] = site;
    _packs[site.id] = Pack(
      siteId: site.id,
      version: site.packVersion,
      sizeMB: sizeMB,
      languages: languages,
      status: packStatus,
      downloadUrl: downloadUrl,
    );
  }

  @override
  Future<void> markPackDeleted(
    String siteId, {
    required bool isBundled,
  }) async {
    final oldSite = _sites[siteId];
    if (!isBundled && oldSite != null) {
      _sites[siteId] = Site(
        id: oldSite.id,
        name: oldSite.name,
        city: oldSite.city,
        state: oldSite.state,
        lat: oldSite.lat,
        lng: oldSite.lng,
        type: oldSite.type,
        installed: false,
      );
    }
    final oldPack = _packs[siteId];
    if (oldPack != null) {
      _packs[siteId] = Pack(
        siteId: oldPack.siteId,
        version: oldPack.version,
        sizeMB: oldPack.sizeMB,
        languages: oldPack.languages,
        status:
            isBundled ? PackStatus.bundled : PackStatus.notDownloaded,
        downloadUrl: oldPack.downloadUrl,
      );
    }
  }

  @override
  Future<void> saveVisit(Visit visit) async => _visits.add(visit);

  @override
  Future<List<Visit>> getVisitsForSite(String siteId) async =>
      _visits.where((v) => v.siteId == siteId).toList(growable: false);

  @override
  Future<void> logQaMiss(QaMiss miss) async => _qaMisses.add(miss);

  @override
  Future<List<QaMiss>> getQaMisses({int limit = 50}) async =>
      _qaMisses.take(limit).toList(growable: false);
}

List<int> _buildMockPackZip({
  String siteId = 'hampi-vittala',
  bool includeZipSlip = false,
}) {
  final manifest = {
    'packVersion': 2,
    'siteId': siteId,
    'languages': ['en', 'hi', 'kn'],
    'site': {
      'id': siteId,
      'name': {'en': 'Vijaya Vittala Temple', 'hi': 'विजया विट्टल मंदिर'},
      'city': 'Hampi',
      'state': 'Karnataka',
      'lat': 15.3422,
      'lng': 76.4751,
      'type': 'temple',
      'summary': {'en': '16th-century Vijayanagara temple complex in Hampi.'},
      'pois': [
        {
          'id': 'vittala-stone-chariot',
          'order': 1,
          'name': {'en': 'Stone Chariot'},
          'lat': 15.3423,
          'lng': 76.4752,
          'shortFact': {'en': 'Carved granite Garuda shrine.'},
          'segments': [
            {
              'id': 's1',
              'text': {'en': 'The stone chariot stands in the eastern courtyard.'},
              'audio': {'en': 'audio/en/vittala-stone-chariot-s1.mp3'},
            },
          ],
        },
      ],
    },
  };

  final archive = Archive();
  final jsonBytes = utf8.encode(jsonEncode(manifest));
  archive.addFile(ArchiveFile('pack.json', jsonBytes.length, jsonBytes));

  final audioBytes = List<int>.filled(1024, 7);
  archive.addFile(
    ArchiveFile(
      'audio/en/vittala-stone-chariot-s1.mp3',
      audioBytes.length,
      audioBytes,
    ),
  );

  final tileBytes = List<int>.filled(512, 9);
  archive.addFile(
    ArchiveFile('tiles/16/47120/29600.png', tileBytes.length, tileBytes),
  );

  if (includeZipSlip) {
    final evil = utf8.encode('pwned');
    archive.addFile(ArchiveFile('../../outside.txt', evil.length, evil));
  }

  return ZipEncoder().encode(archive);
}

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  group('PackManagerController', () {
    test('enforces offline & wifi-only guards, unpacks archive, and deletes cleanly',
        () async {
      final tempDir =
          await Directory.systemTemp.createTemp('naksha_pack_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final repo = _InMemoryCatalogueRepo(
        initialSites: const [
          Site(
            id: 'hampi-vittala',
            name: {'en': 'Vijaya Vittala Temple'},
            city: 'Hampi',
            state: 'Karnataka',
            lat: 15.3422,
            lng: 76.4751,
            type: 'temple',
            installed: false,
          ),
        ],
        initialPacks: const [
          Pack(
            siteId: 'hampi-vittala',
            version: 2,
            sizeMB: 4.5,
            languages: ['en', 'hi', 'kn'],
            status: PackStatus.notDownloaded,
            downloadUrl: 'https://naksha.app/packs/hampi-vittala-v2.zip',
          ),
        ],
      );

      final connectivity = _FakeConnectivityChecker([ConnectivityResult.none]);
      final zipBytes = _buildMockPackZip();

      final container = ProviderContainer(
        overrides: [
          catalogueRepoProvider.overrideWithValue(repo),
          packManagerDependenciesProvider.overrideWithValue(
            PackManagerDependencies(
              docsDirProvider: () async => tempDir,
              connectivityChecker: connectivity,
              downloader: ({
                required url,
                required savePath,
                required CancelToken cancelToken,
                required onProgress,
              }) async {
                onProgress(50, 100);
                await File(savePath).writeAsBytes(zipBytes, flush: true);
                onProgress(100, 100);
              },
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(packManagerProvider.notifier);
      await controller.refresh();

      // 1. Offline -> returns offline_notice
      final offlineRes = await controller.downloadOrUpdatePack('hampi-vittala');
      expect(offlineRes, isA<Failure<PackItemView>>());
      expect(
        (offlineRes as Failure<PackItemView>).error.messageKey,
        'offline_notice',
      );

      // 2. Cellular while wifiOnly=true -> returns packs_wifi_blocked
      connectivity.results = [ConnectivityResult.mobile];
      final wifiBlockedRes =
          await controller.downloadOrUpdatePack('hampi-vittala');
      expect(wifiBlockedRes, isA<Failure<PackItemView>>());
      expect(
        (wifiBlockedRes as Failure<PackItemView>).error.messageKey,
        'packs_wifi_blocked',
      );

      // 3. Wi-Fi -> downloads, extracts pack.json + audio + tiles, updates DB
      connectivity.results = [ConnectivityResult.wifi];
      final okRes = await controller.downloadOrUpdatePack('hampi-vittala');
      expect(okRes, isA<Success<PackItemView>>());

      final installedPackDir = Directory(
        p.join(tempDir.path, 'packs', 'hampi-vittala'),
      );
      expect(await installedPackDir.exists(), isTrue);
      expect(
        await File(
          p.join(
            installedPackDir.path,
            'audio',
            'en',
            'vittala-stone-chariot-s1.mp3',
          ),
        ).exists(),
        isTrue,
      );
      expect(
        await File(
          p.join(installedPackDir.path, 'tiles', '16', '47120', '29600.png'),
        ).exists(),
        isTrue,
      );

      final dbPack = await repo.getPackForSite('hampi-vittala');
      expect(dbPack?.status, PackStatus.downloaded);
      final dbSite = await repo.getSiteById('hampi-vittala');
      expect(dbSite?.installed, isTrue);
      expect(dbSite?.pois.length, 1);

      // 4. Rejects Zip-Slip traversal attempts cleanly
      final badZip = File(p.join(tempDir.path, 'evil.zip'));
      await badZip.writeAsBytes(_buildMockPackZip(includeZipSlip: true));
      await expectLater(
        () => controller.installPackArchive(
          siteId: 'hampi-vittala',
          zipFile: badZip,
        ),
        throwsFormatException,
      );
      expect(
        await File(p.join(tempDir.path, 'outside.txt')).exists(),
        isFalse,
      );

      // 5. Delete removes files and resets pack to notDownloaded
      await controller.deletePack('hampi-vittala');
      expect(await installedPackDir.exists(), isFalse);
      final afterDelete = await repo.getPackForSite('hampi-vittala');
      expect(afterDelete?.status, PackStatus.notDownloaded);
      expect((await repo.getSiteById('hampi-vittala'))?.installed, isFalse);
    });
  });

  group('PacksTab (S8 UI)', () {
    testWidgets('shows storage header, Wi-Fi toggle, badges, and metered confirmation',
        (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('naksha_packs_ui_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final repo = _InMemoryCatalogueRepo(
        initialSites: const [
          Site(
            id: 'meenakshi-temple-madurai',
            name: {'en': 'Meenakshi Amman Temple'},
            city: 'Madurai',
            state: 'Tamil Nadu',
            lat: 9.9195,
            lng: 78.1193,
            type: 'temple',
            installed: true,
          ),
          Site(
            id: 'hampi-vittala',
            name: {'en': 'Vijaya Vittala Temple'},
            city: 'Hampi',
            state: 'Karnataka',
            lat: 15.3422,
            lng: 76.4751,
            type: 'temple',
            installed: false,
          ),
        ],
        initialPacks: const [
          Pack(
            siteId: 'meenakshi-temple-madurai',
            version: 1,
            sizeMB: 0.2,
            languages: ['en', 'hi', 'ta'],
            status: PackStatus.bundled,
          ),
          Pack(
            siteId: 'hampi-vittala',
            version: 2,
            sizeMB: 4.5,
            languages: ['en', 'hi', 'kn'],
            status: PackStatus.notDownloaded,
            downloadUrl: 'https://naksha.app/packs/hampi-vittala-v2.zip',
          ),
        ],
      );

      final connectivity =
          _FakeConnectivityChecker([ConnectivityResult.mobile]);
      final tts = _FakeTtsService();
      final zipBytes = _buildMockPackZip();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialAppStringsProvider.overrideWithValue(enStrings),
            catalogueRepoProvider.overrideWithValue(repo),
            ttsServiceProvider.overrideWithValue(tts),
            packManagerDependenciesProvider.overrideWithValue(
              PackManagerDependencies(
                docsDirProvider: () async => tempDir,
                connectivityChecker: connectivity,
                useIsolateForExtraction: false,
                downloader: ({
                  required url,
                  required savePath,
                  required CancelToken cancelToken,
                  required onProgress,
                }) async {
                  onProgress(100, 100);
                  File(savePath).writeAsBytesSync(zipBytes, flush: true);
                },
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: PacksTab())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Meenakshi Amman Temple'), findsOneWidget);
      expect(find.text('Vijaya Vittala Temple'), findsOneWidget);
      expect(find.text(enStrings.get('packs_status_bundled')), findsOneWidget);
      expect(
        find.text(enStrings.get('packs_status_not_downloaded')),
        findsOneWidget,
      );
      expect(find.text(enStrings.get('packs_wifi_only')), findsOneWidget);

      // Tap Download on mobile network -> prompts Wi-Fi confirmation dialog
      await tester.tap(find.text(enStrings.get('packs_download')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          enStrings.get('packs_wifi_blocked', {'site': 'Vijaya Vittala Temple'}),
        ),
        findsOneWidget,
      );

      // Override mobile data -> downloads and flips badge to Downloaded
      await tester.tap(find.text(enStrings.get('packs_download_anyway')));
      await tester.pumpAndSettle();

      expect(
        find.text(enStrings.get('packs_status_downloaded')),
        findsOneWidget,
      );
      expect(find.text(enStrings.get('packs_delete')), findsOneWidget);
      expect(tts.spoken, isNotEmpty);
    });
  });
}
