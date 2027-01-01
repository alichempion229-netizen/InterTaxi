import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:intertaxi/widgets/theme_reveal.dart';
import 'package:intertaxi/constants/app_constants.dart';
import 'package:intertaxi/app_icons.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/app_localizations.dart';
import 'widgets/language_selector.dart';
import 'widgets/map_credit.dart';
import 'widgets/logo_plate.dart';
import 'widgets/map_tiles.dart';
import 'screens/first_setup_screen.dart';
import 'widgets/settings_widgets.dart';
import 'widgets/lost_item.dart';
import 'widgets/departure_change.dart';
import 'widgets/trip_assistant.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show TickerCanceled;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http_cache_file_store/http_cache_file_store.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'constants/light_glass_theme.dart';
import 'constants/app_colors.dart';
import 'screens/passenger_home_screen.dart';
import 'widgets/seat_picker.dart';
import 'widgets/street_passengers.dart';
import 'widgets/parcel_info.dart';
import 'widgets/booking_actions.dart';
import 'widgets/report_user.dart';
import 'widgets/waiting_passengers.dart';
import 'widgets/sos_button.dart';
import 'utils/next_departure.dart';
import 'screens/driver_earnings_screen.dart';
import 'screens/driver_verification_screen.dart';
import 'models/driver_verification.dart';
import 'screens/google_sign_in_screen.dart';
import 'screens/role_selection_screen.dart' as role_selection;
import 'models/car_brand.dart';
import 'models/intertaxi_models.dart'
    show
        Order,
        deleteAllDriverTripHistory,
        deleteDriverTripHistory,
        loadOrders,
        saveDriverTripHistory;
import 'services/account_deletion.dart';
import 'services/api_service.dart';
import 'services/driver_car_info.dart';
import 'services/socket_service.dart';
import 'services/map_tile_cache.dart';
import 'services/push_notification_service.dart';
import 'services/trip_reminders.dart';
import 'services/user_role.dart';
import 'widgets/chroma_key_image.dart';
import 'widgets/app_bottom_nav.dart';
import 'widgets/delete_account_tile.dart';
import 'widgets/privacy_policy_tile.dart';
import 'widgets/animated_tab_body.dart';
import 'widgets/somoni_letter.dart';
import 'widgets/pickup_choice_dialog.dart';
import 'widgets/return_trip_dialog.dart';
import 'utils/last_route_trip.dart';
import 'utils/route_progress.dart';
import 'utils/trip_part.dart';
import 'widgets/splash_loading_line.dart';
import 'widgets/splash_view.dart';
import 'widgets/stops_card.dart';
import 'widgets/city_selection_modal.dart';
import 'data/tajik_location_coordinates.dart';
import 'utils/app_route.dart';
import 'utils/route_metrics.dart';

const String _appSessionVersion = 'intertaxi_session_v2';
late final Future<bool> _firebaseInitialization;
final GlobalKey<NavigatorState> _appNavigatorKey = GlobalKey<NavigatorState>();
bool _driverVerificationGateOpen = false;
bool _startupNavigationCommitted = false;

Future<File> _persistAvatarFile(File source) async {
  final directory = await getApplicationSupportDirectory();
  final destination = File(
    '${directory.path}${Platform.pathSeparator}user_avatar',
  );
  return source.copy(destination.path);
}

Map<String, Object>? _decodeCarPickerImage(String path) {
  try {
    final decoded = img.decodeImage(File(path).readAsBytesSync());
    if (decoded == null) return null;
    final oriented = img.bakeOrientation(decoded);
    final resized = oriented.width > 800
        ? img.copyResize(oriented, width: 800)
        : oriented;
    final rgbBytes = Uint8List(resized.width * resized.height * 3);
    var offset = 0;
    for (var y = 0; y < resized.height; y++) {
      for (var x = 0; x < resized.width; x++) {
        final pixel = resized.getPixel(x, y);
        rgbBytes[offset++] = pixel.r.round();
        rgbBytes[offset++] = pixel.g.round();
        rgbBytes[offset++] = pixel.b.round();
      }
    }
    return {
      'width': resized.width,
      'height': resized.height,
      'rgb': rgbBytes,
      'preview': Uint8List.fromList(img.encodePng(resized)),
    };
  } catch (_) {
    return null;
  }
}

class _AnimatedCarLoading extends StatefulWidget {
  final Color color;

  const _AnimatedCarLoading({this.color = Colors.white});

  @override
  State<_AnimatedCarLoading> createState() => _AnimatedCarLoadingState();
}

class _AnimatedCarLoadingState extends State<_AnimatedCarLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: Icon(
        AppIcons.directions_car_rounded,
        color: dkFg(widget.color),
        size: 22,
      ),
      builder: (context, child) =>
          Transform.rotate(angle: _controller.value * 6.28318, child: child),
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final splashBackgroundPreload = _preloadSplashBackground();
  _firebaseInitialization = Firebase.initializeApp()
      .timeout(const Duration(seconds: 15))
      .then((_) => true)
      .catchError((Object error, StackTrace stackTrace) {
        debugPrint('Firebase initialization failed: $error');
        debugPrintStack(stackTrace: stackTrace);
        return false;
      });
  ApiService.onDriverVerificationRequired = _showDriverVerificationGate;
  PushNotificationService.onVerificationNotificationTap =
      _openVerificationFromNotification;
  PushNotificationService.onBookingNotificationTap = _openDriverBookingMessages;
  AccountDeletion.onDeleted = _restartFromSplash;
  await splashBackgroundPreload;
  try {
    await AppLocalizations.load();
    await SnowSetting.load();
    await ThemeSetting.load();
    await FirstSetup.load();
  } catch (error) {
    debugPrint('Could not load the app language: $error');
  }
  runApp(const InterTaxiApp());
  unawaited(_configureSystemUi());
  unawaited(_initializePushNotifications());
}

Future<void> _openDriverBookingMessages(String? bookingId) async {
  await _splashGate?.future;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString('user_role') != 'driver') return;
  final navigator = _appNavigatorKey.currentState;
  if (navigator == null) return;
  final name = prefs.getString('user_name') ?? '';
  final phone = prefs.getString('user_phone') ?? '';
  AppRoute.replaceAll<void>(navigator.context, DriverHomeScreen(
    driverName: name,
    driverPhone: phone,
    initialMessagesTab: true,
  ));
}

Future<void> _preloadSplashBackground() async {
  await ThemeSetting.load();
  final imageStream = AssetImage(
    dkAsset('assets/alice.png'),
  ).resolve(ImageConfiguration.empty);
  final firstImage = Completer<void>();
  late final ImageStreamListener listener;
  listener = ImageStreamListener(
    (imageInfo, synchronousCall) {
      imageInfo.dispose();
      if (!firstImage.isCompleted) firstImage.complete();
      imageStream.removeListener(listener);
    },
    onError: (Object error, StackTrace? stackTrace) {
      if (!firstImage.isCompleted) firstImage.completeError(error, stackTrace);
      imageStream.removeListener(listener);
    },
  );
  imageStream.addListener(listener);
  try {
    await firstImage.future.timeout(const Duration(milliseconds: 250));
  } catch (_) {
    imageStream.removeListener(listener);
  }
}

Future<void> _configureSystemUi() async {
  try {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dkIconBrightness,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: dkIconBrightness,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  } catch (error, stackTrace) {
    debugPrint('System UI configuration failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

Future<void> _initializePushNotifications() async {
  try {
    if (await _firebaseInitialization) {
      await PushNotificationService.initialize();
    }
  } catch (error, stackTrace) {
    // Push notifications are optional during startup. A plugin or token
    // failure must not surface as an uncaught startup exception.
    debugPrint('Push notification initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

/* class InterTaxiApp extends StatelessWidget {
  const InterTaxiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'InterTaxi',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0066FF),
          brightness: Brightness.light,
        ),
                    child: Stack(
                      children: [
                        Row(
                          children: [
                            Stack(
                              children: [
                                Container(
                                  width: 72,
                                  height: 72,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.18),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _isOnline
                                          ? const Color(0xFF22C55E)
                                          : Colors.grey,
                                      width: 3,
                                    ),
                                    image: _profileImage != null
                                        ? DecorationImage(
                                            image: MemoryImage(_profileImage!),
                                            fit: BoxFit.cover,
                                          )
                                        : null,
                                  ),
                                  child: _profileImage == null
                                      ? const Icon(
                                          AppIcons.person_rounded,
                                          size: 36,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                                Positioned(
                                  bottom: 0,
                                  right: 0,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0066FF),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      AppIcons.add,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 42),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      data['full_name'] ?? 'Ронанда',
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.16,
                                        ),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.24,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        'Ронанда',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white.withValues(
                                            alpha: 0.92,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Icon(
                                          AppIcons.phone_rounded,
                                          size: 14,
                                          color: Colors.white.withValues(
                                            alpha: 0.82,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            data['phone'] ?? '—',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: Colors.white.withValues(
                                                alpha: 0.82,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        Positioned(
                          top: 0,
                          right: 0,
                          child: Material(
                            color: Colors.white.withValues(alpha: 0.16),
                            shape: const CircleBorder(),
                            child: IconButton(
                              onPressed: _openSettingsScreen,
                              tooltip: 'Танзимот',
                              icon: const Icon(
                                AppIcons.settings_rounded,
                                size: 23,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                      'InterTaxi',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          'Your ride, your way',
                                          style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                                        ),
                                        const SizedBox(height: 40),
                                        const CircularProgressIndicator(
                                          valueColor: AlwaysStoppedAnimation<Color>(
                                            Color(0xFF0066FF),
                                          ),
                                        ),
                        color: Colors.black87,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your ride, your way',
                      style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                    ),
                    const SizedBox(height: 40),
                    const CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(
                        Color(0xFF0066FF),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
      ),
    );
  }
}

*/

class InterTaxiApp extends StatefulWidget {
  const InterTaxiApp({super.key});

  @override
  State<InterTaxiApp> createState() => _InterTaxiAppState();
}

class _InterTaxiAppState extends State<InterTaxiApp> {
  bool _imagesPrecached = false;

  @override
  void initState() {
    super.initState();
    AppLocalizations.language.addListener(_onLanguageChanged);
    ThemeSetting.dark.addListener(_onThemeChanged);
  }

  @override
  void dispose() {
    AppLocalizations.language.removeListener(_onLanguageChanged);
    ThemeSetting.dark.removeListener(_onThemeChanged);
    super.dispose();
  }

  void _onThemeChanged() {
    unawaited(_configureSystemUi());
    _onLanguageChanged();
  }

  /// Rebuilds every open screen in place, keeping its state and navigation.
  void _onLanguageChanged() {
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    setState(() {});
    (context as Element).visitChildren(rebuild);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_imagesPrecached) return;
    _imagesPrecached = true;
    for (final asset in [
      dkAsset('assets/background.png'),
      dkAsset('assets/background all.png'),
      dkAsset('assets/backgroundannounce.png'),
      dkAsset('assets/postannounce.png'),
      dkAsset('assets/passenger2.png'),
      dkAsset('assets/driver1.png'),
      'assets/icon.png',
      'assets/iconcar1.png',
      dkAsset('assets/informationcar.png'),
      'assets/images/google_g.png',
      'assets/images/skyline.png',
      'assets/tojik_plate.png',
      'assets/tojik.jpg',
      dkAsset('assets/not result.png'),
      dkAsset('assets/not announce.png'),
      dkAsset('assets/notannounceyet.png'),
      dkAsset('assets/position1.png'),
      dkAsset('assets/position2.png'),
      dkAsset('assets/position3.png'),
    ]) {
      precacheImage(AssetImage(asset), context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _appNavigatorKey,
      title: 'InterTaxi',
      debugShowCheckedModeBanner: false,
      color: dkBg(const Color(0xFFF4F8FF)),
      // Flutter ships no Tajik texts for its built-in widgets, so Tajik keeps
      // the English defaults it had before.
      locale: Locale(
        AppLocalizations.language.value == 'ru' ? 'ru' : 'en',
      ),
      supportedLocales: const [Locale('en'), Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // The screens pick their colours from ThemeSetting at once, so the
      // theme must not fade between the two.
      themeAnimationDuration: Duration.zero,
      theme: (ThemeSetting.dark.value ? buildDarkTheme() : buildLightGlassTheme())
          .copyWith(
        scaffoldBackgroundColor: dkBg(LightGlassColors.bgLight1),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: CupertinoPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          },
        ),
      ),
      // Above the navigator, so the change of look covers pop-ups too.
      builder: (context, child) => ThemeReveal(
        child: ColoredBox(
          color: dkBg(LightGlassColors.bgLight1),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: const SplashScreen(),
    );
  }
}

Future<void> _showDriverVerificationGate() async {
  await _splashGate?.future;
  if (_driverVerificationGateOpen) return;
  final prefs = await SharedPreferences.getInstance();
  final navigator = _appNavigatorKey.currentState;
  if (navigator == null || prefs.getString('user_role') != 'driver') return;
  _driverVerificationGateOpen = true;
  final name = prefs.getString('user_name') ?? '';
  final phone = prefs.getString('user_phone') ?? '';
  navigator.pushAndRemoveUntil<void>(
    MaterialPageRoute<void>(
      builder: (_) => DriverVerificationScreen(
        onboarding: true,
        onApproved: () => _openDriverHome(name, phone),
      ),
    ),
    (_) => false,
  );
}

Future<void> _openVerificationFromNotification() async {
  await _splashGate?.future;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getString('user_role') != 'driver') return;
  final name = prefs.getString('user_name') ?? '';
  final phone = prefs.getString('user_phone') ?? '';
  _driverVerificationGateOpen = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _appNavigatorKey.currentState?.pushAndRemoveUntil<void>(
      MaterialPageRoute<void>(
        builder: (_) => DriverVerificationScreen(
          onboarding: true,
          onApproved: () => _openDriverHome(name, phone),
        ),
      ),
      (_) => false,
    );
  });
}

void _openDriverHome(String name, String phone) {
  _driverVerificationGateOpen = false;
  unawaited(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('registration_step');
    final navigator = _appNavigatorKey.currentState;
    if (navigator == null) return;
    AppRoute.replaceAll<void>(
      navigator.context,
      DriverHomeScreen(driverName: name, driverPhone: phone),
    );
  }());
}

void _restartFromSplash() {
  _driverVerificationGateOpen = false;
  _startupNavigationCommitted = false;
  _appNavigatorKey.currentState?.pushAndRemoveUntil<void>(
    MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
    (_) => false,
  );
}

Future<void> _resetInAppState() async {
  SocketService.instance.disconnect();
  try {
    await GoogleSignIn.instance.initialize();
    await GoogleSignIn.instance.signOut();
    await GoogleSignIn.instance.disconnect();
  } catch (error) {
    debugPrint('Could not clear the Google sign-in session: $error');
  }
  await FirebaseAuth.instance.signOut();
  await TripReminders.clear();
  final prefs = await SharedPreferences.getInstance();
  final avatarPath = prefs.getString('user_avatar_path');
  final avatarBase64 = prefs.getString('user_avatar_base64');
  final avatarOwnerUid = prefs.getString('user_avatar_owner_uid');
  final welcomeBackShown = prefs.getBool('welcome_back_shown');
  await AppLocalizations.clearPreferences(prefs);
  if (welcomeBackShown == true) {
    await prefs.setBool('welcome_back_shown', true);
  }
  if (avatarPath != null) {
    await prefs.setString('user_avatar_path', avatarPath);
  }
  if (avatarBase64 != null) {
    await prefs.setString('user_avatar_base64', avatarBase64);
  }
  if (avatarOwnerUid != null) {
    await prefs.setString('user_avatar_owner_uid', avatarOwnerUid);
  }
  ApiService.resetInMemoryState();
}

/// Completes when the loading screen has been shown for [splashDuration]. Startup
/// navigation waits for it.
Completer<void>? _splashGate;

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final DateTime _startupTime;
  late final AnimationController _splashController;
  bool _entranceStarted = false;
  bool _didNavigate = false;
  bool _backgroundPrecacheStarted = false;
  final Completer<void> _animationDone = Completer<void>();
  Timer? _animationTimeout;

  /// Set while the first-launch setup page is shown after the loading screen.
  Completer<void>? _setup;

  @override
  void initState() {
    super.initState();
    _startupTime = DateTime.now();
    _splashGate = _animationDone;
    _animationTimeout = Timer(splashDuration, _finishSplash);
    _splashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2850),
    );
    unawaited(_navigateToHome().catchError(_recoverStartupFailure));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_backgroundPrecacheStarted) return;
    _backgroundPrecacheStarted = true;
    precacheImage(const AssetImage('assets/alice.png'), context)
        .timeout(const Duration(milliseconds: 300))
        .catchError((Object _) {})
        .whenComplete(() {
          if (!mounted) return;
          _startEntranceAnimation();
        });
  }

  void _startEntranceAnimation() {
    if (_entranceStarted) return;
    _entranceStarted = true;
    _splashController.forward().whenComplete(() {
      if (mounted) _splashController.stop(canceled: false);
    });
  }

  @override
  void dispose() {
    _finishSplash();
    _splashController.dispose();
    super.dispose();
  }

  void _recoverStartupFailure(Object error, StackTrace stackTrace) {
    debugPrint('Startup navigation failed: $error');
    debugPrintStack(stackTrace: stackTrace);
    if (!mounted) return;

    // Registration is an existing, functional recovery route. It keeps the
    // user inside the app if auth restoration or route replacement fails.
    _replaceStartupRoute(const RegistrationScreen());
  }

  void _finishSplash() {
    _animationTimeout?.cancel();
    if (!_animationDone.isCompleted) _animationDone.complete();
  }

  Future<void> _waitForSplashDelay() async {
    final elapsed = DateTime.now().difference(_startupTime);
    final remaining = splashDuration - elapsed;
    if (remaining > Duration.zero) await Future<void>.delayed(remaining);
  }

  /// How long to wait for the saved profile. On the loading screen it must not
  /// keep the app closed after [splashDuration].
  Duration get _profileTimeout {
    if (_animationDone.isCompleted) return const Duration(seconds: 3);
    final remaining =
        splashDuration - DateTime.now().difference(_startupTime);
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  Future<void> _navigateToHome() async {
    User? firebaseUser;
    try {
      final firebaseReady = await _firebaseInitialization;
      if (firebaseReady) {
        await FirebaseAuth.instance.authStateChanges().first.timeout(
          const Duration(seconds: 8),
        );
        firebaseUser = FirebaseAuth.instance.currentUser;
      }
    } catch (error) {
      debugPrint('Could not restore Firebase session: $error');
    }

    if (!mounted) return;

    // The first launch asks for language, mode and snow after the loading.
    if (!FirstSetup.done) {
      await _animationDone.future;
      if (!mounted) return;
      final setup = Completer<void>();
      setState(() => _setup = setup);
      await setup.future;
      if (!mounted) return;
    }

    if (firebaseUser == null) {
      if (!mounted) return;
      _replaceStartupRoute(
        GoogleSignInScreen(
          onSignedIn: _navigateAuthenticatedUserAfterGoogleSignIn,
        ),
      );
      return;
    }

    await _showReturningWelcome(context);
    await _navigateAuthenticatedUser(context);
  }

  Future<void> _navigateAuthenticatedUserAfterGoogleSignIn() async {
    _didNavigate = false;
    _startupNavigationCommitted = false;
    final navigatorContext = _appNavigatorKey.currentState?.overlay?.context;
    if (navigatorContext == null || !navigatorContext.mounted) {
      throw StateError('App navigator is unavailable after Google sign-in.');
    }
    await _showReturningWelcome(navigatorContext);
    await _navigateAuthenticatedUser(navigatorContext);
  }

  Future<void> _showReturningWelcome(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('welcome_back_shown') == true) return;
    final profile = await ApiService.fetchUserProfile().timeout(
      _profileTimeout,
      onTimeout: () => null,
    );
    final returningAccount =
        profile?['first_name']?.toString().isNotEmpty == true ||
        profile?['last_name']?.toString().isNotEmpty == true;
    if (!returningAccount || !context.mounted) return;
    await _animationDone.future;
    if (!context.mounted) return;
    await prefs.setBool('welcome_back_shown', true);
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const ReturningWelcomeScreen()),
    );
  }

  Future<void> _navigateAuthenticatedUser(
    BuildContext context, {
    bool waitForSplashDelay = false,
  }) async {
    late final SharedPreferences prefs;
    try {
      prefs = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 5),
      );
    } catch (error) {
      debugPrint('Could not restore local user profile: $error');
      if (waitForSplashDelay) await _waitForSplashDelay();
      if (!context.mounted) return;
      AppRoute.replaceAll<void>(context, const RegistrationScreen());
      return;
    }
    if (!context.mounted) return;
    if (waitForSplashDelay) {
      await _waitForSplashDelay();
      if (!context.mounted) return;
    }
    final name = prefs.getString('user_name');
    final phone = prefs.getString('user_phone');
    var storedRole = prefs.getString('user_role');
    if (name == null ||
        phone == null ||
        storedRole == null ||
        prefs.getString('registration_step') == null) {
      // Without a saved name, phone and role the profile is really needed.
      final hasLocalProfile =
          name != null && phone != null && storedRole != null;
      final profile = await ApiService.fetchUserProfile().timeout(
        hasLocalProfile ? _profileTimeout : const Duration(seconds: 3),
        onTimeout: () => null,
      );
      if (profile != null) {
        final firstName = profile['first_name']?.toString() ?? '';
        final lastName = profile['last_name']?.toString() ?? '';
        if (firstName.isNotEmpty || lastName.isNotEmpty) {
          await prefs.setString('user_first_name', firstName);
          await prefs.setString('user_last_name', lastName);
          await prefs.setString('user_name', '$firstName $lastName'.trim());
        }
        for (final field in [
          'phone',
          'birth_year',
          'gender',
          'role',
          'registration_step',
        ]) {
          final value = profile[field]?.toString();
          if (value != null && value.isNotEmpty) {
            await prefs.setString(
              field == 'phone'
                  ? 'user_phone'
                  : field == 'registration_step'
                  ? 'registration_step'
                  : 'user_$field',
              value,
            );
          }
        }
        storedRole ??= profile['role']?.toString();
      }
    }
    final restoredName = prefs.getString('user_name');
    final restoredPhone = prefs.getString('user_phone');
    final role = appUserRoleFromStorage(storedRole);

    var registrationStep = prefs.getString('registration_step');
    var driverSetupApproved = false;
    if (role == AppUserRole.driver &&
        (registrationStep == 'driver_car' ||
            registrationStep == 'driver_photos' ||
            registrationStep == 'driver_verification')) {
      var verificationStatus =
          (await ApiService.cachedDriverVerification())?.status;
      if (verificationStatus == null ||
          verificationStatus == DriverVerificationStatus.unknown) {
        try {
          verificationStatus =
              (await ApiService.fetchDriverVerification())?.status;
        } catch (error) {
          debugPrint('Could not verify completed driver setup: $error');
        }
      }
      if (verificationStatus == DriverVerificationStatus.approved) {
        await prefs.remove('registration_step');
        registrationStep = null;
        driverSetupApproved = true;
      }
    }
    if (registrationStep == 'driver_car' &&
        !driverSetupApproved &&
        restoredName != null &&
        restoredName.isNotEmpty &&
        restoredPhone != null &&
        restoredPhone.isNotEmpty) {
      _replaceStartupRoute(
        DriverRegistrationScreen(
          passengerName: restoredName,
          passengerPhone: restoredPhone,
        ),
        context: context,
      );
      return;
    }
    if (registrationStep == 'driver_photos' &&
        !driverSetupApproved &&
        restoredName != null &&
        restoredName.isNotEmpty &&
        restoredPhone != null &&
        restoredPhone.isNotEmpty) {
      _replaceStartupRoute(
        DriverPhotoCollectionScreen(
          driverName: restoredName,
          driverPhone: restoredPhone,
        ),
        context: context,
      );
      return;
    }
    if (registrationStep == 'role' &&
        restoredName != null &&
        restoredName.isNotEmpty &&
        restoredPhone != null &&
        restoredPhone.isNotEmpty) {
      _replaceStartupRoute(
        role_selection.RoleSelectionScreen(
          passengerName: restoredName,
          passengerPhone: restoredPhone,
          initialRole: prefs.getString('registration_role') == 'driver'
              ? role_selection.UserRole.driver
              : prefs.getString('registration_role') == 'passenger'
              ? role_selection.UserRole.passenger
              : null,
          onRoleSelected: (selectedRole) {
            SharedPreferences.getInstance().then(
              (prefs) => prefs.setString(
                'registration_role',
                selectedRole == role_selection.UserRole.driver
                    ? 'driver'
                    : 'passenger',
              ),
            );
          },
        ),
        context: context,
      );
      return;
    }
    if (registrationStep == 'driver_verification' &&
        !driverSetupApproved &&
        restoredName != null &&
        restoredName.isNotEmpty &&
        restoredPhone != null &&
        restoredPhone.isNotEmpty) {
      _replaceStartupRoute(
        DriverVerificationScreen(
          onboarding: true,
          onApproved: () => _openDriverHome(restoredName, restoredPhone),
        ),
        context: context,
      );
      return;
    }
    if ((registrationStep == 'personal' || registrationStep == null) &&
        (prefs.getString('registration_step') == 'personal')) {
      _replaceStartupRoute(const RegistrationScreen(), context: context);
      return;
    }

    if (restoredName != null &&
        restoredName.isNotEmpty &&
        restoredPhone != null &&
        restoredPhone.isNotEmpty) {
      if (role == AppUserRole.driver) {
        DriverVerificationStatus? cachedStatus;
        try {
          cachedStatus = (await ApiService.cachedDriverVerification())?.status;
        } catch (error) {
          debugPrint('Could not read cached driver verification: $error');
        }
        if (!context.mounted) return;
        if (cachedStatus == null ||
            cachedStatus == DriverVerificationStatus.unknown) {
          try {
            cachedStatus = (await ApiService.fetchDriverVerification())?.status;
          } catch (error) {
            debugPrint(
              'Could not refresh driver verification during startup: $error',
            );
          }
        } else {
          // Cached status gets the first frame; refresh it without delaying startup.
          unawaited(
            ApiService.fetchDriverVerification()
                .then((verification) {
                  // An administrator may have deleted or rejected the driver
                  // since the status was cached.
                  if (cachedStatus == DriverVerificationStatus.approved &&
                      verification != null &&
                      verification.status != DriverVerificationStatus.approved &&
                      verification.status != DriverVerificationStatus.unknown) {
                    unawaited(_showDriverVerificationGate());
                  }
                })
                .catchError((Object error) {
                  debugPrint('Background verification refresh failed: $error');
                }),
          );
        }
        if (!context.mounted) return;
        if (cachedStatus == DriverVerificationStatus.approved) {
          final cachedOrders = (await loadOrders()).reversed.toList();
          final cachedActiveTripId = prefs.getString('active_trip_id');
          if (!context.mounted) return;
          _replaceStartupRoute(
            DriverHomeScreen(
              driverName: restoredName,
              driverPhone: restoredPhone,
              initialOrders: cachedOrders,
              initialActiveTripId: cachedActiveTripId,
            ),
            context: context,
          );
        } else {
          DriverVerification? initialVerification;
          if (cachedStatus != null &&
              cachedStatus != DriverVerificationStatus.unknown) {
            initialVerification = DriverVerification(status: cachedStatus);
          }
          _replaceStartupRoute(
            DriverVerificationScreen(
              onboarding: true,
              initialVerification: initialVerification,
              onApproved: () => _openDriverHome(restoredName, restoredPhone),
            ),
            context: context,
          );
        }
        return;
      } else if (role == AppUserRole.passenger) {
        if (storedRole != 'passenger') {
          unawaited(_saveCanonicalPassengerRole(prefs));
        }
        _replaceStartupRoute(
          PassengerHomeScreen(
            passengerName: restoredName,
            passengerPhone: restoredPhone,
          ),
          context: context,
        );
        return;
      }
    }

    // Google authentication comes first; local profile setup follows it.
    _replaceStartupRoute(const RegistrationScreen(), context: context);
  }

  void _replaceStartupRoute(Widget page, {BuildContext? context}) {
    final routeContext = context ?? this.context;
    if (!mounted && context == null) return;
    if (_didNavigate || _startupNavigationCommitted || !routeContext.mounted)
      return;
    _didNavigate = true;
    _startupNavigationCommitted = true;
    if (!_animationDone.isCompleted) {
      unawaited(
        _animationDone.future.then(
          (_) => _commitStartupRoute(routeContext, page),
        ),
      );
      return;
    }
    _commitStartupRoute(routeContext, page);
  }

  void _commitStartupRoute(BuildContext routeContext, Widget page) {
    if (!routeContext.mounted) return;
    // A notification may already have opened another screen on top.
    if (ModalRoute.of(routeContext)?.isCurrent == false) return;
    if (page is DriverHomeScreen) {
      AppRoute.replace<void, void>(routeContext, page);
    } else {
      Navigator.of(routeContext).pushReplacement<void, void>(
        MaterialPageRoute<void>(builder: (_) => page),
      );
    }
  }

  Future<void> _saveCanonicalPassengerRole(SharedPreferences prefs) async {
    try {
      await prefs.setString('user_role', 'passenger');
    } catch (error) {
      debugPrint('Could not normalize saved passenger role: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final logoProgress = CurvedAnimation(
      parent: _splashController,
      curve: const Interval(0, 700 / 2850, curve: Curves.easeOutCubic),
    );
    final titleProgress = CurvedAnimation(
      parent: _splashController,
      curve: const Interval(
        700 / 2850,
        1300 / 2850,
        curve: Curves.easeOutCubic,
      ),
    );
    final subtitleProgress = CurvedAnimation(
      parent: _splashController,
      curve: const Interval(
        950 / 2850,
        1450 / 2850,
        curve: Curves.easeOutCubic,
      ),
    );
    final setup = _setup;
    if (setup != null) return FirstSetupScreen(onContinue: setup.complete);
    return Scaffold(
      backgroundColor: dkPage(splashBackgroundColor),
      body: Container(
        color: dkPage(splashBackgroundColor),
        child: SplashView(
          logoAnimation: logoProgress,
          titleAnimation: titleProgress,
          subtitleAnimation: subtitleProgress,
        ),
      ),
    );
  }
}

