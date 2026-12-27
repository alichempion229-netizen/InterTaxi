import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/widgets/app_bottom_nav.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('driver home shows the required tabs and announcement CTA', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: DriverHomeScreen(
          driverName: 'Ронанда',
          driverPhone: '+992900000000',
          fetchBookings: (_) async => const [],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    final nav = find.byType(AppBottomNav);
    for (final label in ['Асосӣ', 'Масир', 'Паёмҳо', 'Профил']) {
      expect(
        find.descendant(of: nav, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }

    expect(find.text('Эълон кардан'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
