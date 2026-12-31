import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/trip_reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fake implements ReminderScheduler {
  final scheduled = <int, DateTime>{};
  final bodies = <String>[];
  final cancelled = <int>[];

  @override
  Future<void> schedule(int id, DateTime at, String title, String body) async {
    scheduled[id] = at;
    bodies.add(body);
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    scheduled.remove(id);
  }
}

void main() {
  late _Fake fake;
  // 08:00 in Tajikistan is 03:00 UTC, so the reminder is due at 02:40 UTC.
  final now = DateTime.utc(2027, 1, 1);
  const trip = (from: 'Бохтар', to: 'Душанбе', departure: '2027-01-02T08:00:00');
  final due = DateTime.utc(2027, 1, 2, 2, 40);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fake = _Fake();
    TripReminders.scheduler = fake;
    TripReminders.clock = () => now;
  });

  test('is due 20 minutes before departure, Tajikistan time', () {
    expect(reminderTime(trip.departure, now), due);
    expect(reminderTime('2027-01-02T03:00:00Z', now), due);
    expect(reminderTime('', now), isNull);
    expect(reminderTime(trip.departure, due), isNull);
  });

  test('plans one reminder and does not repeat it', () async {
    await TripReminders.put('passenger', 'b1', trip);
    await TripReminders.put('passenger', 'b1', trip);

    expect(fake.scheduled.values, [due]);
    expect(fake.bodies.single, contains('Бохтар → Душанбе, 08:00'));
  });

  test('a booking that is no longer on is not reminded of', () async {
    await TripReminders.put('passenger', 'b1', trip);
    await TripReminders.put('passenger', 'b1', null);
    await TripReminders.put('passenger', 'never-planned', null);

    expect(fake.scheduled, isEmpty);
    expect(fake.cancelled, hasLength(1));
  });

  test('the driver list drops reminders of deleted trips', () async {
    await TripReminders.replace('driver', {'t1': trip, 't2': trip});
    await TripReminders.replace('driver', {'t2': trip});

    expect(fake.scheduled, hasLength(1));
    expect(fake.cancelled, hasLength(1));
  });

  test('a reminder already shown is left on the screen', () async {
    await TripReminders.put('passenger', 'b1', trip);
    TripReminders.clock = () => due.add(const Duration(minutes: 5));
    await TripReminders.put('passenger', 'b1', trip);

    expect(fake.cancelled, isEmpty);
  });

  test('signing out cancels everything', () async {
    await TripReminders.put('passenger', 'b1', trip);
    await TripReminders.replace('driver', {'t1': trip});
    await TripReminders.clear();

    expect(fake.scheduled, isEmpty);
  });
}
