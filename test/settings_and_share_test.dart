import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:naksha_ai/core/constants.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/catalogue_repo.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/home/home_screen.dart';
import 'package:naksha_ai/features/settings/settings_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';

class _FakeSettingsRepo implements CatalogueRepo {
  final Map<String, String> savedSettings = <String, String>{};
  final List<QaMiss> misses = [
    QaMiss(
      id: 'miss-1',
      siteId: 'meenakshi-temple-madurai',
      poiId: 'meenakshi-gopuram-south',
      question: 'Where is the shoe counter?',
      language: 'en',
      createdAt: DateTime(2026, 12, 2, 10, 0),
    ),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<void> setSetting(String key, String value) async {
    savedSettings[key] = value;
  }

  @override
  Future<List<QaMiss>> getQaMisses({int limit = 50}) async =>
      misses.take(limit).toList(growable: false);
}

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  group('SettingsScreen (S8 Settings tab)', () {
    testWidgets(
      'persists accessibility & tour preferences, shows QA misses, and renders demo QR',
      (tester) async {
        final repo = _FakeSettingsRepo();
        const fakeSite = Site(
          id: 'meenakshi-temple-madurai',
          name: {'en': 'Meenakshi Amman Temple'},
          city: 'Madurai',
          state: 'Tamil Nadu',
          lat: 9.9195,
          lng: 78.1193,
          type: 'temple',
          installed: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              initialAppStringsProvider.overrideWithValue(enStrings),
              catalogueRepoProvider.overrideWithValue(repo),
              safeHomeSitesProvider.overrideWith((ref) async => [fakeSite]),
            ],
            child: const MaterialApp(
              home: SettingsScreen(initialTab: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch text size to Extra large & toggle High contrast
        await tester.tap(find.text(enStrings.get('settings_text_xlarge')));
        await tester.pumpAndSettle();
        expect(repo.savedSettings['text_scale'], '1.55');

        final listScrollable = find.byType(Scrollable).last;
        await tester.scrollUntilVisible(
          find.text(enStrings.get('settings_high_contrast')).hitTestable(),
          200,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(enStrings.get('settings_high_contrast')));
        await tester.pumpAndSettle();
        expect(repo.savedSettings['high_contrast'], 'true');

        // Scroll down to Privacy, Credits, Version, Q&A misses & Demo QR controls
        await tester.scrollUntilVisible(
          find.text(enStrings.get('settings_privacy_note')),
          250,
          scrollable: listScrollable,
        );
        expect(find.text(enStrings.get('settings_privacy_note')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text(
            enStrings.get('settings_version', {
              'version': AppConstants.appVersion,
            }),
          ),
          250,
          scrollable: listScrollable,
        );
        expect(find.text(enStrings.get('settings_credits')), findsOneWidget);

        // Open Q&A misses dialog
        await tester.scrollUntilVisible(
          find.text(enStrings.get('settings_qa_misses')).hitTestable(),
          200,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(enStrings.get('settings_qa_misses')));
        await tester.pumpAndSettle();
        expect(find.text('Where is the shoe counter?'), findsOneWidget);
        await tester.tap(find.text(enStrings.get('map_close')));
        await tester.pumpAndSettle();

        // Open Demo QR dialog -> renders QrImageView & deep link URI
        await tester.scrollUntilVisible(
          find.text(enStrings.get('settings_site_qr_demo')).hitTestable(),
          200,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(enStrings.get('settings_site_qr_demo')));
        await tester.pumpAndSettle();
        expect(find.byType(QrImageView), findsOneWidget);
        expect(
          find.text('naksha://site/meenakshi-temple-madurai'),
          findsOneWidget,
        );
      },
    );
  });
}
