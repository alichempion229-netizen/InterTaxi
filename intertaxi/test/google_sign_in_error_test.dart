import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// The platform interface comes with google_sign_in; only this test needs it.
// ignore: depend_on_referenced_packages
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:intertaxi/screens/google_sign_in_screen.dart';

/// Android answers "canceled" both when the user closes the account picker and
/// when Google rejects the app's signing key.
class _CancelingGoogleSignIn extends GoogleSignInPlatform {
  @override
  Future<void> init(InitParameters params) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) =>
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: '[16] Account reauth failed.',
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a canceled Google sign-in is shown to the user', (tester) async {
    GoogleSignInPlatform.instance = _CancelingGoogleSignIn();
    await tester.pumpWidget(
      MaterialApp(home: GoogleSignInScreen(onSignedIn: () async {})),
    );

    await tester.tap(find.byType(ElevatedButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.text(
        'Воридшавӣ бо Google анҷом наёфт (canceled). Бори дигар кӯшиш кунед.',
      ),
      findsOneWidget,
    );
  });
}
