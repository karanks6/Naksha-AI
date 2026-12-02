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

/// Cache-first OSM tile provider checking:
/// 1. Installed offline site pack tiles (`packs/<siteId>/tiles/{z}/{x}/{y}.png`)
/// 2. Previously viewed on-disk cache (`tile_cache/{z}/{x}/{y}.png`)
/// 3. Network fetch with compliant OSM User-Agent, persisted to disk cache.
class NakshaTileProvider extends TileProvider {
  NakshaTileProvider({
    required this.siteId,
    Dio? dio,
    Directory? rootDirOverride,
  }) : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 6),
                receiveTimeout: const Duration(seconds: 8),
                responseType: ResponseType.bytes,
                headers: const {'User-Agent': AppConstants.osmUserAgent},
              ),
            ),
        _rootDirOverride = rootDirOverride;

  final String siteId;
  final Dio _dio;
  final Directory? _rootDirOverride;

  static Future<Directory> resolveDocsDir(Directory? override) async {
    if (override != null) return override;
    return getApplicationDocumentsDirectory();
  }

  /// Computes relative `{z}/{x}/{y}.png` path under a tile directory.
  static String relativeTilePath(TileCoordinates coords) {
    return p.join('${coords.z}', '${coords.x}', '${coords.y}.png');
  }

  /// Loads tile bytes using priority: pack tiles -> disk cache -> network -> transparent fallback.
  Future<Uint8List> loadTileBytes(
    TileCoordinates coordinates,
    String url,
  ) async {
    try {
      final docsDir = await resolveDocsDir(_rootDirOverride);
      final rel = relativeTilePath(coordinates);

      // 1. Offline pack tile first (extracted by PackManager).
      final packFile = File(p.join(docsDir.path, 'packs', siteId, 'tiles', rel));
      if (await packFile.exists()) {
        final bytes = await packFile.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }

      // 2. Previously cached OSM tile on disk.
      final cacheFile = File(p.join(docsDir.path, 'tile_cache', rel));
      if (await cacheFile.exists()) {
        final bytes = await cacheFile.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }

      // 3. Network tile fetch with compliant User-Agent, persisted atomically.
      final response = await _dio.get<List<int>>(url);
      if (response.statusCode == 200 && response.data != null) {
        final bytes = Uint8List.fromList(response.data!);
        if (bytes.isNotEmpty) {
          await cacheFile.parent.create(recursive: true);
          final tmp = File('${cacheFile.path}.tmp');
          await tmp.writeAsBytes(bytes, flush: true);
          await tmp.rename(cacheFile.path);
          return bytes;
        }
      }
    } catch (_) {
      // Offline or uncached tile: return transparent tile cleanly instead of throwing.
    }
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
    final bytes = await provider.loadTileBytes(coordinates, url);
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
