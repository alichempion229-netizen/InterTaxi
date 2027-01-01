import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/driver_verification.dart';

class DriverVerificationException implements Exception {
  const DriverVerificationException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Lightweight HTTP client for the InterTaxi Flask backend.
///
/// All calls are best-effort: if the backend is offline or unreachable the
/// methods return empty/neutral values and never throw — the driver flow and
/// the passenger UI must keep working with locally stored data.
class ApiService {
  ApiService._();

  /// Effective server address for the InterTaxi Flask backend.
  ///
  /// The backend is now deployed on Render; this is the default address used
  /// by every REST and Socket.IO call. The user can still override it (see
  /// [setCustomBaseUrl]) for local development against a PC-running Flask.

  static const String _baseUrlPrefsKey = 'backend_url';
  static const String _driverVerificationCachePrefix =
      'driver_verification_status_';
  static String? _customBaseUrl;

  /// Deployed backend (Render) — used for HTTP and Socket.IO alike.
  static const String defaultBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://intertaxi-zarc.onrender.com',
  );
  static String? _firebaseAuthFailure;
  static VoidCallback? onDriverVerificationRequired;

  static void resetInMemoryState() {
    _customBaseUrl = null;
    _firebaseAuthFailure = null;
  }

  static String? apiErrorCode(Map<String, dynamic>? body) {
    final error = body?['error'];
    if (error is Map) return error['code']?.toString();
    return body?['code']?.toString();
  }

  static void handleGuardResponse(Map<String, dynamic>? body) {
    if (apiErrorCode(body) == 'DRIVER_VERIFICATION_REQUIRED') {
      onDriverVerificationRequired?.call();
    }
  }

  static String newIdempotencyKey() {
    final random = Random.secure();
    return List<int>.generate(
      32,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<DriverVerification?> fetchDriverVerification() async {
    if (FirebaseAuth.instance.currentUser == null) {
      throw const DriverVerificationException(
        'No Firebase user is signed in. Sign in with Google, then retry.',
      );
    }
    final base = await resolveBaseUrl();
    final headers = await _freshAuthenticatedHeaders();
    if (headers == null) {
      throw const DriverVerificationException(
        'Could not get a Firebase ID token. Check Google sign-in and retry.',
      );
    }

    late final http.Response response;
    try {
      response = await http
          .get(
            Uri.parse('$base/api/driver/verification'),
            headers: headers..remove('Content-Type'),
          )
          .timeout(const Duration(seconds: 20));
    } on SocketException {
      throw DriverVerificationException(
        tr('Бо сервер пайвастшавӣ нест. Интернетро санҷед.'),
      );
    } on TimeoutException {
      throw DriverVerificationException(
        tr('Сервер сари вақт ҷавоб надод. Интернетро санҷед ва аз нав кӯшиш кунед.'),
      );
    } on http.ClientException {
      throw DriverVerificationException(
        tr('Ба сервер пайваст шуда нашуд. Интернетро санҷед.'),
      );
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw DriverVerificationException(
        tr('Ҷавоби сервер хонда нашуд (HTTP {statusCode}).', {'statusCode': response.statusCode}),
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw DriverVerificationException(
        tr('Ҷавоби ғайричашмдошт аз сервер (HTTP {statusCode}).', {'statusCode': response.statusCode}),
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode != 200) {
      handleGuardResponse(decoded);
      final message = switch (response.statusCode) {
        401 =>
          tr('Сервер воридшавиро қабул накард (HTTP 401). Аз нав ворид шавед.'),
        >= 500 =>
          tr('Хатогии сервер (HTTP {statusCode}). Аз нав кӯшиш кунед.', {'statusCode': response.statusCode}),
        _ =>
          tr('Дархост иҷро нашуд (HTTP {statusCode}).', {'statusCode': response.statusCode}),
      };
      throw DriverVerificationException(
        message,
        statusCode: response.statusCode,
      );
    }
    final verification = decoded['verification'];
    final parsed = DriverVerification.fromJson(
      verification is Map<String, dynamic> ? verification : null,
    );
    await cacheDriverVerification(parsed);
    return parsed;
  }

  static Future<DriverVerification?> cachedDriverVerification() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return null;
    final prefs = await SharedPreferences.getInstance();
    final status = prefs.getString('$_driverVerificationCachePrefix$uid');
    if (status == null) return null;
    return DriverVerification(status: parseDriverVerificationStatus(status));
  }

  static Future<void> cacheDriverVerification(
    DriverVerification verification,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null ||
        uid.isEmpty ||
        verification.status == DriverVerificationStatus.unknown)
      return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_driverVerificationCachePrefix$uid',
      switch (verification.status) {
        DriverVerificationStatus.notSubmitted => 'notSubmitted',
        DriverVerificationStatus.pending => 'pending',
        DriverVerificationStatus.approved => 'approved',
        DriverVerificationStatus.rejected => 'rejected',
        DriverVerificationStatus.unknown => 'unknown',
      },
    );
  }

  static Future<Map<String, dynamic>> submitDriverVerification({
    required String documentType,
    required Uint8List documentImage,
    required Uint8List selfieImage,
    required String idempotencyKey,
    void Function(double progress)? onProgress,
  }) async {
    final client = http.Client();
    try {
      final base = await resolveBaseUrl();
      final token = await firebaseIdToken();
      if (token == null || token.isEmpty) {
        return {'ok': false, 'code': 'AUTH_REQUIRED'};
      }
      final profile = await SharedPreferences.getInstance();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$base/api/driver/verifications'),
      )..headers['Authorization'] = 'Bearer $token';
      request.fields.addAll({
        'document_type': documentType,
        'idempotency_key': idempotencyKey,
        'driver_name': profile.getString('user_name')?.trim() ?? '',
        'driver_phone': profile.getString('user_phone')?.trim() ?? '',
      });
      request.files.add(
        http.MultipartFile.fromBytes(
          'document_image',
          documentImage,
          filename: 'document.jpg',
          contentType: MediaType('image', 'jpeg'),
        ),
      );
      request.files.add(
        http.MultipartFile.fromBytes(
          'selfie_image',
          selfieImage,
          filename: 'selfie.jpg',
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      final total = request.contentLength;
      final body = request.finalize();
      final streamed = http.StreamedRequest(request.method, request.url)
        ..headers.addAll(request.headers)
        ..contentLength = total;
      var sent = 0;
      Stream<List<int>> reportProgress() async* {
        await for (final chunk in body) {
          sent += chunk.length;
          onProgress?.call(total == 0 ? 0 : sent / total);
          yield chunk;
        }
      }

      Future<http.StreamedResponse> sendRequest() async {
        final responseFuture = client.send(streamed);
        try {
          await streamed.sink.addStream(reportProgress());
        } finally {
          await streamed.sink.close();
        }
        return responseFuture;
      }

      final response = await sendRequest().timeout(const Duration(seconds: 60));
      final responseBody = (await http.Response.fromStream(response)).body;
      dynamic decoded;
      try {
        decoded = jsonDecode(responseBody);
      } on FormatException {
        if (kDebugMode)
          debugPrint(
            '[Verification] HTTP ${response.statusCode}; invalid JSON response',
          );
        return {
          'ok': false,
          'code': 'INVALID_RESPONSE',
          'status': response.statusCode,
        };
      }
      if (decoded is! Map<String, dynamic>) {
        if (kDebugMode)
          debugPrint(
            '[Verification] HTTP ${response.statusCode}; unexpected response',
          );
        return {
          'ok': false,
          'code': 'INVALID_RESPONSE',
          'status': response.statusCode,
        };
      }
      handleGuardResponse(decoded);
      final code = apiErrorCode(decoded);
      if (kDebugMode)
        debugPrint(
          '[Verification] HTTP ${response.statusCode}; code=${code ?? 'OK'}',
        );
      return {
        'ok': response.statusCode == 200 || response.statusCode == 201,
        'status': response.statusCode,
        if (code != null) 'code': code,
        ...decoded,
      };
    } on TimeoutException {
      if (kDebugMode) debugPrint('[Verification] request timed out');
      return {'ok': false, 'code': 'TIMEOUT'};
    } catch (_) {
      return {'ok': false, 'code': 'NETWORK_ERROR'};
    } finally {
      client.close();
    }
  }

  static String resolvePhotoUrl(String value) {
    final path = value.trim();
    if (path.startsWith('/')) return '${_customBaseUrl ?? defaultBaseUrl}$path';
    return path;
  }

  static String _platformDefault() {
    return defaultBaseUrl;
  }

  static Future<String?> firebaseIdToken() async {
    try {
      final auth = FirebaseAuth.instance;
      // Wait for Firebase to restore the persisted Google session on cold
      // start. This observes the existing session and never starts a sign-in
      // flow or creates a second Firebase account.
      final user =
          auth.currentUser ??
          await auth.authStateChanges().first.timeout(
            const Duration(seconds: 8),
          );
      if (user == null) {
        _firebaseAuthFailure = 'No signed-in Firebase user was restored.';
        return null;
      }
      final token = await user.getIdToken();
      _firebaseAuthFailure = token == null || token.isEmpty
          ? 'Firebase did not return an ID token.'
          : null;
      return token;
    } catch (error) {
      _firebaseAuthFailure = error.toString();
      debugPrint(
        '[ApiService] Could not read the current Firebase session: $error',
      );
      return null;
    }
  }

  static Future<Map<String, String>?> _authenticatedHeaders() async {
    final token = await firebaseIdToken();
    if (token == null || token.isEmpty) return null;
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  static Future<Map<String, String>?> _freshAuthenticatedHeaders() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        _firebaseAuthFailure = 'No signed-in Firebase user was restored.';
        return null;
      }
      final token = await user.getIdToken(true);
      if (token == null || token.isEmpty) {
        _firebaseAuthFailure = 'Firebase did not return an ID token.';
        return null;
      }
      _firebaseAuthFailure = null;
      return {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };
    } catch (error) {
      _firebaseAuthFailure = error.toString();
      debugPrint('[ApiService] Could not refresh Firebase ID token: $error');
      return null;
    }
  }

