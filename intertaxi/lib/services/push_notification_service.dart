import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api_service.dart';

final FlutterLocalNotificationsPlugin _notifications =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel _interTaxiChannel = AndroidNotificationChannel(
  'intertaxi',
  'Огоҳиномаҳо',
  description: 'Паёмҳо дар бораи ҳолати дархост',
  importance: Importance.max,
  playSound: true,
);

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  if (message.notification == null) {
    await PushNotificationService.showMessage(message);
  }
}

abstract final class PushNotificationService {
  static bool _initialized = false;
  static Future<void> Function()? onVerificationNotificationTap;
  static Future<void> Function(String? bookingId)? onBookingNotificationTap;

  static Future<void> initialize() async {
    if (_initialized) return;
    try {
      await _notifications.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(),
        ),
        onDidReceiveNotificationResponse: (response) {
          _handleTap(response.payload);
        },
      );
      await _notifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_interTaxiChannel);
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      await _notifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      FirebaseMessaging.onMessage.listen(showMessage);
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        _handleTap(jsonEncode(message.data));
      });
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _handleTap(jsonEncode(initialMessage.data));
      }
      final launchDetails = await _notifications.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        _handleTap(launchDetails?.notificationResponse?.payload);
      }
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await ApiService.registerPushToken(token);
      }
      messaging.onTokenRefresh.listen(ApiService.registerPushToken);
      FirebaseAuth.instance.authStateChanges().listen((user) async {
        if (user == null) return;
        final refreshedToken = await messaging.getToken();
        if (refreshedToken != null && refreshedToken.isNotEmpty) {
          await ApiService.registerPushToken(refreshedToken);
        }
      });
      _initialized = true;
    } catch (_) {}
  }

  static Future<void> showMessage(RemoteMessage message) async {
    final title = message.notification?.title ?? message.data['title']?.toString();
    final body = message.notification?.body ?? message.data['body']?.toString();
    if ((title == null || title.isEmpty) && (body == null || body.isEmpty)) return;
    await _notifications.show(
      message.hashCode,
      title ?? tr('Огоҳинома'),
      body ?? '',
      NotificationDetails(
        android: AndroidNotificationDetails(
          'intertaxi',
          tr('Огоҳиномаҳо'),
          channelDescription: tr('Паёмҳо дар бораи ҳолати дархост'),
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
        ),
        iOS: DarwinNotificationDetails(presentSound: true),
      ),
      payload: jsonEncode(message.data),
    );
  }

  static void _handleTap(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final data = jsonDecode(payload);
      if (data is Map && data['type'] == 'driver_verification') {
        onVerificationNotificationTap?.call();
      }
      if (data is Map && data['event'] == 'booking_request') {
        onBookingNotificationTap?.call(data['booking_id']?.toString());
      }
    } catch (_) {}
  }
}
