import 'dart:convert';

/// Resolves a localized value from [map], preferring [languageCode] then English.
String resolveLocalized(
  Map<String, String> map,
  String languageCode, {
  String fallback = '',
}) {
  final exact = map[languageCode]?.trim();
  if (exact != null && exact.isNotEmpty) return exact;
  final en = map['en']?.trim();
  if (en != null && en.isNotEmpty) return en;
  for (final value in map.values) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return fallback;
}

Map<String, String> parseStringMap(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    final decoded = jsonDecode(raw);
    return parseStringMap(decoded);
  }
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
  }
  return const <String, String>{};
}

Map<String, int> parseIntMap(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return parseIntMap(jsonDecode(raw));
  }
  if (raw is Map) {
    return raw.map(
      (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
    );
  }
  return const <String, int>{};
}

List<String> parseStringList(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return parseStringList(jsonDecode(raw));
  }
  if (raw is List) {
    return raw.map((e) => e.toString()).toList(growable: false);
  }
  return const <String>[];
}

/// Image asset reference paired with mandatory license/author attribution.
class AttributedImage {
  const AttributedImage({
    required this.file,
    required this.attribution,
  });

  final String file;
  final String attribution;

  factory AttributedImage.fromJson(Map<String, dynamic> json) {
    return AttributedImage(
      file: json['file']?.toString() ?? '',
      attribution: json['attribution']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'file': file,
        'attribution': attribution,
      };
}

/// One spoken and captioned narration chunk (20–35 words target).
class Segment {
  const Segment({
    required this.id,
    required this.poiId,
    required this.order,
    required this.text,
    this.audio = const <String, String>{},
  });

  final String id;
  final String poiId;
  final int order;
  final Map<String, String> text;
  final Map<String, String> audio;

  String textFor(String languageCode) => resolveLocalized(text, languageCode);

  String? audioPathFor(String languageCode) {
    final path = audio[languageCode]?.trim();
    return (path != null && path.isNotEmpty) ? path : null;
  }

  factory Segment.fromJson(
    Map<String, dynamic> json, {
    required String poiId,
    required int order,
  }) {
    return Segment(
      id: json['id']?.toString() ?? 's$order',
      poiId: poiId,
      order: (json['order'] as num?)?.toInt() ?? order,
      text: parseStringMap(json['text']),
      audio: parseStringMap(json['audio']),
    );
  }

  factory Segment.fromDb(Map<String, Object?> row) {
    return Segment(
      id: row['id'] as String,
      poiId: row['poiId'] as String,
      order: (row['ord'] as num).toInt(),
      text: parseStringMap(row['textJson']),
      audio: parseStringMap(row['audioJson']),
    );
  }

  Map<String, Object?> toDb() => {
        'id': '$poiId::$id',
        'poiId': poiId,
        'ord': order,
        'textJson': jsonEncode(text),
        'audioJson': jsonEncode(audio),
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'order': order,
        'text': text,
        'audio': audio,
      };
}

/// Curated Q&A entry matched offline against voice/text intents (Section 12 S7).
class QaEntry {
  const QaEntry({
    required this.id,
    required this.siteId,
    this.poiId,
    required this.intents,
    required this.answer,
    this.source = 'Wikipedia',
  });

  final String id;
  final String siteId;
  final String? poiId;
  final List<String> intents;
  final Map<String, String> answer;
  final String source;

  String answerFor(String languageCode) => resolveLocalized(answer, languageCode);

  factory QaEntry.fromJson(
    Map<String, dynamic> json, {
    required String siteId,
    String? poiId,
    required String fallbackId,
  }) {
    return QaEntry(
      id: json['id']?.toString() ?? fallbackId,
      siteId: siteId,
      poiId: poiId ?? json['poiId']?.toString(),
      intents: parseStringList(json['intents']),
      answer: parseStringMap(json['answer']),
      source: json['source']?.toString() ?? 'Wikipedia',
    );
  }

