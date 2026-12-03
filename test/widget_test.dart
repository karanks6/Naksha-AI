import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/app.dart';
import 'package:naksha_ai/core/naksha_crest.dart';
import 'package:naksha_ai/core/theme.dart';
import 'package:naksha_ai/data/models.dart';
import 'package:naksha_ai/features/home/home_screen.dart';
import 'package:naksha_ai/l10n/strings.dart';
import 'package:naksha_ai/main.dart' show NakshaSplashView;

void main() {
  late AppStrings enStrings;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    NakshaTheme.enableGoogleFonts = false;
    enStrings = await AppStrings.load('en');
  });

  testWidgets('NakshaApp boots to Home route without errors', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: NakshaApp()));
    await tester.pumpAndSettle();

    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_scanner), findsOneWidget);
  });

  test('resolveSiteDeepLink handles naksha:// and https:// deep links', () {
    expect(
      resolveSiteDeepLink(Uri.parse('naksha://site/meenakshi-temple-madurai')),
      '/site/meenakshi-temple-madurai',
    );
    expect(
      resolveSiteDeepLink(
        Uri.parse('https://naksha.app/s/brihadeeswara-temple-thanjavur'),
      ),
      '/site/brihadeeswara-temple-thanjavur',
    );
    expect(
      resolveSiteDeepLink(Uri.parse('https://example.com/other/123')),
      isNull,
    );
  });

  testWidgets('NakshaSplashView renders architectural crest and progress status',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: NakshaTheme.light(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: NakshaSplashView(
            introAnimation: AlwaysStoppedAnimation<double>(1.0),
            preparingLabel: 'Preparing your guide...',
            tagline: 'Audio & map guide for living heritage',
            currentSite: 'Meenakshi Amman Temple',
            progress: 0.5,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(NakshaCrest), findsOneWidget);
    expect(find.text('Naksha AI'), findsOneWidget);
    expect(find.text('Audio & map guide for living heritage'), findsOneWidget);
    expect(find.text('Preparing your guide...'), findsOneWidget);
    expect(find.text('Meenakshi Amman Temple'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('Home displays editorial welcome introduction card and dismisses cleanly',
      (tester) async {
    const sampleSite = Site(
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
          initialOnboardingCompleteProvider.overrideWithValue(true),
          safeHomeSitesProvider.overrideWith((ref) async => [sampleSite]),
        ],
        child: const NakshaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Explore living heritage, hands-free.'), findsOneWidget);
    expect(find.text('PERSONAL FIELD GUIDE'), findsOneWidget);
    expect(find.text('Ask guide'), findsOneWidget);

    await tester.tap(find.byTooltip('Hide intro'));
    await tester.pumpAndSettle();
    expect(find.text('Explore living heritage, hands-free.'), findsNothing);
    expect(find.byTooltip('Guide overview'), findsOneWidget);

    await tester.tap(find.byTooltip('Guide overview'));
    await tester.pumpAndSettle();
    expect(find.text('Explore living heritage, hands-free.'), findsOneWidget);
  });

  test('NakshaTheme provides zero-neon light/dark palettes and DisplaySettings updates ThemeMode',
      () {
    final light = NakshaTheme.light();
    final dark = NakshaTheme.dark();
    expect(light.colorScheme.primary, NakshaTheme.primaryTeal);
    expect(dark.colorScheme.primary, NakshaTheme.primaryTealDark);
    expect(light.scaffoldBackgroundColor, NakshaTheme.lightBackground);
    expect(dark.scaffoldBackgroundColor, NakshaTheme.darkBackground);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(displaySettingsProvider.notifier).setThemeMode(ThemeMode.dark);
    expect(container.read(displaySettingsProvider).themeMode, ThemeMode.dark);
  });
}
