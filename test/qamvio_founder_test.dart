import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_ui/qamvio_ui.dart';

void main() {
  testWidgets('shared founder card shows the same contact details in every app',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: QamvioFounderCard()),
    ));

    expect(find.text(qamvioFounderName), findsOneWidget);
    expect(find.text(qamvioFounderEmail), findsOneWidget);
    expect(find.text(qamvioFounderWhatsApp), findsOneWidget);
    expect(find.text('Founder & Developer'), findsOneWidget);
  });

  testWidgets('About button opens the shared founder details', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        appBar: AppBar(actions: [QamvioAboutButton()]),
      ),
    ));

    await tester.tap(find.byTooltip('د QAMVIO په اړه'));
    await tester.pumpAndSettle();

    expect(find.text('About QAMVIO'), findsOneWidget);
    expect(find.text(qamvioFounderName), findsOneWidget);
    expect(find.text(qamvioFounderEmail), findsOneWidget);
    expect(find.text(qamvioFounderWhatsApp), findsOneWidget);
  });
}
