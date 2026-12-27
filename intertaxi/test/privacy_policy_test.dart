import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/screens/profile_screen.dart';
import 'package:intertaxi/widgets/privacy_policy_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _label = 'Сиёсати махфият';
const _address = 'https://intertaxi-zarc.onrender.com/privacy';

void main() {
  final opened = <Object?>[];
  var browserOpens = true;

  setUp(() {
    opened.clear();
    browserOpens = true;
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('intertaxi/phone'), (
          call,
        ) async {
          if (call.method == 'openUrl') opened.add(call.arguments);
          return browserOpens;
        });
  });

  Future<void> tapTile(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PrivacyPolicyTile())),
    );
    await tester.tap(find.text(_label));
    await tester.pumpAndSettle();
  }

  testWidgets('the policy opens in the browser', (tester) async {
    await tapTile(tester);
    expect(opened, [_address]);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('without a browser the address is shown', (tester) async {
    browserOpens = false;
    await tapTile(tester);
    expect(find.text(_address), findsOneWidget);
  });

  testWidgets('the driver settings link to the policy', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.byType(PrivacyPolicyTile, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('the profile settings link to the policy', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ProfileScreen())),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text('Танзимот'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Танзимот'));
    await tester.pump();
    // The sheet reads its settings half a second after it opens.
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.byType(PrivacyPolicyTile, skipOffstage: false),
      findsOneWidget,
    );
  });
}
