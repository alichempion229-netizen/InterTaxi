import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> booking(String status) => {
  'id': 'b1',
  'trip_id': 't1',
  'passenger_name': 'Фирӯз',
  'requested_seats': 2,
  'status': status,
};

Future<void> openMessages(WidgetTester tester, DriverHomeScreen screen) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  // The screen starts loading half a second after its first frame.
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('driver accepts a seat request from the messages page', (
    tester,
  ) async {
    bool? answer;
    await openMessages(
      tester,
      DriverHomeScreen(
        driverName: 'Ронанда',
        driverPhone: '',
        initialMessagesTab: true,
        fetchBookings: (_) async => [
          booking(answer == null ? 'pending' : 'approved'),
        ],
        decideBooking: ({required bookingId, required approved}) async {
          answer = approved;
          return {'ok': true, 'booking': booking('approved')};
        },
      ),
    );

    expect(find.text('Фирӯз ҷойи сафарро брон кард'), findsOneWidget);
    await tester.tap(find.text('Қабул кардан'));
    await tester.pump();
    await tester.pump();

    expect(answer, isTrue);
    expect(find.text('Брон тасдиқ шуд'), findsOneWidget);
    expect(find.text('Қабул кардан'), findsNothing);
    await close(tester);
  });

  testWidgets('clearing the messages keeps a request without an answer', (
    tester,
  ) async {
    await openMessages(
      tester,
      DriverHomeScreen(
        driverName: 'Ронанда',
        driverPhone: '',
        initialMessagesTab: true,
        fetchBookings: (_) async => [
          booking('pending'),
          {...booking('approved'), 'id': 'b2', 'passenger_name': 'Зафар'},
        ],
      ),
    );
    expect(find.text('Зафар ҷойи сафарро брон кард'), findsOneWidget);

    await tester.tap(find.byTooltip('Ҳамаашро тоза кардан'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Зафар ҷойи сафарро брон кард'), findsNothing);
    expect(find.text('Фирӯз ҷойи сафарро брон кард'), findsOneWidget);
    expect(find.text('Қабул кардан'), findsOneWidget);
    await close(tester);
  });

  testWidgets('messages page says when messages could not be loaded', (
    tester,
  ) async {
    await openMessages(
      tester,
      DriverHomeScreen(
        driverName: 'Ронанда',
        driverPhone: '',
        initialMessagesTab: true,
        fetchBookings: (_) async => null,
      ),
    );

    expect(
      find.text('Паёмҳо бор нашуданд. Интернетро санҷед.'),
      findsOneWidget,
    );
    await close(tester);
  });
}
