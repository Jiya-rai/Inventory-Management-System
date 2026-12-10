// Run on a real device / emulator:  flutter test integration_test
// Smoke test: the app starts with an empty database and shows the first-run setup.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nonentity/app.dart';
import 'package:nonentity/core/providers.dart';
import 'package:nonentity/data/db/app_database.dart';
import 'package:nonentity/data/db/db_providers.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('first run: splash -> shop setup -> home', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        lockedProvider.overrideWith((ref) => false),
      ],
      child: const NonentityApp(),
    ));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    // shop setup screen is shown on first run
    expect(find.byType(TextField), findsWidgets);
    await tester.enterText(find.byType(TextField).first, 'Test Kisan Seva Kendra');
    await tester.scrollUntilVisible(find.byType(FilledButton), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle(const Duration(seconds: 2));

    // Home dashboard: the primary daily workflows are reachable without opening More.
    expect(find.byType(NavigationBar), findsOneWidget);
    final nav = find.byType(NavigationBar);
    expect(find.descendant(of: nav, matching: find.text('Home')), findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('Billing')), findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('Stock')), findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('Suppliers')), findsOneWidget);
    expect(find.descendant(of: nav, matching: find.text('More')), findsOneWidget);
    await db.close();
  });
}
