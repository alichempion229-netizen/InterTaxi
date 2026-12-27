import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/screens/first_setup_screen.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:intertaxi/widgets/splash_loading_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() {
    AppLocalizations.language.value = 'tg';
    ThemeSetting.dark.value = false;
    SnowSetting.enabled.value = true;
    FirstSetup.done = true;
  });

  testWidgets('first launch: choose, continue, and never show again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await FirstSetup.load();
    expect(FirstSetup.done, isFalse);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var continued = 0;
    await tester.pumpWidget(
      MaterialApp(home: FirstSetupScreen(onContinue: () => continued++)),
    );
    await tester.pumpAndSettle();
    Future<void> choose(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await choose(find.text('Торик'));
    await choose(find.byType(Switch));
    await choose(find.text('Русский'));
    await choose(find.text('Идома додан'));

    expect(tester.takeException(), isNull);
    expect(continued, 1);
    expect(ThemeSetting.dark.value, isTrue);
    expect(SnowSetting.enabled.value, isFalse);
    expect(AppLocalizations.language.value, 'ru');

    // Logging out keeps the page away.
    final prefs = await SharedPreferences.getInstance();
    await AppLocalizations.clearPreferences(prefs);
    await FirstSetup.load();
    expect(FirstSetup.done, isTrue);
  });

  testWidgets('loading comes first, then the setup page, translated at once', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FirstSetup.done = false;
    await tester.pumpWidget(const InterTaxiApp());
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SplashLoadingLine), findsOneWidget);
    expect(find.byType(FirstSetupScreen), findsNothing);

    await tester.pump(splashDuration);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(FirstSetupScreen), findsOneWidget);
    expect(find.byType(SplashLoadingLine), findsNothing);

    await tester.tap(find.text('Русский'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Продолжить'), findsOneWidget);
    // The app already asks to precache a picture that is not in the project.
    expect('${tester.takeException()}', contains('background_announce'));
  });
}
