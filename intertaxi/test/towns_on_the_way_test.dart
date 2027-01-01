import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/models/driver_ride_model.dart';
import 'package:intertaxi/screens/trip_detail_screen.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/utils/trip_part.dart';
import 'package:intertaxi/widgets/city_selection_modal.dart';
import 'package:intertaxi/widgets/driver_ride_card.dart';
import 'package:intertaxi/widgets/stops_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The same trip as in backend/test_towns_on_the_way.py.
final trip = <String, dynamic>{
  'id': 't1',
  'driver_name': 'Фирӯз',
  'from_location': 'Душанбе',
  'to_location': 'Кӯлоб',
  'departure_time': '2099-10-08T08:00:00',
  'duration_minutes': 200,
  'price': 100,
  'available_seats': 4,
  'status': 'active',
  'stops': [
    {'name': 'Ваҳдат', 'share': 170},
    {'name': 'Норак', 'share': 430},
    {'name': 'Данғара', 'share': 610},
  ],
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    AppLocalizations.language.value = 'tg';
    ThemeSetting.dark.value = false;
  });

  // The test font is wider than the real one, so the details get more room.
  void phone(WidgetTester tester, {Size size = const Size(360, 640)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  test('towns of the Dushanbe - Kulob road come in driving order', () {
    final names = [for (final t in townsBetween('Душанбе', 'Кӯлоб')) t.name];
    expect(names, containsAllInOrder(['Ваҳдат', 'Норак', 'Данғара']));
    expect(names, isNot(contains('Хуҷанд')));
    expect(names, isNot(contains('Бохтар')));
    expect([
      for (final t in townsBetween('Душанбе', 'Хуҷанд')) t.name,
    ], allOf(contains('Истаравшан'), isNot(contains('Ҳисор'))));
    final back = [for (final t in townsBetween('Кӯлоб', 'Душанбе')) t.name];
    expect(back, containsAllInOrder(['Данғара', 'Норак', 'Ваҳдат']));
  });

  test('every route gives stops that the server accepts', () {
    for (final from in tajikCities) {
      for (final to in tajikCities) {
        final stops = stopsFor(from, to, tajikCities);
        expect(stops.length, lessThanOrEqualTo(maxTripStops));
        var last = 0;
        for (final stop in stops) {
          expect(stop.share, inExclusiveRange(last, 1000));
          expect(stop.name, isNot(anyOf(from, to)));
          last = stop.share;
        }
      }
    }
  });

  test('a part of the route has the same price and time as on the server', () {
    final part = tripPart(trip, ' ваҳдат', 'Данғара')!;
    expect((part['from_location'], part['to_location']), ('Ваҳдат', 'Данғара'));
    expect(part['price'], 44);
    expect(DateTime.parse(part['departure_time']), DateTime(2099, 10, 8, 8, 34));
    expect(part['duration_minutes'], 88);
    expect(tripPart(trip, 'Норак', 'Кӯлоб')!['price'], 57);
    final ride = DriverRide.fromMap(part);
    expect(ride.isExactMatch('Ваҳдат', 'Данғара'), isFalse);
    expect(ride.toMap()['route_from'], 'Душанбе');
  });

  test('the whole route is unchanged and other ways do not match', () {
    expect(identical(tripPart(trip, 'Душанбе', 'Кӯлоб'), trip), isTrue);
    expect(tripPart(trip, 'Данғара', 'Ваҳдат'), isNull);
    expect(tripPart(trip, 'Ваҳдат', 'Ваҳдат'), isNull);
    expect(tripPart(trip, 'Хуҷанд', 'Кӯлоб'), isNull);
    // An older server sends no towns.
    final old = {...trip}..remove('stops');
    expect(tripPart(old, 'Ваҳдат', 'Кӯлоб'), isNull);
    expect(tripPart(old, 'Душанбе', 'Кӯлоб'), isNotNull);
  });

  test('an announcement keeps its towns and turns them round', () {
    final order = Order.fromJson(
      Order(
        id: 'a', fromLocation: 'Душанбе', toLocation: 'Кӯлоб', price: '100',
        duration: '', seats: 3, notes: '', createdAt: '',
        stops: const ['Ваҳдат', 'Норак'],
      ).copyWith(seats: 2).toJson(),
    );
    expect(order.stops, ['Ваҳдат', 'Норак']);
    expect(order.returnTrip().stops, ['Норак', 'Ваҳдат']);
    expect(Order.fromJson(const {}).stops, isEmpty);
  });

  for (final code in ['tg', 'ru', 'en']) {
    for (final dark in [false, true]) {
      testWidgets('the driver picks towns and sees prices ($code, $dark)', (
        tester,
      ) async {
        phone(tester);
        AppLocalizations.language.value = code;
        ThemeSetting.dark.value = dark;
        var chosen = <String>{};
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (context, setState) => StopsCard(
                    from: 'Душанбе',
                    to: 'Кӯлоб',
                    price: 100,
                    chosen: chosen,
                    onChanged: (value) => setState(() => chosen = value),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('stop-Норак')));
        await tester.pumpAndSettle();
        expect(chosen, {'Норак'});
        expect(find.textContaining('${tr('Душанбе')} → ${tr('Норак')}'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('stop-Норак')));
        await tester.pumpAndSettle();
        expect(chosen, isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the form shows towns only after both places', (tester) async {
    phone(tester);
    Future<void> open(Order? template) => tester.pumpWidget(
      MaterialApp(
        home: CreateOrderScreen(
          key: UniqueKey(),
          driverName: 'Ронанда',
          driverPhone: '992900000001',
          template: template,
        ),
      ),
    );
    await open(null);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(StopsCard), findsNothing);
    await open(
      Order(
        id: '', fromLocation: 'Душанбе', toLocation: 'Кӯлоб', price: '100',
        duration: '', seats: 3, notes: '', createdAt: '',
        stops: const ['Данғара'],
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final chip = tester.widget<FilterChip>(
      find.byKey(const ValueKey('stop-Данғара'), skipOffstage: false),
    );
    expect(chip.selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card and the details show the part and the whole route', (
    tester,
  ) async {
    phone(tester, size: const Size(480, 900));
    final ride = DriverRide.fromMap(tripPart(trip, 'Ваҳдат', 'Данғара')!);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverRideCard(
            ride: ride,
            searchFrom: 'Ваҳдат',
            searchTo: 'Данғара',
          ),
        ),
      ),
    );
    expect(find.text('Ваҳдат'), findsOneWidget);
    expect(find.text('44 сомонӣ'), findsOneWidget);
    expect(find.text('Дар роҳи Душанбе → Кӯлоб'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      MaterialApp(home: TripDetailScreen(trip: ride.toMap())),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('44 сомонӣ'), findsOneWidget);
    expect(
      find.text('Мошин аз Душанбе то Кӯлоб меравад. Вақт тақрибӣ аст.'),
      findsOneWidget,
    );
    expect(find.textContaining('08:34'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the details of a whole route list the towns', (tester) async {
    phone(tester, size: const Size(480, 900));
    await tester.pumpWidget(MaterialApp(home: TripDetailScreen(trip: trip)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Дар роҳ: Ваҳдат, Норак, Данғара'), findsOneWidget);
    expect(find.text('100 сомонӣ'), findsOneWidget);
  });
}