  static String get _firebaseAuthErrorMessage {
    final failure = _firebaseAuthFailure ?? '';
    if (failure.contains('No signed-in Firebase user')) {
      return tr('Шумо ворид нашудаед. Бо Google ворид шавед ва аз нав кӯшиш кунед.');
    }
    return 'Firebase authentication is unavailable: $failure';
  }

  /// Resolves the effective backend address: the user-configured override (if
  /// set) or the platform default. Async because the override is stored in prefs.
  static Future<String> resolveBaseUrl() async {
    if (_customBaseUrl != null) return _customBaseUrl!;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_baseUrlPrefsKey)?.trim() ?? '';
    if (saved.isNotEmpty) {
      final normalized = _normalizeUrl(saved);
      _customBaseUrl = normalized;
      return _customBaseUrl!;
    }
    return _platformDefault();
  }

  /// Saves a custom server address for local or alternate deployments.
  /// An empty value resets to the deployed default (Render).
  static Future<void> setCustomBaseUrl(String value) async {
    final trimmed = value.trim();
    final prefs = await SharedPreferences.getInstance();
    if (trimmed.isEmpty) {
      _customBaseUrl = null;
      await prefs.remove(_baseUrlPrefsKey);
      return;
    }
    final normalized = _normalizeUrl(trimmed);
    _customBaseUrl = normalized;
    await prefs.setString(_baseUrlPrefsKey, normalized);
  }

  /// Tidies up a user-typed address: adds scheme, strips trailing slash.
  static String _normalizeUrl(String value) {
    var cleaned = value.trim();
    if (!cleaned.contains('://')) {
      cleaned = 'https://$cleaned';
    }
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  /// Pushes a driver trip/announcement to the backend (REST) and returns the
  /// created trip map — including its REAL server id (UUID) — so callers can
  /// link the locally saved announcement to the server row and later delete
  /// it by that exact id. Returns `null` when the server is unreachable or
  /// rejects the trip.
  static Future<Map<String, dynamic>?> createTrip(
    Map<String, dynamic> payload, {
    bool returnEnvelope = false,
  }) async {
    String? requestUrl;
    String? currentUid;
    try {
      final base = await resolveBaseUrl();
      final uri = Uri.parse('$base/api/trips');
      requestUrl = uri.toString();
      // Keep the verified Firebase owner on the trip so the same signed-in
      // user can later start it.
      final headers = await _freshAuthenticatedHeaders();
      if (headers == null) {
        debugPrint(
          '[ApiService] createTrip not sent: Firebase ID token unavailable; '
          'firebaseUid=${FirebaseAuth.instance.currentUser?.uid ?? "unavailable"}; '
          'firebaseError=$_firebaseAuthFailure',
        );
        return null;
      }
      currentUid = FirebaseAuth.instance.currentUser?.uid;
      final requestBody = jsonEncode(payload);
      if (kDebugMode) {
        // TEMP DEBUG
        debugPrint('[ApiService] createTrip final JSON body: $requestBody');
      }
      debugPrint(
        '[ApiService] createTrip POST $requestUrl; '
        'firebaseUid=${currentUid ?? "unavailable"}; bearerTokenPresent=true; '
        'bodyKeys=${payload.keys.toList()}; price=${payload['price']}; '
        'availableSeats=${payload['available_seats']}',
      );
      final response = await http
          .post(uri, headers: headers, body: requestBody)
          .timeout(const Duration(seconds: 45));
      dynamic responseData;
      try {
        responseData = jsonDecode(response.body);
      } on FormatException {
        responseData = null;
      }
      if (responseData is Map<String, dynamic>) {
        handleGuardResponse(responseData);
      }
      if (kDebugMode) {
        // TEMP DEBUG
        debugPrint(
          '[ApiService] createTrip response: url=$requestUrl; '
          'status=${response.statusCode}; body=${response.body}',
        );
      }
      if (response.statusCode == 201 || response.statusCode == 200) {
        final data = responseData;
        if (data is Map<String, dynamic>) {
          final trip = data['trip'];
          if (returnEnvelope) return data;
          if (trip is Map<String, dynamic>) return trip;
          return data;
        }
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[ApiService] createTrip exception: url=${requestUrl ?? "unresolved"}; '
        'firebaseUid=${currentUid ?? "unavailable"}; '
        'error=$error\n$stackTrace',
      );
      // ignore — backend offline
    }
    return null;
  }

  /// A smaller copy of a car photo, or the photo itself if it cannot be made.
  /// Photos saved by older app versions can be too big for the server.
  static Future<File> _smallPhoto(File photo, String label) async {
    try {
      final compressed = await FlutterImageCompress.compressAndGetFile(
        photo.path,
        '${Directory.systemTemp.path}${Platform.pathSeparator}upload_$label.jpg',
        minWidth: 1280,
        minHeight: 1280,
        quality: 82,
      );
      if (compressed != null && await File(compressed.path).length() > 0) {
        return File(compressed.path);
      }
    } catch (error) {
      debugPrint('[ApiService] photo compression failed: $error');
    }
    return photo;
  }

  /// Sends the three car photos of a trip. A sleeping server or a weak network
  /// often fails the first try, so it tries three times.
  static Future<Map<String, dynamic>?> uploadTripPhotos(
    String tripId,
    File front,
    File rear,
    File side,
  ) async {
    final photos = [
      await _smallPhoto(front, 'front'),
      await _smallPhoto(rear, 'rear'),
      await _smallPhoto(side, 'side'),
    ];
    for (var attempt = 1; attempt <= 3; attempt++) {
      final result = await _sendTripPhotos(
        tripId,
        photos[0],
        photos[1],
        photos[2],
      );
      if (result != null) return result;
      if (attempt < 3) await Future<void>.delayed(Duration(seconds: attempt * 3));
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _sendTripPhotos(
    String tripId,
    File front,
    File rear,
    File side,
  ) async {
    try {
      final base = await resolveBaseUrl();
      final token = await firebaseIdToken();
      if (token == null || token.isEmpty) {
        if (kDebugMode)
          debugPrint('[ApiService] uploadTripPhotos failed: no Firebase token');
        return null;
      }
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$base/api/trips/${Uri.encodeComponent(tripId)}/photos'),
      )..headers['Authorization'] = 'Bearer $token';
      request.files.addAll([
        await http.MultipartFile.fromPath(
          'front',
          front.path,
          contentType: MediaType('image', 'webp'),
        ),
        await http.MultipartFile.fromPath(
          'rear',
          rear.path,
          contentType: MediaType('image', 'webp'),
        ),
        await http.MultipartFile.fromPath(
          'side',
          side.path,
          contentType: MediaType('image', 'webp'),
        ),
      ]);
      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 45),
      );
      final response = await http.Response.fromStream(
        streamedResponse,
      ).timeout(const Duration(seconds: 15));
      if (kDebugMode) {
        debugPrint(
          '[ApiService] uploadTripPhotos response: tripId=$tripId; '
          'status=${response.statusCode}; body=${response.body}',
        );
      }
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) return null;
      final trip = data['trip'];
      return trip is Map<String, dynamic> ? trip : data;
    } catch (error) {
      debugPrint('[ApiService] uploadTripPhotos failed: $error');
      return null;
    }
  }

  static Future<String?> uploadAvatar(File file) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final token = await firebaseIdToken();
      if (user == null || token == null || token.isEmpty) return null;
      final base = await resolveBaseUrl();
      final compressed = await FlutterImageCompress.compressWithFile(
        file.path,
        minWidth: 512,
        minHeight: 512,
        quality: 80,
        format: CompressFormat.webp,
      );
      final bytes = compressed ?? await file.readAsBytes();
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$base/api/users/${Uri.encodeComponent(user.uid)}/avatar'),
      )..headers['Authorization'] = 'Bearer $token';
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: 'avatar.webp',
          contentType: MediaType('image', 'webp'),
        ),
      );
      final response = await http.Response.fromStream(
        await request.send(),
      ).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) return null;
      final payload = jsonDecode(response.body);
      return payload is Map<String, dynamic>
          ? payload['avatar_url']?.toString()
          : null;
    } catch (error) {
      debugPrint('[ApiService] Avatar upload failed: $error');
      return null;
    }
  }

  static Future<bool> registerPushToken(String token) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final headers = await _freshAuthenticatedHeaders();
      if (user == null || headers == null) return false;
      final base = await resolveBaseUrl();
      final response = await http
          .post(
            Uri.parse(
              '$base/api/users/${Uri.encodeComponent(user.uid)}/push-token',
            ),
            headers: headers,
            body: jsonEncode({'token': token}),
          )
          .timeout(const Duration(seconds: 20));
      return response.statusCode == 200;
    } catch (error) {
      debugPrint('[ApiService] Push token registration failed: $error');
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchDriverNotifications() async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _freshAuthenticatedHeaders();
      if (headers == null) return const [];
      final response = await http
          .get(
            Uri.parse('$base/api/driver/notifications'),
            headers: headers..remove('Content-Type'),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return const [];
      final payload = jsonDecode(response.body);
      final notifications = payload is Map ? payload['notifications'] : null;
      if (notifications is! List) return const [];
      return notifications
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// Pushes a driver trip/announcement to the backend (REST fallback used by
  /// the create-order flow). Returns `true` when the server accepted it.
  static Future<bool> postTrip(Map<String, dynamic> payload) async {
    return await createTrip(payload) != null;
  }

  /// Loads bookings stored for a driver so messages survive reconnects.
  /// Returns `null` when they could not be loaded.
  static Future<List<Map<String, dynamic>>?> fetchDriverBookings(
    String driverId,
  ) async {
    try {
      final base = await resolveBaseUrl();
      final uri = Uri.parse(
        '$base/api/bookings',
      ).replace(
        // The server identifies the driver by the token, but it needs a
        // non-empty value even when no phone number is saved.
        queryParameters: {'driver_id': driverId.isEmpty ? 'me' : driverId},
      );
      final headers = await _authenticatedHeaders();
      if (headers == null) return null;
      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final bookings = data['bookings'] as List<dynamic>? ?? const [];
        return bookings.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {
      // ignore — backend offline
    }
    return null;
  }

  /// Returns the server-filtered earnings for the authenticated Firebase user.
  static Future<Map<String, dynamic>?> fetchDriverEarnings({
    required String period,
  }) async {
    String? requestUrl;
    try {
      final base = await resolveBaseUrl();
      final headers = await _freshAuthenticatedHeaders();
      if (headers == null) return null;
      final uri = Uri.parse(
        '$base/api/earnings',
      ).replace(queryParameters: {'period': period});
      requestUrl = uri.toString();
      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
      final decoded = _decodeApiResponse(response, requestUrl);
      if (decoded['ok'] == true && decoded['data'] is Map<String, dynamic>) {
        return decoded['data'] as Map<String, dynamic>;
      }
      debugPrint('[ApiService] earnings failed: ${decoded['error']}');
    } catch (error, stackTrace) {
      // Preserve a distinction between unavailable real data and zero income.
      debugPrint(
        '[ApiService] earnings request failed: url=${requestUrl ?? 'unresolved'}; error=$error\n$stackTrace',
      );
    }
    return null;
  }

  static Future<Map<String, dynamic>?> fetchUserProfile() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final headers = await _freshAuthenticatedHeaders();
      if (user == null || headers == null) return null;
      final base = await resolveBaseUrl();
      final response = await http.get(Uri.parse('$base/api/users/${Uri.encodeComponent(user.uid)}'), headers: headers).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      return data is Map && data['user'] is Map ? Map<String, dynamic>.from(data['user']) : null;
    } catch (_) { return null; }
  }

  static Future<void> saveUserProfile(Map<String, String> profile) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final headers = await _freshAuthenticatedHeaders();
      if (user == null || headers == null) return;
      final base = await resolveBaseUrl();
      await http.put(Uri.parse('$base/api/users/${Uri.encodeComponent(user.uid)}'), headers: headers, body: jsonEncode(profile)).timeout(const Duration(seconds: 15));
    } catch (_) {}
  }

  /// Deletes the signed-in account and its data on the server.
  static Future<Map<String, dynamic>> deleteAccount() async {
    try {
      final headers = await _freshAuthenticatedHeaders();
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (headers == null || uid == null) {
        return {'ok': false, 'error': _firebaseAuthErrorMessage};
      }
      final base = await resolveBaseUrl();
      // The free server may need most of a minute to wake up.
      final response = await http
          .delete(
            Uri.parse('$base/api/users/${Uri.encodeComponent(uid)}'),
            headers: headers..remove('Content-Type'),
          )
          .timeout(const Duration(seconds: 90));
      final decoded = jsonDecode(response.body);
      if (response.statusCode == 200 && decoded is Map<String, dynamic>) {
        return decoded;
      }
      debugPrint('[ApiService] account deletion: ${response.statusCode}');
    } catch (error) {
      debugPrint('[ApiService] account deletion failed: $error');
    }
    return {
      'ok': false,
      'error': tr('Ҳисоб нест нашуд. Интернетро санҷед ва аз нав кӯшиш кунед.'),
    };
  }

  static Future<bool> deleteDriverEarning({required String tripId}) async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _freshAuthenticatedHeaders();
      if (headers == null) return false;
      final uri = Uri.parse(
        '$base/api/earnings/${Uri.encodeComponent(tripId)}',
      );
      final response = await http
          .delete(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return false;
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> && decoded['ok'] == true;
    } catch (error, stackTrace) {
      debugPrint(
        '[ApiService] earnings deletion failed: tripId=$tripId; '
        'error=$error\n$stackTrace',
      );
      return false;
    }
  }

  static Future<Map<String, dynamic>> startTrip({
    required String tripId,
  }) async {
    String? requestUrl;
    String? currentUid;
    try {
      final base = await resolveBaseUrl();
      final uri = Uri.parse(
        '$base/api/trips/${Uri.encodeComponent(tripId)}/start',
      );
      requestUrl = uri.toString();
      final headers = await _freshAuthenticatedHeaders();
      if (headers == null) {
        debugPrint(
          '[ApiService] startTrip not sent: no Firebase ID token; '
          'tripId=$tripId, firebaseError=$_firebaseAuthFailure',
        );
        return {'ok': false, 'error': _firebaseAuthErrorMessage};
      }
      currentUid = FirebaseAuth.instance.currentUser?.uid;
      debugPrint(
        '[ApiService] startTrip POST $requestUrl; tripId=$tripId; '
        'firebaseUid=${currentUid ?? "unavailable"}; '
        'bearerTokenPresent=true',
      );
      final response = await http
          .post(uri, headers: headers)
          .timeout(const Duration(seconds: 45));
      debugPrint(
        '[ApiService] startTrip response: url=$requestUrl; '
        'status=${response.statusCode}; body=${response.body}',
      );
      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } on FormatException catch (error) {
        return {
          'ok': false,
          'error':
              'Server returned non-JSON response '
              '(HTTP ${response.statusCode}): '
              '${response.body.isEmpty ? error.message : response.body}',
        };
      }
      if (decoded is Map<String, dynamic>) {
        if (response.statusCode < 200 || response.statusCode >= 300) {
          final serverError = decoded['error']?.toString();
          final message = response.statusCode == 403
              ? tr('Ин сафарро шумо эҷод накардаед.')
              : response.statusCode == 401
              ? tr('Мӯҳлати воридшавӣ гузашт. Аз нав ворид шавед.')
              : serverError?.isNotEmpty == true
              ? serverError!
              : response.body;
          return {...decoded, 'ok': false, 'error': message};
        }
        return decoded;
      }
      return {
        'ok': false,
        'error':
            tr('Ҷавоби ғайричашмдошт аз сервер (HTTP {statusCode})', {'statusCode': response.statusCode}),
      };
    } catch (error, stackTrace) {
      debugPrint(
        '[ApiService] startTrip request exception: url=${requestUrl ?? "unresolved"}; '
        'tripId=$tripId; firebaseUid=${currentUid ?? "unavailable"}; '
        'error=$error\n$stackTrace',
      );
      return {'ok': false, 'error': tr('Оғози сафар иҷро нашуд')};
    }
  }

  static Future<Map<String, dynamic>> completeTrip({
    required String tripId,
  }) async {
    String? requestUrl;
    try {
      final base = await resolveBaseUrl();
      final headers = await _freshAuthenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': _firebaseAuthErrorMessage};
      }
      requestUrl = '$base/api/trips/${Uri.encodeComponent(tripId)}/complete';
      final response = await http
          .post(Uri.parse(requestUrl), headers: headers)
          .timeout(const Duration(seconds: 45));
      final decoded = _decodeApiResponse(response, requestUrl);
      if (decoded['ok'] != true) {
        return {
          'ok': false,
          'error': decoded['error'],
          'status': response.statusCode,
        };
      }
      return decoded['data'] as Map<String, dynamic>;
    } catch (error, stackTrace) {
      debugPrint(
        '[ApiService] trip completion failed: url=${requestUrl ?? 'unresolved'}; error=$error\n$stackTrace',
      );
      return {
        'ok': false,
        'error':
            tr('Барои анҷоми сафар ба сервер пайваст шуда нашуд. Интернетро санҷед.'),
      };
    }
  }

  static Map<String, dynamic> _decodeApiResponse(
    http.Response response,
    String requestUrl,
  ) {
    final contentType = response.headers['content-type'] ?? '';
    final isJson = RegExp(
      r'application/(?:[a-z0-9.+-]*\+)?json',
      caseSensitive: false,
    ).hasMatch(contentType);
    if (!isJson) {
      final message =
          tr('Ҷавоби нодуруст аз сервер (HTTP {statusCode}).', {'statusCode': response.statusCode});
      debugPrint(
        '[ApiService] non-JSON response: url=$requestUrl; status=${response.statusCode}; content-type=$contentType; location=${response.headers['location'] ?? ''}',
      );
      return {'ok': false, 'error': message};
    }
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return {
          'ok': false,
          'error':
              tr('Ҷавоби нодуруст аз сервер (HTTP {statusCode}).', {'statusCode': response.statusCode}),
        };
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return {
          'ok': false,
          'error':
              decoded['error']?.toString() ??
              tr('Дархост ба сервер иҷро нашуд (HTTP {statusCode}).', {'statusCode': response.statusCode}),
        };
      }
      if (decoded['ok'] == false) {
        return {
          'ok': false,
          'error':
              decoded['error']?.toString() ?? tr('Сервер дархостро рад кард.'),
        };
      }
      return {'ok': true, 'data': decoded};
    } on FormatException {
      debugPrint(
        '[ApiService] malformed JSON response: url=$requestUrl; status=${response.statusCode}; content-type=$contentType',
      );
      return {
        'ok': false,
        'error':
            tr('Ҷавоби нодуруст аз сервер (HTTP {statusCode}). Аз нав кӯшиш кунед.', {'statusCode': response.statusCode}),
      };
    }
  }

  /// Completes a server trip and records the timestamp used by earnings filters.
  static Future<List<Map<String, dynamic>>> fetchPassengerBookings(
    String passengerPhone,
  ) async => await fetchPassengerBookingsOrNull(passengerPhone) ?? const [];

  /// Null when the server could not be asked, unlike an empty list.
  static Future<List<Map<String, dynamic>>?> fetchPassengerBookingsOrNull(
    String passengerPhone,
  ) async {
    try {
      final base = await resolveBaseUrl();
      final uri = Uri.parse(
        '$base/api/bookings',
      ).replace(queryParameters: {'passenger_phone': passengerPhone});
      final headers = await _authenticatedHeaders();
      if (headers == null) return null;
      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final bookings = data['bookings'] as List<dynamic>? ?? const [];
        return bookings.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {
      // ignore transient network errors
    }
    return null;
  }

  /// Clears the Messages page of this account. The server only hides the
  /// bookings; the other side keeps them.
  static Future<bool> deleteAllBookings({
    String? driverId,
    String? passengerPhone,
  }) async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _freshAuthenticatedHeaders();
      if (headers == null) return false;
      final query = <String, String>{
        if (driverId != null)
          'driver_id': driverId.isEmpty ? 'me' : driverId,
        if (passengerPhone != null && passengerPhone.isNotEmpty)
          'passenger_phone': passengerPhone,
      };
      final uri = Uri.parse(
        '$base/api/bookings',
      ).replace(queryParameters: query);
      final response = await http
          .delete(uri, headers: headers..remove('Content-Type'))
          .timeout(const Duration(seconds: 20));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Books a trip through the reliable REST API. The backend persists the
  /// booking and broadcasts the driver notification after committing it.
  static Future<Map<String, dynamic>> createBooking({
    required String tripId,
    required String passengerName,
    required String passengerPhone,
    required int requestedSeats,
    String pickup = '',
    List<String> seats = const [],
    String from = '',
    String to = '',
  }) async {
    try {
      final base = await resolveBaseUrl();
      // Render's free service may sleep. Wake it before sending the booking
      // request so the passenger does not time out during cold start.
      try {
        await http
            .get(Uri.parse('$base/api/health'))
            .timeout(const Duration(seconds: 45));
      } catch (_) {
        // The booking request below remains the source of truth.
      }
      final headers =
          await _freshAuthenticatedHeaders() ??
          {'Content-Type': 'application/json'};
      final response = await http
          .post(
            Uri.parse('$base/api/bookings'),
            headers: headers,
            body: jsonEncode({
              'trip_id': tripId,
              'passenger_name': passengerName,
              'passenger_phone': passengerPhone,
              'requested_seats': requestedSeats,
              'pickup': pickup,
              'seats': seats,
              'from_location': from,
              'to_location': to,
            }),
          )
          .timeout(const Duration(seconds: 45));
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map) {
          return {'ok': false, 'error': tr('${error['message']}')};
        }
        return decoded;
      }
      return {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
    } catch (error) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  /// Asks the driver of a trip to carry a parcel.
  static Future<Map<String, dynamic>> sendParcel({
    required String tripId,
    required String senderName,
    required String senderPhone,
    required Map<String, Object> parcel,
    String from = '',
    String to = '',
  }) async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _authenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': tr('Барои идома ворид шавед')};
      }
      final response = await http
          .post(
            Uri.parse('$base/api/bookings'),
            headers: headers,
            body: jsonEncode({
              'trip_id': tripId,
              'passenger_name': senderName,
              'passenger_phone': senderPhone,
              'parcel': parcel,
              'from_location': from,
              'to_location': to,
            }),
          )
          .timeout(const Duration(seconds: 45));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
      }
      final error = decoded['error'];
      if (error is Map) return {'ok': false, 'error': tr('${error['message']}')};
      return decoded;
    } catch (_) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  /// Takes (+1) or gives back (-1) a seat for someone who did not book.
  /// The driver moves the departure time of an announced trip.
  static Future<Map<String, dynamic>> changeDeparture({
    required String tripId,
    required String departureTime,
  }) async {
    try {
      final headers = await _authenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': tr('Барои идома ворид шавед')};
      }
      final base = await resolveBaseUrl();
      final response = await http
          .post(
            Uri.parse(
              '$base/api/trips/${Uri.encodeComponent(tripId)}/departure',
            ),
            headers: headers,
            body: jsonEncode({'departure_time': departureTime}),
          )
          .timeout(const Duration(seconds: 45));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
      }
      final error = decoded['error'];
      if (error is Map) return {'ok': false, 'error': tr('${error['message']}')};
      if (error is String) return {'ok': false, 'error': tr(error)};
      return decoded;
    } catch (_) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  static Future<Map<String, dynamic>> changeStreetPassengers({
    required String tripId,
    required int delta,
  }) async {
    try {
      final headers = await _authenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': tr('Барои идома ворид шавед')};
      }
      final base = await resolveBaseUrl();
      final response = await http
          .post(
            Uri.parse(
              '$base/api/trips/${Uri.encodeComponent(tripId)}/street-passengers',
            ),
            headers: headers,
            body: jsonEncode({'delta': delta}),
          )
          .timeout(const Duration(seconds: 45));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
      }
      final error = decoded['error'];
      if (error is Map) return {'ok': false, 'error': tr('${error['message']}')};
      return decoded;
    } catch (_) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  /// The id when the driver of [tripId] is a favourite, '' when not, and
  /// null when it cannot be known.
  static Future<String?> findFavoriteDriver(String tripId) async {
    try {
      final headers = await _signedInHeaders();
      if (headers == null || tripId.isEmpty) return null;
      final base = await resolveBaseUrl();
      final response = await http
          .get(
            Uri.parse(
              '$base/api/favorite-drivers?trip_id=${Uri.encodeQueryComponent(tripId)}',
            ),
            headers: headers,
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return '${data['favorite_id'] ?? ''}';
    } catch (_) {
      return null;
    }
  }

  /// The new favourite's id, or null when it failed.
  static Future<String?> addFavoriteDriver(String tripId) async {
    try {
      final headers = await _signedInHeaders();
      if (headers == null) return null;
      final base = await resolveBaseUrl();
      final response = await http
          .post(
            Uri.parse('$base/api/favorite-drivers'),
            headers: headers,
            body: jsonEncode({'trip_id': tripId}),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['id']?.toString();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> removeFavoriteDriver(String id) async {
    try {
      final headers = await _signedInHeaders();
      if (headers == null) return false;
      final base = await resolveBaseUrl();
      final response = await http
          .delete(
            Uri.parse('$base/api/favorite-drivers/${Uri.encodeComponent(id)}'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 20));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// The favourites with their rides, or null when they could not be loaded.
  static Future<List<Map<String, dynamic>>?> fetchFavoriteDrivers() async {
    try {
      final headers = await _signedInHeaders();
      if (headers == null) return null;
      final base = await resolveBaseUrl();
      final response = await http
          .get(Uri.parse('$base/api/favorite-drivers'), headers: headers)
          .timeout(const Duration(seconds: 45));
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final drivers = data['drivers'] as List<dynamic>? ?? const [];
      return drivers.whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return null;
    }
  }

  /// Routes where passengers wait, for an approved driver.
  static Future<List<Map<String, dynamic>>> fetchRouteDemand() async {
    try {
      final headers = await _signedInHeaders();
      if (headers == null) return const [];
      final base = await resolveBaseUrl();
      final response = await http
          .get(Uri.parse('$base/api/route-demand'), headers: headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return const [];
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = data['routes'] as List<dynamic>? ?? const [];
      return routes.whereType<Map<String, dynamic>>().toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<Map<String, dynamic>> decideBooking({
    required String bookingId,
    required bool approved,
  }) async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _authenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': tr('Санҷиши ҳисоб дастрас нест')};
      }
      final response = await http
          .post(
            Uri.parse('$base/api/bookings/$bookingId/decision'),
            headers: headers,
            body: jsonEncode({'decision': approved ? 'approved' : 'rejected'}),
          )
          .timeout(const Duration(seconds: 45));
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) return decoded;
      return {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
    } catch (error) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  /// The passenger takes back a request or booking.
  static Future<Map<String, dynamic>> cancelBooking({
    required String bookingId,
    required String reason,
  }) => _changeBooking(bookingId, 'cancel', {'reason': reason});

  /// The driver marks, or unmarks, a passenger who did not come.
  static Future<Map<String, dynamic>> markNoShow({
    required String bookingId,
    required bool value,
  }) => _changeBooking(bookingId, 'no-show', {'no_show': value});

  /// The passenger asks the driver about something left in the car.
  static Future<Map<String, dynamic>> reportLostItem(
    String bookingId,
    String description,
  ) => _changeBooking(bookingId, 'lost-item', {'description': description});

  /// The driver says whether it is in the car.
  static Future<Map<String, dynamic>> replyLostItem(
    String bookingId,
    bool found,
  ) => _changeBooking(bookingId, 'lost-item/reply', {'found': found});

  /// Reports, and optionally blocks, the other side of a ride.
  static Future<Map<String, dynamic>> reportUser(
    Map<String, Object> body,
  ) async {
    try {
      final headers = await _authenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': tr('Барои идома ворид шавед')};
      }
      final base = await resolveBaseUrl();
      final response = await http
          .post(
            Uri.parse('$base/api/reports'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 45));
      return jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  static Future<bool> unblockUser(String blockId) async {
    try {
      final headers = await _authenticatedHeaders();
      if (headers == null) return false;
      final base = await resolveBaseUrl();
      final response = await http
          .delete(
            Uri.parse('$base/api/blocks/${Uri.encodeComponent(blockId)}'),
            headers: headers,
          )
          .timeout(const Duration(seconds: 20));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> _changeBooking(
    String bookingId,
    String action,
    Map<String, Object> body,
  ) async {
    try {
      final headers = await _authenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': tr('Барои идома ворид шавед')};
      }
      final base = await resolveBaseUrl();
      final response = await http
          .post(
            Uri.parse(
              '$base/api/bookings/${Uri.encodeComponent(bookingId)}/$action',
            ),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 45));
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
      }
      final error = decoded['error'];
      if (error is Map) return {'ok': false, 'error': tr('${error['message']}')};
      return decoded;
    } catch (_) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  static Future<Map<String, dynamic>> sendBookingMessage({
    required String bookingId,
    required String message,
  }) async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _authenticatedHeaders();
      if (headers == null) return {'ok': false, 'error': tr('Иҷозаи воридшавӣ дастрас нест')};
      final response = await http.post(Uri.parse('$base/api/bookings/$bookingId/message'), headers: headers, body: jsonEncode({'message': message})).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
    } catch (error) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  static Future<Map<String, dynamic>> submitReview({
    required String bookingId,
    required String passengerPhone,
    required int rating,
    required String text,
  }) async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _authenticatedHeaders();
      if (headers == null) {
        return {'ok': false, 'error': tr('Иҷозаи воридшавӣ дастрас нест')};
      }
      final response = await http
          .post(
            Uri.parse('$base/api/reviews'),
            headers: headers,
            body: jsonEncode({
              'booking_id': bookingId,
              'passenger_phone': passengerPhone,
              'rating': rating,
              'text': text,
            }),
          )
          .timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map) return {'ok': false, 'error': error['message']};
        return decoded;
      }
      return {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')};
    } catch (error) {
      return {'ok': false, 'error': tr('Пайвастшавӣ ба сервер иҷро нашуд')};
    }
  }

  /// Fetches trips from the backend, optionally filtered by the EXACT route.
  ///
  /// When [from] / [to] are provided they are sent as `?from=...&to=...`
  /// query parameters and the server returns ONLY trips created for that
  /// exact route (from_location + to_location), so the passenger main screen
  /// never displays trips for another route. Returns an empty list on any
  /// failure so callers never have to handle exceptions.
  static Future<List<Map<String, dynamic>>> fetchTrips({
    String? from,
    String? to,
  }) async {
    try {
      final base = await resolveBaseUrl();
      final f = from?.trim();
      final t = to?.trim();
      final uri = Uri.parse('$base/api/trips').replace(
        queryParameters: {
          if (f != null && f.isNotEmpty) 'from': f,
          if (t != null && t.isNotEmpty) 'to': t,
        },
      );
      // The server adds the driver's own phone only for its signed-in owner.
      final response = await http
          .get(uri, headers: await _signedInHeaders())
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final trips = data['trips'] as List<dynamic>? ?? const [];
        return trips.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {
      // ignore — backend offline
    }
    return const [];
  }

  /// Headers of the signed-in account; null for a guest, without waiting.
  static Future<Map<String, String>?> _signedInHeaders() async {
    try {
      if (FirebaseAuth.instance.currentUser == null) return null;
      return await _authenticatedHeaders();
    } catch (_) {
      return null;
    }
  }

  /// Asks for a notification about the next trip on this route. Returns null
  /// on success, otherwise the text of the problem.
  static Future<String?> createRouteAlert({
    required String from,
    required String to,
  }) async {
    try {
      final base = await resolveBaseUrl();
      final headers = await _authenticatedHeaders();
      if (headers == null) return tr('Барои идома ворид шавед');
      final response = await http
          .post(
            Uri.parse('$base/api/route-alerts'),
            headers: headers,
            body: jsonEncode({'from_location': from, 'to_location': to}),
          )
          .timeout(const Duration(seconds: 45));
      if (response.statusCode == 201) return null;
      final decoded = jsonDecode(response.body);
      final error = decoded is Map ? decoded['error'] : null;
      final message = error is Map ? error['message'] : error;
      return message is String
          ? tr(message)
          : tr('Хабарро фаъол карда натавонистем');
    } catch (_) {
      return tr('Пайвастшавӣ ба сервер иҷро нашуд');
    }
  }

  static Future<String?> findActiveDriverTripId({
    required String fromLocation,
    required String toLocation,
    required String departureTime,
  }) async {
    final ownerUid = FirebaseAuth.instance.currentUser?.uid;
    if (ownerUid == null) return null;
    final trips = await fetchTrips();
    final matches = trips.where((trip) {
      return trip['driver_id']?.toString() == ownerUid &&
          trip['from_location']?.toString() == fromLocation &&
          trip['to_location']?.toString() == toLocation &&
          trip['departure_time']?.toString() == departureTime;
    }).toList();
    if (matches.length != 1) return null;
    final id = matches.single['id']?.toString();
    return id == null || id.isEmpty ? null : id;
  }

  /// Deletes a trip on the backend via REST: `http.delete('$base/api/trips/$tripId')`.
  ///
  /// This is the PRIMARY delete path used when the driver taps delete — it
  /// guarantees the row is removed from the server database (Render), and
  /// the server then broadcasts `trip_deleted` to every connected client.
  /// Returns `true` when the server confirmed the deletion (200/204) or
  /// reports the trip as already gone (404) — both mean the server DB is in
  /// sync. Returns `false` only when the server could not be reached.
  static Future<bool> deleteTrip(String tripId) async =>
      (await deleteTripWithResult(tripId))['ok'] == true;

  /// Deletes a trip and exposes diagnostics to the caller. HTTP 404 means the
  /// announcement is already absent, so it is treated as an idempotent success.
  static Future<Map<String, dynamic>> deleteTripWithResult(
    String tripId,
  ) async {
    String url = 'unresolved';
    try {
      final base = await resolveBaseUrl();
      final uri = Uri.parse('$base/api/trips/${Uri.encodeComponent(tripId)}');
      url = uri.toString();
      Map<String, dynamic> lastFailure = {
        'ok': false,
        'error': tr('Ба сервер пайваст шуда нашуд'),
      };

      for (var attempt = 1; attempt <= 2; attempt++) {
        final headers = await _freshAuthenticatedHeaders();
        if (headers == null) {
          final error = _firebaseAuthErrorMessage;
          debugPrint(
            '[ApiService] method=DELETE url=$url attempt=$attempt '
            'status=not_sent body=$error bearerTokenPresent=false',
          );
          lastFailure = {'ok': false, 'error': error};
          continue;
        }
        try {
          final response = await http
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 10));
          final bearerTokenPresent =
              headers['Authorization']?.startsWith('Bearer ') == true;
          debugPrint(
            '[ApiService] method=DELETE url=$url attempt=$attempt '
            'status=${response.statusCode} body=${response.body} '
            'bearerTokenPresent=$bearerTokenPresent',
          );
          if (response.statusCode == 200 ||
              response.statusCode == 204 ||
              response.statusCode == 404) {
            return {'ok': true, 'status': response.statusCode};
          }
          dynamic decoded;
          try {
            decoded = jsonDecode(response.body);
          } on FormatException {
            decoded = null;
          }
          final message = decoded is Map<String, dynamic>
              ? decoded['error']?.toString()
              : null;
          lastFailure = {
            'ok': false,
            'error': message?.isNotEmpty == true
                ? message!
                : tr('Нест кардани эълон иҷро нашуд (HTTP {statusCode})', {'statusCode': response.statusCode}),
            'status': response.statusCode,
            'body': response.body,
          };
        } catch (error, stackTrace) {
          debugPrint(
            '[ApiService] method=DELETE url=$url attempt=$attempt '
            'status=exception body=$error bearerTokenPresent=true\n$stackTrace',
          );
          lastFailure = {
            'ok': false,
            'error': tr('Ба сервер пайваст шуда нашуд'),
          };
        }
      }
      return lastFailure;
    } catch (error, stackTrace) {
      debugPrint(
        '[ApiService] method=DELETE url=$url status=exception body=$error\n$stackTrace',
      );
      return {'ok': false, 'error': tr('Ба сервер пайваст шуда нашуд')};
    }
  }
}
