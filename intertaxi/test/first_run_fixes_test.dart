import 'package:firebase_core/firebase_core.dart';
// The fake Firebase app ships with firebase_core, so no new package is needed.
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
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

  Future<void> chooseRole(
    WidgetTester tester, {
    required int age,
    required UserRole role,
    required List<UserRole> accepted,
  }) async {
    SharedPreferences.setMockInitialValues({
      'user_birth_year': '${DateTime.now().year - age}',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: RoleSelectionScreen(
          passengerName: 'Анис',
          passengerPhone: '901234567',
          initialRole: role,
          onContinue: (role) async => accepted.add(role),
          destinationBuilder: (_) => const Scaffold(),
        ),
      ),
    );
    await tester.tap(find.text('Идома додан'));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('a 12 year old can ride but not drive', (tester) async {
    final accepted = <UserRole>[];
    await chooseRole(
      tester,
      age: 12,
      role: UserRole.driver,
      accepted: accepted,
    );
    expect(accepted, isEmpty);
    expect(
      find.text('Шумо бояд на камтар аз 18 сол дошта бошед'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await chooseRole(
      tester,
      age: 12,
      role: UserRole.passenger,
      accepted: accepted,
    );
    expect(accepted, [UserRole.passenger]);
  });

  testWidgets('registration refuses 11 and takes 12', (tester) async {
    await _setUpSignedOutFirebase(tester);
    tester.view.physicalSize = const Size(392, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (age, allowed) in [(11, false), (12, true)]) {
      SharedPreferences.setMockInitialValues({
        'registration_step': 'personal',
        'user_first_name': 'Анис',
        'user_last_name': 'Каримов',
        'user_birth_year': '${DateTime.now().year - age}',
        'user_phone': '901234567',
        'user_gender': 'Мард',
      });
      await tester.pumpWidget(MaterialApp(home: RegistrationScreen(key: ValueKey(age))));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byType(ElevatedButton));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.byType(RoleSelectionScreen),
        allowed ? findsOneWidget : findsNothing,
        reason: 'age $age',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    }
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

    // The map tab is there, but it holds only the map.
    final map = find.byType(RouteScreen, skipOffstage: false);
    expect(tester.widget<RouteScreen>(map).hasRoute, isFalse);
    Finder onMap(Type type) => find.descendant(
      of: map,
      matching: find.byType(type, skipOffstage: false),
      skipOffstage: false,
    );
    expect(onMap(FlutterMap), findsOneWidget);
    expect(
      tester
          .widget<MarkerLayer>(onMap(MarkerLayer))
          .markers,
      isEmpty,
    );
    expect(
      tester.widget<PolylineLayer<Object>>(onMap(PolylineLayer<Object>)).polylines,
      isEmpty,
    );
    expect(onMap(CircularProgressIndicator), findsNothing);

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
