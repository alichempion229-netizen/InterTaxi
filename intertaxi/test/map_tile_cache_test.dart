import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/map_tile_cache.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.statuses);

  final List<int> statuses;
  final agents = <Object?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    agents.add(options.headers['User-Agent']);
    return ResponseBody.fromBytes([1], statuses[agents.length - 1]);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<_Adapter> get(List<int> statuses) async {
    final adapter = _Adapter(statuses);
    final provider = MapTileCache.provider(
      MemCacheStore(),
      adapter: adapter,
      retryDelay: Duration.zero,
    );
    try {
      await provider.dio.get<List<int>>(
        'https://tile.openstreetmap.org/1/1/1.png',
        options: Options(responseType: ResponseType.bytes),
      );
    } on DioException catch (_) {
      // Counted by the adapter.
    }
    return adapter;
  }

  test('a failed tile is asked for again', () async {
    expect((await get([503, 200])).agents, hasLength(2));
  });

  test('it gives up after three tries and never retries a refusal', () async {
    expect((await get([503, 503, 503, 200])).agents, hasLength(3));
    expect((await get([403, 200])).agents, hasLength(1));
  });

  test('every request names the app', () async {
    expect((await get([200])).agents.single, contains('com.intertaxi.app'));
  });

  test('a stalled request is given up on', () {
    final options = MapTileCache.provider(MemCacheStore()).dio.options;

    expect(options.connectTimeout, isNotNull);
    expect(options.receiveTimeout, isNotNull);
  });
}
