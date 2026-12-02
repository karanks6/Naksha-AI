import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:naksha_ai/app.dart';
import 'package:naksha_ai/core/theme.dart';

void main() {
  setUpAll(() {
    NakshaTheme.enableGoogleFonts = false;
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
}