  factory QaEntry.fromDb(Map<String, Object?> row) {
    return QaEntry(
      id: row['id'] as String,
      siteId: row['siteId'] as String,
      poiId: row['poiId'] as String?,
      intents: parseStringList(row['intentsJson']),
      answer: parseStringMap(row['answerJson']),
      source: (row['source'] as String?) ?? 'Wikipedia',
    );
  }

  Map<String, Object?> toDb() => {
        'id': id,
        'poiId': poiId,
        'siteId': siteId,
        'intentsJson': jsonEncode(intents),
        'answerJson': jsonEncode(answer),
        'source': source,
      };
}

/// Point of interest within a heritage site, in recommended walking order.
class Poi {
  const Poi({
    required this.id,
    required this.siteId,
    required this.order,
    required this.name,
    required this.lat,
    required this.lng,
    this.triggerRadiusM = 25.0,
    this.durationSec = 60,
    this.shortFact = const <String, String>{},
    this.facts = const <String, String>{},
    this.images = const <AttributedImage>[],
    this.segments = const <Segment>[],
    this.qa = const <QaEntry>[],
  });

  final String id;
  final String siteId;
  final int order;
  final Map<String, String> name;
  final double lat;
  final double lng;
  final double triggerRadiusM;
  final int durationSec;
  final Map<String, String> shortFact;
  final Map<String, String> facts;
  final List<AttributedImage> images;
  final List<Segment> segments;
  final List<QaEntry> qa;

  String nameFor(String languageCode) => resolveLocalized(name, languageCode);

  String shortFactFor(String languageCode) =>
      resolveLocalized(shortFact, languageCode);

  factory Poi.fromJson(
    Map<String, dynamic> json, {
    required String siteId,
  }) {
    final poiId = json['id']?.toString() ?? '';
    final rawSegments = (json['segments'] as List?) ?? const [];
    final rawQa = (json['qa'] as List?) ?? const [];
    final rawImages = (json['images'] as List?) ?? const [];

    return Poi(
      id: poiId,
      siteId: siteId,
      order: (json['order'] as num?)?.toInt() ?? 1,
      name: parseStringMap(json['name']),
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      triggerRadiusM: (json['triggerRadiusM'] as num?)?.toDouble() ?? 25.0,
      durationSec: (json['durationSec'] as num?)?.toInt() ?? 60,
      shortFact: parseStringMap(json['shortFact']),
      facts: parseStringMap(json['facts']),
      images: rawImages
          .whereType<Map<String, dynamic>>()
          .map(AttributedImage.fromJson)
          .toList(growable: false),
      segments: [
        for (var i = 0; i < rawSegments.length; i++)
          if (rawSegments[i] is Map<String, dynamic>)
            Segment.fromJson(
              rawSegments[i] as Map<String, dynamic>,
              poiId: poiId,
              order: i + 1,
            ),
      ],
      qa: [
        for (var i = 0; i < rawQa.length; i++)
          if (rawQa[i] is Map<String, dynamic>)
            QaEntry.fromJson(
              rawQa[i] as Map<String, dynamic>,
              siteId: siteId,
              poiId: poiId,
              fallbackId: '$poiId-qa-$i',
            ),
      ],
    );
  }

  factory Poi.fromDb(
    Map<String, Object?> row, {
    List<Segment> segments = const <Segment>[],
    List<QaEntry> qa = const <QaEntry>[],
  }) {
    final rawImages = row['imagesJson'] as String?;
    final parsedImages = (rawImages != null && rawImages.isNotEmpty)
        ? (jsonDecode(rawImages) as List)
            .whereType<Map<String, dynamic>>()
            .map(AttributedImage.fromJson)
            .toList(growable: false)
        : const <AttributedImage>[];

    return Poi(
      id: row['id'] as String,
      siteId: row['siteId'] as String,
      order: (row['ord'] as num).toInt(),
      name: parseStringMap(row['nameJson']),
      lat: (row['lat'] as num).toDouble(),
      lng: (row['lng'] as num).toDouble(),
      triggerRadiusM: (row['triggerRadiusM'] as num?)?.toDouble() ?? 25.0,
      durationSec: (row['durationSec'] as num?)?.toInt() ?? 60,
      shortFact: parseStringMap(row['shortFactJson']),
      facts: parseStringMap(row['factsJson']),
      images: parsedImages,
      segments: segments,
      qa: qa,
    );
  }

