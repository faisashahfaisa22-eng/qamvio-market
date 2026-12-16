import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/core/app_config.dart';
import 'package:qamvio_seller/main.dart' show SellerAuthScreen;

void main() {
  test('QAMVIO SELLER uses a valid Supabase configuration', () {
    expect(AppConfig.supabaseUrl, startsWith('https://'));
    expect(AppConfig.supabasePublishableKey, startsWith('sb_publishable_'));
    expect(AppConfig.authRedirectUrl, contains('qamvio-seller'));
  });

  testWidgets('Seller login screen displays the QAMVIO identity and fields',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: SellerAuthScreen()),
    );

    expect(find.text('QAMVIO SELLER'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Seller Login'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
  });
}
