import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/result.dart';
import '../data/catalogue_repo.dart';
import '../data/models.dart';
import '../features/home/home_screen.dart';
import '../features/place/place_detail_screen.dart';

/// Combined pack metadata and localized site info for S8 UI rendering.
@immutable
class PackItemView {
  const PackItemView({
    required this.pack,
    required this.site,
    required this.diskBytes,
  });

  final Pack pack;
  final Site? site;
  final int diskBytes;

  double get displaySizeMB =>
      diskBytes > 0 ? diskBytes / (1024 * 1024) : pack.sizeMB;
}

/// UI state snapshot emitted by [PackManagerController].
@immutable
class PackManagerState {
  const PackManagerState({
    this.items = const <PackItemView>[],
    this.wifiOnly = true,
    this.totalStorageMB = 0.0,
    this.downloadProgress = const <String, double>{},
    this.isLoading = true,
    this.isRefreshingCatalogue = false,
  });

  final List<PackItemView> items;
  final bool wifiOnly;
  final double totalStorageMB;
  final Map<String, double> downloadProgress;
  final bool isLoading;
  final bool isRefreshingCatalogue;

  bool isDownloading(String siteId) => downloadProgress.containsKey(siteId);

  PackManagerState copyWith({
    List<PackItemView>? items,
    bool? wifiOnly,
    double? totalStorageMB,
    Map<String, double>? downloadProgress,
    bool? isLoading,
    bool? isRefreshingCatalogue,
  }) {
    return PackManagerState(
      items: items ?? this.items,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      totalStorageMB: totalStorageMB ?? this.totalStorageMB,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      isLoading: isLoading ?? this.isLoading,
      isRefreshingCatalogue:
          isRefreshingCatalogue ?? this.isRefreshingCatalogue,
    );
  }
}

/// Abstracts OS network connectivity checks for deterministic unit tests.
abstract class PackConnectivityChecker {
  Future<List<ConnectivityResult>> checkConnectivity();
}

class DefaultPackConnectivityChecker implements PackConnectivityChecker {
  DefaultPackConnectivityChecker([Connectivity? connectivity])
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() {
    return _connectivity.checkConnectivity();
  }
}

/// Downloads a remote pack zip to [savePath], supporting cancellation & progress.
typedef PackZipDownloader = Future<void> Function({
  required String url,
  required String savePath,
  required CancelToken cancelToken,
  required void Function(int received, int total) onProgress,
});

/// Injectable dependencies for [PackManagerController].
class PackManagerDependencies {
  PackManagerDependencies({
    Future<Directory> Function()? docsDirProvider,
    PackConnectivityChecker? connectivityChecker,
    PackZipDownloader? downloader,
    this.useIsolateForExtraction = true,
  })  : docsDirProvider = docsDirProvider ?? getApplicationDocumentsDirectory,
        connectivityChecker =
            connectivityChecker ?? DefaultPackConnectivityChecker(),
        downloader = downloader ?? _defaultDioDownload;

  final Future<Directory> Function() docsDirProvider;
  final PackConnectivityChecker connectivityChecker;
  final PackZipDownloader downloader;
  final bool useIsolateForExtraction;

  static Future<void> _defaultDioDownload({
    required String url,
    required String savePath,
    required CancelToken cancelToken,
    required void Function(int received, int total) onProgress,
  }) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(minutes: 5),
      ),
    );
    await dio.download(
      url,
      savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onProgress,
    );
  }
}

final packManagerDependenciesProvider = Provider<PackManagerDependencies>((ref) {
  return PackManagerDependencies();
});

/// Manages downloading, extracting, updating, deleting, and sizing offline packs.
class PackManagerController extends Notifier<PackManagerState> {
  static const String wifiOnlySettingKey = 'wifi_only';

  final Map<String, CancelToken> _cancelTokens = <String, CancelToken>{};

  PackManagerDependencies get _deps => ref.read(packManagerDependenciesProvider);

  @override
  PackManagerState build() {
    ref.watch(packManagerDependenciesProvider);
    ref.onDispose(() {
      for (final token in _cancelTokens.values) {
        if (!token.isCancelled) token.cancel('disposed');
      }
      _cancelTokens.clear();
    });
    Future<void>.microtask(refresh);
    return const PackManagerState();
  }