  Map<String, Object?> toDb() => {
        'id': id,
        'siteId': siteId,
        'ord': order,
        'nameJson': jsonEncode(name),
        'lat': lat,
        'lng': lng,
        'triggerRadiusM': triggerRadiusM,
        'durationSec': durationSec,
        'shortFactJson': jsonEncode(shortFact),
        'factsJson': jsonEncode(facts),
        'imagesJson': jsonEncode(images.map((e) => e.toJson()).toList()),
      };
}

/// Heritage site containing ordered POIs and site-level metadata (Section 11).
class Site {
  const Site({
    required this.id,
    required this.name,
    required this.city,
    required this.state,
    required this.lat,
    required this.lng,
    this.radiusM = 600.0,
    required this.type,
    this.unesco = false,
    this.timings = '',
    this.entryFeeInr = const <String, int>{'indian': 0, 'foreigner': 0},
    this.bestTimeToVisit = '',
    this.durationMin = 60,
    this.summary = const <String, String>{},
    this.thumbnail = '',
    this.imageAttribution = '',
    this.sources = const <String>[],
    this.packVersion = 1,
    this.installed = false,
    this.pois = const <Poi>[],
    this.qa = const <QaEntry>[],
  });

  final String id;
  final Map<String, String> name;
  final String city;
  final String state;
  final double lat;
  final double lng;
  final double radiusM;
  final String type;
  final bool unesco;
  final String timings;
  final Map<String, int> entryFeeInr;
  final String bestTimeToVisit;
  final int durationMin;
  final Map<String, String> summary;
  final String thumbnail;
  final String imageAttribution;
  final List<String> sources;
  final int packVersion;
  final bool installed;
  final List<Poi> pois;
  final List<QaEntry> qa;

  String nameFor(String languageCode) => resolveLocalized(name, languageCode);

  String summaryFor(String languageCode) =>
      resolveLocalized(summary, languageCode);

  factory Site.fromJson(
    Map<String, dynamic> json, {
    bool installed = false,
    int? packVersion,
  }) {
    final siteId = json['id']?.toString() ?? '';
    final rawPois = (json['pois'] as List?) ?? const [];
    final rawQa = (json['qa'] as List?) ?? const [];

    return Site(
      id: siteId,
      name: parseStringMap(json['name']),
      city: json['city']?.toString() ?? '',
      state: json['state']?.toString() ?? '',
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      radiusM: (json['radiusM'] as num?)?.toDouble() ?? 600.0,
      type: json['type']?.toString() ?? 'heritage-site',
      unesco: json['unesco'] == true,
      timings: json['timings']?.toString() ?? '',
      entryFeeInr: parseIntMap(json['entryFeeINR']),
      bestTimeToVisit: json['bestTimeToVisit']?.toString() ?? '',
      durationMin: (json['durationMin'] as num?)?.toInt() ?? 60,
      summary: parseStringMap(json['summary']),
      thumbnail: json['thumbnail']?.toString() ?? '',
      imageAttribution: json['imageAttribution']?.toString() ?? '',
      sources: parseStringList(json['sources']),
      packVersion: packVersion ?? (json['packVersion'] as num?)?.toInt() ?? 1,
      installed: installed,
      pois: rawPois
          .whereType<Map<String, dynamic>>()
          .map((p) => Poi.fromJson(p, siteId: siteId))
          .toList(growable: false),
      qa: [
        for (var i = 0; i < rawQa.length; i++)
          if (rawQa[i] is Map<String, dynamic>)
            QaEntry.fromJson(
              rawQa[i] as Map<String, dynamic>,
              siteId: siteId,
              fallbackId: '$siteId-qa-$i',
            ),
      ],
    );
  }

