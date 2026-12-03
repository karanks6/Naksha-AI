import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';

import '../core/constants.dart';
import '../data/models.dart';

/// Resolves a human-readable city and state for geographic coordinates.
typedef ReverseGeocodeCallback = Future<({String city, String state})> Function(
  double lat,
  double lng,
);

/// Discovers real nearby heritage sites, landmarks, temples, forts, museums,
/// and viewpoints around GPS coordinates using free Wikimedia & OpenStreetMap APIs,
/// and hydrates tapped sites with ordered stops and factual Q&A on demand.
class NearbyDiscoveryService {
  NearbyDiscoveryService({
    Dio? dio,
    ReverseGeocodeCallback? reverseGeocode,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 7),
                receiveTimeout: const Duration(seconds: 10),
                headers: const {
                  'User-Agent': AppConstants.osmUserAgent,
                  'Accept': 'application/json',
                },
              ),
            ),
        _reverseGeocode = reverseGeocode ?? _defaultReverseGeocode;

  final Dio _dio;
  final ReverseGeocodeCallback _reverseGeocode;

  static const String _wikiApiUrl = 'https://en.wikipedia.org/w/api.php';
  static const List<String> _overpassEndpoints = <String>[
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
  ];

  static Future<({String city, String state})> _defaultReverseGeocode(
    double lat,
    double lng,
  ) async {
    try {
      final placemarks = await Geocoding()
          .placemarkFromCoordinates(lat, lng)
          .timeout(const Duration(seconds: 3));
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final locality = p.locality?.trim() ?? '';
        final subAdmin = p.subAdministrativeArea?.trim() ?? '';
        final admin = p.administrativeArea?.trim() ?? '';
        final city = locality.isNotEmpty ? locality : subAdmin;
        return (city: city, state: admin);
      }
    } catch (_) {
      // Safe fallback when geocoder is offline or unavailable on device/test.
    }
    return (city: 'Nearby', state: 'Live Discovery');
  }

  /// Discovers nearby landmarks around ([lat], [lng]), merging Wikipedia
  /// geosearch + opportunistic Overpass POIs and deduplicating against [knownSites].
  Future<List<Site>> discoverNearby({
    required double lat,
    required double lng,
    String languageCode = 'en',
    int radiusM = 10000,
    int limit = 24,
    List<Site> knownSites = const <Site>[],
  }) async {
    final areaFuture = _reverseGeocode(lat, lng);
    final wikiFuture = _fetchWikipediaGeosearch(
      lat: lat,
      lng: lng,
      radiusM: radiusM.clamp(500, 10000),
      limit: math.min(limit * 2, 40),
      languageCode: languageCode,
    );
    final overpassFuture = _fetchOverpassNearby(
      lat: lat,
      lng: lng,
      radiusM: math.min(radiusM, 4500),
    );

    final results = await Future.wait([wikiFuture, overpassFuture]);
    final wikiCandidates = results[0];
    final overpassCandidates = results[1];
    final area = await areaFuture;

    final merged = <_DiscoveredCandidate>[...wikiCandidates];
    for (final osm in overpassCandidates) {
      final alreadyInWiki = merged.any(
        (w) =>
            haversineMeters(w.lat, w.lng, osm.lat, osm.lng) < 140 ||
            _similarTitles(w.titleEn, osm.titleEn),
      );
      if (!alreadyInWiki) {
        merged.add(osm);
      }
    }

    // Filter out non-visitable administrative / corporate / political entries.
    var visitable = merged
        .where((c) => !_isNonVisitableArticle(c.titleEn, c.description))
        .toList();

    // Small-town / sparse-GPS fallback: search Wikipedia for landmarks by city.
    if (visitable.length < 5 &&
        area.city.trim().isNotEmpty &&
        area.city.toLowerCase() != 'nearby') {
      final cityCandidates = await _fetchWikipediaCityLandmarks(
        city: area.city,
        state: area.state,
        lat: lat,
        lng: lng,
        languageCode: languageCode,
      );
      for (final candidate in cityCandidates) {
        if (_isNonVisitableArticle(candidate.titleEn, candidate.description)) {
          continue;
        }
        final alreadyPresent = visitable.any(
          (w) =>
              haversineMeters(w.lat, w.lng, candidate.lat, candidate.lng) < 140 ||
              _similarTitles(w.titleEn, candidate.titleEn),
        );
        if (!alreadyPresent) {
          visitable.add(candidate);
        }
      }
    }

    // Sort by distance from live GPS position.
    visitable.sort((a, b) {
      final dA = haversineMeters(lat, lng, a.lat, a.lng);
      final dB = haversineMeters(lat, lng, b.lat, b.lng);
      return dA.compareTo(dB);
    });

    final selectedCandidates = <_DiscoveredCandidate>[];
    for (final item in visitable) {
      if (selectedCandidates.length >= limit) break;
      final duplicatesKnown = knownSites.any((existing) {
        final dist = haversineMeters(
          existing.lat,
          existing.lng,
          item.lat,
          item.lng,
        );
        return dist < 160 &&
            _similarTitles(existing.nameFor('en'), item.titleEn);
      });
      if (duplicatesKnown) continue;
      selectedCandidates.add(item);
    }

    // Batch-resolve Wikipedia pageimages thumbnails for any Overpass / un-imaged items.
    final missingThumbTitles = selectedCandidates
        .where((c) => (c.thumbnailUrl == null || c.thumbnailUrl!.isEmpty))
        .map((c) => c.titleEn)
        .take(20)
        .toList(growable: false);
    final batchThumbs = missingThumbTitles.isEmpty
        ? const <String, String>{}
        : await _resolveBatchThumbnails(missingThumbTitles);

    final sites = <Site>[
      for (final item in selectedCandidates)
        _candidateToSummarySite(
          item.thumbnailUrl != null && item.thumbnailUrl!.isNotEmpty
              ? item
              : _DiscoveredCandidate(
                  titleEn: item.titleEn,
                  localizedTitle: item.localizedTitle,
                  lat: item.lat,
                  lng: item.lng,
                  description: item.description,
                  extract: item.extract,
                  thumbnailUrl: batchThumbs[item.titleEn] ?? item.thumbnailUrl,
                  timings: item.timings,
                  wikiUrl: item.wikiUrl,
                  type: item.type,
                ),
          defaultCity: area.city,
          defaultState: area.state,
          languageCode: languageCode,
        ),
    ];

    return sites;
  }

  /// Hydrates a discovered site with full summary, ordered stops, and Q&A.
  Future<Site> hydrateSite(
    Site site, {
    String languageCode = 'en',
  }) async {
    if (site.pois.isNotEmpty) return site;

    final titleEn = site.nameFor('en');
    final extractFuture = _fetchFullWikipediaArticle(
      titleEn: titleEn,
      languageCode: languageCode,
    );
    final microStopsFuture = _fetchWikipediaGeosearch(
      lat: site.lat,
      lng: site.lng,
      radiusM: 450,
      limit: 12,
      languageCode: languageCode,
    );

    final article = await extractFuture;
    final microCandidates = await microStopsFuture;

    final rawSummary = (article?.extract ?? site.summaryFor('en')).trim();
    final fullExtract = rawSummary.isNotEmpty
        ? rawSummary
        : '${site.nameFor('en')} in ${site.city.isNotEmpty ? site.city : "this area"}.';

    final cleanSentences = _splitIntoCleanSentences(fullExtract);
    final introText = cleanSentences.take(3).join(' ').trim();
    final historySentences = cleanSentences.skip(3).take(4).toList();
    final highlightSentences = cleanSentences.skip(7).take(4).toList();

    final resolvedThumb =
        (article?.thumbnailUrl?.isNotEmpty ?? false) ? article!.thumbnailUrl! : site.thumbnail;
    final localizedNames = <String, String>{
      ...site.name,
      if (article?.localizedTitle != null && article!.localizedTitle!.isNotEmpty)
        languageCode: article.localizedTitle!,
    };

    final pois = <Poi>[];

    // Stop 1: Main overview at the landmark's primary pin.
    pois.add(
      Poi(
        id: '${site.id}-stop-1',
        siteId: site.id,
        order: 1,
        name: {
          'en': titleEn,
          if (localizedNames[languageCode] != null)
            languageCode: localizedNames[languageCode]!,
        },
        lat: site.lat,
        lng: site.lng,
        triggerRadiusM: 35,
        durationSec: 55,
        shortFact: {
          'en': introText.isNotEmpty ? introText : titleEn,
        },
        facts: {
          if (site.timings.isNotEmpty) 'timings': site.timings,
          if (article?.description.isNotEmpty ?? false)
            'style': article!.description,
        },
        images: [
          if (resolvedThumb.isNotEmpty)
            AttributedImage(
              file: resolvedThumb,
              attribution: site.imageAttribution.isNotEmpty
                  ? site.imageAttribution
                  : 'Wikimedia Commons',
            ),
        ],
        segments: _sentencesToSegments(
          poiId: '${site.id}-stop-1',
          sentences: cleanSentences.isNotEmpty
              ? cleanSentences.take(3).toList()
              : <String>[introText],
        ),
      ),
    );

    // Sub-landmarks found directly inside a 450m walking radius become real map pins.
    final addedMicro = <_DiscoveredCandidate>[];
    for (final sub in microCandidates) {
      if (_isNonVisitableArticle(sub.titleEn, sub.description)) continue;
      if (_similarTitles(sub.titleEn, titleEn)) continue;
      final dist = haversineMeters(site.lat, site.lng, sub.lat, sub.lng);
      if (dist < 25 || dist > 450) continue;
      addedMicro.add(sub);
      if (addedMicro.length >= 3) break;
    }

    if (historySentences.isNotEmpty) {
      pois.add(
        Poi(
          id: '${site.id}-stop-${pois.length + 1}',
          siteId: site.id,
          order: pois.length + 1,
          name: const {'en': 'History & Background'},
          lat: site.lat + 0.00018,
          lng: site.lng + 0.00018,
          triggerRadiusM: 30,
          durationSec: 60,
          shortFact: {'en': historySentences.first},
          segments: _sentencesToSegments(
            poiId: '${site.id}-stop-${pois.length + 1}',
            sentences: historySentences,
          ),
        ),
      );
    }

    if (highlightSentences.isNotEmpty) {
      pois.add(
        Poi(
          id: '${site.id}-stop-${pois.length + 1}',
          siteId: site.id,
          order: pois.length + 1,
          name: const {'en': 'Architecture & Notable Details'},
          lat: site.lat - 0.00018,
          lng: site.lng + 0.00016,
          triggerRadiusM: 30,
          durationSec: 55,
          shortFact: {'en': highlightSentences.first},
          segments: _sentencesToSegments(
            poiId: '${site.id}-stop-${pois.length + 1}',
            sentences: highlightSentences,
          ),
        ),
      );
    }

    for (final sub in addedMicro) {
      final order = pois.length + 1;
      final subSentences = _splitIntoCleanSentences(
        sub.extract.isNotEmpty ? sub.extract : sub.description,
      );
      final summaryLine = subSentences.isNotEmpty
          ? subSentences.first
          : sub.titleEn;
      pois.add(
        Poi(
          id: '${site.id}-stop-$order',
          siteId: site.id,
          order: order,
          name: {
            'en': sub.titleEn,
            if (sub.localizedTitle != null && sub.localizedTitle!.isNotEmpty)
              languageCode: sub.localizedTitle!,
          },
          lat: sub.lat,
          lng: sub.lng,
          triggerRadiusM: 30,
          durationSec: 45,
          shortFact: {'en': summaryLine},
          images: [
            if (sub.thumbnailUrl != null && sub.thumbnailUrl!.isNotEmpty)
              AttributedImage(
                file: sub.thumbnailUrl!,
                attribution: 'Wikimedia Commons',
              ),
          ],
          segments: _sentencesToSegments(
            poiId: '${site.id}-stop-$order',
            sentences: subSentences.isNotEmpty ? subSentences : <String>[summaryLine],
          ),
        ),
      );
    }

    final qaEntries = <QaEntry>[
      QaEntry(
        id: '${site.id}-qa-about',
        siteId: site.id,
        intents: const [
          'what is this',
          'tell me about',
          'history',
          'who built',
          'when was it built',
          'how old',
          'story',
        ],
        answer: {
          'en': introText.isNotEmpty
              ? '$introText${historySentences.isNotEmpty ? " ${historySentences.first}" : ""}'
              : fullExtract,
        },
        source: 'Wikipedia ($titleEn)',
      ),
      if (site.timings.isNotEmpty)
        QaEntry(
          id: '${site.id}-qa-timings',
          siteId: site.id,
          intents: const ['timings', 'hours', 'open', 'close', 'entry fee'],
          answer: {
            'en': 'Reported OpenStreetMap visiting hours for $titleEn: ${site.timings}.',
          },
          source: 'OpenStreetMap ($titleEn)',
        ),
      if (highlightSentences.isNotEmpty)
        QaEntry(
          id: '${site.id}-qa-architecture',
          siteId: site.id,
          intents: const ['architecture', 'style', 'highlight', 'special', 'built'],
          answer: {'en': highlightSentences.take(2).join(' ')},
          source: 'Wikipedia ($titleEn)',
        ),
    ];

    final sourceUrl = article?.wikiUrl ??
        (site.sources.isNotEmpty
            ? site.sources.first
            : 'https://en.wikipedia.org/wiki/${Uri.encodeComponent(titleEn.replaceAll(' ', '_'))}');

    return Site(
      id: site.id,
      name: localizedNames,
      city: site.city,
      state: site.state,
      lat: site.lat,
      lng: site.lng,
      radiusM: site.radiusM,
      type: site.type,
      unesco: site.unesco ||
          fullExtract.toLowerCase().contains('unesco world heritage'),
      timings: site.timings,
      entryFeeInr: site.entryFeeInr,
      bestTimeToVisit: site.bestTimeToVisit,
      durationMin: math.max(25, pois.length * 12),
      summary: {'en': introText.isNotEmpty ? introText : fullExtract},
      thumbnail: resolvedThumb,
      imageAttribution: resolvedThumb.isNotEmpty
          ? (site.imageAttribution.isNotEmpty
                ? site.imageAttribution
                : 'Wikimedia Commons ($titleEn)')
          : '',
      sources: <String>{...site.sources, sourceUrl}.toList(growable: false),
      packVersion: site.packVersion,
      installed: site.installed,
      pois: pois,
      qa: qaEntries,
    );
  }

  Future<List<_DiscoveredCandidate>> _fetchWikipediaGeosearch({
    required double lat,
    required double lng,
    required int radiusM,
    required int limit,
    required String languageCode,
  }) async {
    try {
      final includeLangLinks =
          languageCode.isNotEmpty && languageCode != 'en';
      final response = await _dio.get<dynamic>(
        _wikiApiUrl,
        queryParameters: <String, dynamic>{
          'action': 'query',
          'generator': 'geosearch',
          'ggscoord': '$lat|$lng',
          'ggsradius': '$radiusM',
          'ggslimit': '$limit',
          'prop': includeLangLinks
              ? 'coordinates|pageimages|description|extracts|info|langlinks'
              : 'coordinates|pageimages|description|extracts|info',
          'pithumbsize': '500',
          'exintro': '1',
          'explaintext': '1',
          'exsentences': '3',
          'exlimit': '20',
          'inprop': 'url',
          if (includeLangLinks) ...{'lllang': languageCode, 'lllimit': '40'},
          'format': 'json',
        },
      );
      return _parseWikiPagesResponse(response.data);
    } catch (_) {
      return const [];
    }
  }

  /// Fallback landmark search by city/town name when GPS geosearch is sparse.
  Future<List<_DiscoveredCandidate>> _fetchWikipediaCityLandmarks({
    required String city,
    required String state,
    required double lat,
    required double lng,
    required String languageCode,
  }) async {
    try {
      final includeLangLinks =
          languageCode.isNotEmpty && languageCode != 'en';
      final response = await _dio.get<dynamic>(
        _wikiApiUrl,
        queryParameters: <String, dynamic>{
          'action': 'query',
          'generator': 'search',
          'gsrsearch': '$city $state temple fort monument palace museum',
          'gsrlimit': '12',
          'prop': includeLangLinks
              ? 'coordinates|pageimages|description|extracts|info|langlinks'
              : 'coordinates|pageimages|description|extracts|info',
          'pithumbsize': '500',
          'exintro': '1',
          'explaintext': '1',
          'exsentences': '3',
          'exlimit': '12',
          'inprop': 'url',
          if (includeLangLinks) ...{'lllang': languageCode, 'lllimit': '20'},
          'format': 'json',
        },
      );
      final parsed = _parseWikiPagesResponse(response.data);
      return parsed
          .where((c) => haversineMeters(lat, lng, c.lat, c.lng) <= 35000)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Resolves Wikimedia `pageimages` thumbnails in a single batch query for
  /// OpenStreetMap / Overpass landmarks that lack an image URL.
  Future<Map<String, String>> _resolveBatchThumbnails(
    List<String> titles,
  ) async {
    if (titles.isEmpty) return const <String, String>{};
    try {
      final response = await _dio.get<dynamic>(
        _wikiApiUrl,
        queryParameters: <String, dynamic>{
          'action': 'query',
          'titles': titles.take(20).join('|'),
          'prop': 'pageimages',
          'pithumbsize': '500',
          'redirects': '1',
          'format': 'json',
        },
      );
      final data = _decodeJsonMap(response.data);
      final query = data['query'];
      if (query is! Map<String, dynamic>) return const <String, String>{};

      // Map normalized / redirected titles back to the requested title.
      final aliasToRequested = <String, String>{
        for (final t in titles) t: t,
      };
      final redirects = query['redirects'];
      if (redirects is List) {
        for (final r in redirects) {
          if (r is Map<String, dynamic>) {
            final from = r['from']?.toString();
            final to = r['to']?.toString();
            if (from != null && to != null && aliasToRequested.containsKey(from)) {
              aliasToRequested[to] = aliasToRequested[from]!;
            }
          }
        }
      }

      final pages = query['pages'];
      if (pages is! Map<String, dynamic>) return const <String, String>{};
      final result = <String, String>{};
      for (final rawPage in pages.values) {
        if (rawPage is! Map<String, dynamic>) continue;
        final pageTitle = rawPage['title']?.toString().trim() ?? '';
        final thumb = rawPage['thumbnail'];
        final source = thumb is Map<String, dynamic>
            ? thumb['source']?.toString().trim() ?? ''
            : '';
        if (pageTitle.isNotEmpty && source.isNotEmpty) {
          final requested = aliasToRequested[pageTitle] ?? pageTitle;
          result[requested] = source;
        }
      }
      return result;
    } catch (_) {
      return const <String, String>{};
    }
  }

  List<_DiscoveredCandidate> _parseWikiPagesResponse(dynamic rawResponse) {
    final data = _decodeJsonMap(rawResponse);
    final query = data['query'];
    if (query is! Map<String, dynamic>) return const [];
    final pages = query['pages'];
    if (pages is! Map<String, dynamic>) return const [];

    final parsed = <_DiscoveredCandidate>[];
    for (final rawPage in pages.values) {
      if (rawPage is! Map<String, dynamic>) continue;
      final title = rawPage['title']?.toString().trim() ?? '';
      final coords = rawPage['coordinates'];
      if (title.isEmpty || coords is! List || coords.isEmpty) continue;
      final firstCoord = coords.first;
      if (firstCoord is! Map<String, dynamic>) continue;
      final pLat = (firstCoord['lat'] as num?)?.toDouble();
      final pLng = (firstCoord['lon'] as num?)?.toDouble();
      if (pLat == null || pLng == null) continue;

      final description = rawPage['description']?.toString().trim() ?? '';
      final extract = rawPage['extract']?.toString().trim() ?? '';
      final fullUrl = rawPage['fullurl']?.toString().trim() ?? '';
      String? thumbUrl;
      final thumb = rawPage['thumbnail'];
      if (thumb is Map<String, dynamic>) {
        thumbUrl = thumb['source']?.toString().trim();
      }
      String? localizedTitle;
      final langlinks = rawPage['langlinks'];
      if (langlinks is List && langlinks.isNotEmpty) {
        final firstLink = langlinks.first;
        if (firstLink is Map<String, dynamic>) {
          localizedTitle = firstLink['*']?.toString().trim();
        }
      }

      parsed.add(
        _DiscoveredCandidate(
          titleEn: title,
          localizedTitle: localizedTitle,
          lat: pLat,
          lng: pLng,
          description: description,
          extract: extract,
          thumbnailUrl: thumbUrl,
          wikiUrl: fullUrl,
          type: _inferSiteType(title, description, extract),
        ),
      );
    }
    return parsed;
  }

  Future<List<_DiscoveredCandidate>> _fetchOverpassNearby({
    required double lat,
    required double lng,
    required int radiusM,
  }) async {
    final query = '''
[out:json][timeout:5];
(
  node(around:$radiusM,$lat,$lng)["historic"];
  way(around:$radiusM,$lat,$lng)["historic"];
  node(around:$radiusM,$lat,$lng)["tourism"~"attraction|museum|viewpoint|gallery"];
  way(around:$radiusM,$lat,$lng)["tourism"~"attraction|museum|viewpoint|gallery"];
  node(around:$radiusM,$lat,$lng)["heritage"];
);
out center 25;
''';

    for (final endpoint in _overpassEndpoints) {
      try {
        final response = await _dio.post<dynamic>(
          endpoint,
          data: {'data': query},
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            sendTimeout: const Duration(seconds: 4),
            receiveTimeout: const Duration(seconds: 6),
          ),
        );
        final data = _decodeJsonMap(response.data);
        final elements = data['elements'];
        if (elements is! List) continue;

        final parsed = <_DiscoveredCandidate>[];
        for (final raw in elements) {
          if (raw is! Map<String, dynamic>) continue;
          final tags = raw['tags'];
          if (tags is! Map<String, dynamic>) continue;
          final nameEn =
              (tags['name:en'] ?? tags['name'])?.toString().trim() ?? '';
          if (nameEn.isEmpty) continue;

          double? pLat = (raw['lat'] as num?)?.toDouble();
          double? pLng = (raw['lon'] as num?)?.toDouble();
          if (pLat == null || pLng == null) {
            final center = raw['center'];
            if (center is Map<String, dynamic>) {
              pLat = (center['lat'] as num?)?.toDouble();
              pLng = (center['lon'] as num?)?.toDouble();
            }
          }
          if (pLat == null || pLng == null) continue;

          final historic = tags['historic']?.toString() ?? '';
          final tourism = tags['tourism']?.toString() ?? '';
          final amenity = tags['amenity']?.toString() ?? '';
          final timings = tags['opening_hours']?.toString().trim() ?? '';
          final descParts = [
            if (historic.isNotEmpty) historic.replaceAll('_', ' '),
            if (tourism.isNotEmpty) tourism.replaceAll('_', ' '),
            if (amenity == 'place_of_worship') 'place of worship',
          ];
          final description = descParts.isNotEmpty
              ? descParts.join(' · ')
              : 'Notable local landmark';

          final rawOsmImage = tags['image']?.toString().trim() ?? '';
          final osmImage = rawOsmImage.startsWith('http://') ||
                  rawOsmImage.startsWith('https://')
              ? rawOsmImage
              : null;

          parsed.add(
            _DiscoveredCandidate(
              titleEn: nameEn,
              lat: pLat,
              lng: pLng,
              description: description,
              extract: tags['description']?.toString().trim() ?? '',
              thumbnailUrl: osmImage,
              timings: timings,
              wikiUrl: tags['wikipedia'] != null
                  ? 'https://en.wikipedia.org/wiki/${tags['wikipedia'].toString().replaceFirst('en:', '')}'
                  : '',
              type: _inferSiteType(nameEn, description, ''),
            ),
          );
        }
        return parsed;
      } catch (_) {
        // Try next Overpass mirror cleanly.
      }
    }
    return const [];
  }

  Future<_WikiArticleDetail?> _fetchFullWikipediaArticle({
    required String titleEn,
    required String languageCode,
  }) async {
    try {
      final includeLangLinks =
          languageCode.isNotEmpty && languageCode != 'en';
      final response = await _dio.get<dynamic>(
        _wikiApiUrl,
        queryParameters: <String, dynamic>{
          'action': 'query',
          'titles': titleEn,
          'prop': includeLangLinks
              ? 'extracts|pageimages|description|info|langlinks'
              : 'extracts|pageimages|description|info',
          'explaintext': '1',
          'exchars': '2200',
          'pithumbsize': '800',
          'inprop': 'url',
          if (includeLangLinks) 'lllang': languageCode,
          'redirects': '1',
          'format': 'json',
        },
      );
      final data = _decodeJsonMap(response.data);
      final query = data['query'];
      if (query is! Map<String, dynamic>) return null;
      final pages = query['pages'];
      if (pages is! Map<String, dynamic> || pages.isEmpty) return null;
      final firstPage = pages.values.first;
      if (firstPage is! Map<String, dynamic>) return null;

      String? thumbUrl;
      final thumb = firstPage['thumbnail'];
      if (thumb is Map<String, dynamic>) {
        thumbUrl = thumb['source']?.toString().trim();
      }
      String? localizedTitle;
      final langlinks = firstPage['langlinks'];
      if (langlinks is List && langlinks.isNotEmpty) {
        final firstLink = langlinks.first;
        if (firstLink is Map<String, dynamic>) {
          localizedTitle = firstLink['*']?.toString().trim();
        }
      }

      return _WikiArticleDetail(
        extract: firstPage['extract']?.toString().trim() ?? '',
        description: firstPage['description']?.toString().trim() ?? '',
        thumbnailUrl: thumbUrl,
        wikiUrl: firstPage['fullurl']?.toString().trim(),
        localizedTitle: localizedTitle,
      );
    } catch (_) {
      return null;
    }
  }

  Site _candidateToSummarySite(
    _DiscoveredCandidate item, {
    required String defaultCity,
    required String defaultState,
    required String languageCode,
  }) {
    final safeDesc = _cleanNarrationText(
      item.extract.isNotEmpty ? item.extract : item.description,
    );
    final slug = _slugify(item.titleEn);
    final id = 'live-${slug.isEmpty ? "${item.lat.toStringAsFixed(3)}-${item.lng.toStringAsFixed(3)}" : slug}';

    return Site(
      id: id,
      name: {
        'en': item.titleEn,
        if (item.localizedTitle != null &&
            item.localizedTitle!.isNotEmpty &&
            languageCode != 'en')
          languageCode: item.localizedTitle!,
      },
      city: defaultCity.isNotEmpty ? defaultCity : 'Nearby',
      state: defaultState.isNotEmpty ? defaultState : 'India',
      lat: item.lat,
      lng: item.lng,
      radiusM: 500,
      type: item.type,
      unesco: '${item.description} ${item.extract}'
          .toLowerCase()
          .contains('unesco world heritage'),
      timings: item.timings,
      durationMin: 35,
      summary: {'en': safeDesc.isNotEmpty ? safeDesc : item.description},
      thumbnail: item.thumbnailUrl ?? '',
      imageAttribution: (item.thumbnailUrl?.isNotEmpty ?? false)
          ? 'Wikimedia Commons (${item.titleEn})'
          : '',
      sources: [
        if (item.wikiUrl.isNotEmpty) item.wikiUrl,
      ],
      packVersion: 1,
      installed: false,
    );
  }

  static Map<String, dynamic> _decodeJsonMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is String && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    return const <String, dynamic>{};
  }

  static bool _isNonVisitableArticle(String title, String description) {
    final text = '$title $description'.toLowerCase();
    const excludePatterns = <String>[
      'megacity',
      'union territory',
      'state in ',
      'state of india',
      'district of ',
      'district in ',
      'constituency',
      'vidhan sabha',
      'lok sabha',
      'constitutional body',
      'government agency',
      'municipal corporation',
      'political party',
      'railway division',
      'police station',
      'shopping mall',
      'private university',
    ];
    for (final p in excludePatterns) {
      if (text.contains(p)) return true;
    }
    return false;
  }

  static String _inferSiteType(
    String title,
    String description,
    String extract,
  ) {
    final text = '$title $description $extract'.toLowerCase();
    if (text.contains('temple') ||
        text.contains('mandir') ||
        text.contains('shrine') ||
        text.contains('masjid') ||
        text.contains('mosque') ||
        text.contains('church') ||
        text.contains('cathedral') ||
        text.contains('gurudwara') ||
        text.contains('dargah')) {
      return 'temple';
    }
    if (text.contains('fort') ||
        text.contains('qila') ||
        text.contains('citadel') ||
        text.contains('castle') ||
        text.contains('wada')) {
      return 'fort';
    }
    if (text.contains('museum') ||
        text.contains('gallery') ||
        text.contains('planetarium') ||
        text.contains('archive')) {
      return 'museum';
    }
    if (text.contains('park') ||
        text.contains('garden') ||
        text.contains('lake') ||
        text.contains('sanctuary') ||
        text.contains('zoo')) {
      return 'park';
    }
    if (text.contains('gate') ||
        text.contains('tomb') ||
        text.contains('memorial') ||
        text.contains('minar') ||
        text.contains('pillar') ||
        text.contains('monument') ||
        text.contains('statue') ||
        text.contains('stepwell') ||
        text.contains('baoli')) {
      return 'monument';
    }
    return 'heritage';
  }

  static String _cleanNarrationText(String text) {
    return text
        .replaceAll(RegExp(r'\[\d+\]'), '')
        .replaceAll('!', '.')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<String> _splitIntoCleanSentences(String extract) {
    final cleaned = _cleanNarrationText(extract);
    if (cleaned.isEmpty) return const [];
    final rawParts = cleaned.split(RegExp(r'(?<=[.।])\s+'));
    return rawParts
        .map((s) => s.trim())
        .where((s) => s.length >= 16)
        .toList(growable: false);
  }

  static List<Segment> _sentencesToSegments({
    required String poiId,
    required List<String> sentences,
  }) {
    final limited = sentences.take(4).toList(growable: false);
    return [
      for (var i = 0; i < limited.length; i++)
        Segment(
          id: 's${i + 1}',
          poiId: poiId,
          order: i + 1,
          text: {'en': _cleanNarrationText(limited[i])},
        ),
    ];
  }

  static String _slugify(String input) {
    final lower = input.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    final trimmed = lower.replaceAll(RegExp(r'^-+|-+$'), '');
    if (trimmed.length <= 56) return trimmed;
    return trimmed.substring(0, 56).replaceAll(RegExp(r'-+$'), '');
  }

  static bool _similarTitles(String a, String b) {
    final normA = _slugify(a);
    final normB = _slugify(b);
    if (normA.isEmpty || normB.isEmpty) return false;
    return normA == normB || normA.contains(normB) || normB.contains(normA);
  }

  /// Fast spherical distance in metres (no platform plugin required in unit tests).
  static double haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusM = 6371000.0;
    final dLat = _toRad(lat2 - lat1);
    final dLng = _toRad(lng2 - lng1);
    final radLat1 = _toRad(lat1);
    final radLat2 = _toRad(lat2);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(radLat1) *
            math.cos(radLat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusM * c;
  }

  static double _toRad(double deg) => deg * math.pi / 180.0;
}

class _DiscoveredCandidate {
  const _DiscoveredCandidate({
    required this.titleEn,
    this.localizedTitle,
    required this.lat,
    required this.lng,
    required this.description,
    required this.extract,
    this.thumbnailUrl,
    this.timings = '',
    this.wikiUrl = '',
    required this.type,
  });

  final String titleEn;
  final String? localizedTitle;
  final double lat;
  final double lng;
  final String description;
  final String extract;
  final String? thumbnailUrl;
  final String timings;
  final String wikiUrl;
  final String type;
}

class _WikiArticleDetail {
  const _WikiArticleDetail({
    required this.extract,
    required this.description,
    this.thumbnailUrl,
    this.wikiUrl,
    this.localizedTitle,
  });

  final String extract;
  final String description;
  final String? thumbnailUrl;
  final String? wikiUrl;
  final String? localizedTitle;
}

final nearbyDiscoveryServiceProvider = Provider<NearbyDiscoveryService>((ref) {
  return NearbyDiscoveryService();
});
