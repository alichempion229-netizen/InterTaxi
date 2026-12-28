import 'package:firebase_core/firebase_core.dart';
// The fake Firebase app ships with firebase_core, so no new package is needed.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/screens/first_setup_screen.dart';
import 'package:intertaxi/screens/passenger_home_screen.dart';
import 'package:intertaxi/screens/role_selection_screen.dart';
import 'package:intertaxi/screens/route_screen.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/widgets/settings_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  tearDown(() => ThemeSetting.dark.value = false);

  testWidgets('registration moves on without a frozen wait', (tester) async {
    SharedPreferences.setMockInitialValues({
      'registration_step': 'personal',
      'user_first_name': 'Анис',
      'user_last_name': 'Каримов',
      'user_birth_year': '1995',
      'user_phone': '901234567',
      'user_gender': 'male',
    });
    await _setUpSignedOutFirebase(tester);
    tester.view.physicalSize = const Size(392, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: RegistrationScreen()));
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byType(ElevatedButton));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.byType(RoleSelectionScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a new passenger starts with no route chosen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _setUpSignedOutFirebase(tester);
    tester.view.physicalSize = const Size(392, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: PassengerHomeScreen(
          passengerName: 'Анис',
          passengerPhone: '901234567',
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Аз куҷо меравед?'), findsOneWidget);
    expect(find.text('Ба куҷо рафтан мехоҳед?'), findsOneWidget);
    expect(find.text('Душанбе'), findsNothing);
    expect(find.text('Кӯлоб'), findsNothing);
    expect(find.byType(RouteScreen, skipOffstage: false), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 15));
  });

  testWidgets('dark first setup glows around every choice and label', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ThemeSetting.dark.value = true;
    await tester.pumpWidget(
      MaterialApp(home: FirstSetupScreen(onContinue: () {})),
    );
    await tester.pumpAndSettle();

    // Icon, language, mode, snow and the continue button.
    expect(find.byType(NeonFrame), findsNWidgets(5));
    for (final label in ['Забони барнома', 'Намуди барнома']) {
      expect(tester.widget<Text>(find.text(label)).style?.shadows, isNotEmpty);
    }
  });
}
