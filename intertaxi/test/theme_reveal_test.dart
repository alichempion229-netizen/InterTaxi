import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/widgets/theme_reveal.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _reveal = find.byKey(const ValueKey('theme-reveal'));

void main() {
  tearDown(() => ThemeSetting.dark.value = false);

  Future<void> open(WidgetTester tester, {bool still = false}) {
    SharedPreferences.setMockInitialValues({});
    return tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: ThemeReveal(child: child!),
        ),
        home: const Scaffold(body: ThemeSwitch()),
      ),
    );
  }

  /// Taps the switch and waits out the loading of the new pictures.
  Future<void> flip(WidgetTester tester) async {
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
  }

  testWidgets('the old look blurs away, both ways', (tester) async {
    await open(tester);
    for (final dark in [true, false]) {
      await flip(tester);
      expect(ThemeSetting.dark.value, dark);
      await tester.pump(ThemeReveal.duration ~/ 2);
      expect(_reveal, findsOneWidget);
      expect(
        find.descendant(of: _reveal, matching: find.byType(ImageFiltered)),
        findsOneWidget,
      );

      await tester.pumpAndSettle();
      expect(_reveal, findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('reduced motion switches at once', (tester) async {
    await open(tester, still: true);
    await flip(tester);

    expect(ThemeSetting.dark.value, isTrue);
    expect(_reveal, findsNothing);
  });
}
