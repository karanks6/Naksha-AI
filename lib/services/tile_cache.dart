import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';

/// 1x1 transparent PNG returned when offline and a tile has not been cached.
final Uint8List kTransparentTileBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Cache-first, multi-mirror tile provider checking:
/// 1. Installed offline site pack tiles (`packs/<siteId>/tiles/{z}/{x}/{y}.png`)
/// 2. Previously viewed on-disk cache (`tile_cache/{z}/{x}/{y}.png`)
/// 3. Primary URL + fallback mirror endpoints with compliant headers and atomic write.
class NakshaTileProvider extends TileProvider {
  NakshaTileProvider({
    required this.siteId,
    Dio? dio,
    Directory? rootDirOverride,
    this.fallbackUrlTemplates = AppConstants.tileMirrorUrlTemplates,
    this.onNetworkResult,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(milliseconds: 4500),
                receiveTimeout: const Duration(seconds: 6),
                responseType: ResponseType.bytes,
                headers: const {
                  'User-Agent': AppConstants.osmUserAgent,
                  'Accept': 'image/png,image/jpeg,image/webp,image/*;q=0.9',
                },
              ),
            ),
        _rootDirOverride = rootDirOverride;

  final String siteId;
  final Dio _dio;
  final Directory? _rootDirOverride;
  final List<String> fallbackUrlTemplates;
  final ValueChanged<bool>? onNetworkResult;

  static const List<String> _subdomains = <String>['a', 'b', 'c'];
  // Shared across map instances so once a slow/blocked mirror fails on a mobile ISP,
  // every subsequent tile immediately leads with the healthy mirror.
  static int _stickyMirrorIndex = 0;

  @visibleForTesting
  static void resetStickyMirrorForTest() {
    _stickyMirrorIndex = 0;
  }

  static Future<Directory> resolveDocsDir(Directory? override) async {
    if (override != null) return override;
    return getApplicationDocumentsDirectory();
  }

  /// Computes relative `{z}/{x}/{y}.png` path under a tile directory.
  static String relativeTilePath(TileCoordinates coords) {
    return p.join('${coords.z}', '${coords.x}', '${coords.y}.png');
  }

  /// Expands `{z}`, `{x}`, `{y}`, `{s}` placeholders for a mirror template.
  static String formatTileUrl(String template, TileCoordinates coords) {
    final idx = ((coords.x + coords.y).abs()) % _subdomains.length;
    return template
        .replaceAll('{z}', '${coords.z}')
        .replaceAll('{x}', '${coords.x}')
        .replaceAll('{y}', '${coords.y}')
        .replaceAll('{s}', _subdomains[idx]);
  }

  /// Validates that network payload looks like a real raster image (not HTML/empty).
  static bool _isValidRasterImage(List<int> bytes) {
    if (bytes.length <= kTransparentTileBytes.length) return false;
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];
    final b3 = bytes[3];
    // PNG magic: 89 50 4E 47
    if (b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47) return true;
    // JPEG magic: FF D8 FF
    if (b0 == 0xFF && b1 == 0xD8 && b2 == 0xFF) return true;
    // WebP magic: RIFF....WEBP
    if (bytes.length > 12 &&
        b0 == 0x52 &&
        b1 == 0x49 &&
        b2 == 0x46 &&
        b3 == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    return false;
  }

