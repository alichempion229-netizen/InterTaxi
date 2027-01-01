import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/map_tile_cache.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/widgets/map_tiles.dart';
import 'package:latlong2/latlong.dart';

/// Answers like a tile server, with one plain land-coloured tile.
class _Server implements HttpClientAdapter {
  _Server(this.tile, {this.hold = false});

  final Uint8List tile;
  final bool hold;
  final asked = <String>[];
  final open = <Completer<void>>[];
  final failOnce = <String>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.path);
    if (failOnce.remove(options.path)) {
      throw const SocketException('offline');
    }
    if (hold) {
      final gate = Completer<void>();
      open.add(gate);
      await gate.future;
    }
    return ResponseBody.fromBytes(tile, 200);
  }

  @override
  void close({bool force = false}) {}
}

Future<Uint8List> _tile(Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final image = await recorder.endRecording().toImage(256, 256);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  const land = Color(0xFFF2EFE9);
  tearDown(() => ThemeSetting.dark.value = false);

  Future<Color> centre(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = (await image.toByteData())!;
      final at = (image.height ~/ 2 * image.width + image.width ~/ 2) * 4;
      return Color.fromARGB(
        data.getUint8(at + 3),
        data.getUint8(at),
        data.getUint8(at + 1),
        data.getUint8(at + 2),
      );
    }))!;
  }

  Widget map(Future<dynamic> provider) => MaterialApp(
    home: RepaintBoundary(
      key: const ValueKey('shot'),
      child: FlutterMap(
        options: const MapOptions(
          backgroundColor: Color(0xFFFF00FF),
          initialCenter: LatLng(38.2, 69.2),
          initialZoom: 8,
        ),
        children: [MapTiles(provider: provider.then((value) => value))],
      ),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the map shows in light, in dark and after switching', (
    tester,
  ) async {
    final tile = (await tester.runAsync(() => _tile(land)))!;
    final server = _Server(tile);
    final provider = Future.value(
      MapTileCache.provider(MemCacheStore(), adapter: server),
    );
    await tester.pumpWidget(map(provider));
    await settle(tester);
    expect(await centre(tester), land);
    final asked = server.asked.length;

    ThemeSetting.dark.value = true;
    await tester.pumpWidget(map(provider));
    await tester.pump();
    // At once, without loading anything again.
    final dark = await centre(tester);
    expect(server.asked, hasLength(asked));
    expect(dark.computeLuminance(), lessThan(0.05));
    expect(dark, isNot(const Color(0xFFFF00FF)));
    expect(dark.b, greaterThan(dark.r));

    // A screen first opened in the dark theme.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(map(provider));
    await settle(tester);
    expect(await centre(tester), dark);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('one lost tile does not take the others away', (tester) async {
    final tile = (await tester.runAsync(() => _tile(land)))!;
    final server = _Server(tile);
    server.failOnce.add('https://tile.openstreetmap.org/8/176/98.png');
    await tester.pumpWidget(
      map(
        Future.value(MapTileCache.provider(MemCacheStore(), adapter: server)),
      ),
    );
    await settle(tester);
    await tester.pump(const Duration(seconds: 9));
    await settle(tester);

    final counts = <String, int>{};
    for (final url in server.asked) {
      counts[url] = (counts[url] ?? 0) + 1;
    }
    expect(counts.remove('https://tile.openstreetmap.org/8/176/98.png'), 2);
    expect(counts.values.toSet(), {1});
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  group('the queue', () {
    Future<void> turn() =>
        Future<void>.delayed(const Duration(milliseconds: 20));

    test('runs a few at a time and what is on the screen goes first', () async {
      final server = _Server(Uint8List(1), hold: true);
      final dio = MapTileCache.provider(MemCacheStore(), adapter: server).dio;
      Future<void> get(String name, {bool later = false}) => dio.get<List<int>>(
        'https://tile/$name',
        options: Options(
          responseType: ResponseType.bytes,
          extra: {TileQueue.background: later},
        ),
      );
      final all = [
        for (var i = 0; i < 4; i++) get('later$i', later: true),
        for (var i = 0; i < 9; i++) get('now$i'),
      ];
      await turn();
      await turn();
      expect(server.open, hasLength(TileQueue.maxRunning));
      expect(server.asked.where((url) => url.contains('later')).length, 2);
      for (var i = 0; i < all.length; i++) {
        server.open[i].complete();
        await turn();
        await turn();
      }
      await Future.wait(all);
      expect(server.asked.sublist(11).every((u) => u.contains('later')), isTrue);
    });

    test('a tile that left the screen gives up its place', () async {
      final server = _Server(Uint8List(1), hold: true);
      final dio = MapTileCache.provider(MemCacheStore(), adapter: server).dio;
      final token = CancelToken();
      final running = [
        for (var i = 0; i < TileQueue.maxRunning; i++)
          dio.get<List<int>>(
            'https://tile/$i',
            options: Options(responseType: ResponseType.bytes),
          ),
      ];
      final gone = expectLater(
        dio.get<List<int>>('https://tile/gone', cancelToken: token),
        throwsA(isA<DioException>()),
      );
      await turn();
      token.cancel();
      await gone;
      for (final gate in server.open) {
        gate.complete();
      }
      await Future.wait(running);
      expect(server.asked.any((url) => url.contains('gone')), isFalse);
    });
  });
}
