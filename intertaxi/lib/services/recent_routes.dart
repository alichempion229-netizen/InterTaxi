import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

typedef RecentRoute = ({String from, String to});

/// The passenger's last searched routes, kept only on this phone.
abstract final class RecentRoutes {
  static const _key = 'recent_routes';
  static const _limit = 3;

  static Future<List<RecentRoute>> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return [
        for (final item in jsonDecode(prefs.getString(_key) ?? '[]') as List)
          (from: '${item['from']}', to: '${item['to']}'),
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> add(String from, String to) async {
    final route = (from: from, to: to);
    final routes = [
      route,
      ...(await load()).where((other) => other != route),
    ].take(_limit);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode([
        for (final item in routes) {'from': item.from, 'to': item.to},
      ]),
    );
  }
}
