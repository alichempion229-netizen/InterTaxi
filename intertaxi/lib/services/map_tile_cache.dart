import 'dart:io';

import 'package:flutter_map_cache/flutter_map_cache.dart';
import 'package:http_cache_file_store/http_cache_file_store.dart';
import 'package:path_provider/path_provider.dart';

class MapTileCache {
  static final Future<FileCacheStore> store = _createStore();

  static Future<FileCacheStore> _createStore() async {
    final directory = await getTemporaryDirectory();
    return FileCacheStore(
      '${directory.path}${Platform.pathSeparator}map_tiles',
    );
  }
}