  /// Reloads SQLite pack rows, site names, preferences, and disk usage.
  Future<void> refresh() async {
    try {
      final repo = ref.read(catalogueRepoProvider);

      final wifiSetting = await repo.getSetting(wifiOnlySettingKey);
      final wifiOnly = wifiSetting == null ? true : wifiSetting == 'true';

      final packs = await repo.getAllPacks();
      final sites = await repo.getAllSites();
      final siteById = <String, Site>{for (final s in sites) s.id: s};

      // Enrich catalogue entries in case a non-installed site isn't in `sites` yet.
      List<CatalogueSiteEntry> catalogueEntries = const [];
      try {
        catalogueEntries = await repo.loadBundledCatalogue();
      } catch (_) {}
      final catById = <String, CatalogueSiteEntry>{
        for (final c in catalogueEntries) c.id: c,
      };

      Directory? docsDir;
      try {
        docsDir = await _deps.docsDirProvider();
      } catch (_) {}

      final items = <PackItemView>[];
      var packsBytes = 0;
      for (final pack in packs) {
        var site = siteById[pack.siteId];
        if (site == null) {
          final entry = catById[pack.siteId];
          if (entry != null) {
            site = Site(
              id: entry.id,
              name: entry.name,
              city: entry.city,
              state: entry.state,
              lat: entry.lat,
              lng: entry.lng,
              radiusM: entry.radiusM,
              type: entry.type,
              unesco: entry.unesco,
              durationMin: entry.durationMin,
              summary: entry.summary,
              thumbnail: entry.thumbnail,
              imageAttribution: entry.imageAttribution,
              packVersion: entry.packVersion,
              installed: false,
            );
          }
        }

        var itemDiskBytes = 0;
        if (docsDir != null) {
          final packDir = Directory(p.join(docsDir.path, 'packs', pack.siteId));
          itemDiskBytes = await _directorySize(packDir);
          packsBytes += itemDiskBytes;
        }

        items.add(
          PackItemView(pack: pack, site: site, diskBytes: itemDiskBytes),
        );
      }

      var tileCacheBytes = 0;
      if (docsDir != null) {
        tileCacheBytes = await _directorySize(
          Directory(p.join(docsDir.path, 'tile_cache')),
        );
      }

      final totalMB = (packsBytes + tileCacheBytes) / (1024 * 1024);

      state = state.copyWith(
        items: items,
        wifiOnly: wifiOnly,
        totalStorageMB: totalMB,
        isLoading: false,
      );
    } catch (_) {
      state = state.copyWith(isLoading: false);
    }
  }

  /// Toggles the Wi-Fi-only download constraint and persists to SQLite.
  Future<void> setWifiOnly(bool value) async {
    state = state.copyWith(wifiOnly: value);
    try {
      await ref
          .read(catalogueRepoProvider)
          .setSetting(wifiOnlySettingKey, value.toString());
    } catch (_) {}
  }

  /// Refreshes remote `catalogue.json` gracefully and updates pack statuses.
  Future<void> refreshCatalogue() async {
    state = state.copyWith(isRefreshingCatalogue: true);
    try {
      await ref.read(catalogueRepoProvider).refreshCatalogue();
      await refresh();
    } finally {
      state = state.copyWith(isRefreshingCatalogue: false);
    }
  }

