import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/recent_routes.dart';
import 'package:intertaxi/widgets/city_selection_modal.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('keeps the last three routes, newest first, without repeats', () async {
    for (final route in [
      ('Бохтар', 'Душанбе'),
      ('Душанбе', 'Кӯлоб'),
      ('Хуҷанд', 'Душанбе'),
      ('Бохтар', 'Душанбе'),
      ('Ваҳдат', 'Душанбе'),
    ]) {
      await RecentRoutes.add(route.$1, route.$2);
    }

    expect(await RecentRoutes.load(), [
      (from: 'Ваҳдат', to: 'Душанбе'),
      (from: 'Бохтар', to: 'Душанбе'),
      (from: 'Хуҷанд', to: 'Душанбе'),
    ]);
  });

  testWidgets('a recent route in the city list picks both cities', (
    tester,
  ) async {
    RecentRoute? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCitySelectionSheet(
                context: context,
                title: 'Аз куҷо меравед?',
                recentRoutes: const [(from: 'Бохтар', to: 'Душанбе')],
                onRoutePicked: (route) => picked = route,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Масирҳои охирин'), findsOneWidget);

    await tester.tap(find.text('Бохтар → Душанбе'));
    await tester.pumpAndSettle();

    expect(picked, (from: 'Бохтар', to: 'Душанбе'));
    expect(find.text('Масирҳои охирин'), findsNothing);
  });
}
