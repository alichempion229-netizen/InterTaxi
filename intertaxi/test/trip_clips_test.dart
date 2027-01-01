import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/utils/trip_clips.dart';

void main() {
  final recorded = Directory('assets/audios')
      .listSync()
      .map((file) => file.uri.pathSegments.last)
      .toSet();
  List<String> clips(String to, int minutes) => tripClips(
    destination: to,
    durationMinutes: minutes,
    now: DateTime(2027, 1, 1, 8, 0),
    available: recorded,
  );

  test('the recorded briefing names the city, duration and arrival', () {
    expect(clips('Хуҷанд', 290), [
      'ассалому алекум.m4a', 'хурчандем.m4a', 'имруз мо.m4a', 'шахри.m4a',
      'зебои.m4a', 'хучанд.m4a', 'харакат.m4a', 'вакти тахминии сафар.m4a',
      'чор.m4a', 'соату.m4a', '50.m4a', 'дакика.m4a', 'будан такрибан_1.m4a',
      // Arrival at 12:50.
      'дувоздах.m4a', '50.m4a', 'ба.m4a', 'хучанд.m4a', 'мерасем.m4a',
      'пас рохат шинед.m4a',
    ]);
  });

  test('every clip exists, for any city and duration', () {
    for (final city in ['Кӯлоб', 'Душанбе', 'Панҷакент', 'Ашт']) {
      for (var minutes = 0; minutes < 1000; minutes += 7) {
        expect(clips(city, minutes), everyElement(isIn(recorded)));
      }
    }
  });

  test('a city without a recording is left out, not half named', () {
    final result = clips('Душанбе', 60);

    expect(result, isNot(contains('шахри.m4a')));
    expect(result, isNot(contains('ба.m4a')));
    expect(result, contains('харакат.m4a'));
  });
}
