import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/lost_item.dart';

Widget _app(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('passenger writes what was left and sees it waiting', (
    tester,
  ) async {
    final sent = <String>[];
    await tester.pumpWidget(
      _app(
        LostItemPassenger(
          booking: {'id': 'b1'},
          report: (id, text) async {
            sent.add('$id:$text');
            return {'ok': true};
          },
        ),
      ),
    );

    await tester.tap(find.text('Чизам дар мошин монд'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Сумка');
    await tester.tap(find.text('Фиристодан'));
    await tester.pumpAndSettle();

    expect(sent, ['b1:Сумка']);
    expect(find.textContaining('Чизи мондагӣ: Сумка'), findsOneWidget);
  });

  testWidgets('driver answers that the thing is in the car', (tester) async {
    final booking = <String, dynamic>{
      'id': 'b1',
      'lost_item': 'Сумка',
      'lost_item_status': 'open',
    };
    await tester.pumpWidget(
      _app(
        LostItemDriver(booking: booking, reply: (id, found) async => {'ok': true}),
      ),
    );

    await tester.tap(find.text('Ёфтам'));
    await tester.pumpAndSettle();

    expect(booking['lost_item_status'], 'found');
  });
}
