import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../l10n/app_localizations.dart';

const reminderLead = Duration(minutes: 20);

/// The app sends departure times in Tajikistan time, without a zone.
const _tajikistanOffset = Duration(hours: 5);

typedef ReminderTrip = ({String from, String to, String departure});

DateTime? _departureInUtc(String departure) {
  final value = DateTime.tryParse(departure.trim());
  if (value == null) return null;
  if (value.isUtc) return value;
  return DateTime.utc(
    value.year,
    value.month,
    value.day,
    value.hour,
    value.minute,
  ).subtract(_tajikistanOffset);
}

/// When to remind about a departure, or null when that time has passed.
DateTime? reminderTime(String departure, DateTime now) {
  final at = _departureInUtc(departure)?.subtract(reminderLead);
  return at != null && at.isAfter(now) ? at : null;
}

/// Where reminders are planned; the phone itself outside tests.
abstract interface class ReminderScheduler {
  Future<void> schedule(int id, DateTime at, String title, String body);
  Future<void> cancel(int id);
}

class _PhoneScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();

  @override
  Future<void> schedule(int id, DateTime at, String title, String body) =>
      _plugin.zonedSchedule(
        id,
        title,
        body,
        tz.TZDateTime.from(at, tz.UTC),
        NotificationDetails(
          android: AndroidNotificationDetails(
            'intertaxi',
            tr('Огоҳиномаҳо'),
            importance: Importance.max,
            priority: Priority.high,
          ),
          iOS: const DarwinNotificationDetails(presentSound: true),
        ),
        // Exact alarms need a permission the user grants by hand.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );

  @override
  Future<void> cancel(int id) => _plugin.cancel(id);
}

/// "Your trip leaves in 20 minutes", planned on the phone itself.
abstract final class TripReminders {
  static ReminderScheduler scheduler = _PhoneScheduler();

  @visibleForTesting
  static DateTime Function() clock = () => DateTime.now().toUtc();

  static const _groups = ['driver', 'passenger'];

  // One change at a time, so two quick updates cannot undo each other.
  static Future<void> _queue = Future.value();

  /// Plans, moves or (with null) cancels the reminder of one trip.
  static Future<void> put(String group, String key, ReminderTrip? trip) =>
      _change(group, (planned) => _apply(planned, group, key, trip));

  /// Makes [trips] the only trips of [group] that are reminded of.
  static Future<void> replace(String group, Map<String, ReminderTrip> trips) =>
      _change(group, (planned) async {
        for (final key in planned.keys.toList()) {
          if (!trips.containsKey(key)) {
            await _apply(planned, group, key, null);
          }
        }
        for (final entry in trips.entries) {
          await _apply(planned, group, entry.key, entry.value);
        }
      });

  static Future<void> clear() async {
    for (final group in _groups) {
      await replace(group, const {});
    }
  }

  static Future<void> _change(
    String group,
    Future<void> Function(Map<String, String> planned) change,
  ) => _queue = _queue.then((_) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final storageKey = 'trip_reminders_$group';
      final planned = <String, String>{
        ...(jsonDecode(prefs.getString(storageKey) ?? '{}') as Map)
            .cast<String, String>(),
      };
      await change(planned);
      await prefs.setString(storageKey, jsonEncode(planned));
    } catch (error) {
      // A missed reminder must never break the screen that asked for it.
      debugPrint('Could not update trip reminders: $error');
    }
  });

  static Future<void> _apply(
    Map<String, String> planned,
    String group,
    String key,
    ReminderTrip? trip,
  ) async {
    final id = _id('$group:$key');
    if (trip == null) {
      if (planned.remove(key) != null) await scheduler.cancel(id);
      return;
    }
    final signature = '${trip.departure}|${trip.from}|${trip.to}';
    if (planned[key] == signature) return;
    final at = reminderTime(trip.departure, clock());
    if (at == null) {
      // Moved to a time too close to remind of: drop the old plan.
      if (planned.remove(key) != null) await scheduler.cancel(id);
      return;
    }
    final local = _departureInUtc(trip.departure)!.add(_tajikistanOffset);
    String two(int value) => value.toString().padLeft(2, '0');
    await scheduler.schedule(
      id,
      at,
      'InterTaxi',
      '${tr('Баъди 20 дақиқа сафари шумо оғоз мешавад')}\n'
          '${tr(trip.from)} → ${tr(trip.to)}, '
          '${two(local.hour)}:${two(local.minute)}',
    );
    planned[key] = signature;
  }

  /// The same number for the same trip after the app restarts (FNV-1a).
  static int _id(String text) {
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
