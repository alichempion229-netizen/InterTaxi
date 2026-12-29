import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/models/driver_ride_model.dart';
import 'package:intertaxi/widgets/driver_ride_card.dart';
import 'package:intertaxi/widgets/route_alert_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => AppLocalizations.language.value = 'tg');

  Future<void> pumpCard(WidgetTester tester, Map<String, dynamic> extra) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ride = DriverRide.fromMap({
      'id': 't1',
      'driver_name': 'Фирӯз',
      'driver_phone': '',
      'from_location': 'Кӯлоб',
      'to_location': 'Душанбе',
      'departure_time': '2099-01-01T08:00:00',
      'price': 100,
      'available_seats': 3,
      ...extra,
    });
    // The details screen reads the rating from this map.
    expect(ride.toMap()['driver_rating'], ride.driverRating);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverRideCard(
            ride: ride,
            searchFrom: 'Кӯлоб',
            searchTo: 'Душанбе',
          ),
        ),
      ),
    );
  }

  testWidgets('the ride card shows the rating and no phone', (tester) async {
    await pumpCard(tester, {'driver_rating': 4.8, 'driver_rating_count': 12});
    expect(find.text('4.8 (12)'), findsOneWidget);
    expect(find.textContaining('тел:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a driver without reviews says so', (tester) async {
    await pumpCard(tester, const {});
    expect(find.text('Ҳоло баҳо нест'), findsOneWidget);
  });

  Future<void> pumpButton(
    WidgetTester tester,
    Future<String?> Function() onSubscribe,
  ) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(child: RouteAlertButton(onSubscribe: onSubscribe)),
      ),
    ),
  );

  testWidgets('one tap subscribes and keeps the button off', (tester) async {
    var calls = 0;
    await pumpButton(tester, () async {
      calls++;
      return null;
    });
    await tester.tap(find.text('Хабарам диҳед'));
    await tester.pump();
    expect(find.text('Хабар медиҳем'), findsOneWidget);
    await tester.tap(find.text('Хабар медиҳем'));
    expect(calls, 1);
  });

  testWidgets('a failure can be tried again', (tester) async {
    await pumpButton(tester, () async => 'Хатогӣ');
    await tester.tap(find.text('Хабарам диҳед'));
    await tester.pump();
    expect(find.text('Хатогӣ'), findsOneWidget);
    expect(find.text('Хабарам диҳед'), findsOneWidget);
  });
}
