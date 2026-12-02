import '../data/models.dart';
import '../l10n/strings.dart';

/// Deterministic offline Q&A outcome matched from curated POI/Site knowledge.
class QaMatchResult {
  const QaMatchResult({
    required this.matched,
    required this.answerText,
    required this.sourceAttribution,
    this.matchedEntryId,
  });

  final bool matched;
  final String answerText;
  final String sourceAttribution;
  final String? matchedEntryId;
}

/// Offline intent-matching engine over curated `Poi.qa`, `Site.qa`, and verified
/// structured metadata (Section 15). Zero network calls, zero hallucinations.
class QaEngine {
  const QaEngine();

  static final RegExp _punctuationPattern =
      RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true);
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static const Set<String> _stopWords = {
    'the',
    'is',
    'are',
    'was',
    'were',
    'what',
    'this',
    'that',
    'there',
    'here',
    'with',
    'for',
    'about',
    'can',
    'you',
    'tell',
    'me',
    'please',
    'hai',
    'kya',
    'yeh',
    'ye',
    'ka',
    'ki',
    'ke',
    'ko',
    'se',
    'mein',
    'idu',
    'ithu',
    'enna',
    'இது',
    'என்ன',
    'क्या',
    'यह',
    'है',
  };

  static const List<String> _nextStopTriggers = [
    'what is next',
    'what next',
    'whats next',
    'next stop',
    'where next',
    'where to go next',
    'agla',
    'aage kya',
    'aage kahan',
    'आगे क्या',
    'अगला पड़ाव',
    'अगला',
    'adutha',
    'aduthu',
    'அடுத்து என்ன',
    'அடுத்த நிறுத்தம்',
    'அடுத்து',
  ];

  static const List<String> _builtByTriggers = [
    'who built',
    'who constructed',
    'who made',
    'builder',
    'kisne banaya',
    'kisne banwaya',
    'किसने बनवाया',
    'किसने बनाया',
    'yaar kattina',
    'yaar kattiyathu',
    'யார் கட்டினார்கள்',
    'யார் கட்டியது',
  ];

  static const List<String> _ageTriggers = [
    'how old',
    'when was it built',
    'when built',
    'which century',
    'what period',
    'age',
    'kitna purana',
    'kab bana',
    'कितना पुराना',
    'कब बना',
    'evvalavu pazhaiyathu',
    'eppo kattinanga',
    'எவ்வளவு பழமையானது',
    'எப்போது கட்டப்பட்டது',
  ];

  static const List<String> _timingsTriggers = [
    'timing',
    'timings',
    'opening time',
    'closing time',
    'when does it open',
    'when does it close',
    'open',
    'closes',
    'hours',
    'samay',
    'समय',
    'कब खुलता',
    'நேரம்',
    'எப்போது திறக்கும்',
  ];

  static const List<String> _styleTriggers = [
    'architecture',
    'style',
    'built style',
    'shaili',
    'शैली',
    'वास्तुकला',
    'கலை பாணி',
    'கட்டடக்கலை',
  ];

  static String normalize(String text) {
    return text
        .toLowerCase()
        .replaceAll(_punctuationPattern, ' ')
        .replaceAll(_whitespacePattern, ' ')
        .trim();
  }

  static List<String> _tokenize(String normalized) {
    if (normalized.isEmpty) return const <String>[];
    return normalized
        .split(' ')
        .where((w) => w.length >= 2 && !_stopWords.contains(w))
        .toList(growable: false);
  }

  /// Resolves an offline factual answer for [question] scoped to [site] & optional [activePoi].
  QaMatchResult answer({
    required String question,
    required Site site,
    Poi? activePoi,
    required String languageCode,
    required AppStrings strings,
    Set<String> visitedPoiIds = const <String>{},
  }) {
    final normalized = normalize(question);
    final tokens = _tokenize(normalized);
    final defaultSource = activePoi?.facts['source'] ??
        (site.sources.isNotEmpty ? site.sources.first : 'Wikipedia');

    if (normalized.isEmpty) {
      return QaMatchResult(
        matched: false,
        answerText: strings.get('reprompt_silence'),
        sourceAttribution: defaultSource,
      );
    }

    // 1. Curated POI + Site Q&A intent scoring (active POI entries weighted higher).
    QaEntry? bestEntry;
    double bestScore = 0.0;

    final candidates = <_ScoredCandidate>[
      if (activePoi != null)
        for (final entry in activePoi.qa) _ScoredCandidate(entry, isActivePoi: true),
      for (final entry in site.qa) _ScoredCandidate(entry, isActivePoi: false),
      // Also search sibling POIs softly in case the tourist asks about another feature.
      for (final poi in site.pois)
        if (poi.id != activePoi?.id)
          for (final entry in poi.qa)
            _ScoredCandidate(entry, isActivePoi: false, siblingBonus: -1.5),
    ];

    for (final candidate in candidates) {
      final entry = candidate.entry;
      var score = candidate.isActivePoi ? 2.5 : 0.0;
      score += candidate.siblingBonus;

      var matchedSignal = 0.0;
      for (final rawIntent in entry.intents) {
        final intentNorm = normalize(rawIntent);
        if (intentNorm.isEmpty) continue;
        if (normalized.contains(intentNorm)) {
          final wordBonus = intentNorm.split(' ').length * 3.0;
          if (10.0 + wordBonus > matchedSignal) {
            matchedSignal = 10.0 + wordBonus;
          }
        } else if (tokens.isNotEmpty) {
          final intentTokens = _tokenize(intentNorm).toSet();
          if (intentTokens.isNotEmpty) {
            final overlap = tokens.where(intentTokens.contains).length;
            if (overlap > 0) {
              final ratioScore = (overlap / intentTokens.length) * 7.0;
              if (ratioScore > matchedSignal) {
                matchedSignal = ratioScore;
              }
            }
          }
        }
      }

      if (matchedSignal > 0) {
        score += matchedSignal;
        if (score > bestScore) {
          bestScore = score;
          bestEntry = entry;
        }
      }
    }

    // Check explicit navigation intent BEFORE returning low-confidence matches.
    final isNextIntent = _matchesAnyPhrase(normalized, _nextStopTriggers);
    if (isNextIntent && bestScore < 10.0) {
      final nextPoi = _findNextPoi(site, activePoi, visitedPoiIds);
      if (nextPoi != null) {
        return QaMatchResult(
          matched: true,
          answerText: strings.get('qa_next_stop_answer', {
            'k': '${nextPoi.order}',
            'poi': nextPoi.nameFor(languageCode),
            'fact': nextPoi.shortFactFor(languageCode),
          }),
          sourceAttribution: nextPoi.facts['source'] ?? defaultSource,
          matchedEntryId: 'nav-next-${nextPoi.id}',
        );
      }
    }

    if (bestEntry != null && bestScore >= 4.5) {
      return QaMatchResult(
        matched: true,
        answerText: bestEntry.answerFor(languageCode),
        sourceAttribution: bestEntry.source,
        matchedEntryId: bestEntry.id,
      );
    }

    // 2. Verified structured facts fallback (Poi.facts + Site metadata).
    if (activePoi != null) {
      final poiName = activePoi.nameFor(languageCode);
      if (_matchesAnyPhrase(normalized, _builtByTriggers) &&
          (activePoi.facts['builtBy'] ?? '').isNotEmpty) {
        return QaMatchResult(
          matched: true,
          answerText: strings.get('qa_built_by_fact', {
            'poi': poiName,
            'builder': activePoi.facts['builtBy']!,
          }),
          sourceAttribution: activePoi.facts['source'] ?? defaultSource,
          matchedEntryId: 'fact-builtBy-${activePoi.id}',
        );
      }
      if (_matchesAnyPhrase(normalized, _ageTriggers) &&
          (activePoi.facts['period'] ?? '').isNotEmpty) {
        return QaMatchResult(
          matched: true,
          answerText: strings.get('qa_period_fact', {
            'poi': poiName,
            'period': activePoi.facts['period']!,
          }),
          sourceAttribution: activePoi.facts['source'] ?? defaultSource,
          matchedEntryId: 'fact-period-${activePoi.id}',
        );
      }
      if (_matchesAnyPhrase(normalized, _styleTriggers) &&
          (activePoi.facts['style'] ?? '').isNotEmpty) {
        return QaMatchResult(
          matched: true,
          answerText: strings.get('qa_style_fact', {
            'poi': poiName,
            'style': activePoi.facts['style']!,
          }),
          sourceAttribution: activePoi.facts['source'] ?? defaultSource,
          matchedEntryId: 'fact-style-${activePoi.id}',
        );
      }
    }

    if (_matchesAnyPhrase(normalized, _timingsTriggers) &&
        site.timings.isNotEmpty) {
      return QaMatchResult(
        matched: true,
        answerText: strings.get('qa_timings_fact', {
          'site': site.nameFor(languageCode),
          'timings': site.timings,
        }),
        sourceAttribution: defaultSource,
        matchedEntryId: 'fact-timings-${site.id}',
      );
    }

    // 3. No factual match -> Section 16 safe honest response & caller logs QaMiss.
    return QaMatchResult(
      matched: false,
      answerText: strings.get('no_match', {
        'poiShortTopic': activePoi?.nameFor(languageCode) ??
            site.nameFor(languageCode),
      }),
      sourceAttribution: defaultSource,
    );
  }

  static bool _containsWholePhrase(String normalized, String phrase) {
    final normPhrase = normalize(phrase);
    if (normPhrase.isEmpty) return false;
    final tokens = normalized.split(' ');
    final phraseTokens = normPhrase.split(' ');
    if (phraseTokens.length == 1) {
      return tokens.contains(phraseTokens.first);
    }
    return normalized.contains(normPhrase);
  }

  static bool _matchesAnyPhrase(String normalized, List<String> phrases) {
    for (final phrase in phrases) {
      if (_containsWholePhrase(normalized, phrase)) return true;
    }
    return false;
  }

  static Poi? _findNextPoi(
    Site site,
    Poi? activePoi,
    Set<String> visitedPoiIds,
  ) {
    if (site.pois.isEmpty) return null;
    final sorted = [...site.pois]..sort((a, b) => a.order.compareTo(b.order));
    if (activePoi != null) {
      for (final poi in sorted) {
        if (poi.order > activePoi.order && !visitedPoiIds.contains(poi.id)) {
          return poi;
        }
      }
      for (final poi in sorted) {
        if (poi.order > activePoi.order) return poi;
      }
    }
    for (final poi in sorted) {
      if (!visitedPoiIds.contains(poi.id)) return poi;
    }
    return sorted.first;
  }
}

class _ScoredCandidate {
  const _ScoredCandidate(
    this.entry, {
    required this.isActivePoi,
    this.siblingBonus = 0.0,
  });

  final QaEntry entry;
  final bool isActivePoi;
  final double siblingBonus;
}
