import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_market/core/password_policy.dart';

void main() {
  group('QAMVIO password policy', () {
    test('accepts a password that meets every rule', () {
      expect(PasswordPolicy.isStrong('Qamvio@2026'), isTrue);
    });

    test('rejects passwords shorter than eight characters', () {
      expect(PasswordPolicy.isStrong('Qm@2026'), isFalse);
    });

    test('requires an uppercase letter', () {
      expect(PasswordPolicy.isStrong('qamvio@2026'), isFalse);
    });

    test('requires a lowercase letter', () {
      expect(PasswordPolicy.isStrong('QAMVIO@2026'), isFalse);
    });

    test('requires a digit', () {
      expect(PasswordPolicy.isStrong('Qamvio@Market'), isFalse);
    });

    test('requires a symbol', () {
      expect(PasswordPolicy.isStrong('Qamvio2026'), isFalse);
    });
  });
}
