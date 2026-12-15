import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/core/auth_error_message.dart';

void main() {
  group('QAMVIO SELLER Auth error messages', () {
    test('maps invalid credentials without exposing server text', () {
      expect(authErrorMessage('Invalid login credentials'), 'ایمیل یا پاسورډ ناسم دی.');
    });

    test('explains email verification requirement', () {
      expect(authErrorMessage('Email not confirmed'), 'لومړی خپل ایمیل تایید کړه، بیا Login وکړه.');
    });

    test('handles rate limits', () {
      expect(authErrorMessage('Too many requests'), 'ډېرې هڅې شوې دي. لږ انتظار وکړه او بیا هڅه وکړه.');
    });

    test('uses a safe generic fallback for unknown server errors', () {
      expect(authErrorMessage('internal database detail'), 'غوښتنه بشپړه نه شوه. خپل معلومات وګوره او بیا هڅه وکړه.');
    });
  });
}