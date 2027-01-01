/// The recorded Tajik clips in `assets/audios/` that make up the briefing at
/// the start of a trip.
library;

const _units = [
  '', 'як', 'ду', 'се', 'чор', 'панч', 'шаш', 'хафт', 'хащт', 'нух', 'дах',
  'ездах', 'дувоздах', '13', '14', '15', '16', '17', '18', '19',
];
// The forms ending in "у" lead on to a smaller number.
const _tens = {
  2: 'бисту', 3: 'сиву', 4: 'чилу', 5: 'панчоху', 6: 'шасту', 7: 'хафтоду',
  8: 'хаштоду', 9: 'наваду',
};
const _hundreds = [
  '', 'саду', 'дусаду', 'сесаду', 'чорсаду', 'панчсаду', 'шашсаду',
  'хафтсаду', 'хаштсаду', 'нухсаду',
];

/// The clips that say [number], from 1 to 999.
List<String> numberClips(int number) {
  if (number < 1 || number > 999) return const [];
  if (number < 20) return ['${_units[number]}.m4a'];
  if (number < 100) {
    return number % 10 == 0
        ? ['$number.m4a']
        : ['${_tens[number ~/ 10]}.m4a', ...numberClips(number % 10)];
  }
  if (number == 100) return const ['100.m4a'];
  return ['${_hundreds[number ~/ 100]}.m4a', ...numberClips(number % 100)];
}

String _fileName(String city) => city
    .trim()
    .toLowerCase()
    .replaceAll('ӯ', 'у')
    .replaceAll('ӣ', 'и')
    .replaceAll('ҳ', 'х')
    .replaceAll('ҷ', 'ч')
    .replaceAll('қ', 'к')
    .replaceAll('ғ', 'г')
    .replaceAll('ё', 'е');

/// [available] holds the recorded file names. A city is named only when it has
/// a recording, so adding one (such as `душанбе.m4a`) is enough.
List<String> tripClips({
  required String destination,
  required int durationMinutes,
  required DateTime now,
  required Set<String> available,
}) {
  final file = '${_fileName(destination)}.m4a';
  final city = available.contains(file) ? file : null;
  final arrival = now.add(Duration(minutes: durationMinutes));
  final hours = durationMinutes ~/ 60;
  final minutes = durationMinutes % 60;
  return [
    'ассалому алекум.m4a',
    'хурчандем.m4a',
    'имруз мо.m4a',
    if (city != null) ...['шахри.m4a', 'зебои.m4a', city],
    'харакат.m4a',
    if (durationMinutes > 0) ...[
      'вакти тахминии сафар.m4a',
      ...numberClips(hours),
      if (hours > 0) minutes > 0 ? 'соату.m4a' : 'соат.m4a',
      if (minutes > 0) ...[...numberClips(minutes), 'дакика.m4a'],
      'будан такрибан_1.m4a',
      ...numberClips(arrival.hour == 0 ? 24 : arrival.hour),
      ...numberClips(arrival.minute),
      if (city != null) ...['ба.m4a', city],
      'мерасем.m4a',
    ],
    'пас рохат шинед.m4a',
  ];
}
