import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'constants.dart';

/// Displays a bundled asset (`assets/...`), disk-cached network photo (`http/https`),
/// local pack file, or Wikipedia-resolved fallback photo for a heritage place,
/// with smooth fade-in transition and calm architectural placeholder.
class SiteImage extends StatefulWidget {
  const SiteImage({
    super.key,
    required this.path,
    this.fallbackQuery,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = BorderRadius.zero,
    this.fallbackIcon = Icons.temple_hindu_outlined,
  });

  final String path;
  final String? fallbackQuery;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius borderRadius;
  final IconData fallbackIcon;

  /// Test hook to override HTTP client or documents directory without platform channels.
  @visibleForTesting
  static Dio? dioOverride;

  @visibleForTesting
  static Future<Directory> Function()? docsDirOverride;

  @visibleForTesting
  static void clearMemoryCacheForTest() {
    _memBytesCache.clear();
    _wikiResolvedUrlCache.clear();
    _cachedDocsDir = null;
  }

  static final Map<String, Uint8List> _memBytesCache = <String, Uint8List>{};
  static final Map<String, String> _wikiResolvedUrlCache = <String, String>{};
  static Directory? _cachedDocsDir;

  @override
  State<SiteImage> createState() => _SiteImageState();
}

class _SiteImageState extends State<SiteImage> {
  static Dio? _sharedDio;

  Uint8List? _networkBytes;
  bool _failedNetwork = false;

