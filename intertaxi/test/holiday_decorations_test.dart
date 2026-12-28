import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/holiday_decorations.dart';
import 'package:intertaxi/widgets/splash_view.dart';

void main() {
  test('snow rests on letter tops, not across gaps or steep sides', () {
    final ledges = snowLedges([
      null, 10, 10, 11, 10, // one letter
      null, // the space between letters
      4, 4, 4, 30, 31, 30, // a tall stem next to a much lower shoulder
      null, 8, 8, null, // too narrow to hold snow
    ]);

    expect(ledges.map((l) => l.first.dx), [1, 6, 9]);
    expect(ledges.map((l) => l.length), [4, 3, 3]);
  });

  testWidgets('the letters are measured and snow is painted on them', (
    tester,
  ) async {
    const text = TextSpan(
      text: 'InterTaxi',
      style: TextStyle(fontSize: 48, color: Colors.black),
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: SnowCappedText(text: text)),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    expect(find.text('InterTaxi', findRichText: true), findsOneWidget);
    expect(find.byType(SnowCappedText), paints..paragraph()..path());
  });

  testWidgets('the loading screen wears the cap and the snow', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: SplashView(
          logoAnimation: AlwaysStoppedAnimation(1),
          titleAnimation: AlwaysStoppedAnimation(1),
          subtitleAnimation: AlwaysStoppedAnimation(1),
        ),
      ),
    );

    expect(find.byType(NewYearHat), findsOneWidget);
    expect(find.byType(SnowCappedText), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
