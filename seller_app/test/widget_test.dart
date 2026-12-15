import 'package:flutter_test/flutter_test.dart';
import 'package:qamvio_seller/core/app_config.dart';

void main() {
  test('QAMVIO SELLER uses a valid Supabase configuration', () {
    expect(AppConfig.supabaseUrl, startsWith('https://'));
    expect(AppConfig.supabasePublishableKey, startsWith('sb_publishable_'));
    expect(AppConfig.authRedirectUrl, contains('qamvio-seller'));
  });
}