  static Dio get _effectiveDio {
    return SiteImage.dioOverride ??
        (_sharedDio ??= Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 7),
            receiveTimeout: const Duration(seconds: 10),
            headers: const {
              'User-Agent': AppConstants.osmUserAgent,
              'Accept': 'image/*,*/*;q=0.8',
            },
          ),
        ));
  }

  bool get _isWidgetTestHarness {
    if (SiteImage.dioOverride != null) return false;
    final bindingName = WidgetsBinding.instance.runtimeType.toString();
    return bindingName.contains('TestWidgetsFlutterBinding');
  }

  @override
  void initState() {
    super.initState();
    _scheduleLoadIfNeeded();
  }

  @override
  void didUpdateWidget(covariant SiteImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.fallbackQuery != widget.fallbackQuery) {
      _networkBytes = null;
      _failedNetwork = false;
      _scheduleLoadIfNeeded();
    }
  }

  void _scheduleLoadIfNeeded() {
    final path = widget.path.trim();
    final fallbackQ = widget.fallbackQuery?.trim() ?? '';

    if (path.startsWith('data:image/')) {
      return;
    }

    if (path.startsWith('http://') || path.startsWith('https://')) {
      final cached = SiteImage._memBytesCache[path];
      if (cached != null) {
        _networkBytes = cached;
        return;
      }
      if (!_isWidgetTestHarness) {
        _loadNetworkOrDisk(path, fallbackQuery: fallbackQ);
      }
      return;
    }

    if (path.isEmpty && fallbackQ.isNotEmpty && !_isWidgetTestHarness) {
      final knownUrl = SiteImage._wikiResolvedUrlCache[fallbackQ];
      if (knownUrl != null && knownUrl.isNotEmpty) {
        final cached = SiteImage._memBytesCache[knownUrl];
        if (cached != null) {
          _networkBytes = cached;
          return;
        }
        _loadNetworkOrDisk(knownUrl);
      } else if (knownUrl == null) {
        _resolveWikipediaAndLoad(fallbackQ);
      }
    }
  }

  Future<void> _resolveWikipediaAndLoad(String queryTitle) async {
    try {
      final resp = await _effectiveDio.get<dynamic>(
        'https://en.wikipedia.org/w/api.php',
        queryParameters: <String, dynamic>{
          'action': 'query',
          'titles': queryTitle,
          'prop': 'pageimages',
          'pithumbsize': '640',
          'redirects': '1',
          'format': 'json',
        },
      );
      final data = resp.data is Map<String, dynamic>
          ? resp.data as Map<String, dynamic>
          : jsonDecode(resp.data.toString()) as Map<String, dynamic>;
      final pages = (data['query'] as Map<String, dynamic>?)?['pages'];
      String resolvedUrl = '';
      if (pages is Map<String, dynamic>) {
        for (final entry in pages.values) {
          if (entry is Map<String, dynamic>) {
            final src =
                (entry['thumbnail'] as Map<String, dynamic>?)?['source']
                    ?.toString()
                    .trim() ??
                '';
            if (src.isNotEmpty) {
              resolvedUrl = src.split('?').first;
              break;
            }
          }
        }
      }
      SiteImage._wikiResolvedUrlCache[queryTitle] = resolvedUrl;
      if (resolvedUrl.isNotEmpty && mounted) {
        await _loadNetworkOrDisk(resolvedUrl);
      }
    } catch (_) {
      SiteImage._wikiResolvedUrlCache[queryTitle] = '';
    }
  }

  Future<void> _loadNetworkOrDisk(
    String url, {
    String fallbackQuery = '',
  }) async {
    final key = _hashKey(url);
    File? diskFile;
    try {
      final dir = SiteImage.docsDirOverride != null
          ? await SiteImage.docsDirOverride!()
          : (SiteImage._cachedDocsDir ??=
                await getApplicationDocumentsDirectory());
      diskFile = File(p.join(dir.path, 'image_cache', '$key.img'));
      if (diskFile.existsSync()) {
        final diskBytes = diskFile.readAsBytesSync();
        if (diskBytes.length > 64) {
          _rememberBytes(url, diskBytes);
          if (mounted) {
            setState(() => _networkBytes = diskBytes);
          }
          return;
        }
      }
    } catch (_) {}

    try {
      final resp = await _effectiveDio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      if (resp.statusCode == 200 && resp.data != null) {
        final bytes = Uint8List.fromList(resp.data!);
        if (bytes.length > 64) {
          _rememberBytes(url, bytes);
          if (diskFile != null) {
            try {
              diskFile.parent.createSync(recursive: true);
              final tmp = File('${diskFile.path}.tmp');
              tmp.writeAsBytesSync(bytes, flush: true);
              tmp.renameSync(diskFile.path);
            } catch (_) {}
          }
          if (mounted) {
            setState(() => _networkBytes = bytes);
          }
          return;
        }
      }
    } catch (_) {}

    if (fallbackQuery.isNotEmpty) {
      final cachedWiki = SiteImage._wikiResolvedUrlCache[fallbackQuery];
      if (cachedWiki == null) {
        await _resolveWikipediaAndLoad(fallbackQuery);
        return;
      }
    }

    if (mounted) {
      setState(() => _failedNetwork = true);
    }
  }

  static void _rememberBytes(String url, Uint8List bytes) {
    if (SiteImage._memBytesCache.length >= 60) {
      SiteImage._memBytesCache.remove(SiteImage._memBytesCache.keys.first);
    }
    SiteImage._memBytesCache[url] = bytes;
  }

  static Uint8List? _decodeDataUri(String dataUri) {
    final existing = SiteImage._memBytesCache[dataUri];
    if (existing != null) return existing;
    final comma = dataUri.indexOf(',');
    if (comma < 0 || comma + 1 >= dataUri.length) return null;
    try {
      final bytes = base64Decode(dataUri.substring(comma + 1));
      _rememberBytes(dataUri, bytes);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static String _hashKey(String input) {
    var hash = 0xcbf29ce484222325;
    const prime = 0x100000001b3;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final Widget fallback = Container(
      key: const ValueKey<String>('site-image-fallback'),
      width: widget.width,
      height: widget.height,
      color: theme.colorScheme.surfaceContainerLow,
      alignment: Alignment.center,
      child: Icon(
        widget.fallbackIcon,
        size: 34,
        color: theme.colorScheme.primary.withValues(alpha: 0.6),
      ),
    );

    final path = widget.path.trim();
    Widget child;

    if (path.startsWith('data:image/')) {
      final dataBytes = _decodeDataUri(path);
      if (dataBytes != null) {
        child = Image.memory(
          dataBytes,
          key: ValueKey<String>('data:${path.hashCode}'),
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallback,
        );
      } else {
        child = fallback;
      }
    } else if (path.startsWith('http://') || path.startsWith('https://')) {
      final bytes = _networkBytes;
      if (bytes != null) {
        child = Image.memory(
          bytes,
          key: ValueKey<String>('mem:$path'),
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => fallback,
        );
      } else if (_failedNetwork) {
        child = fallback;
      } else {
        child = fallback;
      }
    } else if (path.startsWith('assets/')) {
      child = Image.asset(
        path,
        key: ValueKey<String>('asset:$path'),
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) {
        child = Image.file(
          file,
          key: ValueKey<String>('file:$path'),
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          errorBuilder: (_, _, _) => fallback,
        );
      } else {
        child = fallback;
      }
    } else if (_networkBytes != null) {
      child = Image.memory(
        _networkBytes!,
        key: ValueKey<String>('wiki:${widget.fallbackQuery ?? ''}'),
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback,
      );
    } else {
      child = fallback;
    }

    final wrapped = disableAnimations
        ? child
        : AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOut,
            child: child,
          );

    if (widget.borderRadius == BorderRadius.zero) return wrapped;
    return ClipRRect(borderRadius: widget.borderRadius, child: wrapped);
  }
}
