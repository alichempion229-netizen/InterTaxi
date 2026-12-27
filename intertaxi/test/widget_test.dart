// InterTaxi Widget Tests
// Premium quality tests for splash screen and core functionality

import 'package:firebase_core/firebase_core.dart';
// The fake Firebase app ships with firebase_core, so no new package is needed.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:intertaxi/main.dart';
import 'package:intertaxi/widgets/splash_loading_line.dart';
import 'package:intertaxi/widgets/splash_view.dart';

/// Shows the loading screen with its entrance animation finished, but before
/// the app moves on.
Future<void> _pumpSplash(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(const InterTaxiApp());
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 2500));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

/// A signed-out Firebase, so screens that ask for the current user can open.
Future<void> _setUpSignedOutFirebase(WidgetTester tester) async {
  setupFirebaseCoreMocks();
  final messenger = tester.binding.defaultBinaryMessenger;
  const api =
      'dev.flutter.pigeon.firebase_auth_platform_interface.FirebaseAuthHostApi';
  for (final method in [
    'registerIdTokenListener',
    'registerAuthStateListener',
  ]) {
    messenger.setMockMessageHandler(
      '$api.$method',
      (_) async => const StandardMessageCodec().encodeMessage([method]),
    );
    messenger.setMockMethodCallHandler(MethodChannel(method), (_) async => null);
  }
  await Firebase.initializeApp();
}

void main() {
  testWidgets('Splash screen displays logo and loading indicator', (
    WidgetTester tester,
  ) async {
    await _pumpSplash(tester);

    // The name is one RichText with two colours.
    expect(find.text('InterTaxi', findRichText: true), findsOneWidget);
    expect(find.text('Сафари осон ва боэътимод'), findsOneWidget);
    expect(find.byType(SplashLoadingLine), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);

    await _close(tester);
  });

  testWidgets('Splash screen has correct background color', (
    WidgetTester tester,
  ) async {
    await _pumpSplash(tester);

    final scaffold = tester.widget<Scaffold>(
      find.descendant(
        of: find.byType(SplashScreen),
        matching: find.byType(Scaffold),
      ),
    );

    expect(scaffold.backgroundColor, splashBackgroundColor);
    // A see-through background flashes black between pages.
    expect(scaffold.backgroundColor!.a, 1);

    await _close(tester);
  });

  testWidgets('Logo icon is displayed correctly', (WidgetTester tester) async {
    await _pumpSplash(tester);

    final logo = find.descendant(
      of: find.byType(SplashView),
      matching: find.image(const AssetImage('assets/icon.png')),
    );
    expect(logo, findsOneWidget);
    final fade = tester.widget<FadeTransition>(
      find.ancestor(of: logo, matching: find.byType(FadeTransition)).first,
    );
    expect(fade.opacity.value, 1);

    await _close(tester);
  });

  testWidgets('registration stores a clean full name', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await _setUpSignedOutFirebase(tester);
    await tester.pumpWidget(const MaterialApp(home: RegistrationScreen()));

    final textFields = find.byType(TextFormField);
    expect(textFields, findsNWidgets(4));

    await tester.enterText(textFields.at(0), 'Али ');
    await tester.enterText(textFields.at(1), ' Сайф');
    await tester.enterText(textFields.at(2), '1995');
    await tester.enterText(textFields.at(3), '900000000');

    final submitButton = find.widgetWithText(ElevatedButton, 'Идома додан');
    final prefs = await SharedPreferences.getInstance();

    // The gender is required: nothing is stored without it.
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pump(const Duration(seconds: 3));
    expect(prefs.getString('user_name'), isNull);

    await tester.tap(find.text('Мард'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(submitButton);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));

    expect(prefs.getString('user_name'), 'Али Сайф');
    expect(prefs.getString('user_gender'), 'Мард');

    await _close(tester);
  });
}
