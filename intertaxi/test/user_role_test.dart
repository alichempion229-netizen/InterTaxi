import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/user_role.dart';

void main() {
  group('appUserRoleFromStorage', () {
    test('restores canonical passenger role', () {
      expect(appUserRoleFromStorage('passenger'), AppUserRole.passenger);
    });

    test('restores passenger accounts saved with the legacy value', () {
      expect(
        appUserRoleFromStorage(legacyPassengerRoleValue),
        AppUserRole.passenger,
      );
    });

    test('restores driver role', () {
      expect(appUserRoleFromStorage('driver'), AppUserRole.driver);
    });

    test('rejects missing or unknown roles', () {
      expect(appUserRoleFromStorage(null), isNull);
      expect(appUserRoleFromStorage('unknown'), isNull);
    });
  });
}
