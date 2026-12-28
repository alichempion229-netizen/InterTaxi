import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _snow = find.byWidgetPredicate(
  (widget) =>
      widget is CustomPaint &&
      widget.painter.runtimeType.toString() == '_SnowPainter',
);

void main() {
  tearDown(() => SnowSetting.enabled.value = true);

  testWidgets('snow falls behind the content', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SnowBackdrop(
          child: ColoredBox(
            color: Color(0xFF123456),
            child: SizedBox(width: 100, height: 100),
          ),
        ),
      ),
    );

    // Painted in this order: flakes first, the content over them.
    expect(
      find.byType(SnowBackdrop),
      paints
        ..circle()
        ..rect(color: const Color(0xFF123456)),
    );
  });

  testWidgets('the flakes have arms, with small specks among them', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SnowLayer()));

    expect(_snow, paints..path()..circle());
  });

  testWidgets('snow lets taps through', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SnowBackdrop(
            child: Center(
              child: TextButton(
                onPressed: () => taps++,
                child: const Text('tap'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('tap'));

    expect(taps, 1);
    expect(_snow, findsOneWidget);
  });

  testWidgets('snow is hidden when switched off', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: SnowLayer()),
    );
    expect(_snow, findsOneWidget);

    SnowSetting.enabled.value = false;
    await tester.pump();
    expect(_snow, findsNothing);
  });

  testWidgets('snow stops in the background', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: SnowLayer()),
    );
    Future<bool> repaints() async {
      await tester.pump();
      await tester.binding.delayed(const Duration(milliseconds: 100));
      return tester.binding.hasScheduledFrame;
    }

    expect(await repaints(), isTrue);

    // Inactive keeps frames enabled, so only the snow's own pause applies.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(await repaints(), isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(await repaints(), isTrue);
  });

  test('the snow choice is saved and survives logout', () async {
    SharedPreferences.setMockInitialValues({});
    await SnowSetting.set(false);
    final prefs = await SharedPreferences.getInstance();
    await AppLocalizations.clearPreferences(prefs);
    SnowSetting.enabled.value = true;
    await SnowSetting.load();

    expect(SnowSetting.enabled.value, isFalse);
  });
}
