import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_core/auth_error_message.dart';
import 'package:qamvio_core/password_policy.dart';
import 'package:qamvio_market/core/app_config.dart';
import 'package:qamvio_market/main.dart' show EmailAuthScreen;

void main() {
  group('QAMVIO MARKET configuration', () {
    test('uses the expected Supabase project and buyer email callback', () {
      expect(AppConfig.supabaseUrl, startsWith('https://'));
      expect(AppConfig.supabasePublishableKey, startsWith('sb_publishable_'));
      expect(
        AppConfig.authRedirectUrl,
        'com.qamvio.qamvio-market://login-callback',
      );
      expect(AppConfig.defaultCountryCode, '+93');
      expect(AppConfig.currencyCode, 'AFN');
    });
  });

  group('Shared password policy', () {
    test('accepts a password meeting all requirements', () {
      expect(PasswordPolicy.isStrong('Qamvio2026!'), isTrue);
    });

    test('rejects short passwords and missing character classes', () {
      for (final password in [
        'Qamv1!',
        'qamvio2026!',
        'QAMVIO2026!',
        'QamvioPass!',
        'Qamvio2026',
      ]) {
        expect(PasswordPolicy.isStrong(password), isFalse, reason: password);
      }
    });
  });

  group('Friendly authentication errors', () {
    test('maps invalid credentials to safe Pashto text', () {
      expect(
        authErrorMessage('Invalid login credentials'),
        'ایمیل یا پاسورډ ناسم دی.',
      );
    });

    test('explains email verification requirement', () {
      expect(
        authErrorMessage('Email not confirmed'),
        'لومړی خپل ایمیل تایید کړه، بیا Login وکړه.',
      );
    });

    test('uses a safe fallback for unknown errors', () {
      expect(
        authErrorMessage('Unexpected internal server error'),
        'غوښتنه بشپړه نه شوه. خپل معلومات وګوره او بیا هڅه وکړه.',
      );
    });
  });

  testWidgets('Buyer login screen shows identity and login fields',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: EmailAuthScreen()),
    );

    expect(find.text('QAMVIO MARKET'), findsOneWidget);
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));

    await tester.tap(find.text('نوی کارن یې؟ حساب جوړ کړه'));
    await tester.pump();

    expect(find.text('بشپړ نوم'), findsOneWidget);
    expect(find.text('حساب جوړ کړه'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(3));
  });
}
