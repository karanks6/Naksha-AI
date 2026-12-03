import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/core/constants.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/l10n/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Bundled catalogue and all 3 seed site packs parse cleanly', () async {
    final catalogueRaw = await rootBundle.loadString('assets/catalogue.json');
    final catalogueJson = jsonDecode(catalogueRaw) as Map<String, dynamic>;
    final rawSites = catalogueJson['sites'] as List;
    expect(rawSites.length, 3);

    for (final entryRaw in rawSites.cast<Map<String, dynamic>>()) {
      final entry = CatalogueSiteEntry.fromJson(entryRaw);
      expect(entry.bundled, isTrue);
      expect(entry.languages, containsAll(<String>['en', 'hi', 'ta']));

      final packRaw = await rootBundle.loadString(
        'assets/seed/sites/${entry.id}/pack.json',
      );
      final packJson = jsonDecode(packRaw) as Map<String, dynamic>;
      final site = Site.fromJson(
        packJson['site'] as Map<String, dynamic>,
        installed: true,
        packVersion: entry.packVersion,
      );

      expect(site.pois.length, inInclusiveRange(5, 7));
      expect(site.sources, isNotEmpty);
      expect(site.nameFor('en'), isNotEmpty);
      expect(site.nameFor('hi'), isNotEmpty);
      expect(site.nameFor('ta'), isNotEmpty);
      expect(site.summaryFor('en'), isNotEmpty);
      expect(site.summaryFor('hi'), isNotEmpty);
      expect(site.summaryFor('ta'), isNotEmpty);

      for (final poi in site.pois) {
        expect(poi.segments.length, inInclusiveRange(3, 6));
        expect(poi.shortFactFor('en'), isNotEmpty);
        expect(poi.shortFactFor('hi'), isNotEmpty);
        expect(poi.shortFactFor('ta'), isNotEmpty);
        for (final seg in poi.segments) {
          for (final lang in const ['en', 'hi', 'ta']) {
            final line = seg.textFor(lang);
            expect(line, isNotEmpty);
            expect(line.contains('!'), isFalse,
                reason: 'Narration must avoid exclamation marks');
          }
        }
      }
    }
  });

  test('All 12 supported languages load via AppStrings with English fallback',
      () async {
    for (final lang in kSupportedLanguages) {
      final strings = await AppStrings.load(lang.code);
      expect(strings.get('welcome_first'), isNotEmpty);
      expect(strings.get('route_home_title'), isNotEmpty);
      expect(
        strings.get('audio_fallback_note', {'language': lang.englishName}),
        isNot(contains('{language}')),
      );
    }
  });

  test('Site.matchesQuery matches English, Hindi, Tamil, city, and state', () {
    final site = Site(
      id: 'meenakshi-temple-madurai',
      name: const {
        'en': 'Meenakshi Amman Temple',
        'hi': 'मीनाक्षी अम्मन मंदिर',
        'ta': 'மதுரை மீனாட்சி அம்மன் கோயில்',
      },
      city: 'Madurai',
      state: 'Tamil Nadu',
      lat: 9.9195,
      lng: 78.1193,
      type: 'temple',
    );

    expect(site.matchesQuery('meenakshi'), isTrue);
    expect(site.matchesQuery('मीनाक्षी'), isTrue);
    expect(site.matchesQuery('மதுரை'), isTrue);
    expect(site.matchesQuery('madurai'), isTrue);
    expect(site.matchesQuery('tamil nadu'), isTrue);
    expect(site.matchesQuery('jaipur'), isFalse);
  });

  test('Expanded Pan-India heritage catalog parses cleanly with valid POIs',
      () async {
    final raw = await rootBundle.loadString('assets/india_heritage_catalog.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawSites = decoded['sites'] as List;
    expect(rawSites.length, greaterThanOrEqualTo(15));

    final states = <String>{};
    final ids = <String>{};
    for (final siteMap in rawSites.cast<Map<String, dynamic>>()) {
      final site = Site.fromJson(siteMap, installed: true);
      expect(ids.add(site.id), isTrue, reason: 'Duplicate site id ${site.id}');
      expect(site.nameFor('en'), isNotEmpty);
      expect(site.summaryFor('en'), isNotEmpty);
      expect(site.lat, inInclusiveRange(6.0, 38.0));
      expect(site.lng, inInclusiveRange(68.0, 98.0));
      expect(site.pois, isNotEmpty, reason: '${site.id} should have POIs');
      states.add(site.state);

      for (final poi in site.pois) {
        expect(poi.segments, isNotEmpty);
        for (final seg in poi.segments) {
          final line = seg.textFor('en');
          expect(line, isNotEmpty);
          expect(
            line.contains('!'),
            isFalse,
            reason: 'Narration in ${site.id}/${poi.id} must avoid exclamation marks',
          );
        }
      }
    }

    expect(
      states,
      containsAll(<String>{'Delhi', 'Rajasthan', 'Maharashtra', 'Karnataka'}),
    );
  });
}