  factory Site.fromDb(
    Map<String, Object?> row, {
    List<Poi> pois = const <Poi>[],
    List<QaEntry> qa = const <QaEntry>[],
  }) {
    return Site(
      id: row['id'] as String,
      name: parseStringMap(row['nameJson']),
      city: row['city'] as String,
      state: row['state'] as String,
      lat: (row['lat'] as num).toDouble(),
      lng: (row['lng'] as num).toDouble(),
      radiusM: (row['radiusM'] as num?)?.toDouble() ?? 600.0,
      type: row['type'] as String,
      unesco: ((row['unesco'] as num?)?.toInt() ?? 0) == 1,
      timings: (row['timings'] as String?) ?? '',
      entryFeeInr: parseIntMap(row['feesJson']),
      bestTimeToVisit: (row['bestTimeToVisit'] as String?) ?? '',
      durationMin: (row['durationMin'] as num?)?.toInt() ?? 60,
      summary: parseStringMap(row['summaryJson']),
      thumbnail: (row['thumbnail'] as String?) ?? '',
      imageAttribution: (row['imageAttribution'] as String?) ?? '',
      sources: parseStringList(row['sourcesJson']),
      packVersion: (row['packVersion'] as num?)?.toInt() ?? 1,
      installed: ((row['installed'] as num?)?.toInt() ?? 0) == 1,
      pois: pois,
      qa: qa,
    );
  }

  Map<String, Object?> toDb() => {
        'id': id,
        'nameJson': jsonEncode(name),
        'city': city,
        'state': state,
        'lat': lat,
        'lng': lng,
        'radiusM': radiusM,
        'type': type,
        'unesco': unesco ? 1 : 0,
        'timings': timings,
        'feesJson': jsonEncode(entryFeeInr),
        'bestTimeToVisit': bestTimeToVisit,
        'durationMin': durationMin,
        'summaryJson': jsonEncode(summary),
        'thumbnail': thumbnail,
        'imageAttribution': imageAttribution,
        'sourcesJson': jsonEncode(sources),
        'packVersion': packVersion,
        'installed': installed ? 1 : 0,
      };

  /// All searchable strings across every language, city, and state.
  bool matchesQuery(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return true;
    if (city.toLowerCase().contains(normalized)) return true;
    if (state.toLowerCase().contains(normalized)) return true;
    if (type.toLowerCase().contains(normalized)) return true;
    return name.values.any((v) => v.toLowerCase().contains(normalized));
  }
}

/// Lifecycle state of an offline site pack.
enum PackStatus {
  bundled,
  downloaded,
  notDownloaded,
  updateAvailable;

  static PackStatus fromWire(String? value) {
    return switch (value) {
      'bundled' => PackStatus.bundled,
      'downloaded' => PackStatus.downloaded,
      'updateAvailable' || 'update_available' => PackStatus.updateAvailable,
      _ => PackStatus.notDownloaded,
    };
  }

  String get wire => switch (this) {
        PackStatus.bundled => 'bundled',
        PackStatus.downloaded => 'downloaded',
        PackStatus.notDownloaded => 'not_downloaded',
        PackStatus.updateAvailable => 'update_available',
      };

  bool get isAvailableOffline =>
      this == PackStatus.bundled ||
      this == PackStatus.downloaded ||
      this == PackStatus.updateAvailable;
}

/// Offline pack metadata persisted in SQLite `packs`.
class Pack {
  const Pack({
    required this.siteId,
    required this.version,
    required this.sizeMB,
    required this.languages,
    required this.status,
    this.downloadUrl,
  });

  final String siteId;
  final int version;
  final double sizeMB;
  final List<String> languages;
  final PackStatus status;
  final String? downloadUrl;

  factory Pack.fromDb(Map<String, Object?> row) {
    return Pack(
      siteId: row['siteId'] as String,
      version: (row['version'] as num).toInt(),
      sizeMB: (row['sizeMB'] as num).toDouble(),
      languages: parseStringList(row['languagesJson']),
      status: PackStatus.fromWire(row['status'] as String?),
      downloadUrl: row['downloadUrl'] as String?,
    );
  }