class ReturningWelcomeScreen extends StatelessWidget {
  const ReturningWelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      body: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: AssetImage(dkAsset('assets/again.jpeg')),
              fit: BoxFit.cover,
            ),
          ),
          child: SnowBackdrop(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const ChromaKeyImage(
                      assetPath: 'assets/helloagain.jpeg',
                      width: 220,
                      height: 220,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      tr('Салом! Ба барнома дубора хуш омадед!'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: dkFg(Color(0xFF0B1B3A)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      tr('Мо хурсандем, ки шумо боз бо мо ҳастед.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: dkFg(Color(0xFF3D4F66))),
                    ),
                    const SizedBox(height: 32),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: dkBg(Color(0xFF2563D9)),
                          foregroundColor: dkOn(Colors.white),
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(
                          tr('Давом'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _firstNameController;
  late final TextEditingController _lastNameController;
  late final TextEditingController _birthYearController;
  late final TextEditingController _phoneController;
  final ImagePicker _imagePicker = ImagePicker();
  Uint8List? _avatarBytes;
  bool _isLoading = false;
  Future<void> _profileUpload = Future<void>.value();
  String? _passengerName;
  String? _selectedGender;
  bool _hasSubmitted = false;
  late final FocusNode _firstNameFocus;
  late final FocusNode _lastNameFocus;
  late final FocusNode _genderFocus;
  late final FocusNode _birthYearFocus;
  late final FocusNode _phoneFocus;
  final _firstNameFieldKey = GlobalKey();
  final _lastNameFieldKey = GlobalKey();
  final _genderFieldKey = GlobalKey();
  final _birthYearFieldKey = GlobalKey();
  final _phoneFieldKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _firstNameController = TextEditingController();
    _lastNameController = TextEditingController();
    _birthYearController = TextEditingController();
    _phoneController = TextEditingController();
    for (final controller in [
      _firstNameController,
      _lastNameController,
      _birthYearController,
      _phoneController,
    ]) {
      controller.addListener(_saveRegistrationDraft);
    }
    _firstNameFocus = FocusNode();
    _lastNameFocus = FocusNode();
    _genderFocus = FocusNode();
    _birthYearFocus = FocusNode();
    _phoneFocus = FocusNode();
    _loadRegistrationDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _loadSavedAvatar();
      });
    });
    for (final focus in [
      _firstNameFocus,
      _lastNameFocus,
      _genderFocus,
      _birthYearFocus,
      _phoneFocus,
    ]) {
      focus.addListener(_onRegistrationFocusChanged);
    }
    final user = FirebaseAuth.instance.currentUser;
    final parts = (user?.displayName ?? '').trim().split(RegExp(r'\\s+'));
    if (parts.isNotEmpty && parts.first.isNotEmpty) {
      _firstNameController.text = parts.first;
      if (parts.length > 1) _lastNameController.text = parts.skip(1).join(' ');
    }
  }

  Future<void> _loadRegistrationDraft() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || prefs.getString('registration_step') != 'personal') return;
    setState(() {
      _firstNameController.text = prefs.getString('user_first_name') ?? '';
      _lastNameController.text = prefs.getString('user_last_name') ?? '';
      _birthYearController.text = prefs.getString('user_birth_year') ?? '';
      _phoneController.text = _nineDigits(prefs.getString('user_phone') ?? '');
      _selectedGender = prefs.getString('user_gender');
    });
  }

  void _saveRegistrationDraft() {
    SharedPreferences.getInstance().then((prefs) async {
      await prefs.setString('registration_step', 'personal');
      await prefs.setString('user_first_name', _firstNameController.text);
      await prefs.setString('user_last_name', _lastNameController.text);
      await prefs.setString('user_birth_year', _birthYearController.text);
      await prefs.setString('user_phone', _phoneController.text);
      if (_selectedGender != null) {
        await prefs.setString('user_gender', _selectedGender!);
      }
    });
  }

  Future<void> _loadSavedAvatar() async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return;
    final prefs = await SharedPreferences.getInstance();
    final ownerUid = prefs.getString('user_avatar_owner_uid');
    if (ownerUid != null && ownerUid != userId) {
      await prefs.remove('user_avatar_path');
      await prefs.remove('user_avatar_base64');
      await prefs.remove('user_avatar_owner_uid');
      return;
    }
    final encoded = prefs.getString('user_avatar_base64');
    if (encoded == null || encoded.isEmpty) return;
    try {
      final bytes = base64Decode(encoded);
      if (!mounted || _avatarBytes != null) return;
      setState(() => _avatarBytes = bytes);
      if (ownerUid == null) {
        await prefs.setString('user_avatar_owner_uid', userId);
      }
    } catch (_) {
      await prefs.remove('user_avatar_path');
      await prefs.remove('user_avatar_base64');
      await prefs.remove('user_avatar_owner_uid');
    }
  }

  void _onRegistrationFocusChanged() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nodes = [
        _firstNameFocus,
        _lastNameFocus,
        _genderFocus,
        _birthYearFocus,
        _phoneFocus,
      ];
      final keys = [
        _firstNameFieldKey,
        _lastNameFieldKey,
        _genderFieldKey,
        _birthYearFieldKey,
        _phoneFieldKey,
      ];
      final index = nodes.indexWhere((node) => node.hasFocus);
      if (index >= 0 && keys[index].currentContext != null) {
        Scrollable.ensureVisible(
          keys[index].currentContext!,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
          alignment: .12,
        );
      }
    });
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _birthYearController.dispose();
    _phoneController.dispose();
    _firstNameFocus.dispose();
    _lastNameFocus.dispose();
    _genderFocus.dispose();
    _birthYearFocus.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  String? _validateFirstName(String? value) {
    if (value == null || value.isEmpty) return tr('Номро ворид кунед');
    if (value.length < 2) return tr('Ном бояд на камтар аз 2 ҳарф бошад');
    return null;
  }

  String? _validateLastName(String? value) {
    if (value == null || value.isEmpty) return tr('Насабро ворид кунед');
    if (value.length < 2) return tr('Насаб бояд на камтар аз 2 ҳарф бошад');
    return null;
  }

  String? _validateBirthYear(String? value) {
    if (value == null || value.isEmpty) return tr('Соли таваллудро ворид кунед');
    final year = int.tryParse(value);
    if (year == null) return tr('Соли таваллуд бояд рақам бошад');
    final currentYear = DateTime.now().year;
    if (year < 1900 || year > currentYear) return tr('Соли таваллуд нодуруст аст');
    final age = currentYear - year;
    if (age < AppConstants.minPassengerAge) {
      return tr('Шумо бояд на камтар аз 12 сол дошта бошед');
    }
    return null;
  }

  /// The last 9 digits, so a number saved as +992... still fits the field.
  String _nineDigits(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    return digits.length <= 9 ? digits : digits.substring(digits.length - 9);
  }

  String? _validatePhone(String? value) {
    if (value == null || value.isEmpty) return tr('Рақами телефонро ворид кунед');
    if (value.length != 9) {
      return tr('Рақами телефон бояд на камтар аз 9 рақам бошад');
    }
    return null;
  }

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );

      if (image != null) {
        final bytes = await image.readAsBytes();
        unawaited(ApiService.uploadAvatar(File(image.path)));
        final prefs = await SharedPreferences.getInstance();
        final savedAvatar = await _persistAvatarFile(File(image.path));
        await prefs.setString('user_avatar_path', savedAvatar.path);
        await prefs.setString('user_avatar_base64', base64Encode(bytes));
        final userId = FirebaseAuth.instance.currentUser?.uid;
        if (userId != null) {
          await prefs.setString('user_avatar_owner_uid', userId);
        }
        setState(() {
          _avatarBytes = bytes;
        });
      }
    } catch (e) {
      print('Error picking image: $e');
    }
  }

  Future<void> _saveUserBasicInfo(String name, String phone) async {
    final prefs = await SharedPreferences.getInstance();
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final birthYear = _birthYearController.text.trim();

    await prefs.setString('app_session_version', _appSessionVersion);
    await prefs.setString('user_name', name);
    await prefs.setString('user_phone', phone);
    await prefs.setString('user_first_name', firstName);
    await prefs.setString('user_last_name', lastName);
    await prefs.setString('user_birth_year', birthYear);
    await prefs.setString('user_gender', _selectedGender!);
    await prefs.setString('registration_step', 'role');
    if (_avatarBytes != null) {
      await prefs.setString('user_avatar_base64', base64Encode(_avatarBytes!));
    }
    // The server can take most of a minute to wake up, so the upload runs in
    // the background: the phone already has everything the next page needs.
    _profileUpload = ApiService.saveUserProfile({
      'first_name': firstName,
      'last_name': lastName,
      'phone': phone,
      'birth_year': birthYear,
      'gender': _selectedGender!,
    });
  }

  void _handleSubmit() {
    if (_isLoading) return;
    setState(() => _hasSubmitted = true);
    if (_selectedGender == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('Ҷинсро интихоб кунед'))));
      return;
    }
    if (_formKey.currentState!.validate()) {
      FocusScope.of(context).unfocus();
      setState(() {
        _isLoading = true;
        _passengerName =
            '${_firstNameController.text.trim()} ${_lastNameController.text.trim()}';
      });
      // The next frame shows the loading car, which stays until the next page.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted) {
          await _saveUserBasicInfo(_passengerName!, _phoneController.text);
          if (!mounted) return;
          final roleName = _passengerName!;
          final rolePhone = _phoneController.text;
          AppRoute.replace<void, void>(
            context,
            role_selection.RoleSelectionScreen(
              passengerName: roleName,
              passengerPhone: rolePhone,
              onContinue: (role) async {
                final prefs = await SharedPreferences.getInstance();
                final fullName = roleName.trim();
                final nameParts = fullName.split(RegExp(r'\s+'));
                final firstName = nameParts.isNotEmpty ? nameParts.first : '';
                final lastName = nameParts.length > 1
                    ? nameParts.sublist(1).join(' ')
                    : '';

                await prefs.setString(
                  'app_session_version',
                  _appSessionVersion,
                );
                await prefs.setString(
                  'user_role',
                  role == role_selection.UserRole.passenger
                      ? 'passenger'
                      : 'driver',
                );
                await prefs.setString('user_name', roleName);
                await prefs.setString('user_phone', rolePhone);
                await prefs.setString('user_first_name', firstName);
                await prefs.setString('user_last_name', lastName);
                await prefs.setString(
                  'registration_step',
                  role == role_selection.UserRole.passenger
                      ? 'complete'
                      : 'driver_car',
                );
                final roleProfile = {
                  'first_name': firstName,
                  'last_name': lastName,
                  'phone': rolePhone,
                  'birth_year': prefs.getString('user_birth_year') ?? '',
                  'gender': prefs.getString('user_gender') ?? '',
                  'role': role == role_selection.UserRole.passenger
                      ? 'passenger'
                      : 'driver',
                  'registration_step': role == role_selection.UserRole.passenger
                      ? 'complete'
                      : 'driver_car',
                };
                // Sent after the first upload, so the two never overlap.
                unawaited(
                  _profileUpload.then(
                    (_) => ApiService.saveUserProfile(roleProfile),
                  ),
                );
              },
              destinationBuilder: (role) {
                if (role == role_selection.UserRole.passenger) {
                  return PassengerHomeScreen(
                    key: ValueKey(
                      'passenger-home-$rolePhone-'
                      '${DateTime.now().millisecondsSinceEpoch}',
                    ),
                    passengerName: roleName,
                    passengerPhone: rolePhone,
                  );
                }
                return DriverRegistrationScreen(
                  passengerName: roleName,
                  passengerPhone: rolePhone,
                );
              },
            ),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dkIconBrightness,
        statusBarBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: dkPage(Colors.white),
        resizeToAvoidBottomInset: true,
        body: Stack(
          children: [
            const Positioned.fill(child: _AuthBackdrop()),
            const Positioned.fill(child: SnowLayer()),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = MediaQuery.sizeOf(context).height;
                final scale = min(
                  width / 392,
                  height / 850,
                ).clamp(.8, 1.15).toDouble();
                final inset = width * .063;
                final fieldWidth = width - inset * 2;
                final normalFieldHeight = width * .141;
                final genderFieldHeight = normalFieldHeight + 18 * scale;
                final genderFieldOffset = 14 * scale;
                final normalGap = width * .039;
                final theme = Theme.of(context).copyWith(
                  popupMenuTheme: PopupMenuThemeData(
                    color: dkPopup(Colors.white),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(20)),
                    ),
                  ),
                );
                final firstError = _hasSubmitted
                    ? _validateFirstName(_firstNameController.text)
                    : null;
                final lastError = _hasSubmitted
                    ? _validateLastName(_lastNameController.text)
                    : null;
                final genderError = _hasSubmitted && _selectedGender == null
                    ? tr('Лутфан ҷинсро интихоб кунед')
                    : null;
                final birthError = _hasSubmitted
                    ? _validateBirthYear(_birthYearController.text)
                    : null;
                final phoneError = _hasSubmitted
                    ? _validatePhone(_phoneController.text)
                    : null;

                Widget input({
                  required String label,
                  required IconData icon,
                  required FocusNode focus,
                  required String? error,
                  required Widget child,
                  Widget? trailing,
                  double? height,
                }) => _AuthInput(
                  label: label,
                  icon: icon,
                  height: height ?? normalFieldHeight,
                  scale: scale,
                  hasFocus: focus.hasFocus,
                  errorText: error,
                  child: child,
                  trailing: trailing,
                );

                final fields = <Widget>[
                  input(
                    label: tr('Ном'),
                    icon: Icons.person_outline_rounded,
                    focus: _firstNameFocus,
                    error: firstError,
                    child: TextFormField(
                      controller: _firstNameController,
                      focusNode: _firstNameFocus,
                      validator: _validateFirstName,
                      keyboardType: TextInputType.name,
                      textCapitalization: TextCapitalization.words,
                      scrollPadding: const EdgeInsets.only(bottom: 120),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          /*
                          RegExp(r"[A-Za-zА-Яа-яЁёӣӯқғҳҷІіӢӨөҒғҲҳҶҷ'’ -]"),
                          */
                          RegExp(r"[A-Za-z\u0400-\u04FF\u0027\u2019\u02BC \-]"),
                        ),
                      ],
                      style: _registrationValueStyle(scale),
                      decoration: _registrationInputDecoration(scale),
                      textInputAction: TextInputAction.next,
                    ),
                  ),
                  input(
                    label: tr('Насаб'),
                    icon: Icons.person_outline_rounded,
                    focus: _lastNameFocus,
                    error: lastError,
                    child: TextFormField(
                      controller: _lastNameController,
                      focusNode: _lastNameFocus,
                      validator: _validateLastName,
                      keyboardType: TextInputType.name,
                      textCapitalization: TextCapitalization.words,
                      scrollPadding: const EdgeInsets.only(bottom: 120),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          /*
                          RegExp(r"[A-Za-zА-Яа-яЁёӣӯқғҳҷІіӢӨөҒғҲҳҶҷ'’ -]"),
                          */
                          RegExp(r"[A-Za-z\u0400-\u04FF\u0027\u2019\u02BC \-]"),
                        ),
                      ],
                      style: _registrationValueStyle(scale),
                      decoration: _registrationInputDecoration(scale),
                      textInputAction: TextInputAction.next,
                    ),
                  ),
                  input(
                    label: tr('Ҷинс'),
                    icon: Icons.male_rounded,
                    focus: _genderFocus,
                    error: genderError,
                    height: genderFieldHeight,
                    child: Focus(
                      focusNode: _genderFocus,
                      child: Row(
                        children: [
                          _GenderChoice(
                            label: tr('Мард'),
                            icon: Icons.male_rounded,
                            selected: _selectedGender == 'Мард',
                            onTap: () {
                              setState(() => _selectedGender = 'Мард');
                              _saveRegistrationDraft();
                            },
                          ),
                          const SizedBox(width: 10),
                          _GenderChoice(
                            label: tr('Зан'),
                            icon: Icons.female_rounded,
                            selected: _selectedGender == 'Зан',
                            onTap: () {
                              setState(() => _selectedGender = 'Зан');
                              _saveRegistrationDraft();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  input(
                    label: tr('Соли таваллуд'),
                    icon: Icons.calendar_month_outlined,
                    focus: _birthYearFocus,
                    error: birthError,
                    child: TextFormField(
                      controller: _birthYearController,
                      focusNode: _birthYearFocus,
                      validator: _validateBirthYear,
                      keyboardType: TextInputType.number,
                      scrollPadding: const EdgeInsets.only(bottom: 120),
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(4),
                      ],
                      style: _registrationValueStyle(scale),
                      decoration: _registrationInputDecoration(scale),
                      textInputAction: TextInputAction.next,
                    ),
                  ),
                  input(
                    label: tr('Рақами телефон'),
                    icon: Icons.phone_outlined,
                    focus: _phoneFocus,
                    error: phoneError,
                    child: TextFormField(
                      controller: _phoneController,
                      focusNode: _phoneFocus,
                      validator: _validatePhone,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(9),
                      ],
                      scrollPadding: const EdgeInsets.only(bottom: 120),
                      style: _registrationValueStyle(scale),
                      decoration: _registrationInputDecoration(scale),
                      textInputAction: TextInputAction.done,
                    ),
                  ),
                ];

                Widget avatar(double diameter) => _RegistrationAvatar(
                  diameter: diameter,
                  scale: scale,
                  avatarBytes: _avatarBytes,
                  onTap: _pickImage,
                );

                final form = Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      top: height * .076,
                      left: (width - width * .27) / 2,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: 1,
                        child: SettingsEntrance(order: 0, child: avatar(width * .27)),
                      ),
                    ),
                    Positioned(
                      top: height * .228 - 12 * scale,
                      left: inset,
                      right: inset,
                      height: 24 * scale,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: 1,
                        child: SettingsEntrance(order: 1, child: Text(
                          tr('Аксии худро илова кунед'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14 * scale,
                            color: dkFg(Color(0xFF6B7BA0)),
                          ),
                        )),
                      ),
                    ),
                    Positioned(
                      top: height * .27,
                      left: inset,
                      right: inset,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: 1,
                        child: SettingsEntrance(order: 1, child: Text(
                          tr('Хуш омадед ба\nInterTaxi'),
                          style: TextStyle(
                            fontSize: 30 * scale,
                            fontWeight: FontWeight.w800,
                            color: dkFg(Color(0xFF0B1B3F)),
                            height: 1.2,
                          ),
                        )),
                      ),
                    ),
                    Positioned(
                      top: height * .365,
                      left: inset,
                      right: inset,
                      height: height * .055,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: 1,
                        child: SettingsEntrance(order: 2, child: Text(
                          tr('Барои истифодаи хизматрасонихо,\nмаълумоти худро ворид кунед'),
                          style: TextStyle(
                            fontSize: 15 * scale,
                            color: dkFg(Color(0xFF6B7BA0)),
                          ),
                        )),
                      ),
                    ),
                    for (var i = 0; i < fields.length; i++)
                      Positioned(
                        top:
                            height * .446 +
                            i * (normalFieldHeight + normalGap) +
                            (i > 2 ? genderFieldOffset : 0),
                        left: inset,
                        width: fieldWidth,
                        height: i == 2 ? genderFieldHeight : normalFieldHeight,
                        child: SettingsEntrance(order: min(2 + i, 6), child: KeyedSubtree(
                          key: [
                            _firstNameFieldKey,
                            _lastNameFieldKey,
                            _genderFieldKey,
                            _birthYearFieldKey,
                            _phoneFieldKey,
                          ][i],
                          child: fields[i],
                        )),
                      ),
                    Positioned(
                      top: height * .88,
                      left: inset,
                      right: inset,
                      height: width * .124,
                      child: SettingsEntrance(order: 7, child: _registrationButton(
                        scale,
                        _isLoading,
                        _handleSubmit,
                      )),
                    ),
                  ],
                );
                return Theme(
                  data: theme,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                    ),
                    child: SizedBox(
                      height: max(height, constraints.maxHeight),
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => FocusScope.of(context).unfocus(),
                        child: Form(key: _formKey, child: form),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  double _compactFieldHeight(
    double availableHeight,
    double width,
    double scale,
  ) {
    final avatar = min(64 * scale, max(48.0, availableHeight * .17));
    final button = min(48 * scale, max(40.0, availableHeight * .12));
    final gap = min(4 * scale, availableHeight * .012);
    final reserved = avatar + 42 * scale + button + 18 * scale + 4 * gap;
    return ((availableHeight - reserved) / 5)
        .clamp(32.0, width * .141)
        .toDouble();
  }

  Widget _registrationButton(
    double scale,
    bool loading,
    VoidCallback onPressed,
  ) => ElevatedButton(
    onPressed: loading ? null : onPressed,
    style: ElevatedButton.styleFrom(
      backgroundColor: dkBg(Color(0xFF0B6BFF)),
      foregroundColor: dkOn(Colors.white),
      // Stays in colour while the loading car turns.
      disabledBackgroundColor: dkBg(Color(0xFF0B6BFF)),
      elevation: 12,
      shadowColor: dkShadow(Color(0x550B6BFF)),
      shape: const StadiumBorder(),
    ),
    child: loading
        ? const _AnimatedCarLoading()
        : Center(
            child: Text(
              tr('Идома додан'),
              style: TextStyle(
                fontSize: 18 * scale,
                fontWeight: FontWeight.w600,
                color: dkOn(Colors.white),
              ),
            ),
          ),
  );
}

TextStyle _registrationValueStyle(double scale) => TextStyle(
  fontSize: 17 * scale,
  fontWeight: FontWeight.w500,
  color: dkFg(Color(0xFF0B1B3F)),
);

InputDecoration _registrationInputDecoration(
  double scale, {
  String? hintText,
}) => InputDecoration(
  filled: false,
  fillColor: Colors.transparent,
  isDense: true,
  hintText: hintText,
  hintStyle: TextStyle(
    fontSize: 17 * scale,
    fontWeight: FontWeight.w400,
    color: dkFg(Color(0xFFA9B8D3)),
  ),
  errorStyle: const TextStyle(
    fontSize: 0.01,
    height: 0.01,
    color: Colors.transparent,
  ),
  contentPadding: EdgeInsets.zero,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
  errorBorder: InputBorder.none,
  focusedErrorBorder: InputBorder.none,
  disabledBorder: InputBorder.none,
);

class _AuthInput extends StatelessWidget {
  const _AuthInput({
    required this.label,
    required this.icon,
    required this.height,
    required this.scale,
    required this.hasFocus,
    required this.errorText,
    required this.child,
    this.trailing,
  });
  final String label;
  final IconData icon;
  final double height;
  final double scale;
  final bool hasFocus;
  final String? errorText;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final hasError = errorText != null;
    final color = hasError
        ? const Color(0xFFE5484D)
        : hasFocus
        ? const Color(0xFF0B6BFF)
        : const Color(0xFF8CA0C4);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      height: height,
      padding: EdgeInsets.only(left: 12 * scale, right: 11 * scale),
      decoration: BoxDecoration(
        color: dkBg(hasFocus ? Colors.white : const Color(0xFFF4F8FE)),
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(
          color: dkLine(hasError
              ? const Color(0xFFE5484D)
              : hasFocus
              ? const Color(0xFF0B6BFF)
              : const Color(0xFFDCE8F8)),
          width: hasFocus || hasError ? 2 : 1,
        ),
        boxShadow: hasFocus
            ? [BoxShadow(color: dkShadow(Color(0x260B6BFF)), blurRadius: 12)]
            : null,
      ),
      child: Row(
        children: [
          Icon(icon, color: dkFg(color), size: 22 * scale),
          SizedBox(width: 18.5 * scale),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 15 * scale,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: errorText == null
                        ? Text(
                            label,
                            style: TextStyle(
                              fontSize: 12 * scale,
                              fontWeight: FontWeight.w400,
                              color: dkFg(hasFocus
                                  ? const Color(0xFF0B6BFF)
                                  : const Color(0xFF7C8DB0)),
                            ),
                          )
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              errorText!,
                              style: TextStyle(
                                fontSize: 12 * scale,
                                fontWeight: FontWeight.w400,
                                color: dkFg(Color(0xFFE5484D)),
                              ),
                            ),
                          ),
                  ),
                ),
                SizedBox(height: 1 * scale),
                child,
              ],
            ),
          ),
          if (trailing != null) ...[SizedBox(width: 8 * scale), trailing!],
        ],
      ),
    );
  }
}

class _GenderChoice extends StatelessWidget {
  const _GenderChoice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: dkBg(selected ? const Color(0xFFEAF2FF) : Colors.white),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: dkLine(selected ? const Color(0xFF1769E0) : const Color(0xFFDCE4F0)),
          width: selected ? 1.6 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: dkFg(Color(0xFF1769E0))),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: dkFg(selected
                      ? const Color(0xFF1458BD)
                      : const Color(0xFF46536A)),
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 6),
                Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: dkFg(Color(0xFF1769E0)),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class _RegistrationAvatar extends StatelessWidget {
  const _RegistrationAvatar({
    required this.diameter,
    required this.scale,
    required this.avatarBytes,
    required this.onTap,
  });

  final double diameter;
  final double scale;
  final Uint8List? avatarBytes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ImageProvider? image = avatarBytes == null
        ? null
        : MemoryImage(avatarBytes!);
    final badgeSize = diameter * 0.285;
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: diameter + badgeSize * 0.16,
        height: diameter + badgeSize * 0.08,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dkBg(Color(0xFFEAF2FD)),
                border: Border.all(
                  color: dkEdge(Color(0xFF0B6BFF)),
                  width: 2 * scale,
                ),
                image: image == null
                    ? null
                    : DecorationImage(image: image, fit: BoxFit.cover),
              ),
              alignment: Alignment.center,
              child: image == null
                  ? CustomPaint(
                      size: Size(diameter * 0.4, diameter * 0.4),
                      painter: const _ProfileSilhouettePainter(),
                    )
                  : null,
            ),
            Positioned(
              right: -badgeSize * 0.02,
              bottom: badgeSize * 0.20,
              child: Container(
                width: badgeSize,
                height: badgeSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dkBg(Color(0xFF0B6BFF)),
                  border: Border.all(color: dkLine(Colors.white), width: 3 * scale),
                ),
                child: Icon(
                  Icons.camera_alt_outlined,
                  size: badgeSize * 0.53,
                  color: dkOn(Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileSilhouettePainter extends CustomPainter {
  const _ProfileSilhouettePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = dkBg(const Color(0xFFB4C5E3));
    canvas.drawCircle(
      Offset(size.width / 2, size.height * 0.25),
      size.width * .19,
      paint,
    );
    final shoulders = Path()
      ..moveTo(size.width * .06, size.height * .92)
      ..cubicTo(
        size.width * .08,
        size.height * .62,
        size.width * .31,
        size.height * .48,
        size.width / 2,
        size.height * .48,
      )
      ..cubicTo(
        size.width * .69,
        size.height * .48,
        size.width * .92,
        size.height * .62,
        size.width * .94,
        size.height * .92,
      )
      ..quadraticBezierTo(
        size.width * .94,
        size.height,
        size.width * .84,
        size.height,
      )
      ..lineTo(size.width * .16, size.height)
      ..quadraticBezierTo(
        size.width * .06,
        size.height,
        size.width * .06,
        size.height * .92,
      )
      ..close();
    canvas.drawPath(shoulders, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _AuthBackdrop extends StatelessWidget {
  const _AuthBackdrop();
  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _AuthBackdropPainter());
}

class _AuthBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = dkBg(const Color(0xFFDCE9FB)).withValues(alpha: .56);
    final top = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * .43, 0)
      ..cubicTo(
        size.width * .32,
        size.height * .14,
        size.width * .13,
        size.height * .16,
        0,
        size.height * .25,
      )
      ..close();
    canvas.drawPath(top, p);
    final bottom = Path()
      ..moveTo(size.width, size.height * .89)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * .76, size.height)
      ..cubicTo(
        size.width * .85,
        size.height * .96,
        size.width * .91,
        size.height * .92,
        size.width,
        size.height * .89,
      )
      ..close();
    canvas.drawPath(bottom, p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class PassengerTripScreen extends StatefulWidget {
  final String passengerName;
  final String passengerPhone;

  const PassengerTripScreen({
    super.key,
    required this.passengerName,
    required this.passengerPhone,
  });

  @override
  State<PassengerTripScreen> createState() => _PassengerTripScreenState();
}

class _PassengerTripScreenState extends State<PassengerTripScreen> {
  String? _selectedStartLocation;
  String? _selectedDestination;
  bool _isLoading = false;

  final List<String> _locations = [
    'Душанбе',
    'Кӯлоб',
    'Восеъ',
    'Хуҷанд',
    'Бохтар',
    'Конибодом',
    'Исфара',
    'Файзобод',
    'Турсунзода',
    'Панҷакент',
    'Истаравшан',
    'Ваҳдат',
    'Ҳисор',
    'Хоруғ',
    'Данғара',
    'Ёвон',
    'Рашт',
    'Шаҳритус',
    'Қубодиён',
    'Ҷаббор Расулов',
    'Спитамен',
    'Дарвоз',
  ];

  void _handleSearch() async {
    if (_selectedStartLocation == null || _selectedDestination == null) return;

    setState(() => _isLoading = true);
    await Future.delayed(const Duration(milliseconds: 800));

    if (mounted) {
      setState(() => _isLoading = false);
      // Navigate to order details with passenger info
      AppRoute.push<void>(
        context,
        OrderDetailsScreen(
          fromLocation: _selectedStartLocation!,
          toLocation: _selectedDestination!,
          price: '150 сомонӣ',
          duration: '2 соат 30 дақиқа',
          seats: 3,
          passengerPhone: widget.passengerPhone,
          passengerName: widget.passengerName,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Colors.white),
      appBar: AppBar(
        title: _sectionTitlePill(Text(tr('Мусофир'))),
        backgroundColor: dkBg(Colors.white),
        foregroundColor: dkFg(Colors.black87),
        elevation: 0,
      ),
      body: SnowBackdrop(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 20),
                Text(
                  tr('Хуш омадед, мусофир!'),
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: dkFg(Colors.black87),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Биёед саёҳати худро оғоз кунем'),
                  style: TextStyle(fontSize: 14, color: dkFgN(Colors.grey[600])),
                ),
                const SizedBox(height: 32),
                _buildLocationCard(
                  title: tr('Аз куҷо меравед?'),
                  placeholder: tr('Ҷойи оғозро интихоб кунед'),
                  selectedLocation: _selectedStartLocation,
                  icon: AppIcons.trip_origin,
                  onTap: () async {
                    final selected = await AppRoute.push<String>(
                      context,
                      LocationSelectionScreen(
                        title: tr('Аз куҷо меравед?'),
                        locations: _locations,
                        selectedLocation: _selectedStartLocation,
                      ),
                    );
                    if (selected != null) {
                      setState(() => _selectedStartLocation = selected);
                    }
                  },
                ),
                const SizedBox(height: 16),
                _buildLocationCard(
                  title: tr('Ба куҷо рафтан мехоҳед?'),
                  placeholder: tr('Макони таъинотро интихоб кунед'),
                  selectedLocation: _selectedDestination,
                  icon: AppIcons.location_on,
                  onTap: () async {
                    final selected = await AppRoute.push<String>(
                      context,
                      LocationSelectionScreen(
                        title: tr('Ба куҷо рафтан мехоҳед?'),
                        locations: _locations,
                        selectedLocation: _selectedDestination,
                      ),
                    );
                    if (selected != null) {
                      setState(() => _selectedDestination = selected);
                    }
                  },
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed:
                        _isLoading ||
                            _selectedStartLocation == null ||
                            _selectedDestination == null
                        ? null
                        : _handleSearch,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: dkBg(Color(0xFF0066FF)),
                      foregroundColor: dkOn(Colors.white),
                      disabledBackgroundColor: dkBg(Colors.grey),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(25),
                      ),
                    ),
                    child: _isLoading
                        ? CircularProgressIndicator(color: dkOn(Colors.white))
                        : Text(tr('Ҷустуҷӯи мошин')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLocationCard({
    required String title,
    required String placeholder,
    required String? selectedLocation,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: dkBg(Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: dkLine(selectedLocation != null
                ? const Color(0xFF0066FF)
                : Colors.grey[300]!),
            width: 2,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 32,
              color: dkFgN(selectedLocation != null
                  ? const Color(0xFF0066FF)
                  : Colors.grey[600]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 12, color: dkFgN(Colors.grey[600])),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(selectedLocation ?? placeholder),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: selectedLocation != null
                          ? FontWeight.w600
                          : FontWeight.normal,
                      color: dkFgN(selectedLocation != null
                          ? Colors.black87
                          : Colors.grey[600]),
                    ),
                  ),
                ],
              ),
            ),
            Icon(AppIcons.arrow_forward_ios, size: 16, color: dkFgN(Colors.grey[600])),
          ],
        ),
      ),
    );
  }
}

class LocationSelectionScreen extends StatefulWidget {
  final String title;
  final List<String> locations;
  final String? selectedLocation;

  const LocationSelectionScreen({
    super.key,
    required this.title,
    required this.locations,
    this.selectedLocation,
  });

  @override
  State<LocationSelectionScreen> createState() =>
      _LocationSelectionScreenState();
}

class _LocationSelectionScreenState extends State<LocationSelectionScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  String _placeType = 'Ҳама';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locations = switch (_placeType) {
      'Шаҳр' => tajikCityNames,
      'Ноҳия' => tajikDistrictNames,
      _ => tajikCities,
    };
    final query = _query.trim().toLowerCase();
    final filteredLocations = locations
        .where(
          (location) =>
              location.toLowerCase().contains(query) ||
              tr(location).toLowerCase().contains(query),
        )
        .toList();

    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF8FAFF)),
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: dkBg(Color(0xFFF8FAFF)),
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: SnowBackdrop(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'Ҳама', label: Text(tr('Ҳама'))),
                  ButtonSegment(value: 'Шаҳр', label: Text(tr('Шаҳр'))),
                  ButtonSegment(value: 'Ноҳия', label: Text(tr('Ноҳия'))),
                ],
                selected: {_placeType},
                onSelectionChanged: (selection) =>
                    setState(() => _placeType = selection.first),
                showSelectedIcon: false,
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? dkAccent(const Color(0xFF1E56EC))
                        : dkBg(const Color(0xFFEAF1FF)),
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? dkOn(Colors.white)
                        : dkFg(const Color(0xFF2452B8)),
                  ),
                  side: WidgetStateProperty.all(
                    BorderSide(color: dkLine(Color(0xFFD5E2FF))),
                  ),
                  shape: WidgetStateProperty.all(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(AppIcons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(AppIcons.close_rounded),
                        ),
                  filled: true,
                  fillColor: dkBg(Colors.white),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: dkLine(Color(0xFFE4EAF4))),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: dkLine(Color(0xFF0066FF)),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: filteredLocations.isEmpty
                  ? Center(
                      child: Text(
                        tr('Шаҳр ёфт нашуд'),
                        style: TextStyle(color: dkFgN(Colors.grey[600])),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      itemCount: filteredLocations.length,
                      itemBuilder: (context, index) {
                        final location = filteredLocations[index];
                        final isSelected = widget.selectedLocation == location;

                        return _LocationNameEntrance(
                          key: ValueKey('$_placeType-$location'),
                          index: index,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                              color: dkBg(Colors.white),
                              borderRadius: BorderRadius.circular(16),
                              child: InkWell(
                                onTap: () => Navigator.pop(context, location),
                                borderRadius: BorderRadius.circular(16),
                                child: Ink(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 15,
                                  ),
                                  decoration: BoxDecoration(
                                    color: dkBg(isSelected
                                        ? const Color(0xFFEAF2FF)
                                        : Colors.white),
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: dkLine(isSelected
                                          ? const Color(0xFF0066FF)
                                          : const Color(0xFFE2E8F2)),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: dkShadow(Color(0x0A173B73)),
                                        blurRadius: 12,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: dkBg(const Color(
                                            0xFF0066FF,
                                          ).withValues(alpha: 0.1)),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          AppIcons.location_on_rounded,
                                          size: 19,
                                          color: dkFg(Color(0xFF0066FF)),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          tr(location),
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: isSelected
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: dkFg(isSelected
                                                ? const Color(0xFF0066FF)
                                                : Colors.black87),
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        isSelected
                                            ? AppIcons.check_circle_rounded
                                            : AppIcons.chevron_right_rounded,
                                        color: dkFgN(isSelected
                                            ? const Color(0xFF0066FF)
                                            : Colors.grey[400]),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Staggers location rows upward from the bottom when the driver changes the
/// city/district filter.
class _LocationNameEntrance extends StatefulWidget {
  const _LocationNameEntrance({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  State<_LocationNameEntrance> createState() => _LocationNameEntranceState();
}

class _LocationNameEntranceState extends State<_LocationNameEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _entry;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    final reverseStagger = (6 - widget.index).clamp(0, 6);
    final start = (reverseStagger * 45 / 650).toDouble();
    _entry = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _entry,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.45),
        end: Offset.zero,
      ).animate(_entry),
      child: widget.child,
    ),
  );
}

class CarBrandSelectionScreen extends StatefulWidget {
  final List<CarBrand> brands;
  final String? selectedBrand;

  const CarBrandSelectionScreen({
    super.key,
    required this.brands,
    this.selectedBrand,
  });

  @override
  State<CarBrandSelectionScreen> createState() =>
      _CarBrandSelectionScreenState();
}

class _CarBrandSelectionScreenState extends State<CarBrandSelectionScreen> {
  String _query = '';

  List<CarBrand> get _filteredBrands => widget.brands
      .where(
        (brand) =>
            brand.name.toLowerCase().contains(_query.trim().toLowerCase()),
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Colors.white),
      appBar: AppBar(
        title: _sectionTitlePill(Text(tr('Маркаи мошин'))),
        backgroundColor: dkBg(Colors.white),
        foregroundColor: dkFg(Colors.black87),
        elevation: 0,
      ),
      body: SnowBackdrop(
        child: Column(
          children: [
            SettingsEntrance(order: 0, child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: dkBg(Color(0xFFF4F6F9)),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            )),
            Expanded(
              child: SettingsEntrance(order: 1, child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                itemCount: _filteredBrands.length,
                itemBuilder: (context, index) {
                  final brand = _filteredBrands[index];
                  final isSelected =
                      widget.selectedBrand != null &&
                      isSameCarBrand(widget.selectedBrand!, brand.name);
                  return GestureDetector(
                    onTap: () => Navigator.pop(context, brand.name),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: dkBg(isSelected
                            ? const Color(0xFFEAF2FF)
                            : Colors.white),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: dkLine(isSelected
                              ? const Color(0xFF0066FF)
                              : const Color(0xFFE4E8EF)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: dkBg(Colors.white),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: _CarBrandLogo(brand: brand),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              brand.name,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: dkFg(Color(0xFF1D2735)),
                              ),
                            ),
                          ),
                          if (isSelected)
                            Icon(
                              AppIcons.check_circle,
                              color: dkFg(Color(0xFF0066FF)),
                              size: 22,
                            ),
                        ],
                      ),
                    ),
                  );
                },
              )),
            ),
          ],
        ),
      ),
    );
  }
}

