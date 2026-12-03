import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import 'db.dart';
import 'models.dart';

/// Imports bundled seed site packs into SQLite on first run (Section 18).
class SeedLoader {
  const SeedLoader({
    required this.database,
    AssetBundle? bundle,
  }) : _bundle = bundle;

  final AppDatabase database;
  final AssetBundle? _bundle;

  static const int currentSeedVersion = 3;
  static const String seedVersionKey = 'seed_version';

  AssetBundle get _effectiveBundle => _bundle ?? rootBundle;

  /// Ensures bundled seed packs and pan-India curated catalog are imported,
  /// preserving user visits, settings, and downloaded offline packs.
  Future<bool> ensureSeeded({
    void Function(double progress, String siteName)? onProgress,
  }) async {
    final existing = await database.getSetting(seedVersionKey);
    final existingVersion = int.tryParse(existing ?? '') ?? 0;
    if (existingVersion >= currentSeedVersion) {
      return false;
    }

    final catalogueRaw = await _effectiveBundle.loadString('assets/catalogue.json');
    final catalogueJson = jsonDecode(catalogueRaw) as Map<String, dynamic>;
    final rawSites = (catalogueJson['sites'] as List?) ?? const [];
    final entries = rawSites
        .whereType<Map<String, dynamic>>()
        .map(CatalogueSiteEntry.fromJson)
        .toList(growable: false);

    final bundledEntries = entries.where((e) => e.bundled).toList(growable: false);
    final extraCuratedSites = await loadBundledIndiaCatalog(_effectiveBundle);
    final totalSteps = (bundledEntries.length + (extraCuratedSites.isEmpty ? 0 : 1))
        .clamp(1, 999);

    await database.raw.transaction((txn) async {
      // Seed catalogue pack rows first so unbundled entries also appear in Packs tab.
      for (final entry in entries) {
        final existingPack = await txn.query(
          'packs',
          where: 'siteId = ?',
          whereArgs: [entry.id],
          limit: 1,
        );
        if (existingPack.isEmpty) {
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
        }
      }

      for (var i = 0; i < bundledEntries.length; i++) {
        final entry = bundledEntries[i];
        onProgress?.call(
          i / totalSteps,
          resolveLocalized(entry.name, 'en', fallback: entry.id),
        );
        final packRaw = await _effectiveBundle.loadString(
          'assets/seed/sites/${entry.id}/pack.json',
        );
        final packJson = jsonDecode(packRaw) as Map<String, dynamic>;
        final siteJson = (packJson['site'] as Map<String, dynamic>?) ?? packJson;
        final site = Site.fromJson(
          siteJson,
          installed: true,
          packVersion: entry.packVersion,
        );
        final existingPack = await txn.query(
          'packs',
          where: 'siteId = ?',
          whereArgs: [entry.id],
          limit: 1,
        );
        final currentStatus = existingPack.isEmpty
            ? PackStatus.bundled
            : PackStatus.fromWire(existingPack.first['status'] as String?);
        await upsertSiteInTransaction(
          txn,
          site,
          packStatus: currentStatus == PackStatus.notDownloaded
              ? PackStatus.bundled
              : currentStatus,
          packSizeMB: entry.sizeMB,
          languages: entry.languages,
          downloadUrl: entry.downloadUrl,
        );
      }

      if (extraCuratedSites.isNotEmpty) {
        onProgress?.call(
          bundledEntries.length / totalSteps,
          'Heritage monuments across India',
        );
        for (final site in extraCuratedSites) {
          await upsertSiteContentInTransaction(txn, site);
        }
      }

      await txn.insert(
        'settings',
        {'key': seedVersionKey, 'value': currentSeedVersion.toString()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });

    onProgress?.call(1.0, '');
    return true;
  }

  /// Loads the bundled Pan-India heritage catalog (`assets/india_heritage_catalog.json`).
  static Future<List<Site>> loadBundledIndiaCatalog([
    AssetBundle? bundle,
  ]) async {
    final effective = bundle ?? rootBundle;
    try {
      final raw = await effective.loadString('assets/india_heritage_catalog.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final rawSites = (decoded['sites'] as List?) ?? const [];
      return rawSites
          .whereType<Map<String, dynamic>>()
          .map((s) => Site.fromJson(s, installed: true))
          .toList(growable: false);
    } catch (_) {
      return const <Site>[];
    }
  }

  /// Inserts or replaces site, POI, segment, and Q&A rows atomically inside [txn]
  /// without touching offline multimedia pack download metadata.
  static Future<void> upsertSiteContentInTransaction(
    Transaction txn,
    Site site,
  ) async {
    await txn.insert(
      'sites',
      site.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    // Clear child rows for this site so version updates never leave stale POIs/segments.
    await txn.delete('qa', where: 'siteId = ?', whereArgs: [site.id]);
    await txn.delete('pois', where: 'siteId = ?', whereArgs: [site.id]);

    for (final poi in site.pois) {
      await txn.insert(
        'pois',
        poi.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      for (final seg in poi.segments) {
        await txn.insert(
          'segments',
          seg.toDb(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final qa in poi.qa) {
        await txn.insert(
          'qa',
          qa.toDb(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    }

    for (final siteQa in site.qa) {
      await txn.insert(
        'qa',
        siteQa.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  /// Inserts or replaces a complete [site] graph atomically inside [txn].
  static Future<void> upsertSiteInTransaction(
    Transaction txn,
    Site site, {
    required PackStatus packStatus,
    double packSizeMB = 0.0,
    List<String> languages = const ['en'],
    String? downloadUrl,
  }) async {
    await upsertSiteContentInTransaction(txn, site);

    await txn.insert(
      'packs',
      Pack(
        siteId: site.id,
        version: site.packVersion,
        sizeMB: packSizeMB,
        languages: languages,
        status: packStatus,
        downloadUrl: downloadUrl,
      ).toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
