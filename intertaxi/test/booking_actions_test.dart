import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/booking_actions.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget child) {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  }

  testWidgets('cancelling asks why and sends the code', (tester) async {
    final sent = <String>[];
    await show(
      tester,
      CancelBookingButton(onCancel: (reason) async => sent.add(reason)),
    );
    await tester.tap(find.text('Бекор кардани брон'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мошини дигар ёфтам'));
    await tester.pumpAndSettle();
    expect(sent, ['other_car']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing the reasons cancels nothing', (tester) async {
    final sent = <String>[];
    await show(
      tester,
      CancelBookingButton(onCancel: (reason) async => sent.add(reason)),
    );
    await tester.tap(find.text('Бекор кардани брон'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
  });

  testWidgets('no-show is confirmed first and can be undone', (tester) async {
    final sent = <bool>[];
    await show(
      tester,
      NoShowButton(
        marked: false,
        onChange: (value) async {
          sent.add(value);
          return true;
        },
      ),
    );
    await tester.tap(find.text('Наомад'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Не'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);

    await tester.tap(find.text('Наомад'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ҳа'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Қайди «Наомад»-ро бекор кардан'));
    await tester.pumpAndSettle();
    expect(sent, [true, false]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the warning shows only after a missed ride', (tester) async {
    await show(tester, const NoShowWarning(count: 0));
    expect(find.byType(Text), findsNothing);
    await show(tester, const NoShowWarning(count: 2));
    expect(find.text('⚠️ Ин мусофир 2 бор наомадааст'), findsOneWidget);
  });
}
