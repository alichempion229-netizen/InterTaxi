import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/screens/google_sign_in_screen.dart';
import 'package:intertaxi/widgets/splash_loading_line.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the loading line shows for 3 seconds, then the app opens', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
    await tester.pump(const Duration(milliseconds: 2950));
    expect(find.byType(SplashLoadingLine), findsOneWidget);
    expect(find.byType(GoogleSignInScreen), findsNothing);

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byType(GoogleSignInScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
