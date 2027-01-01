import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/models/car_brand.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/widgets/logo_plate.dart';

void main() {
  tearDown(() => ThemeSetting.dark.value = false);

  Finder plate() =>
      find.descendant(of: find.byType(LogoPlate), matching: find.byType(Container));

  testWidgets('logos get a silver plate in the dark theme only', (tester) async {
    await tester.pumpWidget(const LogoPlate(child: SizedBox()));
    expect(plate(), findsNothing);
    expect(LogoPlate.pictureColor, isNull);

    ThemeSetting.dark.value = true;
    await tester.pumpWidget(LogoPlate(key: UniqueKey(), child: const SizedBox()));
    final box = tester.widget<Container>(plate()).decoration! as BoxDecoration;
    expect(box.color, DarkColors.accent);
    // The white box of a logo picture becomes exactly the plate's colour.
    expect(LogoPlate.pictureColor, box.color);
  });

  testWidgets('every brand logo loads', (tester) async {
    for (final brand in supportedCarBrands) {
      final data = await tester.runAsync(
        () => DefaultAssetBundle.of(
          tester.binding.rootElement!,
        ).load(brand.logoAsset).then((value) => value.lengthInBytes),
      );
      expect(data, greaterThan(0), reason: brand.name);
      if (brand.logoAsset.endsWith('.svg')) {
        final picture = await tester.runAsync(
          () => vg.loadPicture(SvgAssetLoader(brand.logoAsset), null),
        );
        expect(picture!.size.isEmpty, isFalse, reason: brand.name);
      }
    }
  });
}
