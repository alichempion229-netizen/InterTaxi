import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../l10n/app_localizations.dart';

/// Temperature in °C and the WMO weather code.
typedef Weather = ({int temperature, int code});

/// Weather at a city from Open-Meteo, which needs no key. Only the city's
/// coordinates are sent, never the driver's position.
Future<Weather?> fetchWeather(LatLng point, {http.Client? client}) async {
  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': point.latitude.toStringAsFixed(2),
    'longitude': point.longitude.toStringAsFixed(2),
    'current': 'temperature_2m,weather_code',
  });
  try {
    final response = await (client?.get(uri) ?? http.get(uri)).timeout(
      const Duration(seconds: 6),
    );
    if (response.statusCode != 200) return null;
    final current = (jsonDecode(response.body) as Map)['current'] as Map;
    return (
      temperature: (current['temperature_2m'] as num).round(),
      code: (current['weather_code'] as num).toInt(),
    );
  } catch (_) {
    return null;
  }
}

/// The sky in one or two words.
String weatherName(int code) => switch (code) {
  0 => tr('ҳаво соф'),
  1 || 2 || 3 => tr('ҳаво абрнок'),
  45 || 48 => tr('туман'),
  >= 51 && <= 67 || >= 80 && <= 82 => tr('борон'),
  >= 71 && <= 77 || 85 || 86 => tr('барф'),
  >= 95 => tr('раъду барқ'),
  _ => tr('ҳаво тағйирёбанда'),
};
