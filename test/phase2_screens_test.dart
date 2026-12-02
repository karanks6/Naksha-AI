import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/app.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/features/onboarding/onboarding_screen.dart';
import 'package:naksha_ai/features/place/place_detail_screen.dart';
import 'package:naksha_ai/features/scanner/qr_parser.dart';
import 'package:naksha_ai/l10n/strings.dart';

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  test('parseNakshaSiteId parses custom scheme, https, and bare test IDs', () {
    expect(
      parseNakshaSiteId('naksha://site/meenakshi-temple-madurai'),
      'meenakshi-temple-madurai',
    );
    expect(
      parseNakshaSiteId('https://naksha.app/s/brihadeeswara-temple-thanjavur'),
      'brihadeeswara-temple-thanjavur',
    );
    expect(
      parseNakshaSiteId('shore-temple-mahabalipuram'),
      'shore-temple-mahabalipuram',
    );
    expect(
      parseNakshaSiteId('https://example.com/random-qr'),
      isNull,
    );
    expect(parseNakshaSiteId('hello world'), isNull);
  });

  testWidgets('OnboardingScreen lists native scripts and sample audio icons',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
        ],
        child: const MaterialApp(home: OnboardingScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('English'), findsOneWidget);
    expect(find.text('हिन्दी'), findsOneWidget);
    expect(find.text('தமிழ்'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_outlined), findsWidgets);
  });

  testWidgets('HomeScreen displays all 3 seed sites and filters by query',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
          initialOnboardingCompleteProvider.overrideWithValue(true),
        ],
        child: const NakshaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Meenakshi Amman Temple'), findsWidgets);
    expect(find.text('Brihadeeswara Temple'), findsWidgets);
    expect(find.text('Shore Temple'), findsWidgets);

    // Search in Hindi script matches Madurai Meenakshi
    final mainScroll = find.byType(Scrollable).first;
    await tester.drag(mainScroll, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'मीनाक्षी');
    await tester.pumpAndSettle();

    expect(find.text('Meenakshi Amman Temple'), findsWidgets);

    // Filter to Forts -> friendly empty state shown
    await tester.ensureVisible(find.text('Forts'));
    await tester.tap(find.text('Forts'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byIcon(Icons.search_off));
    expect(find.byIcon(Icons.search_off), findsOneWidget);
  });

  testWidgets('PlaceDetailScreen displays POI narration, facts, and Next stop',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialAppStringsProvider.overrideWithValue(enStrings),
        ],
        child: const MaterialApp(
          home: PlaceDetailScreen(
            siteId: 'meenakshi-temple-madurai',
            poiId: 'meenakshi-gopuram-south',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('South Gopuram'), findsOneWidget);
    expect(find.textContaining('52 metres'), findsWidgets);
    await tester.drag(find.byType(Scrollable), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text('Next stop: Golden Lotus Tank'), findsOneWidget);
  });
}
