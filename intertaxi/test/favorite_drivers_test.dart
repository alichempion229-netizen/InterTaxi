import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/screens/favorite_drivers_screen.dart';
import 'package:intertaxi/widgets/favorite_driver_button.dart';

void main() {
  void smallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('the heart adds and removes the driver', (tester) async {
    final removed = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FavoriteDriverButton(
            tripId: 't1',
            find: (_) async => '',
            add: (_) async => 'f1',
            remove: (id) async {
              removed.add(id);
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(removed, ['f1']);
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
  });

  testWidgets('a signed-out reader sees no heart', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FavoriteDriverButton(tripId: 't1', find: (_) async => null),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('the list shows drivers, with or without a ride', (
    tester,
  ) async {
    smallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: FavoriteDriversScreen(
          load: () async => [
            {
              'id': 'f1',
              'name': 'Фаррух',
              'rating': 4.8,
              'rating_count': 12,
              'trips': [
                {
                  'from_location': 'Кӯлоб',
                  'to_location': 'Душанбе',
                  'departure_time': '2099-10-08T08:00:00',
                  'price': 100,
                },
              ],
            },
            {'id': 'f2', 'name': 'Сино', 'trips': <dynamic>[]},
          ],
          remove: (_) async => true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Фаррух'), findsOneWidget);
    expect(find.text('Ҳоло эълони фаъол надорад'), findsOneWidget);
    await tester.tap(find.byTooltip('Нест кардан').first);
    await tester.pump();
    expect(find.text('Фаррух'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
