import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nonentity/core/l10n/app_strings.dart';
import 'package:nonentity/core/widgets/common.dart';

Widget _wrap(Widget child, {String lang = 'en'}) => MaterialApp(
      locale: Locale(lang),
      supportedLocales: const [Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppStringsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('MoneyText shows Indian grouping', (tester) async {
    await tester.pumpWidget(_wrap(const MoneyText(12345650)));
    expect(find.text('₹1,23,456.50'), findsOneWidget);
  });

  testWidgets('EmptyState shows its message', (tester) async {
    await tester.pumpWidget(_wrap(const EmptyState(icon: Icons.inbox, message: 'Nothing here')));
    expect(find.text('Nothing here'), findsOneWidget);
  });

  testWidgets('context.t follows the app language', (tester) async {
    late String en;
    await tester.pumpWidget(_wrap(Builder(builder: (c) {
      en = c.t('save_bill');
      return Text(en);
    })));
    expect(find.text('Save bill'), findsOneWidget);

    await tester.pumpWidget(_wrap(Builder(builder: (c) => Text(c.t('save_bill'))), lang: 'hi'));
    await tester.pump();
    expect(find.text('बिल सेव करें'), findsOneWidget);
  });
}
