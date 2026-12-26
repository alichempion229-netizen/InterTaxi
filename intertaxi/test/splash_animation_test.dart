import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/splash_view.dart';

void main() {
  testWidgets('splash reports finished when the movement ends', (
    tester,
  ) async {
    var finished = false;
    const shown = AlwaysStoppedAnimation<double>(1);
    await tester.pumpWidget(
      MaterialApp(
        home: SplashView(
          logoAnimation: shown,
          titleAnimation: shown,
          subtitleAnimation: shown,
          onAnimationFinished: () => finished = true,
        ),
      ),
    );

    var playedMs = 0;
    while (!finished && playedMs < 20000) {
      // Frames decode in real time; their delays run on the test clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
      playedMs += 20;
    }

    expect(finished, isTrue);
    // All 84 frames were shown, without the 3 s hold on the last one.
    expect(playedMs, greaterThanOrEqualTo(3400));
    expect(playedMs, lessThan(6000));
  });
}
