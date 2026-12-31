import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import 'api_service.dart';
import 'trip_reminders.dart';
import 'socket_service.dart';

/// Deletes the signed-in account: first on the server, then the sign-in
/// itself, then what this phone keeps.
abstract final class AccountDeletion {
  /// Opens the app from the start again. Set in `main()`.
  static VoidCallback? onDeleted;

  /// Returns null when everything is deleted, otherwise a message for the
  /// user. After an error the user is still signed in and can try again.
  static Future<String?> run() async {
    final result = await ApiService.deleteAccount();
    if (result['ok'] != true) {
      return result['error']?.toString() ?? tr('Хатогӣ рӯй дод');
    }
    if (result['firebase_user_deleted'] != true &&
        !await _deleteSignInAccount()) {
      return tr(
        'Маълумот нест шуд, аммо ҳисоби воридшавӣ боқӣ монд. Аз нав кӯшиш кунед.',
      );
    }
    await _forgetOnThisPhone();
    return null;
  }

  static Future<bool> _deleteSignInAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return true;
    try {
      try {
        await user.delete();
      } on FirebaseAuthException catch (error) {
        if (error.code == 'user-not-found') return true;
        if (error.code != 'requires-recent-login') rethrow;
        // Firebase wants a fresh sign-in before it deletes an account.
        await GoogleSignIn.instance.initialize();
        final google = await GoogleSignIn.instance.authenticate();
        await user.reauthenticateWithCredential(
          GoogleAuthProvider.credential(idToken: google.authentication.idToken),
        );
        await user.delete();
      }
      return true;
    } catch (error) {
      debugPrint('Could not delete the sign-in account: $error');
      return false;
    }
  }

  static Future<void> _forgetOnThisPhone() async {
    SocketService.instance.disconnect();
    try {
      await GoogleSignIn.instance.initialize();
      await GoogleSignIn.instance.disconnect();
    } catch (error) {
      debugPrint('Could not clear the Google sign-in session: $error');
    }
    try {
      await FirebaseAuth.instance.signOut();
    } catch (error) {
      debugPrint('Could not sign out: $error');
    }
    await TripReminders.clear();
    await clearLocalData();
    ApiService.resetInMemoryState();
  }

  /// Removes the saved profile, trips and pictures. The language and the look
  /// of the app are kept.
  @visibleForTesting
  static Future<void> clearLocalData() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in [
      'user_avatar_path',
      for (var i = 1; i <= 3; i++) 'driver_car_photo_$i',
    ]) {
      final path = prefs.getString(key) ?? '';
      if (path.isEmpty) continue;
      try {
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      } catch (error) {
        debugPrint('Could not delete a saved picture: $error');
      }
    }
    await AppLocalizations.clearPreferences(prefs);
  }
}
