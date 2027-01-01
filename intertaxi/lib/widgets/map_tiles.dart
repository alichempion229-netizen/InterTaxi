import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_cache/flutter_map_cache.dart';

import '../services/map_tile_cache.dart';
import '../theme/app_theme.dart';

/// The OpenStreetMap picture of every map in the app. In the dark theme the
/// same tiles are shown in the app's blue-slate shades.
class MapTiles extends StatefulWidget {
  const MapTiles({super.key, this.provider});

  /// Replaced in tests.
  final Future<CachedTileProvider>? provider;

  /// Dark land, darker roads' beds and light labels. Water keeps a little of
  /// its blue.
  static const darkFilter = ColorFilter.matrix([
    -0.2126, -0.7152, -0.0722, 0, 257, //
    -0.2020, -0.6794, -0.0686, 0, 261, //
    -0.4413, -0.6437, 0.1850, 0, 263, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  State<MapTiles> createState() => _MapTilesState();
}

class _MapTilesState extends State<MapTiles> {
  static const _url = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  late final Future<CachedTileProvider> _provider =
      widget.provider ?? MapTileCache.tiles;

  /// Keeps the loaded tiles when the theme changes.
  final _layers = GlobalKey();

  // While the camera flies, tiles are asked for a few times a second and not
  // on every frame. Each layer needs its own, because it holds a timer.
  final _overviewUpdates = _updates();
  final _detailUpdates = _updates();

  static TileUpdateTransformer _updates() =>
      TileUpdateTransformers.throttle(const Duration(milliseconds: 200));

  @override
  Widget build(BuildContext context) => FutureBuilder<CachedTileProvider>(
    future: _provider,
    builder: (context, snapshot) {
      final provider = snapshot.data;
      if (provider == null) return const SizedBox.shrink();
      final layers = Stack(
        key: _layers,
        fit: StackFit.expand,
        children: [
          // A few wide tiles lie under the detailed ones, so that the land is
          // visible while those are still on their way.
          _layer(provider, _overviewUpdates, maxNativeZoom: 6, panBuffer: 0),
          _layer(provider, _detailUpdates, maxNativeZoom: 19, panBuffer: 1),
        ],
      );
      return ThemeSetting.dark.value
          ? ColorFiltered(colorFilter: MapTiles.darkFilter, child: layers)
          : layers;
    },
  );

  Widget _layer(
    CachedTileProvider provider,
    TileUpdateTransformer updates, {
    required int maxNativeZoom,
    required int panBuffer,
  }) => TileLayer(
    urlTemplate: _url,
    userAgentPackageName: 'com.intertaxi.app',
    tileProvider: provider,
    maxNativeZoom: maxNativeZoom,
    panBuffer: panBuffer,
    keepBuffer: 3,
    tileUpdateTransformer: updates,
    tileDisplay: const TileDisplay.fadeIn(
      duration: Duration(milliseconds: 150),
    ),
    evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
  );
}