  Map<String, Object?> toDb() => {
        'siteId': siteId,
        'version': version,
        'sizeMB': sizeMB,
        'languagesJson': jsonEncode(languages),
        'status': status.wire,
        'downloadUrl': downloadUrl,
      };
}

/// Recorded tour visit session persisted incrementally in SQLite `visits`.
class Visit {
  const Visit({
    required this.id,
    required this.siteId,
    required this.startedAt,
    required this.poisVisited,
    required this.completed,
  });

  final String id;
  final String siteId;
  final DateTime startedAt;
  final List<String> poisVisited;
  final bool completed;

  factory Visit.fromDb(Map<String, Object?> row) {
    return Visit(
      id: row['id'] as String,
      siteId: row['siteId'] as String,
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        (row['startedAt'] as num).toInt(),
      ),
      poisVisited: parseStringList(row['poisVisitedJson']),
      completed: ((row['completed'] as num?)?.toInt() ?? 0) == 1,
    );
  }

  Map<String, Object?> toDb() => {
        'id': id,
        'siteId': siteId,
        'startedAt': startedAt.millisecondsSinceEpoch,
        'poisVisitedJson': jsonEncode(poisVisited),
        'completed': completed ? 1 : 0,
      };
}

/// Unmatched question logged strictly on-device for content improvement (S7).
class QaMiss {
  const QaMiss({
    required this.id,
    required this.siteId,
    this.poiId,
    required this.question,
    required this.language,
    required this.createdAt,
  });

  final String id;
  final String siteId;
  final String? poiId;
  final String question;
  final String language;
  final DateTime createdAt;

  factory QaMiss.fromDb(Map<String, Object?> row) {
    return QaMiss(
      id: row['id'] as String,
      siteId: row['siteId'] as String,
      poiId: row['poiId'] as String?,
      question: row['question'] as String,
      language: row['language'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (row['createdAt'] as num).toInt(),
      ),
    );
  }

  Map<String, Object?> toDb() => {
        'id': id,
        'siteId': siteId,
        'poiId': poiId,
        'question': question,
        'language': language,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };
}

/// Static catalogue entry (Section 9B) used to list sites and pack sizes.
class CatalogueSiteEntry {
  const CatalogueSiteEntry({
    required this.id,
    required this.name,
    required this.city,
    required this.state,
    required this.lat,
    required this.lng,
    required this.radiusM,
    required this.type,
    required this.unesco,
    required this.durationMin,
    required this.summary,
    required this.packVersion,
    required this.sizeMB,
    required this.downloadUrl,
    required this.languages,
    required this.thumbnail,
    required this.imageAttribution,
    this.bundled = false,
  });

  final String id;
  final Map<String, String> name;
  final String city;
  final String state;
  final double lat;
  final double lng;
  final double radiusM;
  final String type;
  final bool unesco;
  final int durationMin;
  final Map<String, String> summary;
  final int packVersion;
  final double sizeMB;
  final String downloadUrl;
  final List<String> languages;
  final String thumbnail;
  final String imageAttribution;
  final bool bundled;

  factory CatalogueSiteEntry.fromJson(Map<String, dynamic> json) {
    return CatalogueSiteEntry(
      id: json['id']?.toString() ?? '',
      name: parseStringMap(json['name']),
      city: json['city']?.toString() ?? '',
      state: json['state']?.toString() ?? '',
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      radiusM: (json['radiusM'] as num?)?.toDouble() ?? 600.0,
      type: json['type']?.toString() ?? 'heritage-site',
      unesco: json['unesco'] == true,
      durationMin: (json['durationMin'] as num?)?.toInt() ?? 60,
      summary: parseStringMap(json['summary']),
      packVersion: (json['packVersion'] as num?)?.toInt() ?? 1,
      sizeMB: (json['sizeMB'] as num?)?.toDouble() ?? 1.0,
      downloadUrl: json['downloadUrl']?.toString() ?? '',
      languages: parseStringList(json['languages']),
      thumbnail: json['thumbnail']?.toString() ?? '',
      imageAttribution: json['imageAttribution']?.toString() ?? '',
      bundled: json['bundled'] == true,
    );
  }
}
