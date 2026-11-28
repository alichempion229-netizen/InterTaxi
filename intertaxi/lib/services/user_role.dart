enum AppUserRole { passenger, driver }

const String legacyPassengerRoleValue =
    '\u0420\u04ef\u0437 \u0432\u0430 \u0432\u0430\u049b\u0442\u0438 \u0440\u0430\u0444\u0442\u0430\u043d\u0440\u043e \u0438\u043d\u0442\u0438\u0445\u043e\u0431 \u043a\u0443\u043d\u0435\u0434';

AppUserRole? appUserRoleFromStorage(String? value) {
  return switch (value) {
    'passenger' || legacyPassengerRoleValue => AppUserRole.passenger,
    'driver' => AppUserRole.driver,
    _ => null,
  };
}
