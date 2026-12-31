import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/share_trip_button.dart';

const _channel = MethodChannel('intertaxi/phone');

const _booking = {
  'from_location': 'Бохтар',
  'to_location': 'Душанбе',
  'departure_time': '2026-12-31T08:05:00',
  'driver_name': 'Алӣ',
  'driver_phone': '992900000001',
  'car_brand': 'Opel',
  'car_model': 'Astra',
  'car_color': 'Сафед',
  'car_plate': '1234 AB',
};

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('the message names the ride, the driver and the car', () {
    expect(
      tripMessage(_booking),
      'Ман бо InterTaxi меравам.\n'
      'Масир: Бохтар → Душанбе\n'
      'Вақт: 31.12 08:05\n'
      'Ронанда: Алӣ, +992900000001\n'
      'Мошин: Opel Astra, Сафед, 1234 AB',
    );
  });

  test('lines the server did not send are left out', () {
    expect(
      tripMessage({'from_location': 'Бохтар', 'to_location': 'Душанбе'}),
      'Ман бо InterTaxi меравам.\nМасир: Бохтар → Душанбе',
    );
  });

  Future<void> press(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ShareTripButton(booking: _booking)),
      ),
    );
    await tester.tap(find.text('Фиристодан ба оила'));
    await tester.pump();
  }

  testWidgets('opens the phone share menu with the message', (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return true;
    });

    await press(tester);

    expect(calls.single.method, 'shareText');
    expect(calls.single.arguments, tripMessage(_booking));
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('copies the message where there is no share menu', (tester) async {
    Object? copied;
    messenger.setMockMethodCallHandler(_channel, (call) async => false);
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'];
      }
      return null;
    });

    await press(tester);
    await tester.pump();

    expect(copied, tripMessage(_booking));
    expect(find.text('Матн нусхабардорӣ шуд'), findsOneWidget);
  });
}
