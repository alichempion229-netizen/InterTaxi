import 'dart:io';
import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter_map_cache/flutter_map_cache.dart';
import 'package:http_cache_file_store/http_cache_file_store.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

class MapTileCache {
  static const _maxCacheBytes = 500 * 1024 * 1024;
  static const _maxPrefetchTilesPerZoom = 16;
  static const _userAgent = 'flutter_map (com.intertaxi.app)';
  static const _tileUrl = 'https://tile.openstreetmap.org';
  static final Future<FileCacheStore> _store = _createStore();
  static bool _pruned = false;

  static Future<FileCacheStore> get store async {
    final cacheStore = await _store;
    // Reading the whole cache is slow, so it happens once per start.
    if (!_pruned) {
      _pruned = true;
      unawaited(_pruneCache());
    }
    return cacheStore;
  }

  /// Saved tiles first. A request that stalls or fails is tried again, so no
  /// hole is left in the map.
  static CachedTileProvider provider(
    CacheStore store, {
    HttpClientAdapter? adapter,
    Duration retryDelay = const Duration(milliseconds: 600),
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 10),
        // OpenStreetMap refuses requests that do not name the app.
        headers: {'User-Agent': _userAgent},
      ),
    );
    if (adapter != null) dio.httpClientAdapter = adapter;
    return CachedTileProvider(
      store: store,
      dio: dio,
      maxStale: const Duration(days: 30),
      interceptors: [_RetryTiles(dio, retryDelay)],
    );
  }

  static Future<void> prefetchRoute(List<LatLng> route) async {
    if (route.length < 2) return;
    try {
      final cacheStore = await _store;
      final tileProvider = provider(cacheStore);
      final tiles = <String>[];
      for (var zoom = 8; zoom <= 12; zoom++) {
        final candidates = _corridorTiles(route, zoom);
        final selected = candidates.length <= _maxPrefetchTilesPerZoom
            ? candidates
            : List<String>.generate(
                _maxPrefetchTilesPerZoom,
                (index) =>
                    candidates[(index *
                            candidates.length /
                            _maxPrefetchTilesPerZoom)
                        .floor()],
              );
        tiles.addAll(selected.map((tile) => '$zoom/$tile'));
      }

      for (var start = 0; start < tiles.length; start += 2) {
        final batch = tiles.skip(start).take(2);
        await Future.wait(
          batch.map((tile) async {
            try {
              await tileProvider.dio.get<List<int>>(
                '$_tileUrl/$tile.png',
                options: Options(responseType: ResponseType.bytes),
              );
            } catch (_) {
              // Keep tile prefetch in the background and let the map retry.
            }
          }),
        );
      }
      await _pruneCache();
    } catch (_) {
      // Prefetch must not block trip creation or trip start.
    }
  }

  static List<String> _corridorTiles(List<LatLng> route, int zoom) {
    final tileCount = 1 << zoom;
    final candidates = <String>{};
    for (var index = 1; index < route.length; index++) {
      final start = _tilePoint(route[index - 1], tileCount);
      final end = _tilePoint(route[index], tileCount);
      final dx = end.$1 - start.$1;
      final dy = end.$2 - start.$2;
      final steps = math.max(dx.abs(), dy.abs()).ceil().clamp(1, 10000);
      for (var step = 0; step <= steps; step++) {
        final progress = step / steps;
        final x = (start.$1 + dx * progress).floor();
        final y = (start.$2 + dy * progress).floor();
        if (dx.abs() >= dy.abs()) {
          for (var offset = -1; offset <= 1; offset++) {
            _addTile(candidates, x, y + offset, tileCount);
          }
        } else {
          for (var offset = -1; offset <= 1; offset++) {
            _addTile(candidates, x + offset, y, tileCount);
          }
        }
      }
    }
    return candidates.toList();
  }

  static (double, double) _tilePoint(LatLng point, int tileCount) {
    final latitude = point.latitude.clamp(-85.0511, 85.0511);
    final x = (point.longitude + 180) / 360 * tileCount;
    final radians = latitude * math.pi / 180;
    final y =
        (1 - math.log(math.tan(radians) + 1 / math.cos(radians)) / math.pi) /
        2 *
        tileCount;
    return (x, y);
  }

  static void _addTile(Set<String> tiles, int x, int y, int tileCount) {
    if (y < 0 || y >= tileCount) return;
    final wrappedX = (x % tileCount + tileCount) % tileCount;
    tiles.add('$wrappedX/$y');
  }

  static Future<void> _pruneCache() async {
    final directory = await _cacheDirectory();
    if (!await directory.exists()) return;
    final now = DateTime.now();
    final files = <File>[];
    await for (final entity in directory.list(recursive: true)) {
      if (entity is File) files.add(entity);
    }
    final entries = <(File, int, DateTime)>[];
    var totalBytes = 0;
    for (final file in files) {
      try {
        final stat = await file.stat();
        if (now.difference(stat.modified) > const Duration(days: 30)) {
          await file.delete();
        } else {
          entries.add((file, stat.size, stat.modified));
          totalBytes += stat.size;
        }
      } catch (_) {
        // Another cache operation may have removed this file.
      }
    }
    if (totalBytes <= _maxCacheBytes) return;
    entries.sort((a, b) => a.$3.compareTo(b.$3));
    for (final entry in entries) {
      if (totalBytes <= _maxCacheBytes) break;
      try {
        await entry.$1.delete();
        totalBytes -= entry.$2;
      } catch (_) {
        // Continue pruning the remaining oldest cache files.
      }
    }
  }

  static Future<FileCacheStore> _createStore() async {
    final directory = await _cacheDirectory();
    return FileCacheStore(directory.path);
  }

  static Future<Directory> _cacheDirectory() async {
    final directory = await getApplicationSupportDirectory();
    return Directory('${directory.path}${Platform.pathSeparator}map_tiles');
  }
}

class _RetryTiles extends Interceptor {
  _RetryTiles(this._dio, this._delay);

  final Dio _dio;
  final Duration _delay;

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final attempt = err.requestOptions.extra['tileAttempt'] as int? ?? 1;
    final status = err.response?.statusCode;
    // A refusal stays a refusal; a lost or busy connection may pass.
    final worthIt = status == null || status >= 500 || status == 429;
    if (err.type == DioExceptionType.cancel || !worthIt || attempt >= 3) {
      return handler.next(err);
    }
    await Future<void>.delayed(_delay * attempt);
    err.requestOptions.extra['tileAttempt'] = attempt + 1;
    try {
      handler.resolve(await _dio.fetch<dynamic>(err.requestOptions));
    } on DioException catch (error) {
      handler.next(error);
    }
  }
}
