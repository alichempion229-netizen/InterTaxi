import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/driver_reliability.dart';
import 'package:intertaxi/widgets/report_user.dart';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('the badge shows finished and cancelled trips', (tester) async {
    await tester.pumpWidget(_app(const DriverReliability(
      trip: {'driver_completed_trips': 12, 'driver_cancelled_trips': 2},
      color: Colors.black,
    )));

    expect(find.text('12 сафар анҷом шуд · 2 бор бекор кард'), findsOneWidget);
  });

  testWidgets('a new driver has no numbers to show', (tester) async {
    await tester.pumpWidget(_app(const DriverReliability(
      trip: {}, color: Colors.black,
    )));

    expect(find.byType(Text), findsNothing);
  });

  testWidgets('a report is sent and a block can be undone', (tester) async {
    Map<String, Object>? sent;
    String? unblocked;
    await tester.pumpWidget(_app(ReportUserButton(
      bookingId: 'b1',
      send: (body) async {
        sent = body;
        return {'ok': true, 'block_id': 'x1'};
      },
      unblock: (id) async {
        unblocked = id;
        return true;
      },
    )));

    await tester.tap(find.text('Шикоят'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Рондани хатарнок'));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Фиристодани шикоят'));
    await tester.pumpAndSettle();

    expect(sent, {
      'booking_id': 'b1',
      'reason': 'danger',
      'note': '',
      'block': true,
    });
    await tester.tap(find.text('Кушодани блок'));
    await tester.pumpAndSettle();
    expect(unblocked, 'x1');
  });
}
