import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/street_passengers.dart';

void main() {
  final add = find.byKey(const ValueKey('street-add'));
  final remove = find.byKey(const ValueKey('street-remove'));

  Future<void> show(
    WidgetTester tester, {
    int count = 0,
    int free = 3,
    required Future<void> Function(int) onChange,
  }) {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StreetPassengerCounter(
            count: count,
            freeSeats: free,
            onChange: onChange,
          ),
        ),
      ),
    );
  }

  testWidgets('a double tap counts one passenger', (tester) async {
    final sent = <int>[];
    final answer = Completer<void>();
    await show(
      tester,
      onChange: (delta) {
        sent.add(delta);
        return answer.future;
      },
    );
    expect(remove, findsNothing);
    await tester.tap(add);
    await tester.tap(add);
    expect(sent, [1]);
    answer.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a full car takes no more, but can be corrected', (
    tester,
  ) async {
    final sent = <int>[];
    await show(
      tester,
      count: 2,
      free: 0,
      onChange: (delta) async => sent.add(delta),
    );
    await tester.tap(add);
    await tester.tap(remove);
    await tester.pump();
    expect(sent, [-1]);
    expect(tester.takeException(), isNull);
  });
}
