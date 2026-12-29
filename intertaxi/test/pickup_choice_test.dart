import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/screens/trip_detail_screen.dart';
import 'package:intertaxi/services/phone_dialer.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/widgets/pickup_choice_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('intertaxi/phone');

void main() {
  late List<Object?> dialled;

  setUpAll(() async {
    final font = FontLoader('Inter');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
      final bytes = File('assets/fonts/Inter_18pt-$weight.ttf');
      font.addFont(
        Future.value(ByteData.sublistView(bytes.readAsBytesSync())),
      );
    }
    await font.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dialled = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          dialled.add(call.arguments);
          return true;
        });
  });

  tearDown(() {
    AppLocalizations.language.value = 'tg';
    ThemeSetting.dark.value = false;
  });

  void smallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> openDialog(WidgetTester tester) async {
    smallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Inter'),
        home: const TripDetailScreen(
          trip: {
            'id': 't1',
            'status': 'active',
            'available_seats': 3,
            'driver_phone': '992900000001',
            'from_location': 'Кӯлоб',
            'to_location': 'Душанбе',
          },
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text(tr('Брон кардан')));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
  }

  testWidgets('call option is offered and does not call a failed booking', (
    tester,
  ) async {
    await openDialog(tester);
    expect(find.text('то аз хона барад'), findsOneWidget);
    await tester.tap(find.text('Занг задан ба ронанда'));
    await tester.pumpAndSettle();
    expect(dialled, isEmpty);
    await close(tester);
  });

  testWidgets('the sent screen shows the number and calls it', (tester) async {
    smallScreen(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: BookingSentScreen(
          requestedSeats: 1,
          from: 'Кӯлоб',
          to: 'Душанбе',
          driverPhone: '992900000001',
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('992900000001'));
    await tester.pump();
    expect(dialled, ['+992900000001']);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('station option and cancel do not call', (tester) async {
    await openDialog(tester);
    await tester.tap(find.text('Бекор кардан'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('Брон кардан'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Худам ба вокзал меоям'));
    await tester.pumpAndSettle();
    // The booking was sent; without a server it ends with an error message.
    expect(find.byType(SnackBar), findsOneWidget);
    expect(dialled, isEmpty);
    await close(tester);
  });

  for (final code in ['tg', 'ru', 'en']) {
    testWidgets('the choice window fits a small screen in $code', (
      tester,
    ) async {
      AppLocalizations.language.value = code;
      ThemeSetting.dark.value = true;
      await openDialog(tester);
      expect(find.text(tr('Аз куҷо савор мешавед?')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }

  testWidgets('driver sees the choice in the messages and the request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const booking = {
      'id': 'b1',
      'passenger_name': 'Фирӯз',
      'passenger_phone': '992900000002',
      'from_location': 'Кӯлоб',
      'to_location': 'Душанбе',
      'pickup': 'home',
      'status': 'pending',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: DriverHomeScreen(
          driverName: 'Ронанда',
          driverPhone: '',
          initialMessagesTab: true,
          fetchBookings: (_) async => [booking],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Аз хона гирифтан лозим'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: BookingDecisionScreen(booking: booking, driverId: ''),
      ),
    );
    expect(find.text('Аз хона гирифтан лозим'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  test('phone numbers and choices', () {
    expect(PhoneDialer.normalize('+992 90 000-00-01'), '+992900000001');
    expect(PhoneDialer.normalize('900000001'), '900000001');
    expect(PhoneDialer.normalize(''), '');
    expect(pickupTextForDriver('station'), 'Ба вокзал меояд');
    expect(pickupTextForDriver(null), isNull);
  });
}