class _CarBrandLogo extends StatelessWidget {
  const _CarBrandLogo({required this.brand});

  final CarBrand brand;

  @override
  Widget build(BuildContext context) {
    return LogoPlate(child: _picture());
  }

  Widget _picture() {
    if (brand.logoAsset.endsWith('.svg')) {
      return SvgPicture.asset(
        brand.logoAsset,
        fit: BoxFit.contain,
        placeholderBuilder: (_) => _BrandInitials(name: brand.name),
        errorBuilder: (_, _, _) => _BrandInitials(name: brand.name),
      );
    }
    return Image.asset(
      brand.logoAsset,
      fit: BoxFit.contain,
      cacheWidth: 96,
      color: LogoPlate.pictureColor,
      colorBlendMode: BlendMode.multiply,
      errorBuilder: (_, _, _) => _BrandInitials(name: brand.name),
    );
  }
}

class _BrandInitials extends StatelessWidget {
  const _BrandInitials({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      name.characters.first.toUpperCase(),
      style: TextStyle(
        // On the silver plate in the dark theme.
        color: dkOn(Color(0xFF0066FF)),
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class CarColorSelectionScreen extends StatelessWidget {
  final List<String> colors;
  final String? selectedColor;

  const CarColorSelectionScreen({
    super.key,
    required this.colors,
    this.selectedColor,
  });

  Color _getColorFromName(String colorName) {
    switch (colorName) {
      case 'Сафед':
        return const Color(0xFFF5F5F5);
      case 'Сиёҳ':
        return const Color(0xFF141414);
      case 'Нуқрагӣ':
        return const Color(0xFFC0C4C8);
      case 'Металлик':
        return const Color(0xFF5A5F66);
      case 'Кабуд':
        return const Color(0xFF1E5AC8);
      case 'Зард':
        return const Color(0xFFF5C814);
      case 'Сабз':
        return const Color(0xFF1E9646);
      case 'Сурх':
        return const Color(0xFFC81E1E);
      default:
        return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Colors.white),
      appBar: AppBar(
        title: _sectionTitlePill(Text(tr('Ранги мошин'))),
        backgroundColor: dkBg(Colors.white),
        foregroundColor: dkFg(Colors.black87),
        elevation: 0,
      ),
      body: SnowBackdrop(
        child: ListView.builder(
          padding: const EdgeInsets.all(24),
          itemCount: colors.length,
          itemBuilder: (context, index) {
            final color = colors[index];
            final isSelected = selectedColor == color;
            final colorValue = _getColorFromName(color);

            return SettingsEntrance(order: min(index, 7), child: GestureDetector(
              onTap: () => Navigator.pop(context, color),
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: dkBg(isSelected ? const Color(0xFF0066FF) : Colors.white),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: dkLine(isSelected
                        ? const Color(0xFF0066FF)
                        : Colors.grey[300]!),
                    width: 2,
                  ),
                ),
                child: Row(
                  children: [
                    // Actual color circle
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: colorValue,
                        shape: BoxShape.circle,
                        border: Border.all(color: dkLine(Colors.grey[300]!), width: 2),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        tr(color),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: dkFg(isSelected ? Colors.white : Colors.black87),
                        ),
                      ),
                    ),
                    if (isSelected)
                      Icon(AppIcons.check_circle, color: dkFg(Colors.white), size: 24),
                  ],
                ),
              ),
            ));
          },
        ),
      ),
    );
  }
}

class DriverRegistrationScreen extends StatefulWidget {
  final String passengerName;
  final String passengerPhone;

  const DriverRegistrationScreen({
    super.key,
    required this.passengerName,
    required this.passengerPhone,
  });

  @override
  State<DriverRegistrationScreen> createState() =>
      _DriverRegistrationScreenState();
}

class CreateOrderScreen extends StatefulWidget {
  final String driverName;
  final String driverPhone;

  /// An earlier ride to announce again.
  final Order? template;

  const CreateOrderScreen({
    super.key,
    required this.driverName,
    required this.driverPhone,
    this.template,
  });

  @override
  State<CreateOrderScreen> createState() => _CreateOrderScreenState();
}

