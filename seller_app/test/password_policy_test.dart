import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/core/password_policy.dart';

void main() {
  group('QAMVIO SELLER password policy', () {
    test('accepts a password that meets every rule', () {
      expect(PasswordPolicy.isStrong('Qamvio@2026'), isTrue);
    });

    test('rejects a password missing a required character class', () {
      expect(PasswordPolicy.isStrong('qamvio2026'), isFalse);
      expect(PasswordPolicy.isStrong('Qamvio2026'), isFalse);
      expect(PasswordPolicy.isStrong('Qamvio@Market'), isFalse);
    });
  });
}
