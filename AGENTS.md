# Development notes

- Backend URLs use `ApiService.resolveBaseUrl()`. A saved `backend_url` setting takes priority over the compile-time `API_BASE_URL` value.
- The default compile-time URL is `https://intertaxi-zarc.onrender.com`, including release builds. For a phone on the laptop's network, run `flutter run --dart-define=API_BASE_URL=http://192.168.43.59:5000` and replace the IP if needed.
- Android cleartext HTTP is enabled only by the debug manifest; keep it out of the main/release manifest.
