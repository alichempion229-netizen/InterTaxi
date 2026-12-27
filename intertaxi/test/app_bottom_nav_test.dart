import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/app_bottom_nav.dart';

void main() {
  testWidgets('the panel button swims both ways without errors', (
    tester,
  ) async {
    var index = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            bottomNavigationBar: AppBottomNav(
              currentIndex: index,
              onTap: (i) => setState(() => index = i),
              items: [
                for (var i = 0; i < 5; i++)
                  AppNavItem(icon: Icons.circle, label: 'tab $i'),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('tab 4'));
    await tester.pump(const Duration(milliseconds: 150));
    // Turn back in the middle of the swim.
    await tester.tap(find.text('tab 1'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(index, 1);
    expect(tester.takeException(), isNull);
  });
}
