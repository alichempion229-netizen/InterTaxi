import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/widgets/parcel_info.dart';
import 'package:intertaxi/widgets/parcel_sheet.dart';
import 'package:intertaxi/widgets/waiting_passengers.dart';

void main() {
  void smallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('the banner stays hidden while nobody waits', (tester) async {
    await tester.pumpWidget(
      host(WaitingPassengersBanner(load: () async => [], onPost: (_, _) {})),
    );
    await tester.pump();
    expect(find.byType(InkWell), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('picking a waiting route opens the form for it', (tester) async {
    smallScreen(tester);
    final posted = <String>[];
    await tester.pumpWidget(
      host(
        WaitingPassengersBanner(
          load: () async => [
            {'from_location': 'Кӯлоб', 'to_location': 'Душанбе', 'count': 7},
          ],
          onPost: (from, to) => posted.addAll([from, to]),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('7 нафар мошин интизоранд'), findsOneWidget);
    await tester.tap(find.byType(InkWell));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(posted, ['Кӯлоб', 'Душанбе']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a parcel is sent only when filled in and promised', (
    tester,
  ) async {
    smallScreen(tester);
    Map<String, Object>? sent;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                sent = await showParcelSheet(context, price: 30),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final send = find.byType(FilledButton);
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Китобҳо');
    await tester.enterText(fields.at(1), 'Сино');
    await tester.enterText(fields.at(2), '123');
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent, isNull);
    expect(find.text('Рақам нодуруст аст'), findsOneWidget);

    await tester.enterText(fields.at(2), '992900000009');
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent?['receiver_phone'], '992900000009');
    expect(sent?['accept_rules'], isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the driver can call the receiver', (tester) async {
    smallScreen(tester);
    await tester.pumpWidget(
      host(
        const ParcelInfo(
          canCall: true,
          booking: {
            'kind': 'parcel',
            'parcel_description': 'Китобҳо',
            'receiver_name': 'Сино',
            'receiver_phone': '992900000009',
          },
        ),
      ),
    );
    expect(find.text('Посылка: Китобҳо'), findsOneWidget);
    expect(find.text('Занг ба қабулкунанда'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
