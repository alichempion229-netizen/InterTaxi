import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/assistant_voice.dart';
import 'package:intertaxi/utils/trip_briefing.dart';
import 'package:intertaxi/widgets/trip_assistant.dart';

class _FakeVoice implements AssistantVoice {
  final said = <String>[];
  Completer<bool>? current;
  bool stopped = false;
  VoidCallback? begin;

  @override
  Future<bool> speak(String sentence, {VoidCallback? onStart}) {
    begin = onStart;
    said.add(sentence);
    return (current = Completer<bool>()).future;
  }

  @override
  Future<void> stop() async => stopped = true;
}

void main() {
  test('the briefing names the route, distance, time and weather', () {
    final lines = tripBriefing(
      from: 'Душанбе',
      to: 'Хуҷанд',
      distanceKm: 302.4,
      durationMinutes: 290,
      hour: 8,
      weather: (temperature: -3, code: 73),
    );

    expect(lines.first, startsWith('Субҳ ба хайр'));
    expect(lines.join(' '), contains('302 километр'));
    expect(lines.join(' '), contains('4 соат 50 дақиқа'));
    expect(lines.join(' '), contains('-3 дараҷа, барф'));
  });

  test('unknown facts are left out', () {
    final lines = tripBriefing(
      from: 'Душанбе',
      to: 'Хуҷанд',
      distanceKm: 0,
      durationMinutes: 0,
      hour: 14,
    );

    expect(lines, hasLength(4));
  });

  test('numbers are said in Tajik', () {
    expect(tajikNumber(8), 'ҳашт');
    expect(tajikNumber(35), 'сию панҷ');
    expect(tajikNumber(302), 'сесаду ду');
    expect(spellNumbers('-3 дараҷа'), 'манфии се дараҷа');
    expect(forRussianVoice('Ҷаҳон'), 'Джахон');
  });

  testWidgets('the car says each sentence in turn and then leaves', (
    tester,
  ) async {
    final voice = _FakeVoice();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTripAssistant(
              context,
              from: 'Душанбе',
              to: 'Хуҷанд',
              distanceKm: 302,
              durationMinutes: 290,
              voice: voice,
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pump();
    // It flies in from the lower right corner.
    await tester.pump(const Duration(milliseconds: 300));
    final flying = tester.getCenter(find.byType(TalkingCar));
    expect(flying.dx, greaterThan(400));
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(find.byType(TalkingCar), findsOneWidget);
    // It lands under the SOS button.
    final car = tester.getRect(find.byType(TalkingCar));
    expect(car.width, moreOrLessEquals(144, epsilon: .5));
    expect(car.top, inInclusiveRange(66, 100));
    expect(car.left, lessThan(24));
    // The mouth waits for the sound.
    bool speaking() =>
        tester.widget<TalkingCar>(find.byType(TalkingCar)).speaking;
    expect(speaking(), isFalse);
    voice.begin!();
    await tester.pump();
    expect(speaking(), isTrue);
    // Only the car: no subtitles, no title and no card behind it.
    expect(find.text(voice.said.single), findsNothing);
    expect(find.text('Ёрдамчии InterTaxi'), findsNothing);
    expect(find.byIcon(Icons.close_rounded), findsNothing);

    while (voice.current!.isCompleted == false) {
      voice.current!.complete(true);
      await tester.pump();
    }
    expect(voice.said, hasLength(8));
    expect(voice.said.join(' '), contains('мерасед'));

    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TalkingCar), findsNothing);
    expect(voice.stopped, isTrue);
  });

  testWidgets('without a voice the driver is told why and the car leaves', (
    tester,
  ) async {
    final voice = _FakeVoice();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTripAssistant(
                context,
                from: 'Душанбе',
                to: 'Хуҷанд',
                distanceKm: 302,
                durationMinutes: 290,
                voice: voice,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump();
    voice.current!.complete(false);
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(voice.said, hasLength(1));

    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TalkingCar), findsNothing);
  });

  testWidgets('with animations removed it only fades in at its place', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showTripAssistant(
              context,
              from: 'Душанбе',
              to: 'Хуҷанд',
              distanceKm: 302,
              durationMinutes: 290,
              voice: _FakeVoice(),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(find.byType(TalkingCar)), const Offset(8, 74));

    await tester.tap(find.byType(TalkingCar));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(TalkingCar), findsNothing);
  });
}
