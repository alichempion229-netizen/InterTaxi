import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/screens/route_screen.dart';
import 'package:intertaxi/widgets/snow_overlay.dart';

class _FailedTile extends Fake implements TileImage {
  @override
  TileCoordinates get coordinates => const TileCoordinates(1, 1, 7);
}

void main() {
  testWidgets('a failed map tile does not rebuild the whole tile layer', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RouteScreen(fromCity: 'Душанбе', toCity: 'Кӯлоб'),
      ),
    );
    await tester.pump();
    TileLayer layer() => tester.widget<TileLayer>(find.byType(TileLayer));
    final key = layer().key;

    layer().errorTileCallback!(
      _FailedTile(),
      const SocketException('offline'),
      null,
    );
    await tester.pump(const Duration(seconds: 4));

    expect(layer().key, key);
    // Snow is painted after the map, so it falls over it.
    final stack = tester.widget<Stack>(
      find.ancestor(of: find.byType(FlutterMap), matching: find.byType(Stack)).first,
    );
    final map = stack.children.indexWhere((child) => child is FlutterMap);
    final snow = stack.children.indexWhere(
      (child) => child is Positioned && child.child is SnowLayer,
    );
    expect(snow, greaterThan(map));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 15));
  });
}
