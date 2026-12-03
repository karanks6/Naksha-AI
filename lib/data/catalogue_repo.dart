import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../core/constants.dart';
import '../core/result.dart';
import 'db.dart';
import 'models.dart';
import 'seed_loader.dart';

/// Repository for catalogue metadata, site/POI queries, visits, and QA misses.
class CatalogueRepo {
  CatalogueRepo({
    required this.database,
    Dio? dio,
    AssetBundle? bundle,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 4),
                headers: const {'User-Agent': AppConstants.osmUserAgent},
              ),
            ),
        _bundle = bundle;

  final AppDatabase database;
  final Dio _dio;
  final AssetBundle? _bundle;

  AssetBundle get _effectiveBundle => _bundle ?? rootBundle;

  /// Loads the bundled static `assets/catalogue.json`.
  static Future<List<CatalogueSiteEntry>> loadBundledCatalogueFromAsset({
    AssetBundle? bundle,
  }) async {
    final effective = bundle ?? rootBundle;
    final raw = await effective.loadString('assets/catalogue.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final list = (decoded['sites'] as List?) ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(CatalogueSiteEntry.fromJson)
        .toList(growable: false);
  }

  /// Loads the bundled static `assets/catalogue.json` using this repo's bundle.
  Future<List<CatalogueSiteEntry>> loadBundledCatalogue() =>
      loadBundledCatalogueFromAsset(bundle: _effectiveBundle);

  Future<String?> getSetting(String key) => database.getSetting(key);

  Future<void> setSetting(String key, String value) =>
      database.setSetting(key, value);

  /// Refreshes catalogue metadata when online; silently falls back offline (Section 9B).
  Future<Result<List<CatalogueSiteEntry>>> refreshCatalogue() async {
    try {
      final response = await _dio.get<dynamic>(AppConstants.remoteCatalogueUrl);
      final data = response.data is String
          ? jsonDecode(response.data as String)
          : response.data;
      if (data is Map<String, dynamic>) {
        final list = (data['sites'] as List?) ?? const [];
        final entries = list
            .whereType<Map<String, dynamic>>()
            .map(CatalogueSiteEntry.fromJson)
            .toList(growable: false);
        if (entries.isNotEmpty) {
          await _syncCataloguePacks(entries);
          return Success(entries);
        }
      }
    } catch (_) {
      // Offline or remote unreachable: silently retain bundled copy.
    }
    try {
      final bundled = await loadBundledCatalogue();
      return Success(bundled);
    } catch (e) {
      return Failure(
        AppFailure(
          kind: AppErrorKind.storage,
          messageKey: 'error_generic',
          detail: e.toString(),
        ),
      );
    }
  }

  Future<void> _syncCataloguePacks(List<CatalogueSiteEntry> entries) async {
    await database.raw.transaction((txn) async {
      for (final entry in entries) {
        final existing = await txn.query(
          'packs',
          where: 'siteId = ?',
          whereArgs: [entry.id],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert(
            'packs',
            Pack(
              siteId: entry.id,
              version: entry.packVersion,
              sizeMB: entry.sizeMB,
              languages: entry.languages,
              status: entry.bundled
                  ? PackStatus.bundled
                  : PackStatus.notDownloaded,
              downloadUrl: entry.downloadUrl,
            ).toDb(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          continue;
        }
        final current = Pack.fromDb(existing.first);
        final hasUpdate =
            current.status.isAvailableOffline && entry.packVersion > current.version;
        await txn.update(
          'packs',
          {
            'sizeMB': entry.sizeMB,
            'languagesJson': jsonEncode(entry.languages),
            'downloadUrl': entry.downloadUrl,
            if (hasUpdate) 'status': PackStatus.updateAvailable.wire,
          },
          where: 'siteId = ?',
          whereArgs: [entry.id],
        );
      }
    });
  }

  /// Returns all sites stored in SQLite (with ordered POIs).
  Future<List<Site>> getAllSites({bool includePois = false}) async {
    final rows = await database.raw.query('sites', orderBy: 'id ASC');
    if (!includePois) {
      return rows.map((r) => Site.fromDb(r)).toList(growable: false);
    }
    final result = <Site>[];
    for (final row in rows) {
      final siteId = row['id'] as String;
      final pois = await getPoisForSite(siteId);
      final siteQa = await getSiteLevelQa(siteId);
      result.add(Site.fromDb(row, pois: pois, qa: siteQa));
    }
    return result;
  }

  /// Fetches a single [Site] with ordered POIs, segments, and Q&A.
  Future<Site?> getSiteById(String siteId) async {
    final rows = await database.raw.query(
      'sites',
      where: 'id = ?',
      whereArgs: [siteId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final pois = await getPoisForSite(siteId);
    final siteQa = await getSiteLevelQa(siteId);
    return Site.fromDb(rows.first, pois: pois, qa: siteQa);
  }

  /// Returns ordered POIs for [siteId] with their segments and POI-level Q&A.
  Future<List<Poi>> getPoisForSite(String siteId) async {
    final poiRows = await database.raw.query(
      'pois',
      where: 'siteId = ?',
      whereArgs: [siteId],
      orderBy: 'ord ASC',
    );
    final pois = <Poi>[];
    for (final row in poiRows) {
      final poiId = row['id'] as String;
      final segRows = await database.raw.query(
        'segments',
        where: 'poiId = ?',
        whereArgs: [poiId],
        orderBy: 'ord ASC',
      );
      final qaRows = await database.raw.query(
        'qa',
        where: 'siteId = ? AND poiId = ?',
        whereArgs: [siteId, poiId],
      );
      pois.add(
        Poi.fromDb(
          row,
          segments: segRows.map(Segment.fromDb).toList(growable: false),
          qa: qaRows.map(QaEntry.fromDb).toList(growable: false),
        ),
      );
    }
    return pois;
  }

  /// Fetches a single [Poi] by ID with segments and Q&A.
  Future<Poi?> getPoiById(String poiId) async {
    final rows = await database.raw.query(
      'pois',
      where: 'id = ?',
      whereArgs: [poiId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    final siteId = row['siteId'] as String;
    final segRows = await database.raw.query(
      'segments',
      where: 'poiId = ?',
      whereArgs: [poiId],
      orderBy: 'ord ASC',
    );
    final qaRows = await database.raw.query(
      'qa',
      where: 'siteId = ? AND poiId = ?',
      whereArgs: [siteId, poiId],
    );
    return Poi.fromDb(
      row,
      segments: segRows.map(Segment.fromDb).toList(growable: false),
      qa: qaRows.map(QaEntry.fromDb).toList(growable: false),
    );
  }

  Future<List<QaEntry>> getSiteLevelQa(String siteId) async {
    final rows = await database.raw.query(
      'qa',
      where: 'siteId = ? AND poiId IS NULL',
      whereArgs: [siteId],
    );
    return rows.map(QaEntry.fromDb).toList(growable: false);
  }

  Future<List<Site>> searchSites({
    String query = '',
    String? typeFilter,
    bool unescoOnly = false,
    bool downloadedOnly = false,
  }) async {
    final sites = await getAllSites();
    return sites.where((site) {
      if (downloadedOnly && !site.installed) return false;
      if (unescoOnly && !site.unesco) return false;
      if (typeFilter != null && typeFilter.isNotEmpty && site.type != typeFilter) {
        return false;
      }
      return site.matchesQuery(query);
    }).toList(growable: false);
  }

  Future<List<Pack>> getAllPacks() async {
    final rows = await database.raw.query('packs', orderBy: 'siteId ASC');
    return rows.map(Pack.fromDb).toList(growable: false);
  }

  Future<Pack?> getPackForSite(String siteId) async {
    final rows = await database.raw.query(
      'packs',
      where: 'siteId = ?',
      whereArgs: [siteId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Pack.fromDb(rows.first);
  }

  Future<void> saveVisit(Visit visit) async {
    await database.raw.insert(
      'visits',
      visit.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Visit>> getVisitsForSite(String siteId) async {
    final rows = await database.raw.query(
      'visits',
      where: 'siteId = ?',
      whereArgs: [siteId],
      orderBy: 'startedAt DESC',
    );
    return rows.map(Visit.fromDb).toList(growable: false);
  }

  Future<void> logQaMiss(QaMiss miss) async {
    await database.raw.insert(
      'qa_misses',
      miss.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<QaMiss>> getQaMisses({int limit = 50}) async {
    final rows = await database.raw.query(
      'qa_misses',
      orderBy: 'createdAt DESC',
      limit: limit,
    );
    return rows.map(QaMiss.fromDb).toList(growable: false);
  }

  /// Persists an internet-discovered or freshly hydrated [Site] graph locally
  /// in SQLite so repeat opens, tours, and Q&A work offline.
  Future<void> saveDiscoveredSite(Site site) async {
    await database.raw.transaction((txn) async {
      await SeedLoader.upsertSiteContentInTransaction(txn, site);
    });
  }

  /// Loads curated Pan-India catalog sites directly from bundled JSON fallback.
  static Future<List<Site>> loadIndiaHeritageCatalogFromAsset({
    AssetBundle? bundle,
  }) async {
    try {
      final effective = bundle ?? rootBundle;
      final raw = await effective.loadString('assets/india_heritage_catalog.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final list = (decoded['sites'] as List?) ?? const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map((s) => Site.fromJson(s, installed: true))
          .toList(growable: false);
    } catch (_) {
      return const <Site>[];
    }
  }

  /// Atomically installs or updates an unpacked offline [Site] graph in SQLite.
  Future<void> installSitePack({
    required Site site,
    required PackStatus packStatus,
    required double sizeMB,
    required List<String> languages,
    String? downloadUrl,
  }) async {
    await database.raw.transaction((txn) async {
      await SeedLoader.upsertSiteInTransaction(
        txn,
        site,
        packStatus: packStatus,
        packSizeMB: sizeMB,
        languages: languages,
        downloadUrl: downloadUrl,
      );
    });
  }

  /// Resets SQLite site & pack installation status after deleting disk files.
  Future<void> markPackDeleted(
    String siteId, {
    required bool isBundled,
  }) async {
    await database.raw.transaction((txn) async {
      if (!isBundled) {
        await txn.update(
          'sites',
          {'installed': 0},
          where: 'id = ?',
          whereArgs: [siteId],
        );
      }
      await txn.update(
        'packs',
        {
          'status': isBundled
              ? PackStatus.bundled.wire
              : PackStatus.notDownloaded.wire,
        },
        where: 'siteId = ?',
        whereArgs: [siteId],
      );
    });
  }
}

/// Provides the initialized [AppDatabase] (overridden in [main] after bootstrap).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError(
    'appDatabaseProvider must be overridden after AppDatabase.open()',
  );
});

/// Provides [CatalogueRepo] backed by [appDatabaseProvider].
final catalogueRepoProvider = Provider<CatalogueRepo>((ref) {
  return CatalogueRepo(database: ref.watch(appDatabaseProvider));
});
