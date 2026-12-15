import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/main.dart' show EmailAuthScreen;

void main() {
  testWidgets('Buyer login screen displays the QAMVIO identity and fields',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: EmailAuthScreen()),
    );

    expect(find.text('QAMVIO MARKET'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });
}
