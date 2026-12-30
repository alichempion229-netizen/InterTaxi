import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/models/driver_ride_model.dart';
import 'package:intertaxi/utils/next_departure.dart';
import 'package:intertaxi/widgets/seat_picker.dart';
import 'package:intertaxi/widgets/sos_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => AppLocalizations.language.value = 'tg');

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<Set<String> Function()> pumpSeats(
    WidgetTester tester, {
    int maxSeats = 2,
    int seatTotal = 4,
  }) async {
    phone(tester);
    var selected = {'back_left'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SeatPicker(
              seatTotal: seatTotal,
              taken: const {'front'},
              selected: selected,
              maxSeats: maxSeats,
              onChanged: (value) => setState(() => selected = value),
            ),
          ),
        ),
      ),
    );
    return () => selected;
  }

  Finder seat(String code) => find.byKey(ValueKey('seat-$code'));

  testWidgets('a taken seat cannot be chosen', (tester) async {
    final selected = await pumpSeats(tester);
    await tester.tap(seat('front'));
    await tester.pump();
    expect(selected(), {'back_left'});
  });

  testWidgets('choosing stops at the free seats and keeps one', (tester) async {
    final selected = await pumpSeats(tester);
    await tester.tap(seat('back_left'));
    await tester.pump();
    expect(selected(), {'back_left'});
    await tester.tap(seat('back_middle'));
    await tester.pump();
    await tester.tap(seat('back_right'));
    await tester.pump();
    expect(selected(), {'back_middle', 'back_right'});
  });

  for (final code in ['tg', 'ru', 'en']) {
    testWidgets('a big car shows row three and fits in $code', (tester) async {
      AppLocalizations.language.value = code;
      await pumpSeats(tester, seatTotal: 7);
      expect(seat('third_4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('seat names for the driver', () {
    expect(seatNames(['front', 'back_left']), 'Пеш, Қафо чап');
    expect(seatNames(null), '');
    expect(carSeatCodes(4).length, 4);
  });

  testWidgets('SOS calls only after a service is picked', (tester) async {
    phone(tester);
    final dialled = <Object?>[];
    const channel = MethodChannel('intertaxi/phone');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      dialled.add(call.arguments);
      return true;
    });
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Center(child: SosButton()))),
    );
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(dialled, isEmpty);
    await tester.tap(find.text('102'));
    await tester.pumpAndSettle();
    expect(dialled, ['102']);
  });

  test('a repeated trip leaves at the next same time', () {
    final now = DateTime(2027, 1, 10, 9);
    expect(
      nextDepartureLike('2026-12-01T14:30:00', now),
      DateTime(2027, 1, 10, 14, 30),
    );
    expect(
      nextDepartureLike('2026-12-01T08:00:00', now),
      DateTime(2027, 1, 11, 8),
    );
    expect(nextDepartureLike('', now), isNull);
  });

  test('the ride keeps the seats and the option for the details page', () {
    final map = DriverRide.fromMap({
      'women_families': true,
      'taken_seats': ['front'],
      'free_seats': 2,
      'seat_total': 3,
    }).toMap();
    expect(map['women_families'], isTrue);
    expect(map['taken_seats'], ['front']);
    expect((map['free_seats'], map['seat_total']), (2, 3));
  });

  testWidgets('repeating fills the announcement form', (tester) async {
    phone(tester);
    final order = Order.fromJson(
      jsonDecode(
            jsonEncode(
              Order(
                id: 'a',
                fromLocation: 'Кӯлоб',
                toLocation: 'Душанбе',
                price: '120 сомонӣ',
                duration: '',
                seats: 1,
                completedSeats: 2,
                notes: '',
                createdAt: '',
                departureTime: '2026-12-01T08:00:00',
                womenFamilies: true,
              ).toJson(),
            ),
          )
          as Map<String, dynamic>,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CreateOrderScreen(
          driverName: 'Ронанда',
          driverPhone: '',
          template: order,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Кӯлоб'), findsOneWidget);
    expect(find.text('Душанбе'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byKey(const ValueKey('women-families'))).value,
      isTrue,
    );
  });
}
