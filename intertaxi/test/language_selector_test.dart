import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/widgets/language_selector.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => AppLocalizations.language.value = 'tg');

  testWidgets('tapping a tab selects and saves the language', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: LanguageSelector())),
    );

    await tester.tap(find.text('English'));
    // Change direction in the middle of the swim.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(AppLocalizations.language.value, 'ru');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(AppLocalizations.languageKey), 'ru');
  });
}