class _CreateOrderScreenState extends State<CreateOrderScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _priceController = TextEditingController();
  int _seats = 3;
  // What the last trip on the route filled in; the driver's own entry stays.
  String _autoPrice = '';
  bool _seatsChosen = false;
  bool _womenFamilies = false;
  bool _takesParcels = false;
  final _parcelPriceController = TextEditingController();
  // Towns on the way where the driver also takes passengers.
  Set<String> _stops = {};
  bool _isLoading = false;
  bool _routeDurationApproximate = false;
  DateTime? _departureTime;
  String? _selectedFromLocation;
  String? _selectedToLocation;
  late final AnimationController _publishAnimationController;

  String get _driverName => widget.driverName;
  String get _driverPhone => widget.driverPhone;

  final List<String> _allLocations = [
    'Душанбе',
    'Кӯлоб',
    'Восеъ',
    'Хуҷанд',
    'Бохтар',
    'Конибодом',
    'Исфара',
    'Файзобод',
    'Турсунзода',
    'Панҷакент',
    'Истаравшан',
    'Ваҳдат',
    'Ҳисор',
    'Хоруғ',
    'Данғара',
    'Ёвон',
    'Рашт',
    'Шаҳритус',
    'Қубодиён',
    'Ҷаббор Расулов',
    'Спитамен',
    'Дарвоз',
  ];

  @override
  void dispose() {
    _publishAnimationController.dispose();
    _priceController.dispose();
    _parcelPriceController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _publishAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fillFrom(widget.template);
    unawaited(_fillFromLastTrip());
  }

  Future<void> _fillFromLastTrip() async {
    final from = _selectedFromLocation;
    final to = _selectedToLocation;
    if (from == null || to == null) return;
    final prefs = await SharedPreferences.getInstance();
    final trips = <Map<String, dynamic>>[];
    for (final key in const ['driver_trip_history', 'saved_orders']) {
      try {
        trips.addAll(
          (jsonDecode(prefs.getString(key) ?? '[]') as List)
              .whereType<Map<String, dynamic>>(),
        );
      } catch (_) {
        // A damaged list only means there is nothing to fill in.
      }
    }
    if (!mounted ||
        from != _selectedFromLocation ||
        to != _selectedToLocation) {
      return;
    }
    final last = lastTripOnRoute(trips, from, to);
    setState(() {
      if (_priceController.text.isEmpty ||
          _priceController.text == _autoPrice) {
        _autoPrice = last?.price ?? '';
        _priceController.text = _autoPrice;
      }
      if (!_seatsChosen && last != null && last.seats > 0) {
        _seats = last.seats.clamp(1, 8);
      }
    });
  }

  void _fillFrom(Order? order) {
    if (order == null) return;
    _selectedFromLocation = order.fromLocation;
    _selectedToLocation = order.toLocation;
    _stops = order.stops.toSet();
    _priceController.text = order.price.replaceAll(RegExp(r'[^0-9]'), '');
    // Booked places were taken off the seats while the ride was open.
    final seats = order.seats + (order.completedSeats ?? 0);
    // A route picked from waiting passengers carries no seats yet.
    if (seats > 0) {
      _seats = seats.clamp(1, 8);
      _seatsChosen = true;
    }
    _takesParcels = order.parcelPrice > 0;
    if (_takesParcels) _parcelPriceController.text = '${order.parcelPrice}';
    _womenFamilies = order.womenFamilies;
    _departureTime = nextDepartureLike(order.departureTime, DateTime.now());
  }

  Future<void> _selectDepartureTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (time != null) {
      setState(
        () => _departureTime = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<int> _calculateDurationMinutes() async {
    final from = locationCoordinatesFor(_selectedFromLocation);
    final to = locationCoordinatesFor(_selectedToLocation);
    if (from == null || to == null) return 0;
    try {
      final uri = Uri.https(
        'router.project-osrm.org',
        '/route/v1/driving/${from.longitude},${from.latitude};${to.longitude},${to.latitude}',
        {'overview': 'false'},
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 2));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final metrics = RouteMetrics.fromOsrm(
          data,
          straightLineMeters:
              const Distance().as(LengthUnit.Kilometer, from, to) * 1000,
        );
        _routeDurationApproximate = false;
        return (metrics.durationSeconds / 60).round();
      }
    } catch (_) {
      // Fall back to a local estimate when routing is temporarily offline.
    }
    final metrics = RouteMetrics.estimate(
      const Distance().as(LengthUnit.Kilometer, from, to) * 1000,
    );
    _routeDurationApproximate = true;
    return (metrics.durationSeconds / 60).round().clamp(1, 24 * 60).toInt();
  }

  String _formatDuration(int totalMinutes) {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    // Saved with the order and sent to the server, so it stays in Tajik.
    if (hours == 0) return '$minutes дақиқа';
    if (minutes == 0) return '$hours соат';
    return '$hours соат $minutes дақиқа';
  }

  /// A new route keeps only the chosen towns that are still on the way.
  void _keepStopsOnRoute() => _stops = {
    for (final stop in _routeStops) stop.name,
  };

  List<TripStop> get _routeStops =>
      stopsFor(_selectedFromLocation, _selectedToLocation, _stops);

  int get _parcelPrice => _takesParcels
      ? int.tryParse(
              _parcelPriceController.text.replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            0
      : 0;

  Future<void> _handleCreateOrder() async {
    if (_selectedFromLocation == null || _selectedToLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Лутфан макони оғоз ва таъинро интихоб кунед')),
          backgroundColor: dkBg(Colors.red),
        ),
      );
      return;
    }

    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    _publishAnimationController.repeat();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('active_route_from', _selectedFromLocation!);
      await prefs.setString('active_route_to', _selectedToLocation!);

      final now = DateTime.now();
      if (_departureTime == null) {
        throw FormatException(tr('Вақти ҳаракат нодуруст аст'));
      }
      final durationTotalMinutes = await _calculateDurationMinutes();
      if (durationTotalMinutes <= 0) {
        throw FormatException(tr('Давомнокии масир муайян карда нашуд'));
      }
      var carInfo = await loadDriverCarInfo();
      if (carInfo.color.trim().isEmpty) {
        final chooseColor = await _promptForMissingCarColor();
        if (chooseColor) carInfo = await loadDriverCarInfo();
      }

      // Publish to the server FIRST and capture the REAL server id (UUID).
      // Storing that id locally is what lets the delete button remove the
      // SAME announcement from the server afterwards (and from passengers).
      final serverResponse = await ApiService.createTrip({
        'driver_id': _driverPhone,
        'driver_name': _driverName,
        'driver_phone': _driverPhone,
        'from_location': _selectedFromLocation!,
        'to_location': _selectedToLocation!,
        'departure_time': _departureTime!.toIso8601String(),
        'duration_minutes': durationTotalMinutes,
        'car_brand': carInfo.brand,
        'car_model': carInfo.model,
        'car_color': carInfo.color,
        'car_plate': carInfo.plate,
        'price':
            int.tryParse(
              _priceController.text.trim().replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            0,
        'available_seats': _seats,
        'women_families': _womenFamilies,
        'parcel_price': _parcelPrice,
        'stops': [
          for (final stop in _routeStops)
            {'name': stop.name, 'share': stop.share},
        ],
      }, returnEnvelope: true);
      if (serverResponse == null) {
        throw Exception(
          tr('Эълон нашр нашуд. Интернетро санҷед ва бо Google ворид шавед.'),
        );
      }

      final responseTrip = serverResponse['trip'];
      final serverTrip = responseTrip is Map
          ? Map<String, dynamic>.from(responseTrip)
          : serverResponse;
      final tripId =
          (serverTrip['id'] ?? serverTrip['trip_id'])?.toString() ?? '';
      if (tripId.isEmpty) {
        throw Exception(tr('Сервер рақами эълонро барнагардонд.'));
      }
      unawaited(_uploadCreatedTripPhotos(carInfo.photoPaths, tripId));

      // Save the announcement so it appears on the driver home screen AND in
      // the passenger route search (real data — no mock). Car info comes from
      // the driver registration data stored earlier.
      final order = Order(
        id: tripId,
        fromLocation: _selectedFromLocation!,
        toLocation: _selectedToLocation!,
        price: _priceController.text.trim(),
        duration: _formatDuration(durationTotalMinutes),
        durationMinutes: durationTotalMinutes,
        seats: _seats,
        notes: '',
        createdAt: now.toIso8601String(),
        departureTime: _departureTime!.toIso8601String(),
        driverName: _driverName,
        driverPhone: _driverPhone,
        carBrand: carInfo.brand,
        carModel: carInfo.model,
        carColor: carInfo.color,
        carPlate: carInfo.plate,
        womenFamilies: _womenFamilies,
        parcelPrice: _parcelPrice,
        // Only what the server kept: an older server knows no towns.
        stops: [
          for (final stop in readTripStops(serverTrip['stops'])) stop.name,
        ],
      );

      // Plain async I/O (SharedPreferences) — never blocks the UI thread.
      // Keeps the announcement on THIS device (driver home screen list).
      await saveOrder(order);
      final routeStart = locationCoordinatesFor(_selectedFromLocation);
      final routeEnd = locationCoordinatesFor(_selectedToLocation);
      if (routeStart != null && routeEnd != null) {
        unawaited(MapTileCache.prefetchRoute([routeStart, routeEnd]));
      }

      if (!mounted) return;
      if (_routeStops.isNotEmpty && order.stops.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Эълон нашр шуд, аммо шаҳрҳои сари роҳ нигоҳ дошта нашуданд'),
            ),
          ),
        );
      }
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Хатогӣ — эълон нигоҳ дошта нашуд')),
          backgroundColor: dkBg(Colors.red),
        ),
      );
    } finally {
      _publishAnimationController.stop();
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _uploadCreatedTripPhotos(
    List<String> paths,
    String tripId,
  ) async {
    if (paths.any((path) => path.isEmpty)) {
      if (kDebugMode)
        debugPrint('[DriverHome] photo upload skipped: no photo paths');
      return;
    }
    final files = paths.map(File.new).toList();
    final exists = await Future.wait(files.map((file) => file.exists()));
    if (!exists.every((value) => value)) {
      if (kDebugMode)
        debugPrint('[DriverHome] photo upload skipped: files missing');
      return;
    }
    if (kDebugMode)
      debugPrint('[DriverHome] photo upload started: ${files.length} files');
    final result = await ApiService.uploadTripPhotos(
      tripId,
      files[0],
      files[1],
      files[2],
    );
    if (result == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Боркунии аксҳо муваффақ нашуд'),
          ),
        ),
      );
    }
  }

  Future<bool> _promptForMissingCarColor() async {
    const colors = [
      '\u0421\u0430\u0444\u0435\u0434',
      '\u0421\u0438\u0451\u04b3',
      '\u041d\u0443\u049b\u0440\u0430\u0433\u04e3',
      '\u041c\u0435\u0442\u0430\u043b\u043b\u0438\u043a',
      '\u041a\u0430\u0431\u0443\u0434',
      '\u0417\u0430\u0440\u0434',
      '\u0421\u0430\u0431\u0437',
      '\u0421\u0443\u0440\u0445',
    ];
    final chooseColor = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(
          tr('Ранги мошин ҳанӯз интихоб нашудааст'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              tr('Интихоб кардан'),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              tr('Бе ранг идома додан'),
            ),
          ),
        ],
      ),
    );
    if (chooseColor != true || !mounted) return false;
    final color = await AppRoute.push<String>(
      context,
      CarColorSelectionScreen(colors: colors),
    );
    if (color == null) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('driver_car_color', color);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.1);
    final dateLabel = _departureTime == null
        ? tr('Рӯз ва вақти рафтанро...')
        : '${_departureTime!.hour.toString().padLeft(2, '0')}:${_departureTime!.minute.toString().padLeft(2, '0')} ${_departureTime!.day.toString().padLeft(2, '0')}.${_departureTime!.month.toString().padLeft(2, '0')}.${_departureTime!.year}';
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: Scaffold(
        backgroundColor: dkPage(Color(0xFFF4F8FF)),
        resizeToAvoidBottomInset: true,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(dkAsset('assets/backgroundannounce.png'), fit: BoxFit.cover),
            const Positioned.fill(child: SnowLayer()),
            SafeArea(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 56,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  tr('Эълон кардан'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                    color: dkFg(Color(0xFF0B1B4D)),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Container(
                                  width: 56,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: dkBg(Color(0xFF0A5CFF)),
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ],
                            ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: _circleButton(
                                Icons.chevron_left_rounded,
                                onTap: () => Navigator.of(context).maybePop(),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      _locationCard(
                        title:
                            tr('Аз куҷо меравед?'),
                        value: _selectedFromLocation,
                        iconCircleColor: const Color(0xFFE8F5E9),
                        leading: Icon(
                          Icons.send_rounded,
                          size: 25,
                          color: dkFg(Color(0xFF2E7D32)),
                        ),
                        onTap: () async {
                          final selected = await AppRoute.push<String>(
                            context,
                            LocationSelectionScreen(
                              title:
                                  tr('Аз куҷо меравед?'),
                              locations: _allLocations,
                              selectedLocation: _selectedFromLocation,
                            ),
                          );
                          if (selected != null) {
                            setState(() {
                              _selectedFromLocation = selected;
                              _keepStopsOnRoute();
                            });
                            unawaited(_fillFromLastTrip());
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      _locationCard(
                        title:
                            tr('Ба куҷо рафтан мехоҳед?'),
                        value: _selectedToLocation,
                        iconCircleColor: const Color(0xFFFFEBEE),
                        leading: Icon(
                          Icons.location_on_rounded,
                          size: 29,
                          color: dkFg(Color(0xFFC62828)),
                        ),
                        onTap: () async {
                          final selected = await AppRoute.push<String>(
                            context,
                            LocationSelectionScreen(
                              title:
                                  tr('Ба куҷо рафтан мехоҳед?'),
                              locations: _allLocations,
                              selectedLocation: _selectedToLocation,
                            ),
                          );
                          if (selected != null) {
                            setState(() {
                              _selectedToLocation = selected;
                              _keepStopsOnRoute();
                            });
                            unawaited(_fillFromLastTrip());
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      _priceCard(),
                      const SizedBox(height: 14),
                      if (_selectedFromLocation != null &&
                          _selectedToLocation != null)
                        ListenableBuilder(
                          listenable: _priceController,
                          builder: (context, _) => StopsCard(
                            from: _selectedFromLocation!,
                            to: _selectedToLocation!,
                            price:
                                int.tryParse(
                                  _priceController.text.replaceAll(
                                    RegExp(r'[^0-9]'),
                                    '',
                                  ),
                                ) ??
                                0,
                            chosen: _stops,
                            onChanged: (stops) =>
                                setState(() => _stops = stops),
                          ),
                        ),
                      _dateCard(dateLabel),
                      const SizedBox(height: 22),
                      _seatsCard(),
                      const SizedBox(height: 14),
                      _womenFamiliesCard(),
                      const SizedBox(height: 14),
                      _parcelCard(),
                      const SizedBox(height: 28),
                      _submitButton(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _circleButton(IconData icon, {required VoidCallback onTap}) =>
      Material(
        color: dkBg(Colors.white),
        shape: const CircleBorder(),
        elevation: 3,
        shadowColor: const Color(0x22173B73),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(icon, size: 30, color: dkFg(Color(0xFF0B1B4D))),
          ),
        ),
      );

  Widget _locationCard({
    required String title,
    required String? value,
    required Color iconCircleColor,
    required Widget leading,
    required VoidCallback onTap,
  }) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(40),
    child: InkWell(
      borderRadius: BorderRadius.circular(40),
      onTap: onTap,
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: dkBg(Colors.white),
          borderRadius: BorderRadius.circular(40),
          boxShadow: [
            BoxShadow(
              color: dkShadow(Color(0x33496BA8)),
              blurRadius: 18,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: dkBg(iconCircleColor),
                shape: BoxShape.circle,
              ),
              child: Center(child: leading),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  tr(value ?? title),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    color: dkFg(Color(0xFF0B1B4D)),
                  ),
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 28,
              color: dkFg(Color(0xFF0B1B4D)),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _priceCard() => Container(
    height: 68,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: dkBg(Colors.white),
      borderRadius: BorderRadius.circular(40),
      boxShadow: [
        BoxShadow(
          color: dkShadow(Color(0x33496BA8)),
          blurRadius: 18,
          offset: const Offset(0, 7),
        ),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: dkBg(Color(0xFFE6EEFC)),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.account_balance_wallet_rounded,
            size: 27,
            color: dkFg(Color(0xFF1F6FF2)),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: TextFormField(
            controller: _priceController,
            validator: (value) {
              if (value == null || value.isEmpty) {
                return tr('Нархо ворид кунед');
              }
              return null;
            },
            keyboardType: TextInputType.number,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w500,
              color: dkFg(Color(0xFF0B1B4D)),
            ),
            decoration: InputDecoration(
              hintText:
                  tr('Нарх (сомонӣ)'),
              hintStyle: TextStyle(
                color: dkFg(Color(0xFF0B1B4D)),
                fontSize: 17,
                fontWeight: FontWeight.w500,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              fillColor: Colors.transparent,
              filled: false,
              isDense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _dateCard(String label) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(40),
    child: InkWell(
      borderRadius: BorderRadius.circular(40),
      onTap: _selectDepartureTime,
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: dkBg(Colors.white),
          borderRadius: BorderRadius.circular(40),
          boxShadow: [
            BoxShadow(
              color: dkShadow(const Color(0xFF0A5CFF)).withValues(alpha: 0.12),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(
              Icons.calendar_month,
              size: 28,
              color: dkFg(Color(0xFF1D4ED8)),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w500,
                  color: dkFg(_departureTime == null
                      ? const Color(0xFF6B7BA8)
                      : const Color(0xFF0B1B4D)),
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 28,
              color: dkFg(Color(0xFF0B1B4D)),
            ),
          ],
        ),
      ),
    ),
  );
  Widget _seatsCard() => Container(
    clipBehavior: Clip.none,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: dkBg(Color(0xFFE6EDFB)),
      borderRadius: BorderRadius.circular(28),
      border: Border.all(color: dkEdge(Colors.white.withValues(alpha: 0.6))),
      boxShadow: [
        BoxShadow(
          color: dkShadow(const Color(0xFF0A5CFF)).withValues(alpha: 0.10),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.groups_rounded, size: 26, color: dkFg(Color(0xFF1D4ED8))),
                SizedBox(width: 10),
                Text(
                  tr('Ҷойҳои холӣ:'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: dkFg(Color(0xFF0B1B4D)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                _buildSeatButton(
                  icon: Icons.remove,
                  onTap: _seats > 1
                      ? () => setState(() {
                          _seats--;
                          _seatsChosen = true;
                        })
                      : null,
                ),
                const SizedBox(width: 28),
                SizedBox(
                  width: 48,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: Text(
                        '$_seats',
                        key: ValueKey(_seats),
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          color: dkFg(Color(0xFF0B1B4D)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 28),
                _buildSeatButton(
                  icon: Icons.add,
                  onTap: _seats < 8
                      ? () => setState(() {
                          _seats++;
                          _seatsChosen = true;
                        })
                      : null,
                  isAdd: true,
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );

  Widget _parcelCard() => Material(
    color: dkBg(Colors.white),
    borderRadius: BorderRadius.circular(28),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        SwitchListTile(
          key: const ValueKey('takes-parcels'),
          value: _takesParcels,
          onChanged: (value) => setState(() => _takesParcels = value),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 4,
          ),
          secondary: Icon(
            Icons.inventory_2_rounded,
            color: dkFg(Color(0xFF1D4ED8)),
          ),
          title: Text(
            tr('Посылка мегирам'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: dkFg(Color(0xFF0B1B4D)),
            ),
          ),
        ),
        if (_takesParcels)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: TextFormField(
              controller: _parcelPriceController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: tr('Нархи посылка (сомонӣ)'),
              ),
              validator: (_) =>
                  _takesParcels && _parcelPrice <= 0 ? tr('Нархо ворид кунед') : null,
            ),
          ),
      ],
    ),
  );

  Widget _womenFamiliesCard() => Material(
    color: dkBg(Colors.white),
    borderRadius: BorderRadius.circular(28),
    clipBehavior: Clip.antiAlias,
    child: SwitchListTile(
      key: const ValueKey('women-families'),
      value: _womenFamilies,
      onChanged: (value) => setState(() => _womenFamilies = value),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      secondary: Icon(
        Icons.family_restroom_rounded,
        color: dkFg(Color(0xFF1D4ED8)),
      ),
      title: Text(
        tr('Барои занон ва оилаҳо'),
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: dkFg(Color(0xFF0B1B4D)),
        ),
      ),
    ),
  );

  Widget _submitButton() => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(40),
    child: InkWell(
      borderRadius: BorderRadius.circular(40),
      onTap: _isLoading ? null : _handleCreateOrder,
      child: Container(
        height: 72,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(40),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [dkAccent(Color(0xFF0A5CFF)), dkAccent(Color(0xFF0B7BFF))],
          ),
          border: Border.all(color: dkEdge(Colors.white.withValues(alpha: 0.5))),
          boxShadow: [
            BoxShadow(
              color: dkShadow(const Color(0xFF0A5CFF)).withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(40),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.center,
                      colors: [
                        dkAccent(Colors.white.withValues(alpha: 0.12)),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Center(
              child: _isLoading
                  ? SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        color: dkOn(Colors.white),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          dkAsset('assets/postannounce.png'),
                          width: 28,
                          height: 28,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              tr('Эълон кардан'),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: dkOn(Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    ),
  );
  Widget _buildSeatButton({
    required IconData icon,
    required VoidCallback? onTap,
    bool isAdd = false,
  }) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: dkAccentN(isAdd ? null : Colors.white),
      gradient: isAdd
          ? LinearGradient(colors: [dkAccent(Color(0xFF0A5CFF)), dkAccent(Color(0xFF2F8CFF))])
          : null,
      boxShadow: [
        BoxShadow(
          color: isAdd ? const Color(0x660A5CFF) : const Color(0x22173B73),
          blurRadius: isAdd ? 12 : 6,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Icon(
          icon,
          color: dkOnN(onTap == null
              ? Colors.grey[300]
              : (isAdd ? Colors.white : const Color(0xFF1D4ED8))),
          size: 26,
        ),
      ),
    ),
  );
}

class OrderDetailsScreen extends StatelessWidget {
  final String fromLocation;
  final String toLocation;
  final String price;
  final String duration;
  final int seats;
  final String passengerPhone;
  final String passengerName;

  const OrderDetailsScreen({
    super.key,
    required this.fromLocation,
    required this.toLocation,
    required this.price,
    required this.duration,
    required this.seats,
    required this.passengerPhone,
    this.passengerName = 'Мусофир',
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Colors.white),
      appBar: AppBar(
        title: Text(tr('Тафсилоти заказ')),
        backgroundColor: dkBg(Colors.white),
        foregroundColor: dkFg(Colors.black87),
        elevation: 0,
      ),
      body: SnowBackdrop(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Map placeholder
              Container(
                width: double.infinity,
                height: 200,
                decoration: BoxDecoration(
                  color: dkBgN(Colors.grey[200]),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: dkLine(Colors.grey[300]!), width: 2),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(AppIcons.map_rounded, size: 60, color: dkFgN(Colors.grey[400])),
                    const SizedBox(height: 8),
                    Text(
                      tr('Харита'),
                      style: TextStyle(fontSize: 16, color: dkFgN(Colors.grey[600])),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              // Route information
              Row(
                children: [
                  // From location
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: dkBg(Colors.green),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              tr('Аз'),
                              style: TextStyle(
                                fontSize: 12,
                                color: dkFgN(Colors.grey[600]),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr(fromLocation),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: dkFg(Colors.black87),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Arrow
                  Icon(
                    AppIcons.arrow_forward_rounded,
                    size: 24,
                    color: dkFgN(Colors.grey[400]),
                  ),
                  // To location
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              tr('Ба'),
                              style: TextStyle(
                                fontSize: 12,
                                color: dkFgN(Colors.grey[600]),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: dkBg(Colors.red),
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr(toLocation),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: dkFg(Colors.black87),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              // Divider
              Divider(color: dkLineN(Colors.grey[300]), height: 1),
              const SizedBox(height: 24),
              // Price
              _buildInfoRow(
                leading: SomoniLetter(size: 24, color: dkFg(Colors.green)),
                label: tr('Нарх'),
                value: price,
                iconColor: dkFg(Colors.green),
              ),
              const SizedBox(height: 16),
              // Duration
              _buildInfoRow(
                icon: AppIcons.access_time_rounded,
                label: tr('Вақт'),
                value: duration,
                iconColor: dkFg(Colors.blue),
              ),
              const SizedBox(height: 16),
              // Seats
              _buildInfoRow(
                icon: AppIcons.airline_seat_recline_normal_rounded,
                label: tr('Ҷойҳои холӣ'),
                value: tr('{seats} ҷой', {'seats': seats}),
                iconColor: dkFg(Colors.orange),
              ),
              const SizedBox(height: 24),
              // Divider
              Divider(color: dkLineN(Colors.grey[300]), height: 1),
              const SizedBox(height: 24),
              // Passenger info
              Text(
                tr('Маълумоти мусофир'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: dkFg(Colors.black87),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: dkBgN(Colors.grey[50]),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: dkEdge(Colors.grey[300]!), width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          AppIcons.person_rounded,
                          size: 24,
                          color: dkFg(Color(0xFF0066FF)),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          tr('Ном:'),
                          style: TextStyle(fontSize: 14, color: dkFgN(Colors.grey[600])),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 36),
                      child: Text(
                        passengerName == 'Мусофир' ? tr(passengerName) : passengerName,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: dkFg(Colors.black87),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Icon(
                          AppIcons.phone_rounded,
                          size: 24,
                          color: dkFg(Color(0xFF0066FF)),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          tr('Телефон:'),
                          style: TextStyle(fontSize: 14, color: dkFgN(Colors.grey[600])),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(left: 36),
                      child: Text(
                        passengerPhone,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: dkFg(Colors.black87),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              // Accept button
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: () {
                    // Show success message
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(tr('Заказ қабул шуд!')),
                        backgroundColor: dkBg(Colors.green),
                      ),
                    );

                    // Navigate back to driver home after delay
                    Future.delayed(const Duration(milliseconds: 500), () {
                      if (context.mounted) {
                        AppRoute.replaceAll<void>(
                          context,
                          const DriverHomeScreen(
                            driverName: 'Ронанда',
                            driverPhone: '',
                          ),
                        );
                      }
                    });
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dkBg(Colors.green),
                    foregroundColor: dkFg(Colors.white),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                  ),
                  child: Text(
                    tr('Заказро қабул кардан'),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow({
    IconData? icon,
    Widget? leading,
    required String label,
    required String value,
    required Color iconColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: dkBgN(Colors.grey[50]),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dkEdge(Colors.grey[300]!), width: 1),
      ),
      child: Row(
        children: [
          leading ?? Icon(icon!, size: 24, color: dkFg(iconColor)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: dkFgN(Colors.grey[600])),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: dkFg(Colors.black87),
            ),
          ),
        ],
      ),
    );
  }
}

/// Order model — represents a driver's ride announcement (эълон)
class Order {
  final String id;
  final String fromLocation;
  final String toLocation;
  final String price;
  final String duration;
  final int durationMinutes;
  final int seats;
  final String notes;
  final String createdAt;
  final String departureTime;
  final String driverName;
  final String driverPhone;
  final String carBrand;
  final String carModel;
  final String carColor;
  final String carPlate;
  final int? completedAmount;
  final int? completedSeats;
  final String? completedAt;
  final bool womenFamilies;
  final int parcelPrice;
  final int streetPassengers;

  /// Towns on the way where the driver also takes passengers.
  final List<String> stops;

  Order({
    required this.id,
    required this.fromLocation,
    required this.toLocation,
    required this.price,
    required this.duration,
    this.durationMinutes = 0,
    required this.seats,
    required this.notes,
    required this.createdAt,
    this.departureTime = '',
    this.driverName = '',
    this.driverPhone = '',
    this.carBrand = '',
    this.carModel = '',
    this.carColor = '',
    this.carPlate = '',
    this.completedAmount,
    this.completedSeats,
    this.completedAt,
    this.womenFamilies = false,
    this.parcelPrice = 0,
    this.streetPassengers = 0,
    this.stops = const [],
  });

  Order copyWith({
    int? seats,
    int? streetPassengers,
    String? departureTime,
  }) => Order(
    id: id,
    fromLocation: fromLocation,
    toLocation: toLocation,
    price: price,
    duration: duration,
    durationMinutes: durationMinutes,
    seats: seats ?? this.seats,
    notes: notes,
    createdAt: createdAt,
    departureTime: departureTime ?? this.departureTime,
    driverName: driverName,
    driverPhone: driverPhone,
    carBrand: carBrand,
    carModel: carModel,
    carColor: carColor,
    carPlate: carPlate,
    completedAmount: completedAmount,
    completedSeats: completedSeats,
    completedAt: completedAt,
    womenFamilies: womenFamilies,
    parcelPrice: parcelPrice,
    streetPassengers: streetPassengers ?? this.streetPassengers,
    stops: stops,
  );

  /// The same ride driven the other way, to prefill a new announcement.
  Order returnTrip({int bookedSeats = 0}) => Order(
    id: '',
    fromLocation: toLocation,
    toLocation: fromLocation,
    price: price,
    duration: '',
    seats: seats + bookedSeats,
    notes: '',
    createdAt: '',
    womenFamilies: womenFamilies,
    parcelPrice: parcelPrice,
    stops: stops.reversed.toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'fromLocation': fromLocation,
    'toLocation': toLocation,
    'price': price,
    'duration': duration,
    'durationMinutes': durationMinutes,
    'seats': seats,
    'notes': notes,
    'createdAt': createdAt,
    'departureTime': departureTime,
    'driverName': driverName,
    'driverPhone': driverPhone,
    'carBrand': carBrand,
    'carModel': carModel,
    'carColor': carColor,
    'carPlate': carPlate,
    'completedAmount': completedAmount,
    'completedSeats': completedSeats,
    'completedAt': completedAt,
    'womenFamilies': womenFamilies,
    'parcelPrice': parcelPrice,
    'streetPassengers': streetPassengers,
    'stops': stops,
  };

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['id'] as String? ?? '',
    fromLocation: json['fromLocation'] as String? ?? '',
    toLocation: json['toLocation'] as String? ?? '',
    price: json['price'] as String? ?? '',
    duration: json['duration'] as String? ?? '',
    durationMinutes: json['durationMinutes'] as int? ?? 0,
    seats: json['seats'] as int? ?? 0,
    notes: json['notes'] as String? ?? '',
    createdAt: json['createdAt'] as String? ?? '',
    departureTime: json['departureTime'] as String? ?? '',
    driverName: json['driverName'] as String? ?? '',
    driverPhone: json['driverPhone'] as String? ?? '',
    carBrand: json['carBrand'] as String? ?? '',
    carModel: json['carModel'] as String? ?? '',
    carColor: json['carColor'] as String? ?? '',
    carPlate: json['carPlate'] as String? ?? '',
    completedAmount: int.tryParse(json['completedAmount']?.toString() ?? ''),
    completedSeats: int.tryParse(json['completedSeats']?.toString() ?? ''),
    completedAt: json['completedAt'] as String?,
    womenFamilies: json['womenFamilies'] == true,
    parcelPrice: json['parcelPrice'] as int? ?? 0,
    streetPassengers: json['streetPassengers'] as int? ?? 0,
    stops: [...?(json['stops'] as List?)?.whereType<String>()],
  );
}

/// Persists an order to SharedPreferences so it survives app restarts / refresh
/// Reminds the driver of every announced trip that has not started yet.
Future<void> _syncDriverReminders() async {
  final orders = await loadOrders();
  final prefs = await SharedPreferences.getInstance();
  final startedId = prefs.getBool('trip_started') == true
      ? prefs.getString('active_trip_id')
      : null;
  await TripReminders.replace('driver', {
    for (final order in orders)
      if (order.id != startedId)
        order.id: (
          from: order.fromLocation,
          to: order.toLocation,
          departure: order.departureTime,
        ),
  });
}

Future<void> saveOrder(Order order) async {
  final prefs = await SharedPreferences.getInstance();
  final orders = await loadOrders();
  orders.add(order);
  await prefs.setString(
    'saved_orders',
    jsonEncode(orders.map((o) => o.toJson()).toList()),
  );
  unawaited(_syncDriverReminders());
}

Future<void> updateOrderSeats(
  String orderId,
  int seats, {
  int? streetPassengers,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final orders = await loadOrders();
  final index = orders.indexWhere((order) => order.id == orderId);
  if (index < 0) return;
  orders[index] = orders[index].copyWith(
    seats: seats,
    streetPassengers: streetPassengers,
  );
  await prefs.setString(
    'saved_orders',
    jsonEncode(orders.map((order) => order.toJson()).toList()),
  );
}

/// Keeps a moved departure time and plans the reminder again.
Future<void> updateOrderDeparture(String orderId, String departureTime) async {
  final prefs = await SharedPreferences.getInstance();
  final orders = await loadOrders();
  final index = orders.indexWhere((order) => order.id == orderId);
  if (index < 0) return;
  orders[index] = orders[index].copyWith(departureTime: departureTime);
  await prefs.setString(
    'saved_orders',
    jsonEncode(orders.map((order) => order.toJson()).toList()),
  );
  unawaited(_syncDriverReminders());
}

/// Loads all saved orders from SharedPreferences
Future<List<Order>> loadOrders() async {
  final prefs = await SharedPreferences.getInstance();
  final ordersJson = prefs.getString('saved_orders');
  if (ordersJson == null || ordersJson.isEmpty) return [];
  final List<dynamic> decoded = jsonDecode(ordersJson);
  return decoded
      .map((item) => Order.fromJson(item as Map<String, dynamic>))
      .toList();
}

/// Deletes a single order by id — from the SERVER (which also broadcasts
/// `trip_deleted` to every passenger device, so the announcement disappears
/// from the мусофир app too) AND from local storage.
Future<bool> deleteOrder(String id, {bool deleteFromServer = true}) async {
  final prefs = await SharedPreferences.getInstance();
  final orders = await loadOrders();
  Order? order;
  for (final candidate in orders) {
    if (candidate.id == id) {
      order = candidate;
      break;
    }
  }

  // Update local persistence first so the announcement cannot reappear if the
  // backend is slow or offline.
  if (prefs.getString('active_trip_id') == id) {
    await _clearPersistedActiveRoute(prefs);
  }
  orders.removeWhere((candidate) => candidate.id == id);
  await prefs.setString(
    'saved_orders',
    jsonEncode(orders.map((candidate) => candidate.toJson()).toList()),
  );
  unawaited(_syncDriverReminders());

  if (!deleteFromServer) return true;

  // New announcements use the server UUID. Older local records are resolved
  // against the server list by route, driver, and price.
  final serverId = _looksLikeUuid(id) ? id : await _resolveServerTripId(order);
  if (serverId != null && serverId.isNotEmpty) {
    return ApiService.deleteTrip(serverId);
  }
  return true;
}

Future<void> _clearPersistedActiveRoute(SharedPreferences prefs) async {
  for (final key in const [
    'active_trip_id',
    'trip_started',
    'active_route_from',
    'active_route_to',
    'active_route_duration_minutes',
    'active_route_distance_km',
    'route_osrm_duration_seconds',
    'route_osrm_distance_km',
    'route_fit_pending',
  ]) {
    await prefs.remove(key);
  }
}

bool _looksLikeUuid(String id) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(id);

/// Finds the server trip matching the given local order by its content
/// (route + driver + price) so old announcements that only carry a local
/// timestamp id can still be removed from the server.
Future<String?> _resolveServerTripId(Order? order) async {
  if (order == null) return null;
  final trips = await ApiService.fetchTrips();
  final norm = (String? s) => (s ?? '').trim().toLowerCase();
  final priceNum = int.tryParse(order.price.replaceAll(RegExp(r'[^0-9]'), ''));
  final candidates = <Map<String, dynamic>>[];
  for (final t in trips) {
    if (norm(t['from_location']) != norm(order.fromLocation)) continue;
    if (norm(t['to_location']) != norm(order.toLocation)) continue;
    if (order.driverPhone.isNotEmpty &&
        norm(t['driver_phone']) != norm(order.driverPhone) &&
        norm(t['driver_id']) != norm(order.driverPhone)) {
      continue;
    }
    if (priceNum != null &&
        t['price'] is num &&
        (t['price'] as num) != priceNum) {
      continue;
    }
    candidates.add(t);
  }
  if (candidates.isEmpty) return null;
  if (candidates.length == 1) return candidates.first['id']?.toString();
  final depart = order.departureTime.trim();
  if (depart.isNotEmpty) {
    for (final t in candidates) {
      if (norm(t['departure_time']) == norm(depart)) {
        return t['id']?.toString();
      }
    }
  }
  return candidates.first['id']?.toString();
}

String firstName(String fullName) {
  final parts = fullName.trim().split(RegExp(r'\s+'));
  return parts.isEmpty || parts.first.isEmpty ? '' : parts.first;
}

class DriverHomeScreen extends StatefulWidget {
  final String driverName;
  final String driverPhone;
  final List<Order> initialOrders;
  final String? initialActiveTripId;
  final bool initialMessagesTab;
  final Future<List<Map<String, dynamic>>?> Function(String driverId)
  fetchBookings;
  final Future<Map<String, dynamic>> Function({
    required String bookingId,
    required bool approved,
  })
  decideBooking;

  const DriverHomeScreen({
    super.key,
    required this.driverName,
    required this.driverPhone,
    this.initialOrders = const [],
    this.initialActiveTripId,
    this.initialMessagesTab = false,
    this.fetchBookings = ApiService.fetchDriverBookings,
    this.decideBooking = ApiService.decideBooking,
  });

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen>
    with WidgetsBindingObserver {
  static const _tripEndCountdownDuration = 5;
  static const _completedTripRemovalDelay = Duration(seconds: 5);
  static const _completedTripRemovalKeyPrefix = 'completed_trip_removal_';
  final ImagePicker _imagePicker = ImagePicker();
  Uint8List? _profileImage;
  int _currentIndex = 0;
  late final Widget _routeMapTabWidget = _RouteMapTab(
    onEndTripRequested: _startEndTripCountdown,
  );
  bool _routeMapTabMounted = false;
  bool _isOnline = true;
  late List<Order> _orders;
  String? _activeTripId;
  final Set<String> _dismissingTripIds = <String>{};
  final Set<String> _completedTripIds = <String>{};
  final Map<String, GlobalKey> _orderCardKeys = <String, GlobalKey>{};
  final List<Map<String, dynamic>> _passengerMessages = [];
  final Set<String> _clearedDriverBookingIds = <String>{};
  int _driverBookingLoadGeneration = 0;
  bool _isClearingDriverMessages = false;
  bool _isLoadingDriverBookings = false;
  bool _driverBookingsFailed = false;
  final Set<String> _decidingBookingIds = <String>{};
  StreamSubscription<Map<String, dynamic>>? _passengerBookedSubscription;
  StreamSubscription<Map<String, dynamic>>? _tripUpdatedSubscription;
  StreamSubscription<Map<String, dynamic>>? _reviewCreatedSubscription;
  double _driverRating = 0;
  Timer? _bookingRefreshTimer;
  Timer? _tripEndCountdownTimer;
  Timer? _completedTripRemovalTimer;
  int? _tripEndCountdown;
  bool _isEndingTripFromHome = false;
  late Future<List<String?>> _carPhotoPathsFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _orders = widget.initialOrders;
    _activeTripId = widget.initialActiveTripId;
    _currentIndex = widget.initialMessagesTab ? 2 : 0;
    _carPhotoPathsFuture = Future<List<String?>>.value(const []);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        setState(() {
          _carPhotoPathsFuture = _loadCarPhotoPaths();
        });
        _loadOrders();
        _resumePendingCompletedTripRemoval();
        _loadActiveTripId();
        _connectDriverMessages();
        _loadDriverAvatar();
        setState(() => _routeMapTabMounted = true);
      });
    });
  }

  Future<void> _loadDriverAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString('user_avatar_base64');
    if (!mounted || encoded == null || encoded.isEmpty) return;
    try {
      setState(() => _profileImage = base64Decode(encoded));
    } catch (_) {
      await prefs.remove('user_avatar_base64');
    }
  }

  Future<List<String?>> _loadCarPhotoPaths() async {
    final carInfo = await loadDriverCarInfo();
    if (kDebugMode) {
      // TEMP DEBUG
      debugPrint(
        '[DriverProfile] photo keys=driver_car_photo_1, '
        'driver_car_photo_2, driver_car_photo_3; paths=${carInfo.photoPaths}',
      );
    }
    return carInfo.photoPaths;
  }

  Color _profileCarColor(String name) {
    switch (name) {
      case 'Сафед':
        return const Color(0xFFF5F5F5);
      case 'Сиёҳ':
        return const Color(0xFF141414);
      case 'Нуқрагӣ':
        return const Color(0xFFC0C4C8);
      case 'Металлик':
        return const Color(0xFF5A5F66);
      case 'Кабуд':
        return const Color(0xFF1E5AC8);
      case 'Зард':
        return const Color(0xFFF5C814);
      case 'Сабз':
        return const Color(0xFF1E9646);
      case 'Сурх':
        return const Color(0xFFC81E1E);
      default:
        return Colors.grey;
    }
  }

  Widget _buildCarPhotosCard({
    VoidCallback? refreshPage,
  }) => FutureBuilder<List<String?>>(
    future: _carPhotoPathsFuture,
    builder: (context, snapshot) {
      final paths = snapshot.data ?? List<String?>.filled(3, null);
      const labels = ['Пеш', 'Қафо', 'Паҳлу'];
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: dkBg(Colors.white),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: dkEdge(Color(0xFFE7ECF3))),
          boxShadow: [
            BoxShadow(
              color: dkShadow(Color(0x0A173B73)),
              blurRadius: 16,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Мошини ман'),
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: dkFg(Color(0xFF1D2735)),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              tr('Аксҳои мошин'),
              style: TextStyle(fontSize: 13, color: dkFgN(Colors.grey[600])),
            ),
            const SizedBox(height: 14),
            Row(
              children: List<Widget>.generate(3, (index) {
                final path = paths[index];
                final exists = path != null && File(path).existsSync();
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: index < 2 ? 8 : 0),
                    child: Column(
                      children: [
                        GestureDetector(
                          onTap: exists
                              ? () => showDialog<void>(
                                  context: context,
                                  builder: (dialogContext) => Dialog(
                                    backgroundColor: dkPage(Colors.black),
                                    insetPadding: EdgeInsets.zero,
                                    child: Stack(
                                      children: [
                                        Positioned.fill(
                                          child: InteractiveViewer(
                                            child: Image.file(
                                              File(path!),
                                              fit: BoxFit.contain,
                                              errorBuilder: (_, _, _) =>
                                                  Icon(
                                                    Icons.broken_image,
                                                    color: dkFg(Colors.white),
                                                  ),
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          top: 24,
                                          right: 12,
                                          child: IconButton(
                                            onPressed: () =>
                                                Navigator.pop(dialogContext),
                                            icon: Icon(
                                              Icons.close,
                                              color: dkFg(Colors.white),
                                              size: 30,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : null,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: dkBg(Colors.white),
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: dkEdge(Color(0xFFE8EDF5)),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: dkShadow(Color(0x0C173B73)),
                                  blurRadius: 10,
                                  offset: Offset(0, 3),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: SizedBox(
                                height: 84,
                                width: double.infinity,
                                child: exists
                                    ? Image.file(
                                        File(path!),
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            _carPhotoPlaceholder(),
                                      )
                                    : _carPhotoPlaceholder(),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          tr(labels[index]),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: dkFg(Color(0xFF65738B)),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  await AppRoute.push<void>(
                    context,
                    DriverPhotoCollectionScreen(
                      driverName: widget.driverName,
                      driverPhone: widget.driverPhone,
                      returnAfterSave: true,
                    ),
                  );
                  if (!mounted) return;
                  setState(() => _carPhotoPathsFuture = _loadCarPhotoPaths());
                  refreshPage?.call();
                },
                icon: const Icon(Icons.photo_camera_outlined),
                label: Text(tr('Аксҳоро иваз кардан')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: dkFg(Color(0xFF0066FF)),
                  side: BorderSide(color: dkLine(Color(0xFFD5E2F5))),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _carPhotoPlaceholder() => Container(
    color: dkBg(Color(0xFFF0F4F8)),
    alignment: Alignment.center,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.image_outlined, color: dkFg(Color(0xFF91A4C3))),
        Text(
          tr('Ҳанӯз илова нашудааст'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 9, color: dkFg(Colors.black54)),
        ),
      ],
    ),
  );

  Future<void> _loadActiveTripId() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _activeTripId = prefs.getString('active_trip_id'));
  }

  void _startEndTripCountdown() {
    if (_tripEndCountdown != null ||
        _isEndingTripFromHome ||
        _activeTripId == null) {
      return;
    }
    final tripId = _activeTripId!;
    final matchingOrders = _orders.where((order) => order.id == tripId);
    final completedOrder = matchingOrders.isEmpty ? null : matchingOrders.first;
    setState(() {
      _currentIndex = 0;
      _tripEndCountdown = _tripEndCountdownDuration;
      final activeOrder = _orders.where((order) => order.id == tripId);
      if (activeOrder.isNotEmpty) {
        final order = activeOrder.first;
        _orders = [order, ..._orders.where((item) => item.id != tripId)];
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cardContext = _orderCardKeys[tripId]?.currentContext;
      if (cardContext != null) {
        Scrollable.ensureVisible(
          cardContext,
          duration: const Duration(milliseconds: 300),
          alignment: 0.2,
        );
      }
    });
    _tripEndCountdownTimer?.cancel();
    _tripEndCountdownTimer = Timer.periodic(const Duration(seconds: 1), (
      timer,
    ) {
      if (!mounted || _activeTripId != tripId) {
        timer.cancel();
        _tripEndCountdownTimer = null;
        if (mounted && _tripEndCountdown != null) {
          setState(() => _tripEndCountdown = null);
        }
        return;
      }
      final secondsLeft = _tripEndCountdown;
      if (secondsLeft == null) {
        timer.cancel();
        return;
      }
      if (secondsLeft > 1) {
        setState(() => _tripEndCountdown = secondsLeft - 1);
        return;
      }
      timer.cancel();
      _tripEndCountdownTimer = null;
      setState(() {
        _tripEndCountdown = null;
      });
      unawaited(_finishTripOnBackend(tripId, completedOrder));
    });
  }

  void _cancelEndTripCountdown() {
    if (_tripEndCountdown == null || _isEndingTripFromHome) return;
    _tripEndCountdownTimer?.cancel();
    _tripEndCountdownTimer = null;
    if (mounted) setState(() => _tripEndCountdown = null);
  }

  Future<void> _clearRouteAfterTripEnds(String tripId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await _clearPersistedActiveRoute(prefs);
    } catch (error, stackTrace) {
      debugPrint(
        '[DriverHome] Could not clear local trip state: $error\n$stackTrace',
      );
    }
  }

  Future<void> _resumePendingCompletedTripRemoval() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final pendingKeys = prefs
        .getKeys()
        .where((key) => key.startsWith(_completedTripRemovalKeyPrefix))
        .toList();
    if (pendingKeys.isEmpty) return;
    final key = pendingKeys.first;
    final tripId = key.substring(_completedTripRemovalKeyPrefix.length);
    final dueAt = prefs.getInt(key) ?? DateTime.now().millisecondsSinceEpoch;
    final remaining = dueAt - DateTime.now().millisecondsSinceEpoch;
    _scheduleCompletedTripRemoval(
      tripId,
      Duration(milliseconds: remaining > 0 ? remaining : 0),
    );
  }

  void _scheduleCompletedTripRemoval(String tripId, Duration delay) {
    _completedTripRemovalTimer?.cancel();
    _completedTripRemovalTimer = Timer(delay, () {
      unawaited(_removeCompletedTripAnnouncement(tripId));
    });
  }

  Future<void> _removeCompletedTripAnnouncement(String tripId) async {
    if (!mounted) return;
    _completedTripRemovalTimer = null;
    _completedTripIds.add(tripId);

    final prefs = await SharedPreferences.getInstance();
    var deleted = false;
    try {
      deleted = await _deleteOrderImmediately(tripId, deleteFromServer: false);
    } catch (error) {
      debugPrint(
        '[DriverHome] Could not delete completed trip $tripId: $error',
      );
    }
    if (!mounted) return;
    if (!deleted) {
      debugPrint(
        '[DriverHome] Completed trip $tripId local removal failed; retrying',
      );
      await prefs.setInt(
        '$_completedTripRemovalKeyPrefix$tripId',
        DateTime.now().add(_completedTripRemovalDelay).millisecondsSinceEpoch,
      );
      if (mounted) {
        _scheduleCompletedTripRemoval(tripId, _completedTripRemovalDelay);
      }
      return;
    }
    await prefs.remove('$_completedTripRemovalKeyPrefix$tripId');
    await _resumePendingCompletedTripRemoval();
  }

  Future<void> _offerReturnTrip(Order back) async {
    if (back.fromLocation.isEmpty || back.toLocation.isEmpty) return;
    final publish = await showReturnTripDialog(
      context,
      from: back.fromLocation,
      to: back.toLocation,
    );
    if (!publish || !mounted) return;
    final wasCreated = await AppRoute.pushModal<bool>(
      context,
      CreateOrderScreen(
        driverName: widget.driverName,
        driverPhone: widget.driverPhone,
        template: back,
      ),
    );
    if (wasCreated == true && mounted) _loadOrders();
  }

  Future<void> _finishTripOnBackend(
    String tripId,
    Order? completedOrder,
  ) async {
    if (_isEndingTripFromHome) return;
    _tripEndCountdownTimer?.cancel();
    _tripEndCountdownTimer = null;
    if (mounted) {
      setState(() {
        _tripEndCountdown = null;
        _isEndingTripFromHome = true;
      });
    }
    String? requestError;
    var confirmed = false;
    var completedTripId = tripId;
    Map<String, dynamic> completion = const {};
    try {
      completion = await ApiService.completeTrip(tripId: tripId);
      if (completion['status'] == 404 && completedOrder != null) {
        final serverTripId = await ApiService.findActiveDriverTripId(
          fromLocation: completedOrder.fromLocation,
          toLocation: completedOrder.toLocation,
          departureTime: completedOrder.departureTime,
        );
        if (serverTripId != null) {
          completion = await ApiService.completeTrip(tripId: serverTripId);
          completedTripId = serverTripId;
        }
      }
      if (completion['ok'] != true) {
        requestError =
            completion['error']?.toString() ?? tr('Анҷоми сафар иҷро нашуд');
      } else {
        confirmed = true;
      }
    } catch (error, stackTrace) {
      requestError = error.toString();
      debugPrint(
        '[DriverHome] End trip backend exception: $error\n$stackTrace',
      );
    } finally {
      _tripEndCountdownTimer?.cancel();
      _tripEndCountdownTimer = null;
      if (mounted) {
        setState(() {
          _tripEndCountdown = null;
          _isEndingTripFromHome = confirmed;
        });
      }
    }

    if (confirmed) {
      try {
        final completedSeats = int.tryParse(
          completion['seats']?.toString() ?? '',
        );
        await saveDriverTripHistory({
          ...(completedOrder?.toJson() ??
              <String, dynamic>{
                'id': completedTripId,
                'fromLocation': completion['from_location']?.toString() ?? '',
                'toLocation': completion['to_location']?.toString() ?? '',
                'price': completion['price_per_seat']?.toString() ?? '',
                'duration': '',
                'durationMinutes': 0,
                'seats': completedSeats ?? 0,
                'notes': '',
                'createdAt': completion['completed_at']?.toString() ?? '',
                'departureTime': '',
              }),
          'id': completedTripId,
          'completedAmount': int.tryParse(
            completion['amount']?.toString() ?? '',
          ),
          'completedSeats': completedSeats,
          'completedAt': completion['completed_at']?.toString(),
        });
        final prefs = await SharedPreferences.getInstance();
        final dueAt = DateTime.now()
            .add(_completedTripRemovalDelay)
            .millisecondsSinceEpoch;
        await prefs.setInt('$_completedTripRemovalKeyPrefix$tripId', dueAt);
        await _clearRouteAfterTripEnds(tripId);
        if (mounted) {
          setState(() {
            if (_activeTripId == tripId) _activeTripId = null;
            _isEndingTripFromHome = false;
          });
          await _removeCompletedTripAnnouncement(tripId);
        }
        if (mounted) {
          final finished =
              completedOrder ??
              Order(
                id: completedTripId,
                fromLocation: completion['from_location']?.toString() ?? '',
                toLocation: completion['to_location']?.toString() ?? '',
                price: completion['price_per_seat']?.toString() ?? '',
                duration: '',
                seats: 0,
                notes: '',
                createdAt: '',
              );
          // Not awaited: the trip is already saved, whatever the driver picks.
          unawaited(
            _offerReturnTrip(
              finished.returnTrip(bookedSeats: completedSeats ?? 0),
            ),
          );
        }
      } catch (error, stackTrace) {
        requestError =
            tr('Сафар дар сервер анҷом ёфт, аммо таърих дар телефон захира нашуд. Аз нав кӯшиш кунед.');
        debugPrint(
          '[DriverHome] Could not persist completed trip $completedTripId: $error\n$stackTrace',
        );
        if (mounted) {
          setState(() => _isEndingTripFromHome = false);
        }
      }
    }

    if (requestError != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(requestError)));
    }
  }

  Future<void> _connectDriverMessages() async {
    _passengerBookedSubscription = SocketService.instance.onPassengerBooked
        .listen((message) {
          if (!_bookingBelongsToDriver(message)) return;
          if (!mounted) return;
          _mergeDriverBookings([message]);
        });
    _tripUpdatedSubscription = SocketService.instance.onTripUpdated.listen(
      (trip) => _applyUpdatedTripSeats(trip),
    );
    _reviewCreatedSubscription = SocketService.instance.onReviewCreated.listen((
      review,
    ) {
      if (!mounted ||
          !(_sameDriver(review['driver_id']) ||
              _sameDriver(review['driver_phone']))) {
        return;
      }
      final rating = double.tryParse(review['rating']?.toString() ?? '');
      if (rating != null) setState(() => _driverRating = rating);
    });
    await _refreshDriverBookings();
    await SocketService.instance.connect(
      userId: widget.driverPhone,
      role: 'driver',
    );
    await _refreshDriverBookings();
    _bookingRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _refreshDriverBookings();
    });
  }

  bool _sameDriver(Object? value) {
    String digits(String input) => input.replaceAll(RegExp(r'[^0-9]'), '');
    final received = digits(value?.toString() ?? '');
    final current = digits(widget.driverPhone);
    return received.isNotEmpty && current.isNotEmpty && received == current;
  }

  bool _bookingBelongsToDriver(Map<String, dynamic> booking) {
    return _sameDriver(booking['driver_id']) ||
        _sameDriver(booking['driver_phone']) ||
        _orders.any((order) => order.id == booking['trip_id']);
  }

  Future<void> _refreshDriverBookings() async {
    if (_isLoadingDriverBookings) return;
    _isLoadingDriverBookings = true;
    final loadGeneration = _driverBookingLoadGeneration;
    List<Map<String, dynamic>>? bookings;
    try {
      bookings = await widget.fetchBookings(widget.driverPhone);
    } finally {
      _isLoadingDriverBookings = false;
    }
    if (!mounted || loadGeneration != _driverBookingLoadGeneration) return;
    final failed = bookings == null;
    if (failed != _driverBookingsFailed) {
      setState(() => _driverBookingsFailed = failed);
    }
    if (bookings != null) _mergeDriverBookings(bookings);
  }

  Future<void> _decideFromMessages(
    Map<String, dynamic> booking,
    bool approved,
  ) async {
    final bookingId = booking['id']?.toString() ?? '';
    if (!_decidingBookingIds.add(bookingId)) return;
    setState(() {});
    final result = await widget.decideBooking(
      bookingId: bookingId,
      approved: approved,
    );
    if (!mounted) return;
    _decidingBookingIds.remove(bookingId);
    final updated = result['booking'];
    if (result['ok'] == true && updated is Map<String, dynamic>) {
      // Ignore a refresh that started before this answer was saved.
      _driverBookingLoadGeneration++;
      _mergeDriverBookings([updated]);
      return;
    }
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['error']?.toString() ?? tr('Хатогӣ рӯй дод')),
        backgroundColor: dkBg(Colors.redAccent),
      ),
    );
  }

  void _mergeDriverBookings(List<Map<String, dynamic>> bookings) {
    if (!mounted || _isClearingDriverMessages || bookings.isEmpty) return;
    setState(() {
      for (final message in bookings.reversed) {
        final messageId = message['id']?.toString();
        if (messageId != null && _clearedDriverBookingIds.contains(messageId)) {
          continue;
        }
        final index = messageId == null
            ? -1
            : _passengerMessages.indexWhere(
                (existing) => existing['id']?.toString() == messageId,
              );
        if (index < 0) {
          _passengerMessages.add(message);
        } else {
          // Keep the status and text in step with the server.
          _passengerMessages[index] = message;
        }
      }
    });
  }

  Future<void> _applyUpdatedTripSeats(Map<String, dynamic> trip) async {
    final tripId = trip['id']?.toString();
    final seats = int.tryParse(trip['available_seats']?.toString() ?? '');
    if (tripId == null || seats == null) return;
    final street = int.tryParse('${trip['street_passengers']}');
    await updateOrderSeats(tripId, seats, streetPassengers: street);
    if (!mounted) return;
    setState(() {
      final index = _orders.indexWhere((order) => order.id == tripId);
      if (index >= 0) {
        _orders[index] = _orders[index].copyWith(
          seats: seats,
          streetPassengers: street,
        );
      }
    });
  }

  Future<void> _loadOrders() async {
    final orders = await loadOrders();
    unawaited(_syncDriverReminders());
    if (!mounted) return;
    setState(
      () => _orders = orders
          .where((order) => !_completedTripIds.contains(order.id))
          .toList()
          .reversed
          .toList(),
    );
  }

  Future<bool> _deleteOrderImmediately(
    String orderId, {
    bool deleteFromServer = true,
  }) async {
    if (_activeTripId == orderId && _tripEndCountdown != null) {
      _cancelEndTripCountdown();
    }
    setState(() {
      _orders.removeWhere((order) => order.id == orderId);
      _dismissingTripIds.remove(orderId);
      if (_activeTripId == orderId) {
        _activeTripId = null;
        _currentIndex = 0;
      }
    });
    return deleteOrder(orderId, deleteFromServer: deleteFromServer);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _passengerBookedSubscription?.cancel();
    _tripUpdatedSubscription?.cancel();
    _reviewCreatedSubscription?.cancel();
    _bookingRefreshTimer?.cancel();
    _tripEndCountdownTimer?.cancel();
    _completedTripRemovalTimer?.cancel();
    SocketService.instance.disconnect();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isOnline = state == AppLifecycleState.resumed;
    if (mounted && _isOnline != isOnline) {
      setState(() => _isOnline = isOnline);
    }
    if (state == AppLifecycleState.resumed) {
      _refreshDriverBookings();
    }
  }

  Future<void> _pickProfileImage() async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );

      if (image != null) {
        final bytes = await image.readAsBytes();
        unawaited(ApiService.uploadAvatar(File(image.path)));
        final prefs = await SharedPreferences.getInstance();
        final savedAvatar = await _persistAvatarFile(File(image.path));
        await prefs.setString('user_avatar_path', savedAvatar.path);
        await prefs.setString('user_avatar_base64', base64Encode(bytes));
        final userId = FirebaseAuth.instance.currentUser?.uid;
        if (userId != null) {
          await prefs.setString('user_avatar_owner_uid', userId);
        }
        setState(() {
          _profileImage = bytes;
        });
      }
    } catch (e) {
      print('Error picking image: $e');
    }
  }

  Future<void> _resetProfileAndRestart() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      final normalized = key.toLowerCase();
      if (normalized.contains('onboarding') ||
          normalized.startsWith('has_seen_') ||
          normalized == 'app_language' ||
          normalized == 'language') {
        await prefs.remove(key);
      }
    }

    if (!mounted) return;

    _startupNavigationCommitted = false;
    AppRoute.replaceAll<void>(context, const SplashScreen());
  }

  void _openSettingsScreen() {
    AppRoute.pushModal<void>(context, const SettingsScreen());
  }

  @override
  Widget build(BuildContext context) {
    debugPrint(
      'DriverHomeScreen build: tab=$_currentIndex, '
      'animationsDisabled=${MediaQuery.of(context).disableAnimations}',
    );
    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ColoredBox(color: dkBg(LightGlassColors.bgLight1)),
          ),
          Positioned.fill(
            child: Image.asset(dkAsset('assets/background.png'), fit: BoxFit.cover),
          ),
          const Positioned.fill(child: SnowLayer()),
          Positioned.fill(
            child: AnimatedTabBody(
              index: _currentIndex,
              duration: const Duration(milliseconds: 200),
              children: [
                _buildHomeTab(),
                _routeMapTabMounted
                    ? _buildRouteTab()
                    : ColoredBox(color: dkBg(Color(0xFFE8ECF1))),
                _buildMessagesTab(),
                _buildProfileTab(),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildBottomNavigationBar(),
          ),
        ],
      ),
    );
  }

  Future<void> _postForRoute(String from, String to) async {
    final wasCreated = await AppRoute.pushModal<bool>(
      context,
      CreateOrderScreen(
        driverName: widget.driverName,
        driverPhone: widget.driverPhone,
        template: Order(
          id: '',
          fromLocation: from,
          toLocation: to,
          price: '',
          duration: '',
          seats: 0,
          notes: '',
          createdAt: '',
        ),
      ),
    );
    if (wasCreated == true && mounted) _loadOrders();
  }

  Widget _buildHomeTab() {
    final name = firstName(widget.driverName);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        76 + 14 + MediaQuery.of(context).padding.bottom + 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          const SizedBox(height: 16),

          // "Закази нав" button — compact card
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: LinearGradient(
                colors: [dkAccent(Color(0xFF0A6CFF)), dkAccent(Color(0xFF0B7BFF))],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: dkShadow(Color(0xFF0A6CFF).withValues(alpha: 0.25)),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(30),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: BorderRadius.circular(30),
                onTap: () async {
                  final wasCreated = await AppRoute.pushModal<bool>(
                    context,
                    CreateOrderScreen(
                      driverName: widget.driverName,
                      driverPhone: widget.driverPhone,
                    ),
                  );
                  if (wasCreated == true && mounted) {
                    _loadOrders();
                  }
                },
                child: SizedBox(
                  width: double.infinity,
                  height: 102,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: dkAccent(Colors.white.withValues(alpha: 0.2)),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Image.asset(
                            dkAsset('assets/postannounce.png'),
                            width: 36,
                            height: 36,
                            fit: BoxFit.contain,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 2,
                          height: 48,
                          decoration: BoxDecoration(
                            color: dkBg(Colors.white.withValues(alpha: 0.6)),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  tr('Эълон кардан'),
                                  maxLines: 1,
                                  softWrap: false,
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: dkOn(Colors.white),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                tr('Барои эълон кардан зер кунед'),
                                maxLines: 2,
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.15,
                                  color: dkOn(Colors.white.withValues(alpha: 0.75)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: dkBg(Colors.white.withValues(alpha: 0.2)),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 28,
                            color: dkOn(Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          WaitingPassengersBanner(
            load: ApiService.fetchRouteDemand,
            onPost: _postForRoute,
          ),
          const SizedBox(height: 24),

          // Section title: Эълонҳо
          Row(
            children: [
              Icon(
                AppIcons.campaign_rounded,
                size: 20,
                color: dkFg(Color(0xFF0066FF)),
              ),
              const SizedBox(width: 8),
              Text(
                tr('Эълонҳои ман'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: dkFg(Colors.black87),
                ),
              ),
              const Spacer(),
              if (_orders.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: dkBg(const Color(0xFF0066FF).withValues(alpha: 0.1)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_orders.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: dkFg(Color(0xFF0066FF)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Orders list
          Expanded(
            child: _orders.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset(
                          dkAsset('assets/notannounceyet.png'),
                          width: 105,
                          height: 105,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tr('Шумо ҳоло эълон надоред'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: dkFg(Color(0xFF24364B)),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: _orders.length,
                    itemBuilder: (context, index) {
                      return _buildOrderCard(_orders[index]);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _countStreetPassenger(String tripId, int delta) async {
    final result = await ApiService.changeStreetPassengers(
      tripId: tripId,
      delta: delta,
    );
    if (!mounted) return;
    final trip = result['trip'];
    if (trip is Map<String, dynamic>) {
      await _applyUpdatedTripSeats(trip);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${result['error'] ?? tr('Хатогӣ рӯй дод')}')),
    );
  }

  Future<void> _changeDeparture(Order order) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await pickNewDeparture(context, order.departureTime);
    if (picked == null || !mounted) return;
    final value = picked.toIso8601String();
    final result = await ApiService.changeDeparture(
      tripId: order.id,
      departureTime: value,
    );
    if (result['ok'] != true) {
      messenger.showSnackBar(
        SnackBar(content: Text('${result['error'] ?? tr('Хатогӣ рӯй дод')}')),
      );
      return;
    }
    await updateOrderDeparture(order.id, value);
    if (!mounted) return;
    setState(() {
      final index = _orders.indexWhere((item) => item.id == order.id);
      if (index >= 0) {
        _orders[index] = _orders[index].copyWith(departureTime: value);
      }
    });
    messenger.showSnackBar(
      SnackBar(content: Text(tr('Вақт тағйир ёфт. Мусофирон огоҳ шуданд.'))),
    );
  }

  Widget _buildOrderCard(Order order) {
    final isDismissing = _dismissingTripIds.contains(order.id);
    final isEndTripPending =
        _activeTripId == order.id &&
        (_tripEndCountdown != null || _isEndingTripFromHome);
    final isCardInteractionDisabled = isDismissing || isEndTripPending;
    final departureDate = DateTime.tryParse(order.departureTime)?.toLocal();
    return AnimatedSize(
      key: _orderCardKeys.putIfAbsent(order.id, () => GlobalKey()),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeInOut,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
        opacity: isDismissing
            ? 0
            : isEndTripPending
            ? 0.45
            : 1,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: dkBg(Colors.white),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: dkEdge(Colors.grey[200]!), width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Route row: from → to
              Row(
                children: [
                  // Route icons
                  Column(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: dkBg(Colors.green),
                          shape: BoxShape.circle,
                        ),
                      ),
                      Container(width: 2, height: 28, color: dkBgN(Colors.grey[300])),
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: dkBg(Colors.red),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  // Locations
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(order.fromLocation),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: dkFg(Colors.black87),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          tr(order.toLocation),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: dkFg(Colors.black87),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Price badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: dkBg(const Color(0xFF0066FF).withValues(alpha: 0.1)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        Text(
                          tr('{price} сом', {'price': order.price}),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: dkFg(Color(0xFF0066FF)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (order.stops.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  tr('Дар роҳ: {towns}', {
                    'towns': order.stops.map((town) => tr(town)).join(', '),
                  }),
                  style: TextStyle(fontSize: 13, color: dkFgN(Colors.grey[600])),
                ),
              ],
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 12),
              // Bottom info row
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (departureDate != null)
                          _buildOrderInfoChip(
                            icon: AppIcons.access_time_rounded,
                            label:
                                '${departureDate.hour.toString().padLeft(2, '0')}:${departureDate.minute.toString().padLeft(2, '0')} '
                                '${departureDate.day.toString().padLeft(2, '0')}.${departureDate.month.toString().padLeft(2, '0')}.${departureDate.year}',
                            color: Colors.blue,
                          ),
                        _buildOrderInfoChip(
                          icon: AppIcons.airline_seat_recline_normal_rounded,
                          label: tr('{seats} ҷой', {'seats': order.seats}),
                          color: Colors.orange,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Delete button
                  GestureDetector(
                    onTap: isCardInteractionDisabled
                        ? null
                        : () => _deleteOrderImmediately(order.id),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: dkBg(Colors.red.withValues(alpha: 0.08)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        AppIcons.delete_outline_rounded,
                        size: 18,
                        color: dkFg(Colors.red),
                      ),
                    ),
                  ),
                ],
              ),
              if (!isDismissing && !isEndTripPending)
                StreetPassengerCounter(
                  count: order.streetPassengers,
                  freeSeats: order.seats,
                  onChange: (delta) => _countStreetPassenger(order.id, delta),
                ),
              if (!isDismissing && !isEndTripPending && _activeTripId != order.id)
                Align(
                  alignment: Alignment.centerLeft,
                  child: ChangeDepartureButton(
                    onPressed: () => _changeDeparture(order),
                  ),
                ),
              const SizedBox(height: 12),
              AnimatedSize(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOut,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  ),
                  child: isDismissing
                      ? const SizedBox.shrink(key: ValueKey('dismissing'))
                      : isEndTripPending
                      ? _tripEndCountdown != null
                            ? _buildOrderEndCountdown(_tripEndCountdown!)
                            : _buildOrderEndPending()
                      : SizedBox(
                          key: ValueKey('trip-action-${order.id}'),
                          width: double.infinity,
                          height: 44,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              if (_activeTripId == order.id) {
                                unawaited(
                                  _finishTripOnBackend(order.id, order),
                                );
                              } else {
                                _startTrip(order);
                              }
                            },
                            icon: Icon(
                              _activeTripId == order.id
                                  ? AppIcons.stop_circle_outlined
                                  : AppIcons.play_arrow_rounded,
                              size: 20,
                            ),
                            label: Text(
                              _activeTripId == order.id
                                  ? tr('Анҷоми сафар')
                                  : tr('Оғози сафар'),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: dkBg(Color(0xFF0066FF)),
                              foregroundColor: dkOn(Colors.white),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrderEndCountdown(int secondsLeft) {
    return Align(
      key: const ValueKey('end-trip-cancel'),
      alignment: Alignment.centerRight,
      child: TextButton(
        onPressed: _cancelEndTripCountdown,
        style: TextButton.styleFrom(
          foregroundColor: dkFg(Color(0xFF1456B8)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          minimumSize: const Size(0, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(tr('Бекор кардан ({secondsLeft})', {'secondsLeft': secondsLeft})),
      ),
    );
  }

  Widget _buildOrderEndPending() {
    return SizedBox(
      key: ValueKey('end-trip-pending'),
      width: double.infinity,
      height: 44,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text(
              tr('Сафар анҷом дода мешавад...'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startTrip(Order order) async {
    final fromCity = order.fromLocation;
    final toCity = order.toLocation;
    final startResult = await ApiService.startTrip(tripId: order.id);
    if (!mounted) return;
    if (startResult['ok'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            startResult['error']?.toString() ?? tr('Сафарро оғоз карда нашуд'),
          ),
        ),
      );
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    // Clear estimates from the previous trip before this route is fetched.
    await prefs.remove('route_osrm_duration_seconds');
    await prefs.remove('route_osrm_distance_km');
    final distanceKm = _estimateDistanceKm(fromCity, toCity);
    final durationMinutes = order.durationMinutes > 0
        ? order.durationMinutes
        : approximateDrivingDurationMinutes(fromCity, toCity) ?? 0;
    await prefs.setString('active_route_from', order.fromLocation);
    await prefs.setString('active_route_to', order.toLocation);
    await prefs.setString('active_trip_id', order.id);
    await prefs.setString('user_phone', widget.driverPhone);
    await prefs.setBool('trip_started', true);
    unawaited(_syncDriverReminders());
    await prefs.setInt('active_route_duration_minutes', durationMinutes);
    await prefs.setDouble('active_route_distance_km', distanceKm);
    final fromPoint = locationCoordinatesFor(fromCity);
    final toPoint = locationCoordinatesFor(toCity);
    if (fromPoint != null && toPoint != null) {
      unawaited(MapTileCache.prefetchRoute([fromPoint, toPoint]));
    }
    // Start the camera introduction from the newly selected trip.
    await prefs.setBool('route_fit_pending', true);
    if (!mounted) return;
    setState(() {
      _activeTripId = order.id;
      _currentIndex = 1;
    });
    unawaited(
      showTripAssistant(
        context,
        from: fromCity,
        to: toCity,
        distanceKm: distanceKm,
        durationMinutes: durationMinutes,
        destination: toPoint,
      ),
    );
  }

  /// Estimates the straight-line distance (km) between two known cities.
  double _estimateDistanceKm(String fromCity, String toCity) {
    final from = locationCoordinatesFor(fromCity);
    final to = locationCoordinatesFor(toCity);
    if (from == null || to == null) return 0;
    return approximateDrivingDistanceKm(fromCity, toCity) ?? 0;
  }

  Widget _buildOrderInfoChip({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: dkBg(color.withValues(alpha: 0.08)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: dkFg(color)),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: dkFg(color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRouteTab() {
    return _routeMapTabWidget;
  }

  Widget _buildMessagesTab() {
    if (_passengerMessages.isNotEmpty) {
      return Column(
        children: [
          _buildMessageHeader(
            title: tr('Паёмҳо'),
            onClear: _clearDriverMessages,
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                76 + 14 + MediaQuery.of(context).padding.bottom + 12,
              ),
              itemCount: _passengerMessages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final message = _passengerMessages[index];
                final name = message['passenger_name']?.toString().trim();
                final passengerName = name == null || name.isEmpty
                    ? tr('Мусофир')
                    : name;
                final requestedSeats =
                    int.tryParse(
                      message['requested_seats']?.toString() ?? '',
                    ) ??
                    1;
                final chosenSeats = seatNames(message['seats']);
                final pickupText = [
                  ?pickupTextForDriver(message['pickup']),
                  if (chosenSeats.isNotEmpty) chosenSeats,
                ].join(' • ');
                final status = message['status']?.toString() ?? 'pending';
                final statusColor = status == 'approved'
                    ? const Color(0xFF159957)
                    : status == 'rejected' || status == 'cancelled'
                    ? const Color(0xFFD64545)
                    : const Color(0xFF1769E0);
                final statusText = message['lost_item_status'] == 'open'
                    ? tr('Дар мошин чизе мондааст')
                    : message['no_show'] == true
                    ? tr('Наомад')
                    : status == 'cancelled'
                    ? '${tr('Мусофир бекор кард')}: ${cancelReasonName(message['cancel_reason'])}'
                    : isExpiredBooking(message)
                    ? tr('Вақти ҷавоб гузашт')
                    : status == 'approved'
                    ? tr('Брон тасдиқ шуд')
                    : status == 'rejected'
                    ? tr('Брон рад карда шуд')
                    : tr('Интизорӣ');
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final updated = await AppRoute.push<Map<String, dynamic>>(
                      context,
                      BookingDecisionScreen(
                        booking: message,
                        driverId: widget.driverPhone,
                      ),
                    );
                    if (!mounted || updated == null) return;
                    setState(() {
                      final messageId = updated['id']?.toString();
                      final messageIndex = _passengerMessages.indexWhere(
                        (item) => item['id']?.toString() == messageId,
                      );
                      if (messageIndex >= 0)
                        _passengerMessages[messageIndex] = updated;
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: dkBg(Colors.white),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: dkEdge(statusColor.withValues(alpha: 0.2)),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: dkShadow(statusColor.withValues(alpha: 0.08)),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: dkBg(statusColor.withValues(alpha: 0.1)),
                              child:
                                  (message['passenger_avatar_url']?.toString() ??
                                          '')
                                      .isEmpty
                                  ? Icon(
                                      AppIcons.person_rounded,
                                      color: dkFg(statusColor),
                                    )
                                  : ClipOval(
                                      child: Image.network(
                                        ApiService.resolvePhotoUrl(
                                          message['passenger_avatar_url']
                                              .toString(),
                                        ),
                                        width: 40,
                                        height: 40,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => Icon(
                                          AppIcons.person_rounded,
                                          color: dkFg(statusColor),
                                        ),
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isParcel(message)
                                        ? '$passengerName • ${tr('Дархости посылка')}'
                                        : tr('{passengerName} ҷойи сафарро брон кард', {'passengerName': passengerName}),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: dkFg(Colors.black87),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  if (!isParcel(message))
                                    Text(
                                      tr('{requestedSeats} ҷой мехоҳад', {'requestedSeats': requestedSeats}),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: dkFgN(Colors.grey[600]),
                                      ),
                                    ),
                                  if (isParcel(message)) ...[
                                    const SizedBox(height: 3),
                                    ParcelInfo(booking: message),
                                  ],
                                  if (pickupText.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      pickupText,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: dkFg(Colors.black87),
                                      ),
                                    ),
                                  ],
                                  NoShowWarning(
                                    count: message['passenger_no_shows'],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    statusText,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: dkFg(statusColor),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              AppIcons.chevron_right_rounded,
                              color: dkFg(Colors.grey),
                            ),
                          ],
                        ),
                        if (status == 'pending') ...[
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton(
                                  onPressed:
                                      _decidingBookingIds.contains(
                                        message['id']?.toString(),
                                      )
                                      ? null
                                      : () => _decideFromMessages(message, true),
                                  child: Text(tr('Қабул кардан')),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed:
                                      _decidingBookingIds.contains(
                                        message['id']?.toString(),
                                      )
                                      ? null
                                      : () =>
                                            _decideFromMessages(message, false),
                                  child: Text(tr('Рад кардан')),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(LucideIcons.messageCircle, size: 64, color: dkFgN(Colors.grey[400])),
          const SizedBox(height: 16),
          Text(
            tr('Паёмҳо'),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: dkFgN(Colors.grey[700]),
            ),
          ),
          if (_driverBookingsFailed) ...[
            const SizedBox(height: 12),
            Text(tr('Паёмҳо бор нашуданд. Интернетро санҷед.')),
            TextButton(
              onPressed: _refreshDriverBookings,
              child: Text(tr('Аз нав кӯшиш кардан')),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMessageHeader({
    required String title,
    required VoidCallback onClear,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  dkCard(AppColors.primaryBlue.withValues(alpha: 0.06)),
                  dkCard(AppColors.primaryBlue.withValues(alpha: 0.14)),
                ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: dkEdge(AppColors.primaryBlue.withValues(alpha: 0.18)),
                width: 1,
              ),
            ),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: dkFg(AppColors.textPrimary),
              ),
            ),
          ),
          const Spacer(),
          IconButton(
            onPressed: onClear,
            tooltip: tr('Ҳамаашро тоза кардан'),
            icon: Icon(
              AppIcons.delete_sweep_rounded,
              color: dkFg(Color(0xFFD64545)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _clearDriverMessages() async {
    // A request without an answer stays: it holds seats in the car.
    bool isAnswered(Map<String, dynamic> message) =>
        message['status']?.toString() != 'pending';
    _driverBookingLoadGeneration++;
    _isClearingDriverMessages = true;
    _clearedDriverBookingIds.addAll(
      _passengerMessages
          .where(isAnswered)
          .map((message) => message['id']?.toString())
          .whereType<String>(),
    );
    setState(() => _passengerMessages.removeWhere(isAnswered));
    await ApiService.deleteAllBookings(driverId: widget.driverPhone);
    if (!mounted) return;
    _isClearingDriverMessages = false;
  }

  String _cleanDebugText(String value) {
    if (value.contains('TextEditingController') ||
        value.contains('TextEditingValue')) {
      var match = RegExp(r'text:\s*-\|\s*([^|]+?)\s*\|').firstMatch(value);
      if (match != null) {
        final extracted = match.group(1)?.trim() ?? '';
        if (extracted.isNotEmpty && !extracted.contains('selection')) {
          return extracted;
        }
      }

      match = RegExp(r"'([^']+)'").firstMatch(value);
      if (match != null) {
        final extracted = match.group(1)?.trim() ?? '';
        if (extracted.isNotEmpty &&
            !extracted.contains('TextEditing') &&
            !extracted.contains('selection') &&
            extracted.length < 50) {
          return extracted;
        }
      }
    }
    return value;
  }

  Future<Map<String, String>> _loadProfileData() async {
    final prefs = await SharedPreferences.getInstance();
    final carInfo = await loadDriverCarInfo();
    var firstName = prefs.getString('user_first_name') ?? '';
    var lastName = prefs.getString('user_last_name') ?? '';
    final phone = prefs.getString('user_phone') ?? widget.driverPhone;
    final birthYear = prefs.getString('user_birth_year') ?? '';
    final gender = prefs.getString('user_gender') ?? '—';
    final carBrand = carInfo.brand.isEmpty ? '—' : carInfo.brand;
    final carColor = carInfo.color.isEmpty ? '—' : carInfo.color;
    final carModel = carInfo.model.isEmpty ? '—' : carInfo.model;
    final plateNumber = carInfo.plate.isEmpty ? '—' : carInfo.plate;
    if (kDebugMode) {
      // TEMP DEBUG
      debugPrint(
        '[DriverProfile] car keys=driver_car_color, '
        'driver_car_brand, driver_car_model, driver_plate_number; '
        'color=${carInfo.color}; photo keys=driver_car_photo_1, '
        'driver_car_photo_2, driver_car_photo_3; '
        'paths=${carInfo.photoPaths}',
      );
    }

    firstName = _cleanDebugText(firstName);
    lastName = _cleanDebugText(lastName);

    final fullName = (firstName.isNotEmpty || lastName.isNotEmpty)
        ? [firstName, lastName].where((item) => item.isNotEmpty).join(' ')
        : (prefs.getString('user_name') ?? '—');

    return {
      'full_name': fullName,
      'first_name': firstName,
      'last_name': lastName,
      'phone': phone,
      'role': 'Ронанда',
      'birth_year': birthYear,
      'gender': gender,
      'car_brand': carBrand,
      'car_color': carColor,
      'car_model': carModel,
      'plate_number': plateNumber,
    };
  }

  Future<void> _showProfileEditor() async {
    final data = await _loadProfileData();
    if (!mounted) return;
    final saved = await AppRoute.push<bool>(
      context,
      _DriverProfileEditPage(initialData: data),
    );
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _showDriverInfoEditor() async {
    final data = await _loadProfileData();
    if (!mounted) return;
    final saved = await AppRoute.push<bool>(
      context,
      _DriverPersonalInfoEditPage(initialData: data),
    );
    if (saved == true && mounted) setState(() {});
  }
  /* Widget _buildProfileTab() {
    return FutureBuilder<Map<String, String>>(
      future: _loadProfileData(),
      builder: (context, snapshot) {
        final data =
            snapshot.data ??
            {
              'full_name': widget.driverName,
              'phone': widget.driverPhone,
              'role': 'Ронанда',
              'birth_year': '—',
              'gender': '—',
              'car_brand': '—',
              'car_color': '—',
              'car_model': '—',
              'plate_number': '—',
            };

        final vehicleStats = [
          _DriverStat(
            icon: AppIcons.directions_car_filled_rounded,
            label: tr('Модел'),
            value: data['car_model'] ?? '—',
          ),
          _DriverStat(
            icon: AppIcons.confirmation_number_rounded,
            label: tr('Рақами давлатӣ'),
            value: data['plate_number'] ?? '—',
          ),
          _DriverStat(
            icon: AppIcons.palette_rounded,
            label: tr('Ранги мошин'),
            value: tr(data['car_color'] ?? '—'),
          ),
          _DriverStat(
            icon: AppIcons.calendar_month_rounded,
            label: tr('Соли таваллуд'),
            value: data['birth_year'] ?? '—',
          ),
        ];

        return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: _pickProfileImage,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 142),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF5F9FF), Color(0xFFE3F0FF)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFFD4E3F6)),
                    ),
                    child: Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Row(
                          children: [
                        Stack(
                          children: [
                            Container(
                              width: 70,
                              height: 70,
                              decoration: BoxDecoration(
                                color: const Color(0xFFEAF2FF),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _isOnline
                                      ? const Color(0xFF22C55E)
                                      : Colors.grey,
                                  width: 3,
                                ),
                                image: _profileImage != null
                                    ? DecorationImage(
                                        image: MemoryImage(_profileImage!),
                                        fit: BoxFit.cover,
                                      )
                                    : null,
                              ),
                              child: _profileImage == null
                                  ? const Icon(
                                      AppIcons.person_rounded,
                                      size: 36,
                                      color: Color(0xFF1769E0),
                                    )
                                  : null,
                            ),
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0066FF),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  AppIcons.add,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 16),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 42),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                              Text(
                                data['full_name'] ?? 'Ронанда',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF172B4D),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEAF2FF),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: const Color(0xFFCADCF4),
                                  ),
                                ),
                                child: Text(
                                  'Ронанда',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF1769E0),
                                  ),
                                ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Icon(
                                            AppIcons.phone_rounded,
                                            size: 14,
                                            color: const Color(0xFF5B6B82),
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              data['phone'] ?? '—',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w500,
                                                color: Color(0xFF52637A),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: Material(
                              color: const Color(0xFFEAF2FF),
                              shape: const CircleBorder(),
                              child: IconButton(
                                onPressed: _openSettingsScreen,
                                tooltip: 'Танзимот',
                                icon: const Icon(
                                  AppIcons.settings_rounded,
                                  size: 23,
                                  color: Color(0xFF1769E0),
                                ),
                              ),
                            ],
                          ),
                        ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const SizedBox(
                  width: double.infinity,
                  child: _ProfileRatingCard(),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: vehicleStats
                      .map((stat) => _buildDriverStatBadge(stat))
                      .toList(),
                ),
                const SizedBox(height: 20),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: _showProfileEditor,
                    icon: const Icon(AppIcons.edit_rounded, size: 18),
                    label: const Text('Таҳрир кардан'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0066FF),
                      side: const BorderSide(color: Color(0xFF0066FF)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _buildProfileActions(),
              ],
            ),
        );
      },
    );
  }

  */

  Widget _buildProfileTab() {
    return FutureBuilder<Map<String, String>>(
      future: _loadProfileData(),
      builder: (context, snapshot) {
        final data =
            snapshot.data ??
            {
              'full_name': widget.driverName,
              'phone': widget.driverPhone,
              'birth_year': '—',
              'car_color': '—',
              'car_model': '—',
              'plate_number': '—',
            };
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            18,
            20,
            76 + 14 + MediaQuery.of(context).padding.bottom + 12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Container(
                constraints: const BoxConstraints(minHeight: 142),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      dkCard(Color(0xFF0052CC)),
                      dkCard(Color(0xFF0066FF)),
                      dkCard(Color(0xFF4D94FF)),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: dkEdge(Colors.white.withValues(alpha: 0.24)),
                  ),
                ),
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Row(
                      children: [
                        GestureDetector(
                          onTap: _pickProfileImage,
                          child: Stack(
                            children: [
                              Container(
                                width: 70,
                                height: 70,
                                decoration: BoxDecoration(
                                  color: dkBg(Colors.white),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: dkLine(_isOnline
                                        ? const Color(0xFF22C55E)
                                        : Colors.grey),
                                    width: 3,
                                  ),
                                  image: _profileImage == null
                                      ? null
                                      : DecorationImage(
                                          image: MemoryImage(_profileImage!),
                                          fit: BoxFit.cover,
                                        ),
                                ),
                                child: _profileImage == null
                                    ? Icon(
                                        AppIcons.person_rounded,
                                        size: 36,
                                        color: dkFg(Color(0xFF0066FF)),
                                      )
                                    : null,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: dkBg(Colors.white),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: dkEdge(Color(0xFF0066FF)),
                                      width: 2,
                                    ),
                                  ),
                                  child: Icon(
                                    AppIcons.photo_camera_rounded,
                                    size: 16,
                                    color: dkFg(Color(0xFF0066FF)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 42),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  data['full_name'] ?? tr('Ронанда'),
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: dkFg(Colors.white),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: dkBg(Colors.white.withValues(alpha: 0.16)),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: dkEdge(Colors.white.withValues(
                                        alpha: 0.24,
                                      )),
                                    ),
                                  ),
                                  child: Text(
                                    tr('Ронанда'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: dkFg(Colors.white),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Icon(
                                      AppIcons.phone_rounded,
                                      size: 14,
                                      color: dkFg(Colors.white70),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        data['phone'] ?? '—',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: dkFg(Colors.white70),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Material(
                        color: dkBg(Colors.white.withValues(alpha: 0.16)),
                        shape: const CircleBorder(),
                        child: IconButton(
                          onPressed: _showDriverInfoEditor,
                          tooltip: tr('Таҳрири маълумоти ронанда'),
                          icon: Icon(
                            AppIcons.edit_rounded,
                            size: 23,
                            color: dkFg(Colors.white),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 2,
                      bottom: 0,
                      child: _ProfileRatingBadge(rating: _driverRating),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _buildProfileActions(data),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProfileActions(Map<String, String> data) {
    return Container(
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: dkEdge(Color(0xFFE7EBF1))),
        boxShadow: [
          BoxShadow(
            color: dkShadow(Color(0x0A173B73)),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildProfileActionTile(
            icon: Icons.directions_car_filled_rounded,
            label: tr('Маълумоти мошин'),
            onTap: () => AppRoute.push<void>(
              context,
              _DriverVehicleInfoPage(
                data: data,
                onEdit: _showProfileEditor,
                loadData: _loadProfileData,
                photosCardBuilder: (refreshPage) =>
                    _buildCarPhotosCard(refreshPage: refreshPage),
              ),
            ),
          ),
          _buildProfileActionDivider(),
          _buildProfileActionTile(
            icon: AppIcons.payments_rounded,
            label: tr('Даромад'),
            onTap: _openDriverEarnings,
          ),
          _buildProfileActionDivider(),
          _buildProfileActionTile(
            icon: AppIcons.history_rounded,
            label: tr('Таърихи сафарҳо'),
            onTap: _showRideHistory,
          ),
          _buildProfileActionDivider(),
          _buildProfileActionTile(
            icon: AppIcons.info_rounded,
            label: tr('Дар бораи барнома'),
            onTap: _showAboutApp,
          ),
          _buildProfileActionDivider(),
          _buildProfileActionTile(
            icon: AppIcons.settings_rounded,
            label: tr('Танзимот'),
            onTap: _openSettingsScreen,
          ),
        ],
      ),
    );
  }

  void _openDriverEarnings() {
    AppRoute.push<void>(context, const DriverEarningsScreen());
  }

  Widget _buildProfileActionDivider() {
    return Divider(
      height: 1,
      indent: 72,
      endIndent: 16,
      color: dkLine(Color(0xFFF0F2F5)),
    );
  }

  Widget _buildProfileActionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: dkBg(Color(0xFFEAF2FF)),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: dkFg(Color(0xFF0066FF)), size: 21),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: dkFg(Colors.black87),
                  ),
                ),
              ),
              Icon(
                AppIcons.chevron_right_rounded,
                color: dkFg(Color(0xFF9AA5B5)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAboutApp() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _DriverAboutSheet(),
    );
  }

  Future<void> _showRideHistory() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) => _DriverRideHistorySheet(
        onRepeat: (order) async {
          Navigator.pop(sheetContext);
          final wasCreated = await AppRoute.pushModal<bool>(
            context,
            CreateOrderScreen(
              driverName: widget.driverName,
              driverPhone: widget.driverPhone,
              template: order,
            ),
          );
          if (wasCreated == true && mounted) _loadOrders();
        },
      ),
    );
  }

  Widget _buildDriverStatBadge(_DriverStat stat) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: dkEdge(Color(0xFFE5EAF2))),
        boxShadow: [
          BoxShadow(
            color: dkShadow(Color(0x0A173B73)),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: dkBg(Color(0xFFEAF2FF)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(stat.icon, color: dkFg(Color(0xFF0066FF)), size: 19),
          ),
          const SizedBox(height: 9),
          Text(
            stat.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: dkFgN(Colors.grey[600])),
          ),
          const SizedBox(height: 3),
          Text(
            stat.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: dkFg(Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavigationBar() {
    return AppBottomNav(
      currentIndex: _currentIndex,
      onTap: (index) {
        debugPrint('DriverHomeScreen tab switch: $_currentIndex -> $index');
        setState(() => _currentIndex = index);
        if (index == 2) _refreshDriverBookings();
      },
      items: [
        AppNavItem(icon: LucideIcons.house, label: trNav('Асосӣ')),
        AppNavItem(icon: LucideIcons.road, label: trNav('Масир')),
        AppNavItem(icon: LucideIcons.messageCircle, label: trNav('Паёмҳо')),
        AppNavItem(icon: LucideIcons.userRound, label: trNav('Профил')),
      ],
    );
  }
}

class BookingDecisionScreen extends StatefulWidget {
  final Map<String, dynamic> booking;
  final String driverId;

  const BookingDecisionScreen({
    super.key,
    required this.booking,
    required this.driverId,
  });

  @override
  State<BookingDecisionScreen> createState() => _BookingDecisionScreenState();
}

class _BookingDecisionScreenState extends State<BookingDecisionScreen> {
  bool _sending = false;
  bool _messaging = false;
  final _messageController = TextEditingController();

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _messaging) return;
    setState(() => _messaging = true);
    final result = await ApiService.sendBookingMessage(
      bookingId: widget.booking['id']?.toString() ?? '', message: text,
    );
    if (!mounted) return;
    setState(() => _messaging = false);
    if (result['ok'] == true) {
      _messageController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Паём ба мусофир фиристода шуд'))),
      );
    }
  }

  Future<bool> _markNoShow(bool value) async {
    final result = await ApiService.markNoShow(
      bookingId: widget.booking['id']?.toString() ?? '',
      value: value,
    );
    if (result['ok'] == true) {
      widget.booking['no_show'] = value;
      return true;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${result['error'] ?? tr('Хатогӣ рӯй дод')}')),
      );
    }
    return false;
  }

  Future<void> _decide(bool approved) async {
    if (_sending) return;
    setState(() => _sending = true);
    final result = await ApiService.decideBooking(
      bookingId: widget.booking['id']?.toString() ?? '',
      approved: approved,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (result['ok'] == true) {
      final booking = result['booking'];
      Navigator.of(
        context,
      ).pop(booking is Map<String, dynamic> ? booking : widget.booking);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result['error']?.toString() ?? tr('Хатогӣ рӯй дод')),
        backgroundColor: dkBg(Colors.redAccent),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final passengerName = widget.booking['passenger_name']?.toString().trim();
    final from = widget.booking['from_location']?.toString() ?? '';
    final to = widget.booking['to_location']?.toString() ?? '';
    final pending = widget.booking['status']?.toString() ?? 'pending';
    final passengerPhone =
        widget.booking['passenger_phone']?.toString().trim() ?? '';
    final requestedSeats =
        int.tryParse(widget.booking['requested_seats']?.toString() ?? '') ?? 1;
    final chosenSeats = seatNames(widget.booking['seats']);
    final pickupText = [
      ?pickupTextForDriver(widget.booking['pickup']),
      if (chosenSeats.isNotEmpty) chosenSeats,
    ].join(' • ');

    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      appBar: AppBar(
        title: Text(
          isParcel(widget.booking)
              ? tr('Дархости посылка')
              : tr('Дархости брон'),
        ),
      ),
      body: SnowBackdrop(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                AppIcons.person_pin_circle_rounded,
                size: 72,
                color: dkFg(Color(0xFF0066FF)),
              ),
              const SizedBox(height: 16),
              Text(
                passengerName == null || passengerName.isEmpty
                    ? tr('Ин дархост ҳоло ҷавоб нагирифтааст')
                    : passengerName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                '${tr(from)} → ${tr(to)}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 10),
              if (isParcel(widget.booking))
                Center(
                  child: ParcelInfo(booking: widget.booking, canCall: true),
                )
              else
                Text(
                  tr('{requestedSeats} ҷой гирифтан мехоҳад', {'requestedSeats': requestedSeats}),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              if (!isParcel(widget.booking) &&
                  widget.booking['seat_price'] is int) ...[
                const SizedBox(height: 6),
                Text(
                  '${tr('Нархи як ҷой:')} '
                  '${tr('{price} сомонӣ', {'price': widget.booking['seat_price']})}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ],
              if (pickupText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  pickupText,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ],
              if (passengerPhone.isNotEmpty) ...[
                const SizedBox(height: 12),
                SelectableText(
                  passengerPhone,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: passengerPhone));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(tr('Рақами мусофир нусха шуд'))),
                    );
                  },
                  icon: const Icon(AppIcons.phone_rounded),
                  label: Text(tr('Нусха гирифтани рақами мусофир')),
                ),
              ],
              LostItemDriver(booking: widget.booking),
              Center(
                child: ReportUserButton(bookingId: '${widget.booking['id']}'),
              ),
              Center(
                child: NoShowWarning(
                  count: widget.booking['passenger_no_shows'],
                ),
              ),
              if (pending == 'approved' && !isParcel(widget.booking)) ...[
                const SizedBox(height: 8),
                NoShowButton(
                  marked: widget.booking['no_show'] == true,
                  onChange: _markNoShow,
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: _messageController,
                decoration: InputDecoration(
                  labelText: tr('Паём ба мусофир'), border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _messaging ? null : _sendMessage,
                icon: const Icon(AppIcons.send_rounded),
                label: Text(_messaging ? tr('Фиристода мешавад...') : tr('Фиристодани паём')),
              ),
              const SizedBox(height: 12),
              Text(
                pending == 'pending'
                    ? tr('Рӯз ва вақти рафтанро интихоб кунед')
                    : tr('Ин дархост аллакай ҷавоб гирифтааст.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: dkFgN(Colors.grey[700])),
              ),
              const Spacer(),
              ElevatedButton(
                onPressed: pending == 'pending' && !_sending
                    ? () => _decide(true)
                    : null,
                child: Text(
                  tr('Қабул кардан'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: pending == 'pending' && !_sending
                    ? () => _decide(false)
                    : null,
                child: Text(
                  tr('Рад кардан'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RouteMapTab extends StatefulWidget {
  final VoidCallback onEndTripRequested;

  const _RouteMapTab({required this.onEndTripRequested});

  @override
  State<_RouteMapTab> createState() => _RouteMapTabState();
}

class _SpeedDisplay {
  const _SpeedDisplay({this.speedKmh});

  final int? speedKmh;
}

class _RouteMapTabState extends State<_RouteMapTab>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _initialLocation = LatLng(38.5598, 68.7870);
  static const _cameraMoveDuration = Duration(milliseconds: 1800);
  static const _cameraFocusDuration = Duration(milliseconds: 700);
  static const _cameraPauseDuration = Duration(seconds: 1);
  final _mapController = MapController();
  late final AnimationController _cameraAnimationController;
  late final AnimationController _routeDrawController;
  final _searchController = TextEditingController();
  double _zoom = 13;
  LatLng _selectedLocation = _initialLocation;
  LatLng? _routeStart;
  LatLng? _routeEnd;
  String? _routeStartName;
  String? _routeEndName;
  List<_PlaceSearchResult> _searchResults = [];
  bool _isSearching = false;
  String? _searchError;
  List<LatLng> _routePoints = [];
  RouteProgress? _routeProgress;
  double? _routeMeters;
  double? _routeSeconds;
  bool _routeEstimated = false;
  // Formatted on each build so they follow the app language.
  String? get _routeDistance => _routeMeters == null
      ? null
      : _routeLabel(formatRouteDistance(_routeMeters!));
  String? get _routeDuration => _routeSeconds == null
      ? null
      : _routeLabel(formatRouteDuration(_routeSeconds!));
  String _routeLabel(String value) =>
      _routeEstimated ? tr('Тақрибан {v}', {'v': value}) : value;
  bool _tripStarted = false;
  final ValueNotifier<LatLng?> _carPosition = ValueNotifier<LatLng?>(null);
  final ValueNotifier<double> _traveledDistance = ValueNotifier<double>(0);
  final ValueNotifier<_SpeedDisplay> _speedDisplay =
      ValueNotifier<_SpeedDisplay>(const _SpeedDisplay(speedKmh: 0));
  Position? _previousGoodPosition;
  bool _isTrackingLocation = false;
  bool _isStartingLocationTracking = false;
  StreamSubscription<Position>? _positionSubscription;
  Timer? _speedStaleTimer;
  Timer? _focusCheckTimer;
  bool _routeAnimationPending = false;
  bool _routeIntroComplete = false;
  bool _animateRouteLine = false;
  bool _routeIntroPlaying = false;
  String? _loadedTripId;
  int _routeRequestId = 0;
  int _routeIntroGeneration = 0;
  http.Client? _routeHttpClient;

  @override
  void initState() {
    super.initState();
    // Created here, not on first use: dispose() may be the first use, and a
    // controller cannot be created while the screen is closing.
    _cameraAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _routeDrawController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        _loadActiveRoute();
        _checkTripStarted();
        unawaited(_startLocationTracking(requestPermission: true));
        _focusCheckTimer = Timer.periodic(const Duration(milliseconds: 400), (
          _,
        ) {
          if (!mounted) {
            _focusCheckTimer?.cancel();
            return;
          }
          unawaited(_syncActiveRouteAndFocus());
        });
      });
    });
  }

  Future<void> _checkTripStarted() async {
    final prefs = await SharedPreferences.getInstance();
    final started = prefs.getBool('trip_started') ?? false;
    if (started && prefs.getString('active_trip_id') != null && mounted) {
      setState(() => _tripStarted = true);
    }
  }

  Future<void> _loadActiveRoute() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final tripId = prefs.getString('active_trip_id');
    final started = prefs.getBool('trip_started') ?? false;
    if (tripId == null || !started) {
      _clearMapRoute();
      _loadedTripId = null;
      return;
    }
    final fromName = prefs.getString('active_route_from');
    final toName = prefs.getString('active_route_to');
    final from = locationCoordinatesFor(fromName);
    final to = locationCoordinatesFor(toName);

    if (!mounted) return;
    _loadedTripId = tripId;
    _cancelRouteRequest();
    final requestId = _routeRequestId;
    setState(() {
      _routeStartName = fromName;
      _routeEndName = toName;
      _routeStart = from;
      _routeEnd = to;
      _routePoints = [];
      // The map (OSRM) fills distance/duration in once its route arrives.
      _routeMeters = null;
      _routeSeconds = null;
    });

    if (from != null && to != null) {
      // Fetch real road route from OSRM API
      await _fetchRoute(from, to, requestId);
    }
  }

  String _compactRouteDuration(String duration) => duration
      .replaceAll(' ${tr('соат')} ', ' ${tr('с')} ')
      .replaceAll(' ${tr('соат')}', ' ${tr('с')}')
      .replaceAll(' ${tr('дақиқа')}', tr('д'));

  Future<void> _syncActiveRouteAndFocus() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final tripId = prefs.getString('active_trip_id');
    final started = prefs.getBool('trip_started') ?? false;
    if (!started || tripId == null) {
      if (_loadedTripId != null || _routeStart != null) {
        _loadedTripId = null;
        _clearMapRoute();
      }
      return;
    }
    if (tripId != _loadedTripId) await _loadActiveRoute();
    await _checkPendingRouteFocus();
  }

  void _resetMapAfterTrip() {
    _loadedTripId = null;
    _cancelRouteRequest();
    _routeIntroGeneration++;
    _cameraAnimationController.stop(canceled: true);
    _routeDrawController.stop(canceled: true);
    _routeIntroPlaying = false;
    if (!mounted) return;
    setState(() {
      _routePoints = [];
      _routeMeters = null;
      _routeSeconds = null;
      _routeStart = null;
      _routeEnd = null;
      _routeStartName = null;
      _routeEndName = null;
      _traveledDistance.value = 0;
    });
    final position = _carPosition.value;
    final target = position ?? _initialLocation;
    try {
      _mapController.move(target, 15);
    } catch (_) {
      // The map controller is not attached until FlutterMap's first frame.
    }
  }

  void _clearMapRoute() {
    _cancelRouteRequest();
    _routeIntroGeneration++;
    _cameraAnimationController.stop(canceled: true);
    _routeDrawController.stop(canceled: true);
    if (!mounted) return;
    setState(() {
      _routePoints = [];
      _routeMeters = null;
      _routeSeconds = null;
      _routeStart = null;
      _routeEnd = null;
      _routeStartName = null;
      _routeEndName = null;
      _tripStarted = false;
      _animateRouteLine = false;
      _routeIntroPlaying = false;
    });
  }

  void _cancelRouteRequest() {
    _routeRequestId++;
    _routeHttpClient?.close();
    _routeHttpClient = null;
  }

  /// Fetches real road route points from OSRM (Open Source Routing Machine)
  Future<void> _fetchRoute(LatLng from, LatLng to, int requestId) async {
    final client = http.Client();
    _routeHttpClient?.close();
    _routeHttpClient = client;
    try {
      final uri = Uri.https(
        'router.project-osrm.org',
        '/route/v1/driving/${from.longitude},${from.latitude};${to.longitude},${to.latitude}',
        {'overview': 'full', 'geometries': 'geojson', 'steps': 'false'},
      );
      final response = await client.get(uri);
      if (!mounted || requestId != _routeRequestId) return;

      if (response.statusCode != 200) {
        throw Exception(tr('Роҳ дастнорас аст'));
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = data['routes'] as List? ?? [];
      if (routes.isEmpty) throw Exception('OSRM returned no routes');

      final route = routes.first as Map<String, dynamic>;
      final geometry = route['geometry'] as Map<String, dynamic>;
      final coordinates = geometry['coordinates'] as List? ?? [];

      final points = coordinates
          .map((coord) {
            final pair = coord as List<dynamic>;
            return LatLng(
              (pair[1] as num).toDouble(),
              (pair[0] as num).toDouble(),
            );
          })
          .where((point) => point.latitude.isFinite && point.longitude.isFinite)
          .toList();

      if (points.length < 2) {
        throw Exception('OSRM route geometry is empty');
      }

      // Extract distance (meters) and duration (seconds) from OSRM
      final straightLineMeters =
          const Distance().as(LengthUnit.Kilometer, from, to) * 1000;
      final metrics = RouteMetrics.fromOsrm(
        data,
        straightLineMeters: straightLineMeters,
      );
      final distanceMeters = metrics.distanceMeters;
      final durationSeconds = metrics.durationSeconds;

      final distanceKm = distanceMeters / 1000;

      if (!mounted) return;
      if (requestId != _routeRequestId) return;
      setState(() {
        _routePoints = points;
        // The map itself (OSRM) is the single source of truth for the duration
        // and distance that the screen shows.
        _routeSeconds = durationSeconds.toDouble();
        _routeMeters = distanceMeters.toDouble();
        _routeEstimated = false;
        _traveledDistance.value = 0;
      });
      unawaited(MapTileCache.prefetchRoute(points));
      if (_routeAnimationPending && _routeIntroComplete) {
        _startRouteLineAnimation();
      }
      // Persist the OSRM estimate for the driver's start button and map card.
      unawaited(_saveOsrmEstimate(distanceKm, durationSeconds, requestId));
    } catch (_) {
      // If OSRM fails, fall back to a straight line
      if (!mounted) return;
      if (requestId != _routeRequestId) return;
      final metrics = RouteMetrics.estimate(
        const Distance().as(LengthUnit.Kilometer, from, to) * 1000,
      );
      final distanceKm = metrics.distanceMeters / 1000;
      setState(() {
        _routePoints = [from, to];
        _routeMeters = metrics.distanceMeters.toDouble();
        _routeSeconds = metrics.durationSeconds.toDouble();
        _routeEstimated = true;
        _traveledDistance.value = 0;
      });
      if (_routeAnimationPending && _routeIntroComplete) {
        _startRouteLineAnimation();
      }
    } finally {
      if (identical(_routeHttpClient, client)) _routeHttpClient = null;
      client.close();
    }
  }

  Future<void> _saveOsrmEstimate(
    double distanceKm,
    double durationSeconds,
    int requestId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (requestId != _routeRequestId ||
        prefs.getString('active_trip_id') != _loadedTripId)
      return;
    await prefs.setDouble('route_osrm_distance_km', distanceKm);
    await prefs.setInt('route_osrm_duration_seconds', durationSeconds.round());
    await prefs.setInt(
      'active_route_duration_minutes',
      (durationSeconds / 60).round(),
    );
    await prefs.setDouble('active_route_distance_km', distanceKm);
  }

  Future<void> _startLocationTracking({bool requestPermission = false}) async {
    if (_isStartingLocationTracking || !mounted) return;
    _isStartingLocationTracking = true;
    try {
      var permission = await Geolocator.checkPermission();
      if (!mounted) return;
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      final permissionGranted =
          permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always;
      if (!permissionGranted) {
        _positionSubscription?.cancel();
        _positionSubscription = null;
        _isTrackingLocation = false;
        _speedStaleTimer?.cancel();
        _speedDisplay.value = const _SpeedDisplay();
        return;
      }
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return;
      if (!serviceEnabled) {
        _positionSubscription?.cancel();
        _positionSubscription = null;
        _isTrackingLocation = false;
        _speedStaleTimer?.cancel();
        _speedDisplay.value = const _SpeedDisplay();
        return;
      }
      if (!mounted || _isTrackingLocation) return;

      final LocationSettings settings;
      if (defaultTargetPlatform == TargetPlatform.android) {
        settings = AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
          intervalDuration: const Duration(milliseconds: 500),
          forceLocationManager: true,
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        settings = AppleSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
          activityType: ActivityType.automotiveNavigation,
        );
      } else {
        settings = const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 0,
        );
      }

      _positionSubscription =
          Geolocator.getPositionStream(locationSettings: settings).listen(
            _onPositionUpdate,
            onError: (Object error, StackTrace stackTrace) {
              _isTrackingLocation = false;
              _positionSubscription?.cancel();
              _positionSubscription = null;
              _speedStaleTimer?.cancel();
              if (kDebugMode) {
                debugPrint('Route map location stream error: $error');
              }
              if (mounted) _speedDisplay.value = const _SpeedDisplay();
            },
          );
      _isTrackingLocation = true;
      _speedDisplay.value = const _SpeedDisplay(speedKmh: 0);
      _armSpeedTimeout();
    } catch (_) {
      _isTrackingLocation = false;
      _positionSubscription?.cancel();
      _positionSubscription = null;
      if (mounted) _speedDisplay.value = const _SpeedDisplay(speedKmh: 0);
    } finally {
      _isStartingLocationTracking = false;
    }
  }

  void _armSpeedTimeout() {
    _speedStaleTimer?.cancel();
    _speedStaleTimer = Timer(const Duration(seconds: 10), () {
      if (!mounted) return;
      _speedDisplay.value = const _SpeedDisplay(speedKmh: 0);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_startLocationTracking());
  }

  void _onPositionUpdate(Position position) {
    if (!mounted) return;

    final previous = _previousGoodPosition;
    var speedKmh = position.speed.isFinite && position.speed >= 0
        ? position.speed * 3.6
        : 0.0;
    if (position.speed == 0 && previous != null) {
      final elapsedSeconds =
          position.timestamp.difference(previous.timestamp).inMilliseconds /
          1000;
      if (elapsedSeconds > 0) {
        final distanceSpeedKmh =
            Geolocator.distanceBetween(
              previous.latitude,
              previous.longitude,
              position.latitude,
              position.longitude,
            ) /
            elapsedSeconds *
            3.6;
        if (distanceSpeedKmh > 3) speedKmh = distanceSpeedKmh;
      }
    }
    final displayedSpeed = speedKmh < 1.5 ? 0 : speedKmh;

    _speedDisplay.value = _SpeedDisplay(speedKmh: displayedSpeed.round());
    _armSpeedTimeout();
    _previousGoodPosition = position;
    if (_tripStarted) {
      final point = LatLng(position.latitude, position.longitude);
      // Before the car moves its marker, which redraws the line.
      _progressOnRoute?.update(point, accuracy: position.accuracy);
      final previousPoint = _carPosition.value;
      if (previousPoint != null) {
        _traveledDistance.value += const Distance().as(
          LengthUnit.Kilometer,
          previousPoint,
          point,
        );
      }
      _carPosition.value = point;
    }
  }

  Widget _buildSpeedIndicator() => ValueListenableBuilder<_SpeedDisplay>(
    valueListenable: _speedDisplay,
    builder: (context, display, _) {
      final speedText = display.speedKmh?.toString() ?? '--';
      const primary = Color(0xFF0066FF);
      return Container(
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: dkBg(Colors.white),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: dkBg(primary.withOpacity(0.12)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.speed_rounded, size: 18, color: dkFg(primary)),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Суръат'),
                    style: TextStyle(
                      fontSize: 10,
                      color: dkFg(Colors.black54),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            speedText,
                            style: TextStyle(
                              fontSize: 23,
                              color: dkFg(Colors.black87),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        tr('км/ч'),
                        style: TextStyle(
                          fontSize: 12,
                          color: dkFg(Colors.black54),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusCheckTimer?.cancel();
    _speedStaleTimer?.cancel();
    _cancelRouteRequest();
    _routeIntroGeneration++;
    _cameraAnimationController.stop(canceled: true);
    _positionSubscription?.cancel();
    _carPosition.dispose();
    _traveledDistance.dispose();
    _speedDisplay.dispose();
    _searchController.dispose();
    _cameraAnimationController.dispose();
    _routeDrawController.dispose();
    super.dispose();
  }

  /// After "Оғози сафар": frame A+B on screen, then zoom in on A once the
  /// the route introduction is ready to begin.
  Future<void> _checkPendingRouteFocus() async {
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getBool('route_fit_pending') ?? false;
    if (!pending || !mounted || _routeIntroPlaying) return;
    final from = _routeStart;
    final to = _routeEnd;
    if (from == null || to == null || !mounted) return;
    _routeIntroPlaying = true;
    await prefs.setBool('route_fit_pending', false);
    unawaited(_playRouteIntroduction(from, to));
  }

  Future<void> _playRouteIntroduction(LatLng a, LatLng b) async {
    final generation = ++_routeIntroGeneration;
    _routeAnimationPending = true;
    _routeIntroComplete = false;
    _animateRouteLine = true;
    _routeDrawController.stop();
    _routeDrawController.value = 0;
    await _animateCamera(
      _mapController.camera.center,
      a,
      _zoom,
      15,
      duration: _cameraFocusDuration,
    );
    if (!mounted || generation != _routeIntroGeneration) return;
    await Future<void>.delayed(_cameraPauseDuration);
    if (!mounted || generation != _routeIntroGeneration) return;
    final halfKm = const Distance().as(LengthUnit.Kilometer, a, b) / 2;
    final fitZoom = halfKm <= 8
        ? 14.0
        : halfKm <= 20
        ? 12.0
        : halfKm <= 45
        ? 10.0
        : halfKm <= 110
        ? 8.0
        : 6.0;
    // Up to the height of the whole route and down again. At street level the
    // tiles between two cities could never load in time.
    await _animateCamera(
      a,
      b,
      15,
      15,
      duration: _cameraMoveDuration,
      rise: 15 - fitZoom,
    );
    if (!mounted || generation != _routeIntroGeneration) return;
    await Future<void>.delayed(_cameraPauseDuration);
    if (!mounted || generation != _routeIntroGeneration) return;

    final center = LatLng(
      (a.latitude + b.latitude) / 2,
      (a.longitude + b.longitude) / 2,
    );
    await _animateCamera(b, center, 15, fitZoom, duration: _cameraMoveDuration);
    if (mounted && generation == _routeIntroGeneration) {
      _routeIntroComplete = true;
      _startRouteLineAnimation();
      _routeIntroPlaying = false;
    }
  }

  Future<void> _animateCamera(
    LatLng from,
    LatLng to,
    double fromZoom,
    double toZoom, {
    Duration duration = _cameraMoveDuration,
    double rise = 0,
  }) async {
    final controller = _cameraAnimationController;
    controller.duration = duration;
    controller.reset();
    void moveCamera() {
      final t = Curves.easeInOutCubic.transform(controller.value);
      final center = LatLng(
        from.latitude + (to.latitude - from.latitude) * t,
        from.longitude + (to.longitude - from.longitude) * t,
      );
      _zoom = fromZoom + (toZoom - fromZoom) * t - rise * sin(pi * t);
      _mapController.move(center, _zoom);
    }

    controller.addListener(moveCamera);
    try {
      await controller.forward().orCancel;
    } on TickerCanceled {
      return;
    } finally {
      controller.removeListener(moveCamera);
    }
  }

  void _startRouteLineAnimation() {
    if (_routePoints.length < 2) return;
    _routeAnimationPending = false;
    _routeDrawController.forward(from: 0);
  }

  /// Starts over whenever another route is shown.
  RouteProgress? get _progressOnRoute {
    if (_routePoints.length < 2) return null;
    if (!identical(_routeProgress?.route, _routePoints)) {
      _routeProgress = RouteProgress(_routePoints);
    }
    return _routeProgress;
  }

  List<LatLng> get _visibleRoutePoints {
    if (_routePoints.length < 2) return _routePoints;
    final ahead = _progressOnRoute!.remaining;
    if (!_animateRouteLine) return ahead;
    final progress = _routeDrawController.value;
    if (progress >= 1) return ahead;
    final segments = _routePoints.length - 1;
    final visibleSegments = (progress * segments).floor();
    final points = _routePoints.take(visibleSegments + 1).toList();
    final nextIndex = visibleSegments + 1;
    if (nextIndex < _routePoints.length) {
      final current = _routePoints[visibleSegments];
      final next = _routePoints[nextIndex];
      final fraction = progress * segments - visibleSegments;
      points.add(
        LatLng(
          current.latitude + (next.latitude - current.latitude) * fraction,
          current.longitude + (next.longitude - current.longitude) * fraction,
        ),
      );
    }
    return points;
  }

  /// Picks a zoom that keeps both cities visible while getting as close as
  /// possible (the route never disappears from the edges of the map).
  void _fitRouteBounds(LatLng a, LatLng b) {
    final halfKm = const Distance().as(LengthUnit.Kilometer, a, b) / 2;
    final double zoom = halfKm <= 8
        ? 14
        : halfKm <= 20
        ? 12
        : halfKm <= 45
        ? 10
        : halfKm <= 110
        ? 8
        : 6;
    _zoom = zoom;
    _mapController.move(
      LatLng((a.latitude + b.latitude) / 2, (a.longitude + b.longitude) / 2),
      _zoom,
    );
  }

  /// Zooms the camera right onto the start city (marker A).
  void _focusOnStart(LatLng start) {
    _zoom = 15;
    _mapController.move(start, 15);
  }

  void _changeZoom(double difference) {
    _zoom = (_zoom + difference).clamp(3, 18).toDouble();
    _mapController.move(_mapController.camera.center, _zoom);
  }

  void _goToInitialLocation() {
    _zoom = 13;
    setState(() => _selectedLocation = _initialLocation);
    _mapController.move(_initialLocation, _zoom);
  }

  Future<void> _searchPlace([String? value]) async {
    final query = (value ?? _searchController.text).trim();
    if (query.isEmpty) return;

    setState(() {
      _isSearching = true;
      _searchError = null;
      _searchResults = [];
    });

    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'jsonv2',
        'limit': '5',
        'countrycodes': 'tj',
        'q': query,
      });
      final response = await http.get(
        uri,
        headers: const {
          'User-Agent': 'InterTaxi/1.0 (com.intertaxi.app)',
          'Accept-Language': 'tg,ru;q=0.9,en;q=0.8',
        },
      );

      if (response.statusCode != 200) {
        throw Exception(tr('Ҷустуҷӯ дастнорас аст'));
      }

      final places = (jsonDecode(response.body) as List)
          .map(
            (item) => _PlaceSearchResult.fromJson(item as Map<String, dynamic>),
          )
          .where((item) => item.location != null)
          .toList();

      if (!mounted) return;
      setState(() => _searchResults = places);
    } catch (_) {
      if (!mounted) return;
      setState(() => _searchError = tr('Ҷой ёфт нашуд. Аз нав кӯшиш кунед.'));
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _selectSearchResult(_PlaceSearchResult result) {
    final location = result.location!;
    _searchController.text = result.name;
    FocusScope.of(context).unfocus();
    setState(() {
      _selectedLocation = location;
      _searchResults = [];
    });
    _zoom = 15;
    _mapController.move(location, _zoom);
  }

  @override
  Widget build(BuildContext context) {
    if (kDebugMode) debugPrint('driver map build'); // TEMP DEBUG
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            backgroundColor: dkBg(Color(0xFFE8ECF1)),
            initialCenter: _initialLocation,
            initialZoom: 13,
            maxZoom: 18,
            minZoom: 3,
            onTap: (_, point) => setState(() => _selectedLocation = point),
          ),
          children: [
            const MapTiles(),
            if (_routePoints.isNotEmpty)
              AnimatedBuilder(
                animation: Listenable.merge([
                  _routeDrawController,
                  _carPosition,
                ]),
                builder: (context, _) {
                  final visiblePoints = _visibleRoutePoints;
                  if (visiblePoints.length < 2)
                    return const SizedBox.shrink();
                  return PolylineLayer(
                    polylines: [
                      Polyline(
                        points: visiblePoints,
                        color: const Color(0xFF0066FF),
                        strokeWidth: 6,
                        borderColor: dkLine(Colors.white),
                        borderStrokeWidth: 2,
                      ),
                    ],
                  );
                },
              ),
            ValueListenableBuilder<LatLng?>(
              valueListenable: _carPosition,
              builder: (context, carPosition, _) => MarkerLayer(
                markers: _routeStart != null && _routeEnd != null
                    ? [
                        _routeMarker(_routeStart!, Colors.green, tr('А')),
                        _routeMarker(_routeEnd!, Colors.red, tr('Б')),
                        if (carPosition != null)
                          Marker(
                            point: carPosition,
                            width: 48,
                            height: 48,
                            child: Container(
                              decoration: BoxDecoration(
                                color: dkBg(Color(0xFF0066FF)),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: dkEdge(Colors.white),
                                  width: 3,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black38,
                                    blurRadius: 5,
                                  ),
                                ],
                              ),
                              child: Icon(
                                AppIcons.local_taxi_rounded,
                                size: 28,
                                color: dkOn(Colors.white),
                              ),
                            ),
                          ),
                      ]
                    : [
                        Marker(
                          point: _selectedLocation,
                          width: 54,
                          height: 54,
                          child: Icon(
                            AppIcons.location_on_rounded,
                            size: 54,
                            color: dkFg(Color(0xFF0066FF)),
                            shadows: [
                              Shadow(color: Colors.black38, blurRadius: 5),
                            ],
                          ),
                        ),
                      ],
              ),
            ),
            const MapCredit(),
          ],
        ),
        // On top of the map itself; the panels below stay clear of it.
        const Positioned.fill(child: SnowLayer()),
        Positioned(top: 18, right: 16, child: _buildSpeedIndicator()),
        if (_routeStartName != null && _routeEndName != null)
          const Positioned(top: 18, left: 16, child: SosButton(compact: true)),
        if (_searchResults.isNotEmpty || _searchError != null)
          Positioned(
            top: 82,
            left: 16,
            right: 16,
            child: Material(
              color: dkBg(Colors.white),
              borderRadius: BorderRadius.circular(14),
              elevation: 5,
              child: _searchError != null
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _searchError!,
                        style: TextStyle(color: dkFg(Colors.redAccent)),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: _searchResults.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final result = _searchResults[index];
                        return ListTile(
                          leading: Icon(
                            AppIcons.location_on_outlined,
                            color: dkFg(Color(0xFF0066FF)),
                          ),
                          title: Text(
                            result.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _selectSearchResult(result),
                        );
                      },
                    ),
            ),
          ),

        // Combined route, duration, and trip-progress panel.
        if (_routeStartName != null && _routeEndName != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 0,
            child: SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 76 + 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 480,
                    maxHeight: MediaQuery.sizeOf(context).height * 0.6,
                  ),
                  child: SingleChildScrollView(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: dkBg(Colors.white),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: const [
                          BoxShadow(color: Colors.black26, blurRadius: 8),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_routeStartName != null && _routeEndName != null)
                            Row(
                              children: [
                                Icon(
                                  AppIcons.trip_origin,
                                  size: 16,
                                  color: dkFg(Colors.green),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    tr(_routeStartName!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 5),
                                  child: Icon(
                                    AppIcons.arrow_forward_rounded,
                                    size: 16,
                                  ),
                                ),
                                Icon(
                                  AppIcons.location_on_rounded,
                                  size: 17,
                                  color: dkFg(Colors.red),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    tr(_routeEndName!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          if (_routeStart == null || _routeEnd == null)
                            Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                tr('Координатаи ин макон ҳанӯз илова нашудааст'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          if (_routeDistance != null && _routeDuration != null)
                            Padding(
                              padding: EdgeInsets.only(
                                top: _routeStartName != null ? 10 : 0,
                              ),
                              child: Row(
                                children: [
                                  // Distance
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: dkBg(const Color(
                                              0xFF0066FF,
                                            ).withValues(alpha: 0.1)),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            AppIcons.straighten_rounded,
                                            size: 20,
                                            color: dkFg(Color(0xFF0066FF)),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr('Масофа'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: dkFgN(Colors.grey[600]),
                                                ),
                                              ),
                                              Text(
                                                _routeDistance!,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                  color: dkFg(Colors.black87),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Divider
                                  Container(
                                    width: 1,
                                    height: 32,
                                    color: dkBgN(Colors.grey[300]),
                                  ),
                                  const SizedBox(width: 12),
                                  // Duration
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: dkBg(Colors.blue.withValues(
                                              alpha: 0.1,
                                            )),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            AppIcons.access_time_rounded,
                                            size: 20,
                                            color: dkFg(Colors.blue),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr('Вақт'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: dkFgN(Colors.grey[600]),
                                                ),
                                              ),
                                              Text(
                                                _compactRouteDuration(
                                                  _routeDuration!,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                  color: dkFg(Colors.black87),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (_tripStarted)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: SizedBox(
                                width: double.infinity,
                                height: 42,
                                child: ElevatedButton.icon(
                                  onPressed: widget.onEndTripRequested,
                                  icon: const Icon(
                                    AppIcons.stop_circle_outlined,
                                  ),
                                  label: Text(
                                    tr('Анҷоми сафар'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Marker _routeMarker(LatLng point, Color color, String label) {
    return Marker(
      point: point,
      width: 42,
      height: 42,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: dkBg(color),
          shape: BoxShape.circle,
          border: Border.all(color: dkLine(Colors.white), width: 3),
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 5)],
        ),
        child: Text(
          label,
          style: TextStyle(
            color: dkOn(Colors.white),
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _PlaceSearchResult {
  final String name;
  final LatLng? location;

  const _PlaceSearchResult({required this.name, required this.location});

  factory _PlaceSearchResult.fromJson(Map<String, dynamic> json) {
    return _PlaceSearchResult(
      name: json['display_name'] as String? ?? tr('Ҷойи номаълум'),
      location:
          double.tryParse(json['lat']?.toString() ?? '') != null &&
              double.tryParse(json['lon']?.toString() ?? '') != null
          ? LatLng(
              double.parse(json['lat'].toString()),
              double.parse(json['lon'].toString()),
            )
          : null,
    );
  }
}

class _MapControlButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;

  const _MapControlButton({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: dkBg(Colors.white),
      borderRadius: BorderRadius.circular(12),
      elevation: 4,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: dkFg(Color(0xFF0066FF))),
        ),
      ),
    );
  }
}

class _DriverStat {
  final IconData icon;
  final String label;
  final String value;

  const _DriverStat({
    required this.icon,
    required this.label,
    required this.value,
  });
}

class _DriverVehicleInfoPage extends StatefulWidget {
  final Map<String, String> data;
  final Future<void> Function() onEdit;
  final Future<Map<String, String>> Function() loadData;
  final Widget Function(VoidCallback refreshPage) photosCardBuilder;

  const _DriverVehicleInfoPage({
    required this.data,
    required this.onEdit,
    required this.loadData,
    required this.photosCardBuilder,
  });

  @override
  State<_DriverVehicleInfoPage> createState() => _DriverVehicleInfoPageState();
}

class _DriverVehicleInfoPageState extends State<_DriverVehicleInfoPage> {
  late Map<String, String> _data;

  @override
  void initState() {
    super.initState();
    _data = widget.data;
  }

  Future<void> _editVehicle() async {
    await widget.onEdit();
    final data = await widget.loadData();
    if (mounted) setState(() => _data = data);
  }

  @override
  Widget build(BuildContext context) {
    final brand = _data['car_brand'] == '—' ? '' : _data['car_brand'] ?? '';
    final details = [
      (
        tr('Модели мошин'),
        _data['car_model'] ?? '—',
        Icons.directions_car_filled_rounded,
      ),
      (
        tr('Рақами давлатӣ'),
        _data['plate_number'] ?? '—',
        AppIcons.confirmation_number_rounded,
      ),
      (tr('Ранги мошин'), tr(_data['car_color'] ?? '—'), AppIcons.palette_rounded),
    ];

    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: _sectionTitlePill(Text(tr('Маълумоти мошин'))),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(dkAsset('assets/background all.png'), fit: BoxFit.cover),
          const Positioned.fill(child: SnowLayer()),
          ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + kToolbarHeight + 20,
              20,
              20,
            ),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: dkBg(Colors.white),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: dkEdge(Color(0xFFE7ECF3))),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 58,
                      height: 58,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: dkBg(Color(0xFFEAF2FF)),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: _BrandMark(brand: brand),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tr('Маркаи мошин'),
                            style: TextStyle(
                              fontSize: 12,
                              color: dkFgN(Colors.grey[600]),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            brand.isNotEmpty ? brand : tr('Интихоб нашудааст'),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: dkFg(Color(0xFF1D2735)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: dkBg(Colors.white),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: dkEdge(Color(0xFFE7ECF3))),
                ),
                child: Column(
                  children: [
                    for (var index = 0; index < details.length; index++) ...[
                      if (index > 0)
                        Divider(height: 22, color: dkLine(Color(0xFFEFF2F7))),
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: dkBg(Color(0xFFEAF2FF)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              details[index].$3,
                              color: dkFg(Color(0xFF0066FF)),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  details[index].$1,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: dkFgN(Colors.grey[600]),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  details[index].$2,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: dkFg(Color(0xFF1D2735)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _editVehicle,
                  icon: const Icon(AppIcons.edit_rounded, size: 18),
                  label: Text(tr('Таҳрир кардан')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: dkFg(Color(0xFF0066FF)),
                    side: BorderSide(color: Color(0xFF0066FF)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              widget.photosCardBuilder(() => setState(() {})),
            ],
          ),
        ],
      ),
    );
  }
}

class _DriverProfileEditPage extends StatefulWidget {
  final Map<String, String> initialData;

  const _DriverProfileEditPage({required this.initialData});

  @override
  State<_DriverProfileEditPage> createState() => _DriverProfileEditPageState();
}

class _DriverProfileEditPageState extends State<_DriverProfileEditPage> {
  late final TextEditingController _phoneController;
  late final TextEditingController _modelController;
  late final TextEditingController _plateController;
  late String _brand;
  late String _color;

  @override
  void initState() {
    super.initState();
    _phoneController = TextEditingController(
      text: widget.initialData['phone'] ?? '',
    );
    _modelController = TextEditingController(
      text: widget.initialData['car_model'] ?? '',
    );
    _plateController = TextEditingController(
      text: widget.initialData['plate_number'] ?? '',
    );
    _brand = widget.initialData['car_brand'] ?? '';
    _color = widget.initialData['car_color'] ?? '';
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _modelController.dispose();
    _plateController.dispose();
    super.dispose();
  }

  Future<void> _selectBrand() async {
    final result = await AppRoute.push<String>(
      context,
      CarBrandSelectionScreen(
        brands: supportedCarBrands,
        selectedBrand: _brand.isEmpty ? null : _brand,
      ),
    );
    if (result != null && mounted) setState(() => _brand = result);
  }

  Future<void> _selectColor() async {
    final result = await AppRoute.push<String>(
      context,
      CarColorSelectionScreen(
        colors: [
          'Сафед',
          'Сиёҳ',
          'Нуқрагӣ',
          'Металлик',
          'Кабуд',
          'Зард',
          'Сабз',
          'Сурх',
        ],
        selectedColor: _color.isEmpty ? null : _color,
      ),
    );
    if (result != null && mounted) setState(() => _color = result);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final phone = _phoneController.text.trim();
    if (phone.isNotEmpty) await prefs.setString('user_phone', phone);
    if (_brand.isNotEmpty) await prefs.setString('driver_car_brand', _brand);
    await prefs.setString('driver_car_model', _modelController.text.trim());
    await prefs.setString('driver_car_color', _color);
    await prefs.setString('driver_plate_number', _plateController.text.trim());
    if (mounted) Navigator.pop(context, true);
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, color: dkFg(Color(0xFF3978D4))),
    filled: true,
    fillColor: dkBg(Color(0xFFF8FAFF)),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: dkLine(Color(0xFFE3EAF4))),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: dkLine(Color(0xFFE3EAF4))),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: _sectionTitlePill(Text(tr('Таҳрири маълумоти мошин'))),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(dkAsset('assets/background all.png'), fit: BoxFit.cover),
          const Positioned.fill(child: SnowLayer()),
          ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
              20,
              28,
            ),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: dkBg(Colors.white),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: dkEdge(Color(0xFFE7ECF3))),
                  boxShadow: [
                    BoxShadow(
                      color: dkShadow(Color(0x0A173B73)),
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Маълумоти шахсӣ'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: _decoration(
                        tr('Рақами телефон'),
                        AppIcons.phone_rounded,
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      tr('Маълумоти мошин'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    InkWell(
                      onTap: _selectBrand,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: dkPopup(Color(0xFFF8FAFF)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: dkEdge(Color(0xFFE3EAF4))),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 38,
                              height: 38,
                              child: _BrandMark(brand: _brand),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _brand.isEmpty ? tr('Маркаи мошин') : _brand,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: dkFgN(_brand.isEmpty
                                      ? Colors.grey[600]
                                      : const Color(0xFF1D2735)),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Icon(
                              AppIcons.chevron_right_rounded,
                              color: dkFg(Color(0xFF9AA5B5)),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _modelController,
                      decoration: _decoration(
                        tr('Модели мошин'),
                        Icons.directions_car_filled_rounded,
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: _selectColor,
                      borderRadius: BorderRadius.circular(14),
                      child: InputDecorator(
                        decoration: _decoration(
                          tr('Ранги мошин'),
                          AppIcons.palette_rounded,
                        ),
                        child: Text(
                          _color.isEmpty ? tr('Интихоби ранг') : tr(_color),
                          style: TextStyle(color: dkFg(Color(0xFF1D2735))),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _plateController,
                      decoration: _decoration(
                        tr('Рақами давлатӣ'),
                        AppIcons.confirmation_number_rounded,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _save,
                  icon: const Icon(AppIcons.check_rounded),
                  label: Text(tr('Сабт кардан')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dkBg(Color(0xFF1769E0)),
                    foregroundColor: dkOn(Colors.white),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DriverPersonalInfoEditPage extends StatefulWidget {
  final Map<String, String> initialData;

  const _DriverPersonalInfoEditPage({required this.initialData});

  @override
  State<_DriverPersonalInfoEditPage> createState() =>
      _DriverPersonalInfoEditPageState();
}

class _DriverPersonalInfoEditPageState
    extends State<_DriverPersonalInfoEditPage> {
  late final TextEditingController _firstNameController;
  late final TextEditingController _lastNameController;
  late final TextEditingController _birthYearController;
  late final TextEditingController _phoneController;

  @override
  void initState() {
    super.initState();
    _firstNameController = TextEditingController(
      text: widget.initialData['first_name'] ?? '',
    );
    _lastNameController = TextEditingController(
      text: widget.initialData['last_name'] ?? '',
    );
    _birthYearController = TextEditingController(
      text: widget.initialData['birth_year'] ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.initialData['phone'] ?? '',
    );
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _birthYearController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    await prefs.setString('user_first_name', firstName);
    await prefs.setString('user_last_name', lastName);
    await prefs.setString(
      'user_name',
      [firstName, lastName].where((part) => part.isNotEmpty).join(' '),
    );
    await prefs.setString('user_birth_year', _birthYearController.text.trim());
    await prefs.setString('user_phone', _phoneController.text.trim());
    if (mounted) Navigator.pop(context, true);
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, color: dkFg(Color(0xFF3978D4))),
    filled: true,
    fillColor: dkBg(Color(0xFFF8FAFF)),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: dkLine(Color(0xFFE3EAF4))),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: dkLine(Color(0xFFE3EAF4))),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: _sectionTitlePill(Text(tr('Маълумоти ронанда'))),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(dkAsset('assets/background all.png'), fit: BoxFit.cover),
          const Positioned.fill(child: SnowLayer()),
          ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
              20,
              28,
            ),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: dkBg(Colors.white),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: dkEdge(Color(0xFFE7ECF3))),
                  boxShadow: [
                    BoxShadow(
                      color: dkShadow(Color(0x0A173B73)),
                      blurRadius: 18,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _firstNameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: _decoration(tr('Ном'), AppIcons.person_rounded),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _lastNameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: _decoration(tr('Насаб'), AppIcons.person_rounded),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _birthYearController,
                      keyboardType: TextInputType.number,
                      decoration: _decoration(
                        tr('Соли таваллуд'),
                        AppIcons.cake_rounded,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: _decoration(
                        tr('Рақами телефон'),
                        AppIcons.phone_rounded,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _save,
                  icon: const Icon(AppIcons.check_rounded),
                  label: Text(tr('Сабт кардан')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: dkBg(Color(0xFF1769E0)),
                    foregroundColor: dkOn(Colors.white),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProfileRatingBadge extends StatelessWidget {
  final double rating;

  const _ProfileRatingBadge({required this.rating});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: dkBg(Colors.white.withValues(alpha: 0.16)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: dkEdge(Colors.white.withValues(alpha: 0.28))),
      ),
      child: Row(
        children: [
          Icon(AppIcons.star_rounded, color: dkFg(Color(0xFFFFD166)), size: 19),
          const SizedBox(width: 4),
          Text(
            rating == 0 ? '—' : rating.toStringAsFixed(1),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: dkFg(Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverAboutSheet extends StatelessWidget {
  const _DriverAboutSheet();

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.82,
      ),
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      decoration: BoxDecoration(
        color: dkPopup(Colors.white),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: dkBg(Color(0xFFD5DCE7)),
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
            ),
            const SizedBox(height: 20),
            ClipOval(
              child: Image.asset(
                'assets/icon.png',
                width: 82,
                height: 82,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: dkBg(Color(0xFFEAF2FF)),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'v1.0.0',
                style: TextStyle(
                  color: dkFg(Color(0xFF1565C0)),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              tr('InterTaxi — Барномаи муосири такси ва сафарҳои байнишаҳрӣ дар Тоҷикистон.'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: dkFg(Color(0xFF1D2735)),
                fontSize: 15,
                height: 1.45,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 18),
            _AboutFeature(
              icon: AppIcons.route_rounded,
              text: tr('Эълон ва идоракунии сафарҳои байнишаҳрӣ'),
            ),
            _AboutFeature(
              icon: AppIcons.map_rounded,
              text: tr('Харитаи зинда ва масири воқеии роҳ'),
            ),
            _AboutFeature(
              icon: AppIcons.people_alt_rounded,
              text: tr('Пайвасти мустақими ронанда ва мусофир'),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: dkFg(Color(0xFF1565C0)),
                  side: BorderSide(color: dkLine(Color(0xFF1565C0))),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(tr('Пӯшидан')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AboutFeature extends StatelessWidget {
  final IconData icon;
  final String text;

  const _AboutFeature({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: dkBg(Color(0xFFEAF2FF)),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: dkFg(Color(0xFF1565C0)), size: 19),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: dkFg(Color(0xFF4F5D6F)),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverRideHistorySheet extends StatefulWidget {
  final ValueChanged<Order> onRepeat;

  const _DriverRideHistorySheet({required this.onRepeat});

  @override
  State<_DriverRideHistorySheet> createState() =>
      _DriverRideHistorySheetState();
}

class _DriverRideHistorySheetState extends State<_DriverRideHistorySheet> {
  late Future<List<Order>> _historyFuture;

  @override
  void initState() {
    super.initState();
    _historyFuture = _loadDriverHistory();
  }

  Future<List<Order>> _loadDriverHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('driver_trip_history');
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .whereType<Map<String, dynamic>>()
          .map(Order.fromJson)
          .toList()
          .reversed
          .toList();
    } catch (_) {
      return [];
    }
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _historyFuture = _loadDriverHistory());
  }

  String _historySummary(Order order) {
    if (order.completedAmount == null) {
      return tr('{price} • {seats} ҷой', {'price': order.price, 'seats': order.seats});
    }
    final completedAt = DateTime.tryParse(order.completedAt ?? '')?.toLocal();
    final date = completedAt == null
        ? ''
        : '${completedAt.day.toString().padLeft(2, '0')}.'
              '${completedAt.month.toString().padLeft(2, '0')}.${completedAt.year} '
              '${completedAt.hour.toString().padLeft(2, '0')}:'
              '${completedAt.minute.toString().padLeft(2, '0')}';
    return tr('{completedAmount} сомонӣ • {v} ҷой × {price} • {date}', {'completedAmount': order.completedAmount, 'v': order.completedSeats ?? 0, 'price': order.price, 'date': date});
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Таърихи сафарҳо тоза карда шавад?')),
        content: Text(tr('Таърихи захирашуда аз ин телефон нест мешавад.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Бекор кардан')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await deleteAllDriverTripHistory();
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.78,
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: BoxDecoration(
        color: dkPopup(Color(0xFFF8F9FA)),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: dkBg(Color(0xFFD5DCE7)),
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Таърихи сафарҳо'),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: dkFg(Color(0xFF172235)),
                  ),
                ),
              ),
              FutureBuilder<List<Order>>(
                future: _historyFuture,
                builder: (context, snapshot) =>
                    snapshot.data?.isNotEmpty == true
                    ? IconButton(
                        onPressed: _clearHistory,
                        tooltip: tr('Тоза кардани таърих'),
                        icon: Icon(
                          AppIcons.delete_outline_rounded,
                          color: dkFg(Colors.red),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.58,
            child: FutureBuilder<List<Order>>(
              future: _historyFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final orders = snapshot.data ?? const <Order>[];
                if (orders.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          AppIcons.route_rounded,
                          size: 52,
                          color: dkFgN(Colors.grey[350]),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          tr('Ҳанӯз сафар сабт нашудааст'),
                          style: TextStyle(color: dkFgN(Colors.grey[600])),
                        ),
                      ],
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: orders.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final order = orders[index];
                    return Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: dkBg(Colors.white),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: dkEdge(Color(0xFFE5EAF1))),
                        boxShadow: [
                          BoxShadow(
                            color: dkShadow(Color(0x0A173B73)),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: dkBg(Color(0xFFEAF2FF)),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              AppIcons.route_rounded,
                              color: dkFg(Color(0xFF1565C0)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr(order.fromLocation),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: dkFg(Color(0xFF1D2735)),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tr(order.toLocation),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: dkFg(Color(0xFF1D2735)),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _historySummary(order),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: dkFgN(Colors.grey[600]),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => widget.onRepeat(order),
                            tooltip: tr('Такрори сафар'),
                            icon: Icon(
                              AppIcons.refresh_rounded,
                              color: dkFg(Color(0xFF1565C0)),
                              size: 20,
                            ),
                          ),
                          IconButton(
                            onPressed: () async {
                              await deleteDriverTripHistory(order.id);
                              _reload();
                            },
                            tooltip: tr('Нест кардани сафар'),
                            icon: Icon(
                              AppIcons.delete_outline_rounded,
                              color: dkFg(Colors.red),
                              size: 19,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _resetProfileAndRestart(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Аз нав оғоз кунед?')),
        content: Text(
          tr('Ҳамаи маълумот нест мешавад ва бояд аз нав ворид шавед'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Бекор кардан')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('Ҳамаро нест кардан')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    await _resetInAppState();

    if (!context.mounted) return;

    _driverVerificationGateOpen = false;
    _startupNavigationCommitted = false;
    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil<void>(
      MaterialPageRoute<void>(builder: (_) => const SplashScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(
          tr('Танзимот'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: dkFg(AppColors.textPrimary),
          ),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        foregroundColor: dkFg(Colors.black87),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(dkAsset('assets/background.png'), fit: BoxFit.cover),
          const Positioned.fill(child: SnowLayer()),
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
              20,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SettingsEntrance(
                  order: 0,
                  child: NeonFrame(radius: 28, child: _SettingsHero()),
                ),
                const SizedBox(height: 24),
                SettingsEntrance(
                  order: 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsLabel(tr('Забони барнома')),
                      const NeonFrame(radius: 28, child: LanguageSelector()),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                const SettingsEntrance(
                  order: 2,
                  child: NeonFrame(
                    radius: 24,
                    child: SettingsCard(
                      children: [SnowSwitch(), ThemeSwitch()],
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                SettingsEntrance(
                  order: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: dkPrimaryGradient,
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: dkShadow(const Color(0x550066FF)),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: ElevatedButton.icon(
                      onPressed: () => _resetProfileAndRestart(context),
                      icon: const Icon(AppIcons.restart_alt_rounded),
                      label: Text(tr('Аз нав оғоз кардан')),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        foregroundColor: dkOn(Colors.white),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                const SettingsEntrance(
                  order: 4,
                  child: NeonFrame(
                    radius: 24,
                    child: SettingsCard(children: [PrivacyPolicyTile(), DeleteAccountTile()]),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The blue card at the top of the settings screen.
class _SettingsHero extends StatelessWidget {
  const _SettingsHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            dkCard(const Color(0xFF0047B3)),
            dkCard(const Color(0xFF0066FF)),
            dkCard(const Color(0xFF3385FF)),
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: dkShadow(const Color(0x550066FF)),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -18,
            top: -22,
            child: Icon(
              LucideIcons.snowflake,
              size: 120,
              color: Colors.white.withValues(alpha: 0.12),
            ),
          ),
          SettingsEntrance(order: 5, child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                  ),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: -0.5, end: 0),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutBack,
                    builder: (context, turns, child) =>
                        Transform.rotate(angle: turns * 2 * pi, child: child),
                    child: const Icon(
                      LucideIcons.settings,
                      size: 30,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'InterTaxi',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'v1.0.0',
                        style: TextStyle(fontSize: 13, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }
}

class _DriverRegistrationScreenState extends State<DriverRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _carModelController = TextEditingController();
  final _licensePlateController = TextEditingController();
  String? _selectedCarBrand;
  bool _isLoading = false;
  bool _submitButtonPressed = false;

  @override
  void initState() {
    super.initState();
    _loadSavedCarDetails();
    _carModelController.addListener(_saveCarDraft);
    _licensePlateController.addListener(_saveCarDraft);
  }

  void _saveCarDraft() {
    SharedPreferences.getInstance().then((prefs) async {
      await prefs.setString('driver_car_model', _carModelController.text);
      await prefs.setString(
        'driver_plate_number',
        _licensePlateController.text,
      );
    });
  }

  Future<void> _loadSavedCarDetails() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _selectedCarBrand = prefs.getString('driver_car_brand');
      _carModelController.text = prefs.getString('driver_car_model') ?? '';
      _licensePlateController.text =
          prefs.getString('driver_plate_number') ?? '';
    });
  }

  @override
  void dispose() {
    _carModelController.dispose();
    _licensePlateController.dispose();
    super.dispose();
  }

  Widget _buildLicensePlateBox({
    required TextEditingController controller,
    required int startIndex,
    required int length,
    required bool isNumber,
  }) {
    return Container(
      height: 50,
      decoration: BoxDecoration(
        border: Border.all(color: dkLine(Colors.grey[300]!), width: 2),
        borderRadius: BorderRadius.circular(8),
      ),
      child: TextField(
        controller: controller,
        maxLength: length,
        keyboardType: isNumber ? TextInputType.number : TextInputType.text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          letterSpacing: 2,
        ),
        decoration: const InputDecoration(
          counterText: '',
          border: InputBorder.none,
        ),
        inputFormatters: [
          TextInputFormatter.withFunction((oldValue, newValue) {
            // Only allow numbers for first and last sections
            if (isNumber) {
              final filtered = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
              return TextEditingValue(
                text: filtered.substring(0, min(filtered.length, length)),
                selection: newValue.selection,
              );
            } else {
              // Only allow letters for middle section
              final filtered = newValue.text.replaceAll(
                RegExp(r'[^A-Za-z]'),
                '',
              );
              return TextEditingValue(
                text: filtered
                    .substring(0, min(filtered.length, length))
                    .toUpperCase(),
                selection: newValue.selection,
              );
            }
          }),
        ],
      ),
    );
  }

  Future<void> _saveDriverProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final originalFirstName = prefs.getString('user_first_name') ?? '';
    final originalLastName = prefs.getString('user_last_name') ?? '';
    final originalBirthYear = prefs.getString('user_birth_year') ?? '';

    await prefs.setString('app_session_version', _appSessionVersion);
    await prefs.setString('user_name', widget.passengerName);
    await prefs.setString('user_phone', widget.passengerPhone);
    await prefs.setString('user_role', 'driver');
    await prefs.setString('registration_step', 'driver_photos');
    await prefs.setString(
      'user_first_name',
      originalFirstName.isNotEmpty
          ? originalFirstName
          : widget.passengerName.split(RegExp(r'\s+')).first,
    );
    await prefs.setString(
      'user_last_name',
      originalLastName.isNotEmpty
          ? originalLastName
          : widget.passengerName.split(RegExp(r'\s+')).skip(1).join(' '),
    );
    await prefs.setString('user_birth_year', originalBirthYear);

    if (_selectedCarBrand != null) {
      await prefs.setString('driver_car_brand', _selectedCarBrand!);
    }
    if (_carModelController.text.trim().isNotEmpty) {
      await prefs.setString(
        'driver_car_model',
        _carModelController.text.trim(),
      );
    }
    if (_licensePlateController.text.trim().isNotEmpty) {
      await prefs.setString(
        'driver_plate_number',
        _licensePlateController.text.trim(),
      );
    }
  }

  void _handleSubmit() {
    if (_formKey.currentState!.validate()) {
      setState(() => _isLoading = true);
      Future.delayed(const Duration(seconds: 2), () async {
        if (mounted) {
          setState(() => _isLoading = false);
          await _saveDriverProfile();
          if (!mounted) return;
          AppRoute.replace<void, void>(
            context,
            DriverPhotoCollectionScreen(
              driverName: widget.passengerName,
              driverPhone: widget.passengerPhone,
            ),
          );
        }
      });
    }
  }

  Widget _buildAnimatedSubmitButton(bool enabled) => Listener(
    onPointerDown: enabled
        ? (_) => setState(() => _submitButtonPressed = true)
        : null,
    onPointerUp: enabled
        ? (_) => setState(() => _submitButtonPressed = false)
        : null,
    onPointerCancel: enabled
        ? (_) => setState(() => _submitButtonPressed = false)
        : null,
    child: AnimatedScale(
      scale: _submitButtonPressed ? 0.96 : 1,
      duration: const Duration(milliseconds: 420),
      curve: Curves.elasticOut,
      child: AppButton(
        text: tr('Идома додан'),
        enabled: enabled,
        onPressed: _handleSubmit,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final allFilled =
        (_selectedCarBrand?.isNotEmpty ?? false) &&
        _carModelController.text.trim().isNotEmpty &&
        RegExp(r'^\d{4}[A-Z]{2}\d{2}$').hasMatch(_licensePlateController.text);

    return Scaffold(
      backgroundColor: dkPage(Colors.white),
      resizeToAvoidBottomInset: false,
      extendBody: true,
      body: SnowBackdrop(
        child: SizedBox.expand(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Image.asset(
                    dkAsset('assets/informationcar.png'),
                    fit: BoxFit.cover,
                    alignment: Alignment.bottomCenter,
                  ),
                ),
                SafeArea(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      20,
                      16,
                      20,
                      16 + MediaQuery.of(context).viewInsets.bottom,
                    ),
                    child: Column(
                      children: [
                        Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SettingsEntrance(order: 0, child: Text(
                                tr('Маълумоти мошин'),
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w700,
                                  color: dkFg(Color(0xFF0F1B3D)),
                                ),
                              )),
                              const SizedBox(height: 8),
                              SettingsEntrance(order: 1, child: Text(
                                tr('Маълумоти мошини худро ворид кунед'),
                                style: TextStyle(
                                  fontSize: 15,
                                  color: dkFg(Color(0xFF4B5B7C)),
                                ),
                              )),
                              const SizedBox(height: 24),
                              SettingsEntrance(order: 2, child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tr('Маркаи мошин'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: dkFg(Color(0xFF6B7690)),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        AppField(
                                          hint: '',
                                          icon: Icons.directions_car_rounded,
                                          logoBrand: _selectedCarBrand,
                                          isPicker: true,
                                          value: _selectedCarBrand ?? '',
                                          onTap: () async {
                                            final selected =
                                                await showModalBottomSheet<
                                                  String
                                                >(
                                                  context: context,
                                                  isScrollControlled: true,
                                                  backgroundColor:
                                                      Colors.transparent,
                                                  builder: (_) => _PickerSheet(
                                                    title: tr('Маркаи мошин'),
                                                    child:
                                                        CarBrandSelectionScreen(
                                                          brands:
                                                              supportedCarBrands,
                                                          selectedBrand:
                                                              _selectedCarBrand,
                                                        ),
                                                  ),
                                                );
                                            if (selected != null && mounted) {
                                              setState(
                                                () =>
                                                    _selectedCarBrand = selected,
                                              );
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 2,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          tr('Модел'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: dkFg(Color(0xFF6B7690)),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Container(
                                          height: 48,
                                          alignment: Alignment.center,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                          decoration: BoxDecoration(
                                            color: dkBg(Colors.white.withOpacity(.97)),
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                            border: Border.all(
                                              color: dkEdge(Color(0xFFDCE6F5)),
                                            ),
                                          ),
                                          child: TextFormField(
                                            controller: _carModelController,
                                            onChanged: (_) => setState(() {}),
                                            validator: (value) =>
                                                value == null ||
                                                    value.trim().isEmpty
                                                ? tr('Рӯз ва вақти рафтанро интихоб кунед')
                                                : null,
                                            textInputAction: TextInputAction.next,
                                            textAlignVertical:
                                                TextAlignVertical.center,
                                            textCapitalization:
                                                TextCapitalization.words,
                                            autocorrect: false,
                                            enableSuggestions: false,
                                            maxLines: 1,
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w500,
                                              color: dkFg(Color(0xFF0F1B3D)),
                                            ),
                                            decoration: InputDecoration(
                                              isDense: true,
                                              filled: false,
                                              fillColor: Colors.transparent,
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 0,
                                                    vertical: 12,
                                                  ),
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                              disabledBorder: InputBorder.none,
                                              errorBorder: InputBorder.none,
                                              focusedErrorBorder:
                                                  InputBorder.none,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              )),
                              const SizedBox(height: 12),
                              SettingsEntrance(order: 3, child: Text(
                                tr('Рақами давлатӣ'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: dkFg(Color(0xFF6B7690)),
                                ),
                              )),
                              const SizedBox(height: 4),
                              SettingsEntrance(order: 4, child: _LicensePlateCard(
                                controller: _licensePlateController,
                                onChanged: (_) => setState(() {}),
                              )),
                              const SizedBox(height: 24),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: _buildAnimatedSubmitButton(
                            allFilled && !_isLoading,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ),
    );
  }
}

class DriverPhotoCollectionScreen extends StatefulWidget {
  final String driverName;
  final String driverPhone;
  final bool returnAfterSave;

  const DriverPhotoCollectionScreen({
    super.key,
    required this.driverName,
    required this.driverPhone,
    this.returnAfterSave = false,
  });

  @override
  State<DriverPhotoCollectionScreen> createState() =>
      _DriverPhotoCollectionScreenState();
}

class _DriverPhotoCollectionScreenState
    extends State<DriverPhotoCollectionScreen> {
  static const _photoLabels = ['Пеши мошин', 'Қафои мошин', 'Паҳлуи мошин'];
  final ImagePicker _imagePicker = ImagePicker();
  final List<String?> _photoPaths = List<String?>.filled(3, null);
  bool _isSaving = false;
  bool _isPickingColor = false;
  bool _continuePressed = false;

  @override
  void initState() {
    super.initState();
    _loadDraftPhotos();
  }

  Future<void> _loadDraftPhotos() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      for (var index = 0; index < _photoPaths.length; index++) {
        final path = prefs.getString('driver_registration_photo_${index + 1}');
        if (path != null && File(path).existsSync()) _photoPaths[index] = path;
      }
    });
  }

  static const _carColors = [
    'Сафед',
    'Сиёҳ',
    'Нуқрагӣ',
    'Металлик',
    'Кабуд',
    'Зард',
    'Сабз',
    'Сурх',
  ];

  Color _colorValue(String name) {
    switch (name) {
      case 'Сафед':
        return const Color(0xFFF5F5F5);
      case 'Сиёҳ':
        return const Color(0xFF141414);
      case 'Нуқрагӣ':
        return const Color(0xFFC0C4C8);
      case 'Металлик':
        return const Color(0xFF5A5F66);
      case 'Кабуд':
        return const Color(0xFF1E5AC8);
      case 'Зард':
        return const Color(0xFFF5C814);
      case 'Сабз':
        return const Color(0xFF1E9646);
      case 'Сурх':
        return const Color(0xFFC81E1E);
      default:
        return Colors.grey;
    }
  }

  ({Color color, double uniformity, List<double> rgb})? _samplePatch(
    img.Image image,
    int centerX,
    int centerY,
  ) {
    final startX = (centerX - 10).clamp(0, max(0, image.width - 21)).toInt();
    final startY = (centerY - 10).clamp(0, max(0, image.height - 21)).toInt();
    final endX = min(image.width, startX + 21);
    final endY = min(image.height, startY + 21);
    final pixels =
        <
          ({
            double red,
            double green,
            double blue,
            double value,
            double saturation,
          })
        >[];
    var hasBrightPixels = false;
    for (var y = startY; y < endY; y++) {
      for (var x = startX; x < endX; x++) {
        final pixel = image.getPixel(x, y);
        final red = pixel.rNormalized.toDouble();
        final green = pixel.gNormalized.toDouble();
        final blue = pixel.bNormalized.toDouble();
        final high = max(red, max(green, blue)).toDouble();
        final low = min(red, min(green, blue)).toDouble();
        final saturation = high == 0 ? 0.0 : (high - low) / high;
        pixels.add((
          red: red,
          green: green,
          blue: blue,
          value: high,
          saturation: saturation,
        ));
        if (high >= 0.70) hasBrightPixels = true;
      }
    }
    final usablePixels = pixels.where((pixel) {
      final specular = pixel.value > 0.97 && pixel.saturation < 0.08;
      final shadow = hasBrightPixels && pixel.value < 0.15;
      return !specular && !shadow;
    }).toList();
    if (usablePixels.isEmpty) return null;
    double medianChannel(List<double> values) {
      values.sort();
      final middle = values.length ~/ 2;
      return values.length.isOdd
          ? values[middle]
          : (values[middle - 1] + values[middle]) / 2;
    }

    final reds = usablePixels.map((pixel) => pixel.red).toList();
    final greens = usablePixels.map((pixel) => pixel.green).toList();
    final blues = usablePixels.map((pixel) => pixel.blue).toList();
    final red = medianChannel(reds);
    final green = medianChannel(greens);
    final blue = medianChannel(blues);
    double standardDeviation(List<double> values) {
      final mean = values.reduce((a, b) => a + b) / values.length;
      final variance =
          values
              .map((value) => (value - mean) * (value - mean))
              .reduce((a, b) => a + b) /
          values.length;
      return sqrt(variance) * 255;
    }

    final uniformity = max(
      standardDeviation(reds),
      max(standardDeviation(greens), standardDeviation(blues)),
    ).toDouble();
    return (
      color: Color.fromARGB(
        255,
        (red * 255).round(),
        (green * 255).round(),
        (blue * 255).round(),
      ),
      uniformity: uniformity,
      rgb: [red, green, blue],
    );
  }

  String _classifySample(List<double> rgb) {
    final red = rgb[0];
    final green = rgb[1];
    final blue = rgb[2];
    final high = max(red, max(green, blue)).toDouble();
    final low = min(red, min(green, blue)).toDouble();
    final delta = high - low;
    final saturation = high == 0 ? 0.0 : delta / high;
    var hue = 0.0;
    if (delta != 0) {
      if (high == red) {
        hue = 60 * (((green - blue) / delta) % 6);
      } else if (high == green) {
        hue = 60 * ((blue - red) / delta + 2);
      } else {
        hue = 60 * ((red - green) / delta + 4);
      }
      if (hue < 0) hue += 360;
    }
    if (high < 0.15) return 'Сиёҳ';
    if (saturation < 0.18) {
      final nearBoundary =
          (high - 0.80).abs() <= 0.03 ||
          (high - 0.55).abs() <= 0.03 ||
          (high - 0.22).abs() <= 0.03;
      if (!nearBoundary) {
        if (high >= 0.80) return 'Сафед';
        if (high >= 0.55) return 'Нуқрагӣ';
        if (high >= 0.22) return 'Металлик';
        return 'Сиёҳ';
      }
      List<double> lab(List<double> channels) {
        double linear(double channel) => channel <= 0.04045
            ? channel / 12.92
            : pow((channel + 0.055) / 1.055, 2.4).toDouble();
        final r = linear(channels[0]);
        final g = linear(channels[1]);
        final b = linear(channels[2]);
        final x = (r * 0.4124 + g * 0.3576 + b * 0.1805) / 0.95047;
        final y = r * 0.2126 + g * 0.7152 + b * 0.0722;
        final z = (r * 0.0193 + g * 0.1192 + b * 0.9505) / 1.08883;
        double pivot(double value) => value > 0.008856
            ? pow(value, 1 / 3).toDouble()
            : 7.787 * value + 16 / 116;
        final fx = pivot(x);
        final fy = pivot(y);
        final fz = pivot(z);
        return [116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)];
      }

      final sampleLab = lab(rgb);
      var closestName = 'Сиёҳ';
      var closestDistance = double.infinity;
      for (final name in const ['Сафед', 'Сиёҳ', 'Нуқрагӣ', 'Металлик']) {
        final display = _colorValue(name);
        final candidateLab = lab([
          display.red / 255,
          display.green / 255,
          display.blue / 255,
        ]);
        final distance = sqrt(
          pow(sampleLab[0] - candidateLab[0], 2) +
              pow(sampleLab[1] - candidateLab[1], 2) +
              pow(sampleLab[2] - candidateLab[2], 2),
        );
        if (distance < closestDistance) {
          closestDistance = distance;
          closestName = name;
        }
      }
      return closestName;
    }
    if (hue >= 345 || hue < 20 || (hue >= 310 && hue < 345)) return 'Сурх';
    if (hue < 70) return 'Зард';
    if (hue < 165) return 'Сабз';
    if (hue < 310) return 'Кабуд';
    return 'Кабуд';
  }

  Future<String?> _showCarColorPicker() async {
    final imageCache = List<img.Image?>.filled(3, null);
    final previewCache = List<Uint8List?>.filled(3, null);
    final loadingIndexes = <int>{};
    var selectedIndex = 2;
    img.Image? selectedImage;
    Uint8List? selectedPreview;
    Uint8List? loupePreview;
    bool loadingImage = true;
    String? selectedColor;
    String? sampledName;
    Color? sampledColor;
    double? sampledUniformity;
    Offset? marker;
    var initialLoadStarted = false;

    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          Future<void> loadPhoto(int index) async {
            setSheetState(() {
              selectedIndex = index;
              selectedImage = imageCache[index];
              selectedPreview = previewCache[index];
              loadingImage = selectedImage == null;
              marker = null;
              loupePreview = null;
              sampledColor = null;
              sampledName = null;
              sampledUniformity = null;
              selectedColor = null;
            });
            if (imageCache[index] != null || !loadingIndexes.add(index)) return;
            final path = _photoPaths[index];
            if (path == null) {
              loadingIndexes.remove(index);
              if (selectedIndex == index) {
                setSheetState(() => loadingImage = false);
              }
              return;
            }
            Map<String, Object>? data;
            try {
              data = await compute(_decodeCarPickerImage, path);
            } catch (_) {
              loadingIndexes.remove(index);
              if (!mounted || !sheetContext.mounted) return;
              if (selectedIndex == index) {
                setSheetState(() => loadingImage = false);
              }
              return;
            }
            loadingIndexes.remove(index);
            if (!mounted || !sheetContext.mounted) return;
            if (data == null) {
              if (selectedIndex == index) {
                setSheetState(() => loadingImage = false);
              }
              return;
            }
            try {
              final imageBytes = data['rgb'] as Uint8List;
              final image = img.Image.fromBytes(
                width: data['width'] as int,
                height: data['height'] as int,
                bytes: imageBytes.buffer,
                numChannels: 3,
                order: img.ChannelOrder.rgb,
              );
              imageCache[index] = image;
              previewCache[index] = data['preview'] as Uint8List;
              if (selectedIndex != index) return;
              setSheetState(() {
                selectedImage = image;
                selectedPreview = previewCache[index];
                loadingImage = false;
              });
            } catch (_) {
              if (selectedIndex == index) {
                setSheetState(() => loadingImage = false);
              }
            }
          }

          void sampleAt(Offset point, Size size) {
            final image = selectedImage;
            if (image == null || size.isEmpty) return;
            final scale = min(
              size.width / image.width,
              size.height / image.height,
            );
            final drawnWidth = image.width * scale;
            final drawnHeight = image.height * scale;
            final imageLeft = (size.width - drawnWidth) / 2;
            final imageTop = (size.height - drawnHeight) / 2;
            if (point.dx < imageLeft ||
                point.dx > imageLeft + drawnWidth ||
                point.dy < imageTop ||
                point.dy > imageTop + drawnHeight) {
              return;
            }
            final imageX = ((point.dx - imageLeft) / scale)
                .floor()
                .clamp(0, image.width - 1)
                .toInt();
            final imageY = ((point.dy - imageTop) / scale)
                .floor()
                .clamp(0, image.height - 1)
                .toInt();
            final sample = _samplePatch(image, imageX, imageY);
            if (sample == null) return;
            final colorName = _classifySample(sample.rgb);
            final red = sample.rgb[0];
            final green = sample.rgb[1];
            final blue = sample.rgb[2];
            final high = max(red, max(green, blue)).toDouble();
            final low = min(red, min(green, blue)).toDouble();
            final delta = high - low;
            var hue = 0.0;
            if (delta != 0) {
              if (high == red) {
                hue = 60 * (((green - blue) / delta) % 6);
              } else if (high == green) {
                hue = 60 * ((blue - red) / delta + 2);
              } else {
                hue = 60 * ((red - green) / delta + 4);
              }
              if (hue < 0) hue += 360;
            }
            final saturation = high == 0 ? 0.0 : delta / high;
            final value = high;
            final cropX = (imageX - 10).clamp(0, image.width - 1).toInt();
            final cropY = (imageY - 10).clamp(0, image.height - 1).toInt();
            final cropWidth = min(21, image.width - cropX);
            final cropHeight = min(21, image.height - cropY);
            final crop = img.copyCrop(
              image,
              x: cropX,
              y: cropY,
              width: cropWidth,
              height: cropHeight,
            );
            final loupe = img.copyResize(crop, width: 84, height: 84);
            setSheetState(() {
              marker = point;
              sampledColor = sample.color;
              sampledName = colorName;
              sampledUniformity = sample.uniformity;
              loupePreview = Uint8List.fromList(img.encodePng(loupe));
              selectedColor = colorName;
            });
            // TEMP DEBUG
            if (kDebugMode) {
              debugPrint(
                'TEMP DEBUG color sample: RGB='
                '${sample.rgb.map((channel) => (channel * 255).round()).toList()}, '
                'HSV=(${hue.toStringAsFixed(1)}, ${saturation.toStringAsFixed(3)}, ${value.toStringAsFixed(3)}), '
                'std=${sample.uniformity.toStringAsFixed(2)}, result=$colorName',
              );
            }
          }

          if (!initialLoadStarted) {
            initialLoadStarted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (sheetContext.mounted) unawaited(loadPhoto(2));
            });
          }

          return SafeArea(
            child: Container(
              height: MediaQuery.sizeOf(context).height,
              decoration: BoxDecoration(color: dkPopup(Color(0xFFF7F9FC))),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 52,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            tr('Интихоби ранг'),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: dkFg(Color(0xFF15223A)),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: IconButton(
                              onPressed: () => Navigator.pop(sheetContext),
                              icon: const Icon(Icons.arrow_back_rounded),
                              color: dkFg(const Color(0xFF596A83)),
                              padding: EdgeInsets.zero,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      tr('Ба ҷисми мошин ангушт монед'),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: dkFg(Color(0xFF15223A)),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SettingsEntrance(order: 0, child: Container(
                      height: 58,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: dkBg(Colors.white),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: dkEdge(Color(0xFFE0E5ED))),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.colorize_rounded,
                            color: dkFg(Color(0xFF526681)),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              tr('Рангро аз акс ё аз рӯйхат интихоб кунед'),
                              style: TextStyle(
                                fontSize: 14,
                                color: dkFg(Color(0xFF26354C)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )),
                    const SizedBox(height: 16),
                    SettingsEntrance(order: 1, child: Container(
                      decoration: BoxDecoration(
                        color: dkBg(Colors.white),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: dkEdge(Color(0xFFE0E5ED))),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x120D2445),
                            blurRadius: 18,
                            offset: Offset(0, 7),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: SizedBox(
                          height: 260,
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final canvasSize = Size(
                                constraints.maxWidth,
                                constraints.maxHeight,
                              );
                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapDown: (details) =>
                                    sampleAt(details.localPosition, canvasSize),
                                onPanStart: (details) =>
                                    sampleAt(details.localPosition, canvasSize),
                                onPanUpdate: (details) =>
                                    sampleAt(details.localPosition, canvasSize),
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: loadingImage
                                          ? const Center(
                                              child:
                                                  CircularProgressIndicator(),
                                            )
                                          : selectedPreview == null
                                          ? Center(
                                              child: Icon(
                                                Icons.broken_image_outlined,
                                                size: 54,
                                                color: dkFg(Color(0xFF91A4C3)),
                                              ),
                                            )
                                          : Image.memory(
                                              selectedPreview!,
                                              fit: BoxFit.contain,
                                            ),
                                    ),
                                    if (marker != null &&
                                        sampledColor != null) ...[
                                      Positioned(
                                        left: marker!.dx - 16,
                                        top: marker!.dy - 16,
                                        child: Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: dkEdge(Colors.black.withValues(
                                                alpha: 0.38,
                                              )),
                                              width: 5,
                                            ),
                                          ),
                                          child: Container(
                                            margin: const EdgeInsets.all(2),
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: dkEdge(Colors.white),
                                                width: 2,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (loupePreview != null)
                                        Positioned(
                                          left: (marker!.dx - 36)
                                              .clamp(
                                                0,
                                                max(0, canvasSize.width - 72),
                                              )
                                              .toDouble(),
                                          top: max(
                                            0,
                                            marker!.dy - 100,
                                          ).toDouble(),
                                          child: Container(
                                            width: 72,
                                            height: 72,
                                            padding: const EdgeInsets.all(3),
                                            decoration: BoxDecoration(
                                              color: dkBg(Colors.white),
                                              shape: BoxShape.circle,
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.16),
                                                  blurRadius: 12,
                                                  offset: const Offset(0, 4),
                                                ),
                                              ],
                                            ),
                                            child: ClipOval(
                                              child: Image.memory(
                                                loupePreview!,
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    )),
                    const SizedBox(height: 14),
                    SettingsEntrance(order: 2, child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: dkBg(Color(0xFFF0F3F8)),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: dkEdge(Color(0xFFDCE2EB))),
                      ),
                      child: Row(
                        children: List<Widget>.generate(3, (index) {
                          const labels = ['Пеш', 'Қафо', 'Паҳлу'];
                          final selected = selectedIndex == index;
                          return Expanded(
                            child: GestureDetector(
                              onTap: () {
                                unawaited(HapticFeedback.selectionClick());
                                unawaited(loadPhoto(index));
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: dkBg(selected
                                      ? const Color(0xFF2454D8)
                                      : Colors.transparent),
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: Center(
                                  child: Text(
                                    tr(labels[index]),
                                    style: TextStyle(
                                      color: selected
                                          ? dkOn(Colors.white)
                                          : dkFg(const Color(0xFF53627A)),
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    )),
                    const SizedBox(height: 16),
                    SettingsEntrance(order: 3, child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: dkBg(Colors.white),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: dkEdge(Color(0xFFE0E5ED))),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x0F000000),
                            blurRadius: 16,
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              color: selectedColor == null
                                  ? Colors.white
                                  : sampledName == selectedColor &&
                                        sampledColor != null
                                  ? sampledColor!
                                  : _colorValue(selectedColor!),
                              shape: BoxShape.circle,
                              border: Border.all(color: dkEdge(Colors.grey.shade300)),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('Ранги мошин'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: dkFg(Color(0xFF6B7690)),
                                  ),
                                ),
                                Text(
                                  selectedColor ?? '—',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: dkFg(Color(0xFF15223A)),
                                  ),
                                ),
                                if (sampledName == selectedColor &&
                                    sampledUniformity != null &&
                                    sampledUniformity! > 35)
                                  Text(
                                    tr('Ҷои ҳамвортарро интихоб кунед'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: dkFg(Color(0xFF8994A6)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    )),
                    const SizedBox(height: 20),
                    SettingsEntrance(order: 4, child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 14,
                      runSpacing: 14,
                      children: _carColors.map((color) {
                        final selected = selectedColor == color;
                        return SizedBox(
                          width: 68,
                          child: GestureDetector(
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              setSheetState(() => selectedColor = color);
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 58,
                                  height: 58,
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: selected
                                        ? Border.all(
                                            color: dkEdge(Color(0xFF0066FF)),
                                            width: 2.5,
                                          )
                                        : null,
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Container(
                                        width: 48,
                                        height: 48,
                                        decoration: BoxDecoration(
                                          color: _colorValue(color),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: dkEdge(Colors.grey.shade400),
                                            width: selected ? 0.5 : 0.75,
                                          ),
                                        ),
                                      ),
                                      if (selected)
                                        Icon(
                                          Icons.check_rounded,
                                          size: 20,
                                          color: dkFg(Color(0xFF0066FF)),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  tr(color),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: dkFg(Color(0xFF26354C)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    )),
                    const SizedBox(height: 18),
                    SettingsEntrance(order: 5, child: SizedBox(
                      height: 60,
                      child: ElevatedButton(
                        onPressed: selectedColor == null
                            ? null
                            : () => Navigator.pop(sheetContext, selectedColor),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: dkBg(Color(0xFF2454D8)),
                          disabledBackgroundColor: dkBg(Color(0xFFD7DEE9)),
                          foregroundColor: dkOn(Colors.white),
                          disabledForegroundColor: dkOn(Colors.white),
                          elevation: 6,
                          shadowColor: dkShadow(Color(0x552454D8)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        child: Text(
                          tr('Идома додан  →'),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    )),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _takePhoto(int index) async {
    try {
      final source = await showModalBottomSheet<ImageSource>(
        context: context,
        backgroundColor: dkPopup(Colors.white),
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(tr('Камера')),
                onTap: () => Navigator.pop(context, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(tr('Аз галерея')),
                onTap: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
      if (!mounted || source == null) return;
      // A full-size camera photo is too big for the server to accept.
      final photo = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (!mounted || photo == null) return;
      final documentsDirectory = await getApplicationDocumentsDirectory();
      final draftDirectory = Directory(
        '${documentsDirectory.path}${Platform.pathSeparator}registration_photos',
      );
      await draftDirectory.create(recursive: true);
      final savedFile = File(
        '${draftDirectory.path}${Platform.pathSeparator}photo_${index + 1}.jpg',
      );
      await File(photo.path).copy(savedFile.path);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'driver_registration_photo_${index + 1}',
        savedFile.path,
      );
      if (!mounted) return;
      setState(() => _photoPaths[index] = savedFile.path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Кушодани камера муяссар нашуд'))),
      );
    }
  }

  Future<void> _continue() async {
    if (_photoPaths.any((path) => path == null) || _isSaving) return;
    setState(() {
      _isSaving = true;
      _isPickingColor = true;
    });
    try {
      final confirmedColor = await _showCarColorPicker();
      if (!mounted) return;
      setState(() => _isPickingColor = false);
      if (confirmedColor == null) {
        setState(() => _isSaving = false);
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      final documentsDirectory = await getApplicationDocumentsDirectory();
      if (!mounted) return;
      final carPhotosDirectory = Directory(
        '${documentsDirectory.path}${Platform.pathSeparator}car_photos',
      );
      await carPhotosDirectory.create(recursive: true);
      if (!mounted) return;
      const fileNames = ['front.jpg', 'rear.jpg', 'side.jpg'];
      for (var index = 0; index < _photoPaths.length; index++) {
        final permanentFile = File(
          '${carPhotosDirectory.path}${Platform.pathSeparator}${fileNames[index]}',
        );
        await File(_photoPaths[index]!).copy(permanentFile.path);
        if (!mounted) return;
        await prefs.setString(
          'driver_car_photo_${index + 1}',
          permanentFile.path,
        );
        if (!mounted) return;
      }
      await prefs.setString('driver_car_color', confirmedColor);
      await prefs.setString('registration_step', 'driver_verification');
      if (!mounted) return;
      if (widget.returnAfterSave) {
        Navigator.pop(context);
        return;
      }
      AppRoute.replace<void, void>(
        context,
        DriverVerificationScreen(
          onboarding: true,
          onApproved: () =>
              _openDriverHome(widget.driverName, widget.driverPhone),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _isPickingColor = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Нигоҳдории аксҳо муяссар нашуд'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final allPhotosTaken = _photoPaths.every((path) => path != null);
    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [dkCard(Color(0xFFF8FBFF)), dkCard(Color(0xFFEAF4FF))],
          ),
        ),
        child: Stack(
          children: [
            const Positioned.fill(child: SnowLayer()),
            Positioned(
              top: -100,
              right: -105,
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  color: dkBg(Color(0xFFDCEBFF)),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              bottom: -125,
              left: -125,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  color: dkBg(Color(0xFFDCEBFF)),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final cardGap = constraints.maxHeight < 680 ? 5.0 : 8.0;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SettingsEntrance(order: 0, child: Text(
                          tr('Лутфан мошинро аз 3 тараф аксбардорӣ кунед'),
                          style: TextStyle(
                            fontSize: 22,
                            height: 1.12,
                            fontWeight: FontWeight.w700,
                            color: dkFg(Color(0xFF0F1B3D)),
                          ),
                        )),
                        const SizedBox(height: 7),
                        Expanded(
                          child: Column(
                            children: [
                              for (
                                var index = 0;
                                index < _photoLabels.length;
                                index++
                              ) ...[
                                Expanded(child: SettingsEntrance(order: index + 1, child: _buildPhotoCard(index))),
                                if (index < _photoLabels.length - 1)
                                  SizedBox(height: cardGap),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 7),
                        SettingsEntrance(order: 4, child: _buildAnimatedContinueButton(
                          allPhotosTaken && !_isSaving,
                        )),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnimatedContinueButton(bool enabled) => Listener(
    onPointerDown: enabled
        ? (_) => setState(() => _continuePressed = true)
        : null,
    onPointerUp: enabled
        ? (_) => setState(() => _continuePressed = false)
        : null,
    onPointerCancel: enabled
        ? (_) => setState(() => _continuePressed = false)
        : null,
    child: AnimatedScale(
      scale: _continuePressed ? 0.96 : 1,
      duration: const Duration(milliseconds: 420),
      curve: Curves.elasticOut,
      child: AppButton(
        text: _isPickingColor
            ? tr('Рӯз ва вақти рафтанро интихоб кунед')
            : tr('Идома додан'),
        enabled: enabled,
        onPressed: _continue,
      ),
    ),
  );

  Widget _buildPhotoCard(int index) {
    final path = _photoPaths[index];
    return InkWell(
      onTap: () => _takePhoto(index),
      borderRadius: BorderRadius.circular(28),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: dkBg(Colors.white.withOpacity(.94)),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: dkEdge(Colors.white), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: dkShadow(Color(0x1C6A9DD9)),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              top: -68,
              right: -12,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  color: dkBg(Color(0xFFEFF6FF)),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              bottom: -68,
              left: -66,
              child: Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  color: dkBg(Color(0xFFF0F7FF)),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [dkCard(Color(0xFF42B5FF)), dkCard(Color(0xFF1674F5))],
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: dkFg(Colors.white),
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tr(_photoLabels[index]),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: dkFg(Color(0xFF10264F)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          flex: path == null ? 5 : 7,
                          child: path == null
                              ? Image.asset(
                                  dkAsset('assets/position${index + 1}.png'),
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => Icon(
                                    Icons.directions_car_filled_rounded,
                                    size: 76,
                                    color: dkFg(Color(0xFFB8C2D1)),
                                  ),
                                )
                              : SizedBox.expand(
                                  child: Stack(
                                    alignment: Alignment.topRight,
                                    children: [
                                      Positioned.fill(
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            18,
                                          ),
                                          child: ColoredBox(
                                            color: dkBg(Colors.white),
                                            child: Image.file(
                                              File(path),
                                              fit: BoxFit.contain,
                                              alignment: Alignment.center,
                                              errorBuilder: (_, __, ___) =>
                                                  Center(
                                                    child: Icon(
                                                      Icons
                                                          .broken_image_outlined,
                                                      color: dkFg(Colors.black38),
                                                    ),
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: EdgeInsets.all(6),
                                        child: CircleAvatar(
                                          radius: 14,
                                          backgroundColor: dkBg(Color(0xFF16A34A)),
                                          child: Icon(
                                            Icons.check,
                                            color: dkFg(Colors.white),
                                            size: 18,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: path == null ? 6 : 4,
                          child: InkWell(
                            onTap: () => _takePhoto(index),
                            borderRadius: BorderRadius.circular(40),
                            child: Container(
                              height: 42,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                              ),
                              decoration: BoxDecoration(
                                color: dkBg(Color(0xFFF0F7FF)),
                                borderRadius: BorderRadius.circular(40),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: dkBg(Color(0xFFDDEEFF)),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      path == null
                                          ? Icons.photo_camera_outlined
                                          : Icons.refresh_rounded,
                                      size: 19,
                                      color: dkFg(Color(0xFF0878FF)),
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      path == null
                                          ? tr('Акс гирифтан')
                                          : tr('Иваз кардан'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: dkFg(Color(0xFF0878FF)),
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                    color: dkFg(Color(0xFF91A4C3)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  final String brand;
  const _BrandMark({required this.brand});

  @override
  Widget build(BuildContext context) {
    final path = carBrandLogoAsset(brand);
    if (path == null) return const LogoPlate(child: _GenericCarIcon());
    final image = path.toLowerCase().endsWith('.svg')
        ? SvgPicture.asset(
            path,
            fit: BoxFit.contain,
            placeholderBuilder: (_) => const _GenericCarIcon(),
            errorBuilder: (_, __, ___) => const _GenericCarIcon(),
          )
        : Image.asset(
            path,
            fit: BoxFit.contain,
            color: LogoPlate.pictureColor,
            colorBlendMode: BlendMode.multiply,
            errorBuilder: (_, __, ___) => const _GenericCarIcon(),
          );
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      child: KeyedSubtree(key: ValueKey(brand), child: LogoPlate(child: image)),
    );
  }
}

class _GenericCarIcon extends StatelessWidget {
  const _GenericCarIcon();
  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size(24, 24), painter: _CarOutlinePainter());
}

class _CarOutlinePainter extends CustomPainter {
  const _CarOutlinePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF2563EB)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(3, 14)
      ..lineTo(4.2, 10.5)
      ..quadraticBezierTo(4.6, 9.2, 6, 9.2)
      ..lineTo(8.2, 5.8)
      ..quadraticBezierTo(8.6, 5.2, 9.4, 5.2)
      ..lineTo(15.3, 5.2)
      ..quadraticBezierTo(16.1, 5.2, 16.6, 5.9)
      ..lineTo(19, 9.2)
      ..lineTo(20.1, 9.7)
      ..quadraticBezierTo(21, 10.1, 21, 11.2)
      ..lineTo(21, 15)
      ..quadraticBezierTo(21, 16, 20, 16)
      ..lineTo(18, 16);
    canvas.drawPath(path, p);
    final lower = Path()
      ..moveTo(6.2, 16)
      ..lineTo(3.8, 16)
      ..quadraticBezierTo(3, 16, 3, 15)
      ..lineTo(3, 14);
    canvas.drawPath(lower, p);
    canvas.drawLine(const Offset(7, 9.2), const Offset(17.8, 9.2), p);
    canvas.drawCircle(const Offset(7.2, 16), 2, p);
    canvas.drawCircle(const Offset(15.8, 16), 2, p);
  }

  @override
  bool shouldRepaint(covariant _CarOutlinePainter oldDelegate) => false;
}

class _LicensePlateCard extends StatefulWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  const _LicensePlateCard({required this.controller, required this.onChanged});

  @override
  State<_LicensePlateCard> createState() => _LicensePlateCardState();
}

class _LicensePlateCardState extends State<_LicensePlateCard> {
  final FocusNode _focus = FocusNode();
  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_refresh);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 150),
    padding: EdgeInsets.zero,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      border: Border.all(
        color: _focus.hasFocus ? const Color(0xFF2563EB) : Colors.transparent,
        width: _focus.hasFocus ? 2 : 0,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x100F1B3D),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: LayoutBuilder(
      builder: (context, box) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: AspectRatio(
          aspectRatio: 2131 / 410,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset('assets/tojik_plate.png', fit: BoxFit.contain),
              Positioned(
                left: box.maxWidth * .21,
                right: box.maxWidth * .03,
                top: 0,
                bottom: 0,
                child: Center(
                  child: SizedBox(
                    width: double.infinity,
                    child: TextFormField(
                      controller: widget.controller,
                      focusNode: _focus,
                      textAlign: TextAlign.center,
                      textAlignVertical: TextAlignVertical.center,
                      maxLength: 8,
                      maxLines: 1,
                      keyboardType: TextInputType.text,
                      textCapitalization: TextCapitalization.characters,
                      style: TextStyle(
                        color: const Color(0xFF111111),
                        fontWeight: FontWeight.w800,
                        fontSize: box.maxWidth * .11,
                        letterSpacing: 2,
                        height: 1,
                      ),
                      decoration: const InputDecoration(
                        counterText: '',
                        hintText: null,
                        hintStyle: TextStyle(color: Color(0x55111111)),
                        filled: false,
                        fillColor: Colors.transparent,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        isDense: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp('[A-Za-z0-9]'),
                        ),
                        _PlateFormat(),
                      ],
                      onChanged: widget.onChanged,
                      validator: (value) =>
                          value != null &&
                              RegExp(r'^\d{4}[A-Z]{2}\d{2}$').hasMatch(value)
                          ? null
                          : tr('Формат: 0000AA00'),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _PlateFormat extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var out = newValue.text.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    final chars = <String>[];
    for (var i = 0; i < out.length && chars.length < 8; i++) {
      final c = out[i];
      if (chars.length < 4
          ? RegExp('[0-9]').hasMatch(c)
          : chars.length < 6
          ? RegExp('[A-Z]').hasMatch(c)
          : RegExp('[0-9]').hasMatch(c))
        chars.add(c);
    }
    out = chars.join();
    return TextEditingValue(
      text: out,
      selection: TextSelection.collapsed(offset: out.length),
    );
  }
}

class _PickerSheet extends StatelessWidget {
  final String title;
  final Widget child;
  const _PickerSheet({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Container(
    height: MediaQuery.sizeOf(context).height * .82,
    decoration: BoxDecoration(
      color: dkPopup(Colors.white),
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: dkBg(Color(0xFFC7CEDB)),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        Semantics(label: title, child: const SizedBox.shrink()),
        Expanded(child: child),
      ],
    ),
  );
}

class AppField extends StatefulWidget {
  final String hint;
  final IconData icon;
  final String? value;
  final VoidCallback? onTap;
  final TextEditingController? controller;
  final bool isPicker;
  final TextInputAction? action;
  final TextCapitalization capitalization;
  final ValueChanged<String>? onChanged;
  final FormFieldValidator<String>? validator;
  final List<TextInputFormatter>? inputFormatters;
  final bool showIcon;
  final bool showChevron;
  final String? logoBrand;

  const AppField({
    super.key,
    required this.hint,
    required this.icon,
    this.value,
    this.onTap,
    this.controller,
    this.isPicker = false,
    this.action,
    this.capitalization = TextCapitalization.none,
    this.onChanged,
    this.validator,
    this.inputFormatters = const [],
    this.showIcon = true,
    this.showChevron = false,
    this.logoBrand,
  });

  @override
  State<AppField> createState() => _AppFieldState();
}

class _AppFieldState extends State<AppField> {
  final FocusNode _focus = FocusNode();
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
    widget.controller?.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant AppField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_refresh);
      widget.controller?.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_refresh);
    _focus.removeListener(_refresh);
    _focus.dispose();
    super.dispose();
  }

  bool get _filled => widget.isPicker
      ? (widget.value?.isNotEmpty ?? false)
      : (widget.controller?.text.isNotEmpty ?? false);

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF2563EB);
    final active = _focus.hasFocus || _pressed;
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: dkBg(Colors.white.withOpacity(.97)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: dkLine(active ? blue : const Color(0xFFDCE6F5)),
            width: 1,
          ),
          boxShadow: active
              ? [BoxShadow(color: dkShadow(blue.withOpacity(.15)), blurRadius: 12)]
              : const [],
        ),
        child: Row(
          children: [
            if (widget.showIcon)
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: dkBg(Color(0xFFEAF0FE)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: widget.logoBrand == null
                    ? const SizedBox.shrink()
                    : carBrandLogoAsset(widget.logoBrand!) == null
                    ? const LogoPlate(child: _GenericCarIcon())
                    : Padding(
                        // The dark theme's plate has its own margin.
                        padding: EdgeInsets.all(ThemeSetting.dark.value ? 0 : 4),
                        child: _BrandMark(brand: widget.logoBrand!),
                      ),
              ),
            if (widget.showIcon) const SizedBox(width: 12),
            Expanded(
              child: widget.isPicker
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onTap,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_filled && widget.hint.isNotEmpty)
                            Text(
                              widget.hint,
                              style: TextStyle(
                                fontSize: 11,
                                color: dkFg(Color(0xFF6B7280)),
                              ),
                            ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              tr(widget.value ?? widget.hint),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: _filled
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                color: dkFg(_filled
                                    ? const Color(0xFF0F1B3D)
                                    : const Color(0xFF9AA3B5)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_filled || active)
                          Text(
                            widget.hint,
                            style: TextStyle(
                              fontSize: 11,
                              color: dkFg(Color(0xFF6B7280)),
                            ),
                          ),
                        SizedBox(
                          height: 22,
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              if (!_filled && !active)
                                Text(
                                  widget.hint,
                                  style: TextStyle(
                                    fontSize: 16,
                                    color: dkFg(Color(0xFF9AA3B5)),
                                  ),
                                ),
                              Positioned.fill(
                                child: Theme(
                                  data: Theme.of(context).copyWith(
                                    inputDecorationTheme:
                                        const InputDecorationTheme(),
                                  ),
                                  child: TextFormField(
                                    controller: widget.controller,
                                    focusNode: _focus,
                                    validator: widget.validator,
                                    inputFormatters: widget.inputFormatters,
                                    textInputAction: widget.action,
                                    textCapitalization: widget.capitalization,
                                    onChanged: widget.onChanged,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                      color: dkFg(Color(0xFF0F1B3D)),
                                    ),
                                    decoration: const InputDecoration(
                                      isCollapsed: true,
                                      filled: false,
                                      fillColor: Colors.transparent,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      disabledBorder: InputBorder.none,
                                      errorBorder: InputBorder.none,
                                      focusedErrorBorder: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            if (widget.isPicker || widget.showChevron)
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: dkFg(Color(0xFF9AA3B5)),
              ),
          ],
        ),
      ),
    );
  }
}

class AppButton extends StatelessWidget {
  final String text;
  final bool enabled;
  final VoidCallback onPressed;
  const AppButton({
    super.key,
    required this.text,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: enabled ? onPressed : null,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      height: 56,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dkBg(enabled ? const Color(0xFF2563EB) : const Color(0xFFC7CEDB)),
        borderRadius: BorderRadius.circular(16),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: dkShadow(Color(0xFF2563EB).withOpacity(.25)),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ]
            : const [],
      ),
      child: Text(
        text,
        style: TextStyle(
          color: dkOn(Colors.white),
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

Widget _sectionTitlePill(Widget title) => Container(
  constraints: const BoxConstraints(maxWidth: 280),
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  decoration: BoxDecoration(
    color: dkBg(LightGlassColors.surface),
    borderRadius: BorderRadius.circular(LightGlassRadius.card),
    border: Border.all(color: dkEdge(LightGlassColors.glassBorderSubtle)),
  ),
  child: DefaultTextStyle.merge(
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    child: title,
  ),
);
