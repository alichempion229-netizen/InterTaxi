import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/widgets/return_trip_dialog.dart';

void main() {
  test('the return trip swaps the cities and leaves the time empty', () {
    final back = Order(
      id: 't1',
      fromLocation: 'Бохтар',
      toLocation: 'Душанбе',
      price: '50',
      duration: '1 соат',
      seats: 1,
      notes: '',
      createdAt: '',
      departureTime: '2026-12-31T08:00:00',
      parcelPrice: 20,
      womenFamilies: true,
    ).returnTrip(bookedSeats: 3);

    expect(back.id, isEmpty);
    expect(back.fromLocation, 'Душанбе');
    expect(back.toLocation, 'Бохтар');
    expect(back.price, '50');
    expect(back.seats, 4);
    expect(back.departureTime, isEmpty);
    expect(back.parcelPrice, 20);
    expect(back.womenFamilies, isTrue);
  });

  Future<List<bool>> openDialog(WidgetTester tester) async {
    final answers = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await showReturnTripDialog(
                context,
                from: 'Душанбе',
                to: 'Бохтар',
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('shows the way back without a passenger count', (tester) async {
    await openDialog(tester);

    expect(find.text('Душанбе → Бохтар'), findsOneWidget);
    expect(find.textContaining('мусофир'), findsNothing);
  });

  testWidgets('answers true only for the publish button', (tester) async {
    final answers = await openDialog(tester);
    await tester.tap(find.text('Эълони бозгашт'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ҳоло не'));
    await tester.pumpAndSettle();

    expect(answers, [true, false]);
  });
}
