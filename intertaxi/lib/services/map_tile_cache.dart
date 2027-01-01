import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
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
  static final Future<CacheStore> _store = _openStore();

  /// Shared by every map, so they use the same saved tiles and connections.
  static final Future<CachedTileProvider> tiles = _store.then(provider);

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
    dio.httpClientAdapter = TileQueue(
      adapter ??
          IOHttpClientAdapter(
            // Opening a connection is the slow part on a phone, so they are
            // kept for the next tiles.
            createHttpClient: () =>
                HttpClient()..idleTimeout = const Duration(seconds: 60),
          ),
      retryDelay: retryDelay,
    );
    return CachedTileProvider(
      store: store,
      dio: dio,
      maxStale: const Duration(days: 30),
    );
  }

  static Future<void> prefetchRoute(List<LatLng> route) async {
    if (route.length < 2) return;
    try {
      final tileProvider = await MapTileCache.tiles;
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
                options: Options(
                  responseType: ResponseType.bytes,
                  extra: {TileQueue.background: true},
                ),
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

  static Future<CacheStore> _openStore() async {
    try {
      final directory = await _cacheDirectory();
      unawaited(_pruneCache().catchError((Object _) {}));
      return _TileStore(directory.path);
    } catch (_) {
      // The map must still open when the phone gives no folder.
      return MemCacheStore();
    }
  }

  static Future<Directory> _cacheDirectory() async {
    final directory = await getApplicationSupportDirectory();
    return Directory('${directory.path}${Platform.pathSeparator}map_tiles');
  }
}

class _TileStore extends FileCacheStore {
  _TileStore(super.directory);

  /// The package reads every saved tile when it starts, which holds up the
  /// first map. Old tiles are removed by date in [MapTileCache] instead.
  @override
  Future<void> clean({
    CachePriority priorityOrBelow = CachePriority.high,
    bool staleOnly = false,
  }) async {
    if (staleOnly) return;
    await super.clean(priorityOrBelow: priorityOrBelow);
  }
}

/// Loads a few tiles at a time over connections that stay open. Tiles on the
/// screen go before the ones saved for later, and a tile that fails is asked
/// for again by itself, without touching the others.
class TileQueue implements HttpClientAdapter {
  TileQueue(this._inner, {required this.retryDelay});

  /// Marks a request whose tile nobody is looking at yet.
  static const background = 'tileBackground';
  static const maxRunning = 6;
  static const _maxBackground = 2;
  static const _longestDelay = Duration(seconds: 10);

  final HttpClientAdapter _inner;
  final Duration retryDelay;
  final _waiting = <(Completer<void>, bool)>[];
  int _running = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    var cancelled = false;
    unawaited(cancelFuture?.then((_) => cancelled = true));
    for (var attempt = 1; ; attempt++) {
      await _turn(options, cancelFuture);
      // The map stops asking for a tile once it is out of sight; until then
      // it is worth trying. Nobody waits for the others, so they give up.
      final last = cancelFuture == null && attempt >= 3;
      try {
        if (cancelled) throw _cancelled(options);
        final body = await _load(options, requestStream, cancelFuture);
        final busy = body.statusCode >= 500 || body.statusCode == 429;
        if (!busy || last) return body;
      } catch (_) {
        if (cancelled || last) rethrow;
      } finally {
        _running--;
        _startNext();
      }
      final delay = retryDelay * attempt;
      await _wait(
        delay > _longestDelay ? _longestDelay : delay,
        cancelFuture,
      );
      if (cancelled) throw _cancelled(options);
    }
  }

  Future<ResponseBody> _load(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = await _inner.fetch(options, requestStream, cancelFuture);
    // Read here, so that the next tile starts when this one is complete.
    final bytes = BytesBuilder(copy: false);
    await body.stream
        .timeout(options.receiveTimeout ?? const Duration(seconds: 10))
        .forEach(bytes.add);
    final type = body.headers['content-type']?.firstOrNull;
    if (body.statusCode == 200 && type != null && !type.startsWith('image/')) {
      // A Wi-Fi sign-in page, for example. It must not be saved as a tile.
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Not a map tile: $type',
      );
    }
    return ResponseBody.fromBytes(
      bytes.takeBytes(),
      body.statusCode,
      headers: body.headers,
      statusMessage: body.statusMessage,
    );
  }

  Future<void> _turn(RequestOptions options, Future<void>? cancelFuture) {
    final entry = (Completer<void>(), options.extra[background] == true);
    _waiting.add(entry);
    unawaited(
      cancelFuture?.then((_) {
        if (_waiting.remove(entry)) entry.$1.completeError(_cancelled(options));
      }),
    );
    _startNext();
    return entry.$1.future;
  }

  void _startNext() {
    while (_running < maxRunning && _waiting.isNotEmpty) {
      var next = _waiting.indexWhere((entry) => !entry.$2);
      if (next < 0) {
        if (_running >= _maxBackground) return;
        next = 0;
      }
      _running++;
      _waiting.removeAt(next).$1.complete();
    }
  }

  static Future<void> _wait(Duration delay, Future<void>? cancelFuture) {
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    final timer = Timer(delay, finish);
    unawaited(
      cancelFuture?.then((_) {
        timer.cancel();
        finish();
      }),
    );
    return done.future;
  }

  static DioException _cancelled(RequestOptions options) =>
      DioException.requestCancelled(requestOptions: options, reason: null);

  @override
  void close({bool force = false}) => _inner.close(force: force);
}
