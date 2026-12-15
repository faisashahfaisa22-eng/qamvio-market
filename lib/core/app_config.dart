class AppConfig {
  AppConfig._();

  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://ozdjkgcyttdykdxlcfym.supabase.co',
  );

  // Publishable client key only. Never put service_role keys in a mobile app.
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_z4hP2eL9XxvMQnkZU5raeg_k_q8KsIy',
  );

  // Supabase email confirmation deep link for the Android app.
  // URI schemes cannot contain underscores, so use a hyphenated scheme.
  static const authRedirectUrl = 'com.qamvio.qamvio-market://login-callback';

  static String get supabaseSessionStorageKey =>
      'sb-${Uri.parse(supabaseUrl).host.split('.').first}-auth-token';

  static const defaultCountryCode = '+93';
  static const currencyCode = 'AFN';
}
