// Basic smoke test for Flow Reader's home (sites) screen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:asura_reader/features/sites/sites_page.dart';

void main() {
  testWidgets('Sites screen shows empty state and add button',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      MaterialApp(
        home: SitesPage(
          themeMode: ThemeMode.dark,
          onCycleThemeMode: () {},
        ),
      ),
    );
    // Settings + sites load asynchronously; let the loader resolve.
    await tester.pumpAndSettle();

    expect(find.text('Your shelf is empty'), findsOneWidget);
    expect(find.text('Add your first site'), findsOneWidget);
    // Private-shelf entry point is present.
    expect(find.byTooltip('Private shelf'), findsOneWidget);
  });
}