  /// Downloads and installs (or updates) an offline site pack archive.
  Future<Result<PackItemView>> downloadOrUpdatePack(
    String siteId, {
    bool allowMeteredOverride = false,
  }) async {
    final repo = ref.read(catalogueRepoProvider);
    final pack = await repo.getPackForSite(siteId);
    final url = pack?.downloadUrl?.trim() ?? '';
    if (url.isEmpty) {
      return const Failure(
        AppFailure(
          kind: AppErrorKind.storage,
          messageKey: 'error_generic',
          detail: 'Missing downloadUrl',
        ),
      );
    }

    final connectivity = await _deps.connectivityChecker.checkConnectivity();
    final isOffline = connectivity.isEmpty ||
        connectivity.every((r) => r == ConnectivityResult.none);
    if (isOffline) {
      return const Failure(
        AppFailure(
          kind: AppErrorKind.offline,
          messageKey: 'offline_notice',
        ),
      );
    }

    final onWifiOrEthernet = connectivity.contains(ConnectivityResult.wifi) ||
        connectivity.contains(ConnectivityResult.ethernet);
    if (state.wifiOnly && !allowMeteredOverride && !onWifiOrEthernet) {
      return const Failure(
        AppFailure(
          kind: AppErrorKind.offline,
          messageKey: 'packs_wifi_blocked',
        ),
      );
    }

    final docsDir = await _deps.docsDirProvider();
    final packsRoot = Directory(p.join(docsDir.path, 'packs'));
    packsRoot.createSync(recursive: true);
    final tempZip = File(p.join(packsRoot.path, '.download_$siteId.zip.tmp'));

    final cancelToken = CancelToken();
    _cancelTokens[siteId] = cancelToken;
    _setProgress(siteId, 0.0);

    try {
      await _deps.downloader(
        url: url,
        savePath: tempZip.path,
        cancelToken: cancelToken,
        onProgress: (received, total) {
          if (total > 0) {
            _setProgress(siteId, (received / total).clamp(0.0, 0.95));
          }
        },
      );

      if (cancelToken.isCancelled) {
        return const Failure(
          AppFailure(
            kind: AppErrorKind.unavailable,
            messageKey: 'packs_cancel',
          ),
        );
      }

      _setProgress(siteId, 0.98);
      await installPackArchive(
        siteId: siteId,
        zipFile: tempZip,
        fallbackDownloadUrl: url,
        fallbackSizeMB: pack?.sizeMB ?? 0.0,
      );

      await refresh();
      ref.invalidate(safeHomeSitesProvider);
      ref.invalidate(siteDetailProvider(siteId));

      final installedView = state.items.firstWhere(
        (e) => e.pack.siteId == siteId,
        orElse: () => PackItemView(
          pack: pack!,
          site: null,
          diskBytes: 0,
        ),
      );
      return Success(installedView);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        return const Failure(
          AppFailure(
            kind: AppErrorKind.unavailable,
            messageKey: 'packs_cancel',
          ),
        );
      }
      return Failure(
        AppFailure(
          kind: AppErrorKind.offline,
          messageKey: 'offline_notice',
          detail: e.message,
        ),
      );
    } catch (e) {
      return Failure(
        AppFailure(
          kind: AppErrorKind.storage,
          messageKey: 'error_generic',
          detail: e.toString(),
        ),
      );
    } finally {
      _cancelTokens.remove(siteId);
      _clearProgress(siteId);
      if (tempZip.existsSync()) {
        try {
          tempZip.deleteSync();
        } catch (_) {}
      }
    }
  }

  /// Cancels an active pack download and cleans up temporary files.
  void cancelDownload(String siteId) {
    final token = _cancelTokens.remove(siteId);
    if (token != null && !token.isCancelled) {
      token.cancel('user_cancelled');
    }
    _clearProgress(siteId);
  }

  /// Validates, atomically unpacks [zipFile], and ingests its `pack.json` into SQLite.
  Future<Site> installPackArchive({
    required String siteId,
    required File zipFile,
    String? fallbackDownloadUrl,
    double fallbackSizeMB = 0.0,
  }) async {
    final docsDir = await _deps.docsDirProvider();
    final packsRoot = Directory(p.join(docsDir.path, 'packs'));
    final stagingPath = p.join(packsRoot.path, '.staging_$siteId');
    final targetPath = p.join(packsRoot.path, siteId);
    final zipPath = zipFile.path;

    final unpacked = _deps.useIsolateForExtraction
        ? await Isolate.run(
            () => _unpackAndSwapSync(
              zipPath: zipPath,
              stagingPath: stagingPath,
              targetPath: targetPath,
              siteId: siteId,
            ),
          )
        : _unpackAndSwapSync(
            zipPath: zipPath,
            stagingPath: stagingPath,
            targetPath: targetPath,
            siteId: siteId,
          );

    final rawJson = unpacked.manifestJson;
    final siteMap = (rawJson['site'] as Map<String, dynamic>?) ?? rawJson;
    final packVersion = (rawJson['packVersion'] as num?)?.toInt() ??
        (siteMap['packVersion'] as num?)?.toInt() ??
        1;
    final languages = parseStringList(rawJson['languages']);
    final site = Site.fromJson(
      siteMap,
      installed: true,
      packVersion: packVersion,
    );

    final repo = ref.read(catalogueRepoProvider);
    final existingPack = await repo.getPackForSite(siteId);
    final isBundledSite = await _isBundledSite(siteId, existingPack);

    final sizeMb = unpacked.extractedBytes > 0
        ? unpacked.extractedBytes / (1024 * 1024)
        : (existingPack?.sizeMB ?? fallbackSizeMB);

    await repo.installSitePack(
      site: site,
      packStatus: isBundledSite ? PackStatus.bundled : PackStatus.downloaded,
      sizeMB: sizeMb,
      languages: languages.isNotEmpty
          ? languages
          : (existingPack?.languages ?? const ['en']),
      downloadUrl: existingPack?.downloadUrl ?? fallbackDownloadUrl,
    );

    return site;
  }

  /// Removes downloaded pack files from disk and resets SQLite pack status cleanly.
  Future<void> deletePack(String siteId) async {
    final docsDir = await _deps.docsDirProvider();
    final targetDir = Directory(p.join(docsDir.path, 'packs', siteId));
    if (targetDir.existsSync()) {
      targetDir.deleteSync(recursive: true);
    }

    final repo = ref.read(catalogueRepoProvider);
    final existingPack = await repo.getPackForSite(siteId);
    final isBundled = await _isBundledSite(siteId, existingPack);
    await repo.markPackDeleted(siteId, isBundled: isBundled);

    await refresh();
    ref.invalidate(safeHomeSitesProvider);
    ref.invalidate(siteDetailProvider(siteId));
  }

  Future<bool> _isBundledSite(String siteId, Pack? existingPack) async {
    if (existingPack?.status == PackStatus.bundled) return true;
    try {
      final entries =
          await ref.read(catalogueRepoProvider).loadBundledCatalogue();
      for (final e in entries) {
        if (e.id == siteId) return e.bundled;
      }
    } catch (_) {}
    return false;
  }

  void _setProgress(String siteId, double value) {
    state = state.copyWith(
      downloadProgress: {...state.downloadProgress, siteId: value},
    );
  }

  void _clearProgress(String siteId) {
    if (!state.downloadProgress.containsKey(siteId)) return;
    final next = {...state.downloadProgress}..remove(siteId);
    state = state.copyWith(downloadProgress: next);
  }

  static ({Map<String, dynamic> manifestJson, int extractedBytes})
      _unpackAndSwapSync({
    required String zipPath,
    required String stagingPath,
    required String targetPath,
    required String siteId,
  }) {
    final bytes = File(zipPath).readAsBytesSync();
    final archive = ZipDecoder().decodeBytes(bytes);

    final stagingDir = Directory(stagingPath);
    final targetDir = Directory(targetPath);
    if (stagingDir.existsSync()) {
      stagingDir.deleteSync(recursive: true);
    }
    stagingDir.createSync(recursive: true);

    try {
      var extractedBytes = 0;
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final safeSegments = _sanitizeZipEntryPath(
          entry.name,
          stripRootPrefix: siteId,
        );
        if (safeSegments.isEmpty) continue;

        final outFile = File(p.joinAll([stagingDir.path, ...safeSegments]));
        outFile.parent.createSync(recursive: true);
        final fileBytes = entry.content;
        extractedBytes += fileBytes.length;
        outFile.writeAsBytesSync(fileBytes, flush: true);
      }

      final manifestFile = File(p.join(stagingDir.path, 'pack.json'));
      if (!manifestFile.existsSync()) {
        throw const FormatException('Missing pack.json inside offline archive');
      }

      final rawJson =
          jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
      final siteMap = (rawJson['site'] as Map<String, dynamic>?) ?? rawJson;
      final parsedId = siteMap['id']?.toString() ?? '';
      if (parsedId.isEmpty || parsedId != siteId) {
        throw FormatException(
          'Archive site id "$parsedId" does not match expected "$siteId"',
        );
      }

      if (targetDir.existsSync()) {
        targetDir.deleteSync(recursive: true);
      }
      stagingDir.renameSync(targetDir.path);
      return (manifestJson: rawJson, extractedBytes: extractedBytes);
    } catch (_) {
      if (stagingDir.existsSync()) {
        try {
          stagingDir.deleteSync(recursive: true);
        } catch (_) {}
      }
      rethrow;
    }
  }

  static List<String> _sanitizeZipEntryPath(
    String rawName, {
    required String stripRootPrefix,
  }) {
    final unix = rawName.replaceAll('\\', '/').trim();
    if (unix.isEmpty || unix.startsWith('/') || unix.contains(':')) {
      throw FormatException('Unsafe zip entry path: $rawName');
    }
    final normalized = p.posix.normalize(unix);
    if (normalized == '.' ||
        normalized == '..' ||
        normalized.startsWith('../') ||
        normalized.contains('/../')) {
      throw FormatException('Zip-slip traversal detected: $rawName');
    }
    final parts = normalized.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.isNotEmpty && parts.first == stripRootPrefix && parts.length > 1) {
      parts.removeAt(0);
    }
    return parts;
  }

  static Future<int> _directorySize(Directory dir) async {
    try {
      if (!dir.existsSync()) return 0;
      var total = 0;
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          total += entity.lengthSync();
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }
}

final packManagerProvider =
    NotifierProvider<PackManagerController, PackManagerState>(
  PackManagerController.new,
);
