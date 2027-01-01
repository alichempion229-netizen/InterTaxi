import '../l10n/app_localizations.dart';
import '../services/weather_service.dart';

/// What the car assistant says when a trip starts, one sentence per item.
/// Anything unknown is left out rather than guessed.
List<String> tripBriefing({
  required String from,
  required String to,
  required double distanceKm,
  required int durationMinutes,
  required int hour,
  int minute = 0,
  Weather? weather,
}) {
  final greeting = hour >= 5 && hour < 11
      ? tr('Субҳ ба хайр, ронандаи азиз!')
      : hour >= 18 || hour < 5
      ? tr('Шаб ба хайр, ронандаи азиз!')
      : tr('Рӯз ба хайр, ронандаи азиз!');
  final km = distanceKm.round();
  final hours = durationMinutes ~/ 60;
  final minutes = durationMinutes % 60;
  final duration = hours > 0 && minutes > 0
      ? tr('{hours} соат {minutes} дақиқа', {
          'hours': hours,
          'minutes': minutes,
        })
      : hours > 0
      ? tr('{hours} соат', {'hours': hours})
      : tr('{minutes} дақиқа', {'minutes': minutes});
  return [
    greeting,
    tr('Сафар аз {from} ба {to} оғоз шуд.', {'from': tr(from), 'to': tr(to)}),
    if (km > 0) tr('Масофа тақрибан {km} километр аст.', {'km': km}),
    if (durationMinutes > 0)
      tr('Роҳ тақрибан {duration} давом мекунад.', {'duration': duration}),
    if (durationMinutes > 0)
      tr('Тақрибан соати {time} ба {to} мерасед.', {
        'time': _clock(hour * 60 + minute + durationMinutes),
        'to': tr(to),
      }),
    if (weather != null)
      tr('Дар {to} ҳоло {degrees} дараҷа, {sky}.', {
        'to': tr(to),
        'degrees': weather.temperature,
        'sky': weatherName(weather.code),
      }),
    // Fog, rain, snow and storms start at code 45.
    if (weather != null && (weather.code >= 45 || weather.temperature <= 0))
      tr('Роҳ метавонад лағжон бошад, оҳиста ва бодиққат ронед.'),
    if (durationMinutes >= 120)
      tr('Роҳ дур аст. Агар хаста шавед, каме истед ва дам гиред.'),
    tr('Мусофирон ба шумо бовар мекунанд, шумо ронандаи олӣ ҳастед.'),
    tr('Камарбандро бандед. Роҳи сафед ва сафари хуш!'),
  ];
}

/// Minutes since midnight as "14:05".
String _clock(int minutes) =>
    '${minutes ~/ 60 % 24}:${(minutes % 60).toString().padLeft(2, '0')}';

const _units = [
  'сифр', 'як', 'ду', 'се', 'чор', 'панҷ', 'шаш', 'ҳафт', 'ҳашт', 'нӯҳ',
  'даҳ', 'ёздаҳ', 'дувоздаҳ', 'сездаҳ', 'чордаҳ', 'понздаҳ', 'шонздаҳ',
  'ҳабдаҳ', 'ҳаждаҳ', 'нуздаҳ',
];
const _tens = [
  '', '', 'бист', 'сӣ', 'чил', 'панҷоҳ', 'шаст', 'ҳафтод', 'ҳаштод', 'навад',
];
const _hundreds = [
  '', 'сад', 'дусад', 'сесад', 'чорсад', 'панҷсад', 'шашсад', 'ҳафтсад',
  'ҳаштсад', 'нӯҳсад',
];

/// [number] in Tajik words, so that a foreign voice does not read the digits
/// in its own language.
String tajikNumber(int number) {
  if (number < 0) return 'манфии ${tajikNumber(-number)}';
  if (number < 20) return _units[number];
  String join(String head, int rest) {
    if (rest == 0) return head;
    // After a vowel "and" is written "ю", and "ӣ" shortens before it.
    final joined = head.endsWith('ӣ')
        ? '${head.substring(0, head.length - 1)}ию'
        : head.endsWith('у')
        ? '${head}ю'  // ignore: unnecessary_brace_in_string_interps
       
        : '${head}у'; // ignore: unnecessary_brace_in_string_interps
    return '$joined ${tajikNumber(rest)}';
  }

  if (number < 100) return join(_tens[number ~/ 10], number % 10);
  if (number < 1000) return join(_hundreds[number ~/ 100], number % 100);
  final thousands = number ~/ 1000;
  return join(
    thousands == 1 ? 'ҳазор' : '${tajikNumber(thousands)} ҳазор',
    number % 1000,
  );
}

/// Tajik text with its numbers written out.
String spellNumbers(String text) => text.replaceAllMapped(
  RegExp(r'-?\d+'),
  (match) => tajikNumber(int.parse(match[0]!)),
);

/// Phones rarely have a Tajik voice. This respells the letters a Russian
/// voice would skip, so it can still read the sentence aloud.
String forRussianVoice(String text) => text
    .replaceAll('ҷ', 'дж')
    .replaceAll('Ҷ', 'Дж')
    .replaceAll('қ', 'к')
    .replaceAll('Қ', 'К')
    .replaceAll('ҳ', 'х')
    .replaceAll('Ҳ', 'Х')
    .replaceAll('ғ', 'г')
    .replaceAll('Ғ', 'Г')
    .replaceAll('ӣ', 'и')
    .replaceAll('Ӣ', 'И')
    .replaceAll('ӯ', 'у')
    .replaceAll('Ӯ', 'У');
