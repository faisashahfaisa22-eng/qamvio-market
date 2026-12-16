/// Shared QAMVIO registration password policy.
class PasswordPolicy {
  PasswordPolicy._();

  /// Requires 8+ characters with lower/upper-case letters, a digit,
  /// and at least one non-alphanumeric symbol.
  static bool isStrong(String value) {
    return value.length >= 8 &&
        RegExp(r'[a-z]').hasMatch(value) &&
        RegExp(r'[A-Z]').hasMatch(value) &&
        RegExp(r'[0-9]').hasMatch(value) &&
        RegExp(r'[^A-Za-z0-9]').hasMatch(value);
  }
}
