import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart' show CarColorSelectionScreen;
import 'package:intertaxi/screens/google_sign_in_screen.dart';
import 'package:intertaxi/screens/role_selection_screen.dart';
import 'package:intertaxi/widgets/settings_widgets.dart';

Finder _animated(Finder target) =>
    find.ancestor(of: target, matching: find.byType(SettingsEntrance));

void main() {
  testWidgets('sign-in text and button appear, the background does not', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: GoogleSignInScreen(onSignedIn: () async {})),
    );

    expect(_animated(find.text('Бо Google идома дихед')), findsOneWidget);
    expect(_animated(find.textContaining('Бо Google ворид шавед')), findsOneWidget);
    expect(
      _animated(find.byWidgetPredicate(
        (w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName == 'assets/images/skyline.png',
      )),
      findsNothing,
    );
  });

  testWidgets('role choice title and cards appear', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
        home: RoleSelectionScreen(passengerName: 'Алӣ', passengerPhone: '1'),
      ));

    for (final text in ['Шумо кистед?', 'Мусофир', 'Ронанда']) {
      expect(_animated(find.text(text)), findsOneWidget);
    }
  });

  testWidgets('car colours appear one after another', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CarColorSelectionScreen(colors: ['Сафед', 'Сиёҳ']),
      ),
    );

    final orders = [
      for (final name in ['Сафед', 'Сиёҳ'])
        tester.widget<SettingsEntrance>(_animated(find.text(name))).order,
    ];
    expect(orders, [0, 1]);
  });
}
