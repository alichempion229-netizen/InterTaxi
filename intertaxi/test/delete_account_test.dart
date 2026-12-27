import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/services/account_deletion.dart';
import 'package:intertaxi/widgets/delete_account_tile.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tileLabel = 'Нест кардани ҳисоб';
const _confirmLabel = 'Нест кардан';

void main() {
  late int restarts;

  setUp(() {
    restarts = 0;
    SharedPreferences.setMockInitialValues({});
    AccountDeletion.onDeleted = () => restarts++;
  });
  tearDown(() => AccountDeletion.onDeleted = null);

  Future<void> open(
    WidgetTester tester,
    Future<String?> Function() deleteAccount,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DeleteAccountTile(deleteAccount: deleteAccount)),
      ),
    );
    await tester.tap(find.text(_tileLabel));
    await tester.pumpAndSettle();
  }

  testWidgets('nothing is deleted without a confirmation', (tester) async {
    var calls = 0;
    await open(tester, () async {
      calls++;
      return null;
    });
    await tester.tap(find.text('Бекор кардан'));
    await tester.pumpAndSettle();

    expect(calls, 0);
    expect(restarts, 0);
  });

  testWidgets('a confirmed deletion runs once and restarts the app', (
    tester,
  ) async {
    var calls = 0;
    final answer = Completer<String?>();
    await open(tester, () {
      calls++;
      return answer.future;
    });
    await tester.tap(find.text(_confirmLabel));
    await tester.pump(const Duration(milliseconds: 400));

    // The back button must not hide a deletion that is still running.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    answer.complete(null);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(restarts, 1);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a failed deletion says why and keeps the user in', (
    tester,
  ) async {
    await open(tester, () async => 'Сервер дастрас нест');
    await tester.tap(find.text(_confirmLabel));
    await tester.pumpAndSettle();

    expect(find.text('Сервер дастрас нест'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(restarts, 0);
  });

  test('the phone forgets the profile and the pictures, not the language',
      () async {
    final folder = Directory.systemTemp.createTempSync('intertaxi-delete-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final avatar = File('${folder.path}/user_avatar')..writeAsStringSync('x');
    final car = File('${folder.path}/car.jpg')..writeAsStringSync('x');
    SharedPreferences.setMockInitialValues({
      'user_name': 'Али',
      'user_avatar_path': avatar.path,
      'user_avatar_base64': 'eA==',
      'driver_car_photo_2': car.path,
      'dark_theme': true,
    });

    await AccountDeletion.clearLocalData();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'dark_theme'});
    expect(avatar.existsSync(), isFalse);
    expect(car.existsSync(), isFalse);
  });

  testWidgets('the driver settings offer the deletion', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text(_tileLabel),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(_tileLabel), findsOneWidget);
  });
}