  /// Resolves real bytes from offline pack, disk cache, or live mirrors.
  /// Returns `null` when unavailable so `flutter_map` can track/evict failed tiles.
  Future<Uint8List?> _resolveTileBytesOrNull(
    TileCoordinates coordinates,
    String url,
  ) async {
    final docsDir = await resolveDocsDir(_rootDirOverride);
    final rel = relativeTilePath(coordinates);

    // 1. Offline pack tile first (extracted by PackManager).
    try {
      final packFile = File(p.join(docsDir.path, 'packs', siteId, 'tiles', rel));
      if (await packFile.exists()) {
        final bytes = await packFile.readAsBytes();
        if (bytes.isNotEmpty) {
          onNetworkResult?.call(true);
          return bytes;
        }
      }
    } catch (_) {}

    // 2. Previously cached OSM tile on disk.
    final cacheFile = File(p.join(docsDir.path, 'tile_cache', rel));
    try {
      if (await cacheFile.exists()) {
        final bytes = await cacheFile.readAsBytes();
        if (bytes.isNotEmpty && !listEquals(bytes, kTransparentTileBytes)) {
          onNetworkResult?.call(true);
          return bytes;
        }
      }
    } catch (_) {}

    // 3. Network tile fetch starting from last known healthy mirror, persisted atomically.
    final mirrorUrls = fallbackUrlTemplates
        .map((t) => formatTileUrl(t, coordinates))
        .toList(growable: false);
    final orderedMirrors = <String>[];
    if (mirrorUrls.isNotEmpty) {
      final startIdx = _stickyMirrorIndex % mirrorUrls.length;
      for (var offset = 0; offset < mirrorUrls.length; offset++) {
        orderedMirrors.add(mirrorUrls[(startIdx + offset) % mirrorUrls.length]);
      }
    }
    if (url.isNotEmpty && !orderedMirrors.contains(url)) {
      orderedMirrors.add(url);
    }

    final seen = <String>{};
    for (final candidate in orderedMirrors) {
      if (!seen.add(candidate)) continue;
      try {
        final response = await _dio.get<List<int>>(candidate);
        if (response.statusCode == 200 && response.data != null) {
          final bytes = Uint8List.fromList(response.data!);
          if (_isValidRasterImage(bytes)) {
            final idx = mirrorUrls.indexOf(candidate);
            if (idx >= 0) {
              _stickyMirrorIndex = idx;
            }
            try {
              await cacheFile.parent.create(recursive: true);
              final tmp = File('${cacheFile.path}.tmp');
              await tmp.writeAsBytes(bytes, flush: true);
              await tmp.rename(cacheFile.path);
            } catch (_) {
              // Cache write error should never hide a valid fetched tile.
            }
            onNetworkResult?.call(true);
            return bytes;
          }
        }
      } catch (_) {
        // Try next mirror cleanly.
      }
    }

    onNetworkResult?.call(false);
    return null;
  }

  /// Loads tile bytes using priority: pack tiles -> disk cache -> network -> transparent fallback.
  Future<Uint8List> loadTileBytes(
    TileCoordinates coordinates,
    String url,
  ) async {
    try {
      final resolved = await _resolveTileBytesOrNull(coordinates, url);
      if (resolved != null) return resolved;
    } catch (_) {}
    return kTransparentTileBytes;
  }

  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) {
    final url = getTileUrl(coordinates, options);
    return _CachedOsmTileImage(
      provider: this,
      url: url,
      coordinates: coordinates,
    );
  }
}

@immutable
class _CachedOsmTileImage extends ImageProvider<_CachedOsmTileImage> {
  const _CachedOsmTileImage({
    required this.provider,
    required this.url,
    required this.coordinates,
  });

  final NakshaTileProvider provider;
  final String url;
  final TileCoordinates coordinates;

  @override
  Future<_CachedOsmTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_CachedOsmTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _CachedOsmTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
    );
  }

  Future<ui.Codec> _loadAsync(
    _CachedOsmTileImage key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await provider._resolveTileBytesOrNull(coordinates, url);
    if (bytes == null) {
      throw StateError(
        'Tile unavailable for ${coordinates.z}/${coordinates.x}/${coordinates.y}',
      );
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _CachedOsmTileImage &&
        other.provider.siteId == provider.siteId &&
        other.url == url &&
        other.coordinates == coordinates;
  }

  @override
  int get hashCode => Object.hash(provider.siteId, url, coordinates);
}
